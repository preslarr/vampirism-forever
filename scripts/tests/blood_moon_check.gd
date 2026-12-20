extends Node

const HEADSTART_WAIT_SEC: float = 20.0
const FOG_WAIT_SEC: float = 0.35
const BUILD_WAIT_SEC: float = 1.4

var _failures: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()


func _ready() -> void:
	call_deferred("_boot")


func _boot() -> void:
	if name != "BloodMoonCheckRunner":
		var runner: Node = Node.new()
		runner.name = "BloodMoonCheckRunner"
		runner.set_script(get_script())
		get_tree().root.add_child(runner)
		return
	await _run()
	_print_report()
	if NetworkManager.has_active_peer():
		NetworkManager.disconnect_session()
	var scene: Node = get_tree().current_scene
	if scene != null:
		scene.queue_free()
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	_expect(NetworkManager.host_enet(7792, 8) == OK, "Host must open an ENet listen server for Blood Moon checks")
	if not NetworkManager.has_active_peer():
		return
	GameManager.local_player_name = "BloodMoonHost"
	GameManager.prepare_host_lobby()
	GameManager.rpc_request_team_change.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)
	await get_tree().process_frame
	GameManager.rpc_request_headstart_change.rpc_id(1, 30)
	GameManager.start_match()

	var loaded: bool = await _wait_until(func() -> bool:
		return get_tree().current_scene != null and str(get_tree().current_scene.name) == "GameWorld"
	, 8.0)
	_expect(loaded, "Starting a Blood Moon match must load GameWorld")
	if not loaded:
		return

	var headstart: bool = await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HEADSTART
	, HEADSTART_WAIT_SEC)
	_expect(headstart, "Ready-handshake must enter HEADSTART")
	if not headstart:
		return

	var world: Node = get_tree().current_scene
	var day_night: DayNightManager = world.get_node_or_null("Systems/DayNightManager") as DayNightManager
	_expect(day_night != null, "GameWorld must include DayNightManager")
	_expect(world.get_node_or_null("Systems/BotManager") != null, "GameWorld must keep BotManager for Blood Moon bot checks")
	if day_night == null:
		return
	_expect(not day_night.is_cycle_running(), "Day/Night cycle must stay paused during HEADSTART")
	_expect(not day_night.is_blood_moon, "Blood Moon must stay inactive during HEADSTART")
	_expect(day_night.phase == DayNightManager.CyclePhase.PAUSED, "Cycle phase must be PAUSED during HEADSTART")

	GameManager.request_skip_headstart()
	var hunting: bool = await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HUNT
	, 8.0)
	_expect(hunting, "Match must enter THE HUNT after Headstart")
	if not hunting:
		return
	await get_tree().process_frame
	_expect(day_night.is_cycle_running(), "Day/Night cycle must run during THE HUNT")
	_expect(day_night.phase == DayNightManager.CyclePhase.NORMAL, "Hunt must begin in Normal Night")
	_expect(not day_night.is_blood_moon, "Blood Moon must be inactive at Hunt start")

	day_night.server_debug_set_hunt_elapsed(165.0)
	await get_tree().process_frame
	_expect(day_night.phase == DayNightManager.CyclePhase.WARNING, "A 15s warning must begin 15s before the 180s Blood Moon mark")
	_expect(not day_night.is_blood_moon, "Warning phase must not enable Blood Moon bonuses")

	day_night.server_debug_set_hunt_elapsed(180.0)
	await get_tree().process_frame
	_expect(day_night.phase == DayNightManager.CyclePhase.BLOOD_MOON, "Cycle must enter Blood Moon at the 180s Hunt mark")
	_expect(day_night.is_blood_moon, "is_blood_moon must be true at the 180s mark")
	_expect(day_night.time_remaining > 44.0 and day_night.time_remaining <= 45.0, "Blood Moon must start with 45s remaining")

	await _check_vision_and_siege(world, day_night)

	day_night.server_debug_set_hunt_elapsed(225.0)
	await get_tree().process_frame
	_expect(day_night.phase == DayNightManager.CyclePhase.NORMAL, "Blood Moon must end after 45s and return to Normal Night")
	_expect(not day_night.is_blood_moon, "is_blood_moon must restore to false after 45s")

	await _check_vision_and_siege_restored(world, day_night)
	await _check_bot_integration(world, day_night)

	_expect(AudioDirector.has_stream(AudioDirector.SFX_BLOOD_MOON_RISE), "Blood Moon rise cue must load")
	_expect(AudioDirector.has_stream(AudioDirector.SFX_BLOOD_MOON_FADE), "Blood Moon fade cue must load")
	_expect(_living_bots_ok(), "Bots must remain valid through Blood Moon integration")


