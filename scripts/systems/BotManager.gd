class_name BotManager
extends Node

const TICK_SEC: float = 0.33
const LOW_HP_RATIO: float = 0.35
const RESUME_HP_RATIO: float = 0.72
const THREAT_RANGE: float = 16.0
const SANCTUM_CENTER: Vector3 = Vector3(96.0, 0.0, 96.0)
const SHOP_PRIORITY: Array[String] = ["claws", "siege_fangs", "carapace", "boots", "blood_vial"]

var grid_manager: GridManager = null
var pathfinding: PathfindingManager = null
var building_manager: BuildingManager = null
var economy_manager: EconomyManager = null
var combat_manager: CombatManager = null
var ability_manager: AbilityManager = null
var fog_manager: FogOfWarManager = null

var _blueprint: MapBlueprint = MapBlueprint.new()
var _tick_left: float = 0.0
var _claimed_pockets: Dictionary = {}
var _bot_memory: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func setup(
	grid: GridManager,
	pathfinder: PathfindingManager,
	buildings: BuildingManager,
	economy: EconomyManager,
	combat: CombatManager,
	abilities: AbilityManager,
	fog: FogOfWarManager
) -> void:
	grid_manager = grid
	pathfinding = pathfinder
	building_manager = buildings
	economy_manager = economy
	combat_manager = combat
	ability_manager = abilities
	fog_manager = fog


func begin_match() -> void:
	_tick_left = 0.0
	_claimed_pockets.clear()
	_bot_memory.clear()


func _physics_process(delta: float) -> void:
	if not _is_authority():
		return
	if not _match_running():
		return
	_tick_left -= delta
	if _tick_left > 0.0:
		return
	_tick_left = TICK_SEC
	_refresh_claims()
	for peer_id: int in GameManager.bot_ids():
		_tick_bot(peer_id)


func _tick_bot(peer_id: int) -> void:
	var unit: UnitController = _unit_for_bot(peer_id)
	if unit == null or not unit.is_alive:
		return
	if unit.role_id == "human":
		_tick_human_bot(peer_id, unit)
		return
	if unit.role_id == "elder_vampire" or unit.role_id == "familiar":
		_tick_vampire_bot(peer_id, unit)


func _tick_human_bot(peer_id: int, unit: UnitController) -> void:
	var memory: Dictionary = _memory_for(peer_id)
	var pocket: Dictionary = _ensure_pocket_claim(peer_id, unit, memory)
	if pocket.is_empty():
		return
	var threat: UnitController = _nearest_visible_enemy(unit)
	if threat != null and _xz_distance(unit.global_position, threat.global_position) <= THREAT_RANGE:
		_human_defend(peer_id, unit, pocket, threat)
		return
	if _repair_if_needed(peer_id, unit):
		return
	if _blood_moon_active() and _repair_walls_if_needed(peer_id, unit):
		return
	if not _unit_inside_pocket(unit, pocket):
		unit.command_move(_pocket_world(pocket))
		return
	if _needs_harvest(peer_id, pocket):
		_harvest_pocket_tree(unit, pocket)
		return
	if _wall_chokes(peer_id, unit, pocket):
		return
	if _build_economy_and_defense(peer_id, unit, pocket):
		return
	if _upgrade_owned_buildings(peer_id, unit):
		return
	if unit.move_state == UnitController.MoveState.IDLE:
		_harvest_pocket_tree(unit, pocket)


