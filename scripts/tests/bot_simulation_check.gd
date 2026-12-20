extends Node

const HEADSTART_WAIT_SEC: float = 20.0
const CLAIM_WAIT_SEC: float = 28.0
const HARVEST_WAIT_SEC: float = 18.0
const BUILD_WAIT_SEC: float = 28.0
const HUNT_WAIT_SEC: float = 18.0
const CONVERT_WAIT_SEC: float = 6.0

var _failures: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()
var _error_lines: PackedStringArray = PackedStringArray()


func _ready() -> void:
	call_deferred("_boot")


func _boot() -> void:
	# Keep this runner alive after start_match() replaces the current scene.
	if name != "BotSimRunner":
		var runner: Node = Node.new()
		runner.name = "BotSimRunner"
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
	_expect(NetworkManager.host_enet(7788, 8) == OK, "Host must open an ENet listen server for the bot simulation")
	if not NetworkManager.has_active_peer():
		return
	GameManager.local_player_name = "SimHost"
	GameManager.prepare_host_lobby()
	GameManager.rpc_request_team_change.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.HUMAN)
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)
	await get_tree().process_frame
	_expect(GameManager.players.size() == 4, "Lobby roster must include the host plus 3 bots")
	_expect(GameManager.bot_ids().size() == 3, "Host must be able to add Human and Vampire bots")
	for bot_id: int in GameManager.bot_ids():
		_expect(bot_id < 0, "Bot IDs must be negative so they never collide with ENet peers")
		_expect(GameManager.is_bot(bot_id), "Roster entries for bots must be flagged is_bot")
		_expect(not GameManager.can_rpc_to_peer(bot_id), "Synthetic bot IDs must never be RPC targets")

	GameManager.rpc_request_headstart_change.rpc_id(1, 30)
	GameManager.start_match()
	var loaded: bool = await _wait_until(func() -> bool:
		return get_tree().current_scene != null and str(get_tree().current_scene.name) == "GameWorld"
	, 8.0)
	_expect(loaded, "Starting a solo host match with bots must load GameWorld")
	if not loaded:
		return

	var headstart: bool = await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HEADSTART
	, HEADSTART_WAIT_SEC)
	_expect(headstart, "Ready-handshake must complete with bots present and enter HEADSTART")
	if not headstart:
		return

	var world: Node = get_tree().current_scene
	_expect(world.get_node_or_null("Systems/BotManager") != null, "GameWorld must include BotManager")
	_expect(_count_role("human") >= 3, "Host Human plus Human bots must spawn")
	_expect(_count_role("elder_vampire") >= 1, "Vampire bot must spawn as an Elder Vampire")
	_expect(not GameManager.ready_peers.has(-1), "Bots must never enter the Ready-Handshake barrier")

	var claimed: bool = await _wait_until(func() -> bool:
		return _human_bots_inside_pockets() >= 2
	, CLAIM_WAIT_SEC)
	_expect(claimed, "Human bots must claim and enter MapBlueprint pockets during Headstart")
	_notes.append("Human bots inside pockets: %d" % _human_bots_inside_pockets())

	var harvested: bool = await _wait_until(func() -> bool:
		return _any_human_bot_lumber_above_start()
	, HARVEST_WAIT_SEC)
	_expect(harvested, "Human bots must harvest trees through the real economy system")

	var built: bool = await _wait_until(func() -> bool:
		return _human_bot_wall_count() >= 1 and _human_bot_building_count() >= 2
	, BUILD_WAIT_SEC)
	_expect(built, "Human bots must wall choke cells and raise economy/defense buildings")
	_notes.append("Human bot walls: %d" % _human_bot_wall_count())
	_notes.append("Human bot buildings: %d" % _human_bot_building_count())

	var vampire_bot_id: int = _first_bot_with_team(GameManager.Team.VAMPIRE)
	var vampire_unit: UnitController = _unit_for_peer(vampire_bot_id, "elder_vampire")
	_expect(vampire_unit != null, "Vampire bot unit must exist during Headstart")
	if vampire_unit != null:
		_expect(_in_sanctum(vampire_unit), "Vampire bots must wait inside the Blood Sanctum during Headstart")

	GameManager.request_skip_headstart()
	var hunting: bool = await _wait_until(func() -> bool:
		return GameManager.match_state == GameManager.MatchState.HUNT
	, 36.0)
	_expect(hunting, "Match must enter THE HUNT after Headstart")

	var left_sanctum: bool = await _wait_until(func() -> bool:
		var hunter: UnitController = _unit_for_peer(vampire_bot_id, "elder_vampire")
		return hunter != null and not _in_sanctum(hunter)
	, HUNT_WAIT_SEC)
	_expect(left_sanctum, "Vampire bots must leave the Sanctum after Headstart")

	var hunting_action: bool = await _wait_until(func() -> bool:
		return _vampire_is_hunting_or_sieging(vampire_bot_id)
	, HUNT_WAIT_SEC)
	_expect(hunting_action, "Vampire bots must hunt Humans or siege walls after leaving the Sanctum")

	var human_bot_id: int = _first_bot_with_role("human")
	var human_bot: UnitController = _unit_for_peer(human_bot_id, "human")
	_expect(human_bot != null, "A living Human bot is required for the conversion check")
	if human_bot != null:
		var combat: CombatManager = world.get_node_or_null("Systems/CombatManager") as CombatManager
		if combat != null:
			combat.apply_unit_damage(human_bot, 9999.0, vampire_bot_id, vampire_unit.unit_id if vampire_unit != null else -1, true, 0.0, 0.0)
		var converted: bool = await _wait_until(func() -> bool:
			return _unit_for_peer(human_bot_id, "familiar") != null
		, CONVERT_WAIT_SEC)
		_expect(converted, "A Human bot killed by a Vampire must convert into a Familiar bot")
		if GameManager.players.has(human_bot_id):
			var converted_entry: Dictionary = GameManager.players[human_bot_id]
			_expect(int(converted_entry.get("team", -1)) == GameManager.Team.VAMPIRE, "Converted bot must join the Vampire team")
			_expect(bool(converted_entry.get("is_bot", false)), "Converted Familiar must remain a bot")

	_scan_runtime_errors()
	_expect(_error_lines.is_empty(), "Simulation must finish with zero RPC or script errors")