func _check_vision_and_siege(world: Node, day_night: DayNightManager) -> void:
	var fog: FogOfWarManager = world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager
	var combat: CombatManager = world.get_node_or_null("Systems/CombatManager") as CombatManager
	var buildings: BuildingManager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	_expect(fog != null and combat != null and buildings != null and grid != null, "Vision and siege checks need fog, combat, buildings, and grid")
	if fog == null or combat == null or buildings == null or grid == null:
		return

	var vampire: UnitController = _spawn_dummy_vampire(Vector3(96.0, 0.0, 70.0))
	_expect(vampire != null, "Vision checks need a dummy Elder Vampire")
	if vampire == null:
		return
	day_night.set_meta("vampire_id", vampire.unit_id)
	vampire.vision_radius = 16.0
	vampire.siege_mult = 1.0
	vampire.hp = 5000.0
	vampire.max_hp = 5000.0
	var base_radius: float = 16.0
	await get_tree().create_timer(FOG_WAIT_SEC).timeout
	var boosted_radius: float = fog.effective_vision_radius(vampire)
	_expect(boosted_radius >= base_radius + DayNightManager.VISION_BONUS_M - 0.01, "Vampire vision radius must increase during Blood Moon")
	var outer_point: Vector3 = vampire.global_position + Vector3(base_radius + 2.0, 0.0, 0.0)
	_expect(fog.team_has_vision(GameManager.Team.VAMPIRE, outer_point), "Blood Moon vision must reveal cells outside the normal Vampire radius")
	_notes.append("Blood Moon vision radius %.1f" % boosted_radius)

	var wall: BuildingEntity = await _place_test_wall(world, buildings, grid)
	_expect(wall != null, "Siege checks need a Human wall")
	if wall == null:
		return
	_teleport_unit(vampire, wall.footprint_center() + Vector3(1.6, 0.0, 0.0))
	buildings.server_ability_heal(wall.building_id, wall.max_hp)
	wall = buildings.get_building(wall.building_id)
	var hp_before: float = wall.hp
	combat.apply_building_attack(vampire, wall.building_id)
	wall = buildings.get_building(wall.building_id)
	var moon_damage: float = hp_before - wall.hp
	_expect(moon_damage > 0.0, "Vampire must deal siege damage to the test wall during Blood Moon")
	day_night.set_meta("moon_damage", moon_damage)
	day_night.set_meta("base_radius", base_radius)
	day_night.set_meta("wall_id", wall.building_id)
	_notes.append("Blood Moon siege damage %.2f" % moon_damage)


func _check_vision_and_siege_restored(world: Node, day_night: DayNightManager) -> void:
	var fog: FogOfWarManager = world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager
	var combat: CombatManager = world.get_node_or_null("Systems/CombatManager") as CombatManager
	var buildings: BuildingManager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
	if fog == null or combat == null or buildings == null:
		return
	var vampire: UnitController = combat.find_unit(int(day_night.get_meta("vampire_id", -1)))
	var wall: BuildingEntity = buildings.get_building(int(day_night.get_meta("wall_id", -1)))
	_expect(vampire != null, "Dummy Vampire must still exist after Blood Moon ends")
	if vampire == null:
		return
	await get_tree().create_timer(FOG_WAIT_SEC).timeout
	var restored_radius: float = fog.effective_vision_radius(vampire)
	var base_radius: float = float(day_night.get_meta("base_radius", 16.0))
	_expect(absf(restored_radius - base_radius) <= 0.05, "Vampire vision radius must restore after Blood Moon")
	var outer_point: Vector3 = vampire.global_position + Vector3(base_radius + 2.0, 0.0, 0.0)
	_expect(not fog.team_has_vision(GameManager.Team.VAMPIRE, outer_point), "Cells revealed only by Blood Moon vision must fade after it ends")
	if wall == null:
		_failures.append("Test wall disappeared before restored siege check")
		return
	buildings.server_ability_heal(wall.building_id, wall.max_hp)
	wall = buildings.get_building(wall.building_id)
	var hp_before: float = wall.hp
	combat.apply_building_attack(vampire, wall.building_id)
	wall = buildings.get_building(wall.building_id)
	var normal_damage: float = hp_before - wall.hp
	var moon_damage: float = float(day_night.get_meta("moon_damage", 0.0))
	_expect(normal_damage > 0.0, "Vampire must still deal siege damage after Blood Moon")
	_expect(moon_damage > normal_damage + 0.4, "Blood Moon siege damage must exceed restored Normal Night siege damage")
	_notes.append("Normal siege damage %.2f" % normal_damage)