func _tick_vampire_bot(peer_id: int, unit: UnitController) -> void:
	_spend_skill_points(peer_id, unit)
	if GameManager.match_state == GameManager.MatchState.HEADSTART:
		if unit.move_state == UnitController.MoveState.IDLE:
			unit.command_move(SANCTUM_CENTER)
		return
	var memory: Dictionary = _memory_for(peer_id)
	var hp_ratio: float = unit.hp / maxf(unit.max_hp, 1.0)
	if hp_ratio <= LOW_HP_RATIO:
		memory["retreating"] = true
	if bool(memory.get("retreating", false)):
		if hp_ratio >= RESUME_HP_RATIO and economy_manager != null and economy_manager.unit_in_shop_range(unit):
			memory["retreating"] = false
		else:
			unit.command_move(SANCTUM_CENTER)
			_try_shop(peer_id, unit)
			_bot_memory[peer_id] = memory
			return
	_bot_memory[peer_id] = memory
	if economy_manager != null and economy_manager.unit_in_shop_range(unit):
		_try_shop(peer_id, unit)
	var prey: UnitController = _nearest_visible_enemy(unit)
	var siege_target: BuildingEntity = _priority_siege_building(unit)
	if _blood_moon_active() and siege_target != null:
		var prey_close: bool = prey != null and _xz_distance(unit.global_position, prey.global_position) <= 7.0
		if not prey_close:
			_cast_vampire_combat(peer_id, unit, null)
			unit.command_attack_building(siege_target.building_id)
			return
	if prey != null:
		_cast_vampire_combat(peer_id, unit, prey)
		unit.command_attack_unit(prey.unit_id)
		return
	if siege_target != null:
		_cast_vampire_combat(peer_id, unit, null)
		unit.command_attack_building(siege_target.building_id)
		return
	_roam_next_pocket(peer_id, unit, memory)


func _human_defend(peer_id: int, unit: UnitController, pocket: Dictionary, threat: UnitController) -> void:
	var wall: BuildingEntity = _most_damaged_owned_building(peer_id)
	if wall != null and ability_manager != null:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 3, wall.footprint_center(), wall.building_id)
		ability_manager.server_cast_for(peer_id, unit.unit_id, 1, wall.footprint_center(), wall.building_id)
	if ability_manager != null:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 2, threat.global_position, -1)
		var retreat: Vector3 = _pocket_world(pocket)
		ability_manager.server_cast_for(peer_id, unit.unit_id, 0, retreat, -1)
	if wall != null and wall.is_damaged():
		unit.command_repair(wall.building_id)
		return
	unit.command_move(_pocket_world(pocket))


func _ensure_pocket_claim(peer_id: int, unit: UnitController, memory: Dictionary) -> Dictionary:
	var claimed_name: String = str(memory.get("pocket", ""))
	if not claimed_name.is_empty():
		var existing: Dictionary = _pocket_by_name(claimed_name)
		if not existing.is_empty():
			return existing
	var best: Dictionary = {}
	var best_distance: float = INF
	for pocket: Dictionary in _blueprint.pockets:
		var pocket_name: String = str(pocket.get("name", ""))
		if _claimed_pockets.has(pocket_name) and int(_claimed_pockets[pocket_name]) != peer_id:
			continue
		if _pocket_occupied_by_other_human(pocket, peer_id):
			continue
		var distance: float = _xz_distance(unit.global_position, _pocket_world(pocket))
		if distance < best_distance:
			best_distance = distance
			best = pocket
	if best.is_empty():
		return {}
	var chosen: String = str(best.get("name", ""))
	_claimed_pockets[chosen] = peer_id
	memory["pocket"] = chosen
	_bot_memory[peer_id] = memory
	unit.command_move(_pocket_world(best))
	return best


func _refresh_claims() -> void:
	var stale: Array[String] = []
	for pocket_name_variant: Variant in _claimed_pockets.keys():
		var pocket_name: String = str(pocket_name_variant)
		var owner_id: int = int(_claimed_pockets[pocket_name])
		var unit: UnitController = _unit_for_bot(owner_id)
		if unit == null or not unit.is_alive or unit.role_id != "human":
			stale.append(pocket_name)
	for pocket_name: String in stale:
		_claimed_pockets.erase(pocket_name)


func _needs_harvest(peer_id: int, pocket: Dictionary) -> bool:
	if economy_manager == null:
		return false
	var lumber: int = economy_manager.lumber_of(peer_id)
	var choke_count: int = _blueprint.pocket_choke_cells(pocket).size()
	var wall_budget: int = choke_count * 15
	if lumber < wall_budget + 40:
		return true
	return lumber < 80 and not _pocket_walls_complete(peer_id, pocket)


func _harvest_pocket_tree(unit: UnitController, pocket: Dictionary) -> void:
	var tree: Vector2i = _nearest_pocket_tree(unit, pocket)
	if tree.x < 0:
		return
	if unit.move_state == UnitController.MoveState.HARVESTING:
		return
	unit.command_harvest(tree)