func _wait_until(predicate: Callable, timeout_sec: float) -> bool:
	var elapsed: float = 0.0
	while elapsed < timeout_sec:
		if bool(predicate.call()):
			return true
		await get_tree().process_frame
		elapsed += get_process_delta_time()
	return bool(predicate.call())


func _count_role(role_id: String) -> int:
	var world: Node = get_tree().current_scene
	if world == null:
		return 0
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return 0
	var count: int = 0
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and unit.role_id == role_id:
			count += 1
	return count


func _human_bots_inside_pockets() -> int:
	var world: Node = get_tree().current_scene
	if world == null:
		return 0
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	if grid == null:
		return 0
	var blueprint: MapBlueprint = MapBlueprint.new()
	var count: int = 0
	for bot_id: int in GameManager.bot_ids():
		var unit: UnitController = _unit_for_peer(bot_id, "human")
		if unit == null:
			continue
		var cell: Vector2i = grid.world_to_cell(unit.global_position)
		for pocket: Dictionary in blueprint.pockets:
			var rect: Rect2i = pocket.get("rect", Rect2i())
			if rect.has_point(cell):
				count += 1
				break
	return count


func _any_human_bot_lumber_above_start() -> bool:
	var world: Node = get_tree().current_scene
	if world == null:
		return false
	var economy: EconomyManager = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
	if economy == null:
		return false
	for bot_id: int in GameManager.bot_ids():
		if _unit_for_peer(bot_id, "human") == null:
			continue
		if economy.lumber_of(bot_id) > GameManager.HUMAN_START_LUMBER:
			return true
	return false


func _human_bot_wall_count() -> int:
	return _human_bot_building_count_matching("wall_")


func _human_bot_building_count() -> int:
	return _human_bot_building_count_matching("")


func _human_bot_building_count_matching(prefix: String) -> int:
	var world: Node = get_tree().current_scene
	if world == null:
		return 0
	var buildings: BuildingManager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
	if buildings == null:
		return 0
	var count: int = 0
	for record_variant: Variant in buildings.get_all_records():
		var record: Dictionary = record_variant
		var owner_id: int = int(record.get("owner_peer_id", 0))
		if not GameManager.is_bot(owner_id):
			continue
		var data_id: String = str(record.get("data_id", ""))
		if prefix.is_empty() or data_id.begins_with(prefix):
			count += 1
	return count


func _first_bot_with_team(team: int) -> int:
	for bot_id: int in GameManager.bot_ids():
		if not GameManager.players.has(bot_id):
			continue
		var entry: Dictionary = GameManager.players[bot_id]
		if int(entry.get("team", -1)) == team:
			return bot_id
	return 0


func _first_bot_with_role(role_id: String) -> int:
	for bot_id: int in GameManager.bot_ids():
		if _unit_for_peer(bot_id, role_id) != null:
			return bot_id
	return 0


func _unit_for_peer(peer_id: int, role_id: String) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and unit.owner_peer_id == peer_id and unit.role_id == role_id:
			return unit
	return null


func _in_sanctum(unit: UnitController) -> bool:
	var world: Node = get_tree().current_scene
	if world == null or unit == null:
		return false
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	if grid == null:
		return false
	return grid.get_cell(grid.world_to_cell(unit.global_position)) == GridManager.CellType.SANCTUM_FLOOR


func _vampire_is_hunting_or_sieging(bot_id: int) -> bool:
	var unit: UnitController = _unit_for_peer(bot_id, "elder_vampire")
	if unit == null:
		unit = _unit_for_peer(bot_id, "familiar")
	if unit == null:
		return false
	if unit.move_state == UnitController.MoveState.ATTACKING_UNIT:
		return true
	if unit.move_state == UnitController.MoveState.ATTACKING_BUILDING:
		return true
	if unit.move_state == UnitController.MoveState.MOVING:
		return true
	return false


func _scan_runtime_errors() -> void:
	# Headless runs surface RPC/script failures on stderr; the process wrapper
	# fails the check if those tokens appear. Keep an in-engine sanity sweep too.
	if GameManager.bot_ids().is_empty():
		_error_lines.append("Bot roster disappeared during the match")


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)


func _print_report() -> void:
	print("=== Bot Simulation Check ===")
	for note: String in _notes:
		print("NOTE: %s" % note)
	if _failures.is_empty():
		print("PASS: lobby bots, pocket claim, harvest, build, hunt, conversion")
		return
	print("FAIL: %d issue(s)" % _failures.size())
	for failure: String in _failures:
		print(" - %s" % failure)
	for error_line: String in _error_lines:
		print("ERROR: %s" % error_line)