func _check_bot_integration(world: Node, day_night: DayNightManager) -> void:
	day_night.server_debug_set_hunt_elapsed(360.0)
	await get_tree().process_frame
	_expect(day_night.is_blood_moon, "Second Blood Moon must start at the 360s mark")
	await get_tree().create_timer(1.0).timeout
	var bot_manager: BotManager = world.get_node_or_null("Systems/BotManager") as BotManager
	_expect(bot_manager != null, "BotManager must remain available during Blood Moon")
	_expect(GameManager.bot_ids().size() >= 2, "Human and Vampire bots must remain in the roster during Blood Moon")
	_expect(_living_bots_ok(), "Bots must keep living units while Blood Moon is active")


func _place_test_wall(world: Node, buildings: BuildingManager, grid: GridManager) -> BuildingEntity:
	var human: UnitController = _host_human()
	if human == null:
		_notes.append("Host Human missing before wall placement")
		return null
	var economy: EconomyManager = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
	if economy != null:
		economy.add_resources(1, 80, 20)
	var pair: Array[Vector2i] = _find_build_pair(grid)
	if pair.size() < 2:
		_notes.append("No adjacent GROUND cells found for the test wall")
		return null
	_teleport_unit(human, grid.cell_to_world(pair[0]))
	var check: Dictionary = buildings.evaluate_placement("wall_t1", pair[1], 1)
	if not bool(check.get("ok", false)):
		_notes.append("Wall placement rejected: %s" % str(check.get("reason", "")))
		return null
	if not buildings.server_place_for(1, "wall_t1", pair[1]):
		_notes.append("server_place_for failed for wall_t1 at %s" % str(pair[1]))
		return null
	await get_tree().create_timer(BUILD_WAIT_SEC).timeout
	var building_id: int = grid.get_building_id_at(pair[1])
	return buildings.get_building(building_id)


func _find_build_pair(grid: GridManager) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y: int in range(6, 90):
		for x: int in range(6, 90):
			var stand: Vector2i = Vector2i(x, y)
			var wall: Vector2i = Vector2i(x + 1, y)
			if grid.get_cell(stand) != GridManager.CellType.GROUND:
				continue
			if grid.get_cell(wall) != GridManager.CellType.GROUND:
				continue
			if grid.has_building_at(stand) or grid.has_building_at(wall):
				continue
			result.append(stand)
			result.append(wall)
			return result
	return result


func _spawn_dummy_vampire(spawn_pos: Vector3) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node3D = world.get_node_or_null("Units") as Node3D
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	var pathfinding: PathfindingManager = world.get_node_or_null("Systems/PathfindingManager") as PathfindingManager
	if units_root == null or grid == null or pathfinding == null:
		return null
	var unit_scene: PackedScene = load("res://scenes/units/Unit.tscn") as PackedScene
	if unit_scene == null:
		return null
	var unit: UnitController = unit_scene.instantiate() as UnitController
	unit.role_id = "elder_vampire"
	unit.owner_peer_id = 1
	unit.unit_id = GameManager.allocate_unit_id()
	unit.name = "Unit_%d" % unit.unit_id
	unit.position = spawn_pos
	unit.vampire_subclass = VampireSubclasses.SHADOW_STALKER
	units_root.add_child(unit)
	unit.bind_world(grid, pathfinding)
	VampireSubclasses.apply_to_unit(unit)
	unit.vision_radius = 16.0
	unit.siege_mult = 1.0
	return unit


func _teleport_unit(unit: UnitController, world_pos: Vector3) -> void:
	if unit == null:
		return
	unit.global_position = world_pos
	unit.net_pos = world_pos
	unit.command_stop()


func _host_human() -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and unit.owner_peer_id == 1 and unit.role_id == "human":
			return unit
	return null


func _living_bots_ok() -> bool:
	var world: Node = get_tree().current_scene
	if world == null:
		return false
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return false
	var living_bots: int = 0
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and GameManager.is_bot(unit.owner_peer_id):
			living_bots += 1
	return living_bots >= 1


func _wait_until(predicate: Callable, timeout_sec: float) -> bool:
	var elapsed: float = 0.0
	while elapsed < timeout_sec:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	return bool(predicate.call())


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)


func _print_report() -> void:
	print("=== Blood Moon Check ===")
	for note: String in _notes:
		print("NOTE: %s" % note)
	if _failures.is_empty():
		print("PASS: cycle timing, vision, siege, bots, and audio cues")
		return
	print("FAIL: %d issue(s)" % _failures.size())
	for failure: String in _failures:
		print(" - %s" % failure)