func _wall_chokes(peer_id: int, unit: UnitController, pocket: Dictionary) -> bool:
	if building_manager == null or grid_manager == null:
		return false
	var chokes: Array[Vector2i] = _blueprint.pocket_choke_cells(pocket)
	for choke: Vector2i in chokes:
		if grid_manager.has_building_at(choke):
			continue
		if economy_manager != null and economy_manager.lumber_of(peer_id) < 15:
			return true
		if _try_place_near(peer_id, unit, "wall_t1", choke):
			return true
		return true
	return false


func _build_economy_and_defense(peer_id: int, unit: UnitController, pocket: Dictionary) -> bool:
	var plan: Array[String] = ["lumber_t1", "econ_t1", "tower_t1", "tower_frost", "lumber_t1", "econ_t1"]
	for data_id: String in plan:
		if _owned_count(peer_id, data_id) > 0 and data_id != "lumber_t1" and data_id != "econ_t1":
			continue
		if data_id == "lumber_t1" and _owned_limit_count(peer_id, "lumber_mill") >= 2:
			continue
		if data_id == "econ_t1" and _owned_limit_count(peer_id, "econ_house") >= 1:
			continue
		var data: BuildingData = GameDatabase.get_building(data_id)
		if data == null:
			continue
		if economy_manager != null and not economy_manager.has_resources(peer_id, data.lumber_cost, data.gold_cost):
			continue
		var cell: Vector2i = _find_build_cell(peer_id, unit, pocket, data_id)
		if cell.x < 0:
			continue
		if _try_place_near(peer_id, unit, data_id, cell):
			return true
	return false


func _upgrade_owned_buildings(peer_id: int, unit: UnitController) -> bool:
	if building_manager == null:
		return false
	var preferred: Array[String] = ["wall_t1", "wall_t2", "tower_t1", "lumber_t1", "econ_t1", "econ_t2"]
	for data_id: String in preferred:
		for record_variant: Variant in building_manager.get_all_records():
			var record: Dictionary = record_variant
			if int(record.get("owner_peer_id", 0)) != peer_id:
				continue
			if str(record.get("data_id", "")) != data_id:
				continue
			var building_id: int = int(record.get("building_id", -1))
			var building: BuildingEntity = building_manager.get_building(building_id)
			if building == null:
				continue
			if unit.global_position.distance_to(building.footprint_center()) > 6.0:
				unit.command_move(building.footprint_center())
				return true
			if building_manager.server_upgrade_for(peer_id, building_id):
				return true
	return false


func _repair_if_needed(peer_id: int, unit: UnitController) -> bool:
	var damaged: BuildingEntity = _most_damaged_owned_building(peer_id)
	if damaged == null:
		return false
	if unit.move_state == UnitController.MoveState.REPAIRING:
		return true
	unit.command_repair(damaged.building_id)
	return true


func _repair_walls_if_needed(peer_id: int, unit: UnitController) -> bool:
	var wall: BuildingEntity = _most_damaged_owned_wall(peer_id)
	if wall == null:
		return false
	if unit.move_state == UnitController.MoveState.REPAIRING:
		return true
	unit.command_repair(wall.building_id)
	return true


func _blood_moon_active() -> bool:
	var world: Node = get_tree().current_scene
	if world == null:
		world = get_parent().get_parent() if get_parent() != null else null
	if world == null:
		return false
	var day_night: DayNightManager = world.get_node_or_null("Systems/DayNightManager") as DayNightManager
	return day_night != null and day_night.is_blood_moon


func _try_place_near(peer_id: int, unit: UnitController, data_id: String, cell: Vector2i) -> bool:
	if building_manager == null or grid_manager == null:
		return false
	var data: BuildingData = GameDatabase.get_building(data_id)
	var footprint: Vector2i = Vector2i(1, 1)
	if data != null:
		footprint = data.footprint
	var center: Vector3 = grid_manager.footprint_to_world_center(cell, footprint)
	var check: Dictionary = building_manager.evaluate_placement(data_id, cell, peer_id)
	if bool(check.get("ok", false)):
		return building_manager.server_place_for(peer_id, data_id, cell)
	var reason: String = str(check.get("reason", ""))
	if reason.contains("out of range") or reason.contains("standing"):
		unit.command_move(_stand_near(center, unit.global_position))
		return true
	if _xz_distance(unit.global_position, center) > 5.5:
		unit.command_move(_stand_near(center, unit.global_position))
		return true
	return false


func _find_build_cell(peer_id: int, unit: UnitController, pocket: Dictionary, data_id: String) -> Vector2i:
	if grid_manager == null:
		return Vector2i(-1, -1)
	var rect: Rect2i = pocket.get("rect", Rect2i())
	var best: Vector2i = Vector2i(-1, -1)
	var best_score: float = INF
	for y: int in range(rect.position.y, rect.position.y + rect.size.y):
		for x: int in range(rect.position.x, rect.position.x + rect.size.x):
			var cell: Vector2i = Vector2i(x, y)
			if grid_manager.get_cell(cell) != GridManager.CellType.GROUND:
				continue
			if grid_manager.has_building_at(cell):
				continue
			var check: Dictionary = building_manager.evaluate_placement(data_id, cell, peer_id)
			var reason: String = str(check.get("reason", ""))
			if not bool(check.get("ok", false)) and not reason.contains("out of range") and not reason.contains("standing"):
				continue
			var score: float = _xz_distance(unit.global_position, grid_manager.cell_to_world(cell))
			if data_id == "lumber_t1":
				score -= 8.0
			if score < best_score:
				best_score = score
				best = cell
	return best


func _try_shop(peer_id: int, unit: UnitController) -> void:
	if economy_manager == null:
		return
	if unit.hp / maxf(unit.max_hp, 1.0) < 0.55:
		economy_manager.server_buy_shop_for(peer_id, "blood_vial")
	for upgrade_id: String in SHOP_PRIORITY:
		economy_manager.server_buy_shop_for(peer_id, upgrade_id)


func _spend_skill_points(peer_id: int, unit: UnitController) -> void:
	if ability_manager == null or unit.skill_points <= 0:
		return
	var order: Array[int] = _skill_order_for(unit)
	for slot: int in order:
		if unit.skill_points <= 0:
			return
		ability_manager.server_level_for(peer_id, unit.unit_id, slot)


func _cast_vampire_combat(peer_id: int, unit: UnitController, prey: UnitController) -> void:
	if ability_manager == null:
		return
	var aim: Vector3 = unit.global_position + Vector3(0.0, 0.0, -4.0)
	if prey != null:
		aim = prey.global_position
	var subclass_id: String = VampireSubclasses.normalize(unit.vampire_subclass)
	if subclass_id == VampireSubclasses.SHADOW_STALKER:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 0, aim, -1)
		ability_manager.server_cast_for(peer_id, unit.unit_id, 1, unit.global_position, -1)
		if unit.hp / maxf(unit.max_hp, 1.0) < 0.50:
			ability_manager.server_cast_for(peer_id, unit.unit_id, 2, unit.global_position, -1)
	elif subclass_id == VampireSubclasses.NECRO_ALCHEMIST:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 1, unit.global_position, -1)
		ability_manager.server_cast_for(peer_id, unit.unit_id, 0, aim, -1)
		if unit.hp / maxf(unit.max_hp, 1.0) < 0.60:
			ability_manager.server_cast_for(peer_id, unit.unit_id, 2, unit.global_position, -1)
	else:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 1, unit.global_position, -1)
		ability_manager.server_cast_for(peer_id, unit.unit_id, 0, aim, -1)
		if unit.hp / maxf(unit.max_hp, 1.0) < 0.55:
			ability_manager.server_cast_for(peer_id, unit.unit_id, 2, unit.global_position, -1)
	if unit.level >= 4:
		ability_manager.server_cast_for(peer_id, unit.unit_id, 3, unit.global_position, -1)


func _roam_next_pocket(peer_id: int, unit: UnitController, memory: Dictionary) -> void:
	var index: int = int(memory.get("roam_index", absi(peer_id)))
	if _blueprint.pockets.is_empty():
		return
	var pocket: Dictionary = _blueprint.pockets[index % _blueprint.pockets.size()]
	var target: Vector3 = _pocket_world(pocket)
	if _xz_distance(unit.global_position, target) <= 4.0:
		memory["roam_index"] = index + 1
		_bot_memory[peer_id] = memory
		pocket = _blueprint.pockets[int(memory["roam_index"]) % _blueprint.pockets.size()]
		target = _pocket_world(pocket)
	if unit.move_state == UnitController.MoveState.IDLE or unit.move_state == UnitController.MoveState.MOVING:
		unit.command_move(target)


func _priority_siege_building(unit: UnitController) -> BuildingEntity:
	if building_manager == null:
		return null
	var best: BuildingEntity = null
	var best_distance: float = INF
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("team", GameManager.Team.HUMAN)) != GameManager.Team.HUMAN:
			continue
		var building: BuildingEntity = building_manager.get_building(int(record.get("building_id", -1)))
		if building == null:
			continue
		var data_id: String = str(record.get("data_id", ""))
		var distance: float = _xz_distance(unit.global_position, building.footprint_center())
		if data_id.begins_with("wall_"):
			distance -= 12.0
		if distance < best_distance:
			best_distance = distance
			best = building
	return best


func _nearest_visible_enemy(unit: UnitController) -> UnitController:
	if combat_manager == null:
		return null
	var best: UnitController = null
	var best_distance: float = INF
	for other: UnitController in combat_manager.living_units():
		if other.team == unit.team:
			continue
		if fog_manager != null and not fog_manager.team_can_see_unit(unit.team, other):
			continue
		var distance: float = _xz_distance(unit.global_position, other.global_position)
		if distance < best_distance:
			best_distance = distance
			best = other
	return best


func _most_damaged_owned_wall(peer_id: int) -> BuildingEntity:
	if building_manager == null:
		return null
	var best: BuildingEntity = null
	var worst_ratio: float = 0.995
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("owner_peer_id", 0)) != peer_id:
			continue
		var data_id: String = str(record.get("data_id", ""))
		if not data_id.begins_with("wall_"):
			continue
		var hp: float = float(record.get("hp", 0.0))
		var max_hp: float = maxf(float(record.get("max_hp", 1.0)), 1.0)
		var ratio: float = hp / max_hp
		if ratio >= worst_ratio:
			continue
		var building: BuildingEntity = building_manager.get_building(int(record.get("building_id", -1)))
		if building == null or not building.is_damaged():
			continue
		worst_ratio = ratio
		best = building
	return best


func _most_damaged_owned_building(peer_id: int) -> BuildingEntity:
	if building_manager == null:
		return null
	var best: BuildingEntity = null
	var worst_ratio: float = 0.98
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("owner_peer_id", 0)) != peer_id:
			continue
		var hp: float = float(record.get("hp", 0.0))
		var max_hp: float = maxf(float(record.get("max_hp", 1.0)), 1.0)
		var ratio: float = hp / max_hp
		if ratio >= worst_ratio:
			continue
		var building: BuildingEntity = building_manager.get_building(int(record.get("building_id", -1)))
		if building == null or not building.is_damaged():
			continue
		worst_ratio = ratio
		best = building
	return best


func _pocket_walls_complete(peer_id: int, pocket: Dictionary) -> bool:
	if grid_manager == null:
		return false
	for choke: Vector2i in _blueprint.pocket_choke_cells(pocket):
		if not grid_manager.has_building_at(choke):
			return false
		var building_id: int = grid_manager.get_building_id_at(choke)
		if building_manager == null:
			continue
		var record: Dictionary = building_manager.get_record(building_id)
		if int(record.get("owner_peer_id", 0)) != peer_id:
			return false
	return true


func _owned_count(peer_id: int, data_id: String) -> int:
	if building_manager == null:
		return 0
	var count: int = 0
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("owner_peer_id", 0)) != peer_id:
			continue
		if str(record.get("data_id", "")) == data_id:
			count += 1
	return count


func _owned_limit_count(peer_id: int, limit_group: String) -> int:
	if building_manager == null:
		return 0
	var count: int = 0
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("owner_peer_id", 0)) != peer_id:
			continue
		var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
		if data != null and data.limit_group == limit_group:
			count += 1
	return count


func _nearest_pocket_tree(unit: UnitController, pocket: Dictionary) -> Vector2i:
	var best: Vector2i = Vector2i(-1, -1)
	var best_distance: float = INF
	var trees: Array = pocket.get("trees", [])
	for tree_variant: Variant in trees:
		var tree: Vector2i = tree_variant as Vector2i
		if grid_manager != null and grid_manager.get_cell(tree) != GridManager.CellType.TREE:
			continue
		var distance: float = _xz_distance(unit.global_position, grid_manager.cell_to_world(tree) if grid_manager != null else Vector3.ZERO)
		if distance < best_distance:
			best_distance = distance
			best = tree
	if best.x >= 0:
		return best
	if grid_manager == null:
		return Vector2i(-1, -1)
	for tree: Vector2i in grid_manager.tree_positions:
		var distance: float = _xz_distance(unit.global_position, grid_manager.cell_to_world(tree))
		if distance < best_distance:
			best_distance = distance
			best = tree
	return best


func _unit_inside_pocket(unit: UnitController, pocket: Dictionary) -> bool:
	if grid_manager == null:
		return false
	var cell: Vector2i = grid_manager.world_to_cell(unit.global_position)
	var rect: Rect2i = pocket.get("rect", Rect2i())
	if rect.has_point(cell):
		return true
	return _xz_distance(unit.global_position, _pocket_world(pocket)) <= 6.0


func _pocket_occupied_by_other_human(pocket: Dictionary, peer_id: int) -> bool:
	if combat_manager == null or grid_manager == null:
		return false
	var rect: Rect2i = pocket.get("rect", Rect2i())
	for unit: UnitController in combat_manager.living_units():
		if unit.role_id != "human" or unit.owner_peer_id == peer_id:
			continue
		if rect.has_point(grid_manager.world_to_cell(unit.global_position)):
			return true
	return false


func _pocket_by_name(pocket_name: String) -> Dictionary:
	for pocket: Dictionary in _blueprint.pockets:
		if str(pocket.get("name", "")) == pocket_name:
			return pocket
	return {}


func _pocket_world(pocket: Dictionary) -> Vector3:
	if grid_manager == null:
		return Vector3(96.0, 0.0, 96.0)
	return grid_manager.cell_to_world(_blueprint.pocket_sample_cell(pocket))


func _stand_near(target: Vector3, from_pos: Vector3) -> Vector3:
	var offset: Vector3 = Vector3(from_pos.x - target.x, 0.0, from_pos.z - target.z)
	if offset.length() < 0.1:
		offset = Vector3(1.5, 0.0, 0.0)
	return target + offset.normalized() * 2.2


func _unit_for_bot(peer_id: int) -> UnitController:
	if combat_manager == null:
		return null
	var human: UnitController = null
	var vampire: UnitController = null
	for unit: UnitController in combat_manager.living_units():
		if unit.owner_peer_id != peer_id:
			continue
		if unit.role_id == "human":
			human = unit
		elif unit.role_id == "elder_vampire" or unit.role_id == "familiar":
			vampire = unit
	if human != null:
		return human
	return vampire


func _skill_order_for(unit: UnitController) -> Array[int]:
	if unit != null and unit.role_id == "elder_vampire":
		var subclass_id: String = VampireSubclasses.normalize(unit.vampire_subclass)
		if subclass_id == VampireSubclasses.SHADOW_STALKER:
			return [0, 2, 1, 3]
		if subclass_id == VampireSubclasses.NECRO_ALCHEMIST:
			return [1, 0, 2, 3]
		return [1, 0, 3, 2]
	return [0, 1, 2, 3]


func _memory_for(peer_id: int) -> Dictionary:
	if not _bot_memory.has(peer_id):
		_bot_memory[peer_id] = {}
	return (_bot_memory[peer_id] as Dictionary).duplicate(true)


func _xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _match_running() -> bool:
	return (
		GameManager.match_state == GameManager.MatchState.HEADSTART
		or GameManager.match_state == GameManager.MatchState.HUNT
	)


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return false
	return multiplayer.is_server()
