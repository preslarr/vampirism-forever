class_name BuildingManager
extends Node

signal action_rejected(reason: String)
const BUILDING_SCENE_PATH: String = "res://scenes/buildings/Building.tscn"
const STARTER_BUILDING_IDS: Array[String] = [
	"wall_t1",
	"tower_t1",
	"tower_frost",
	"watchtower",
	"lumber_t1",
	"econ_t1",
	"slayer_guild",
]
const REPAIR_HP_PER_SEC: float = 35.0
const REPAIR_HP_PER_LUMBER: float = 15.0
const REPAIR_RANGE: float = 3.5
const SELL_DAMAGE_LOCK_SEC: float = 5.0
const CONSTRUCTION_START_RATIO: float = 0.10
const HP_SYNC_INTERVAL: float = 0.2
const SLAYER_RECRUIT_LUMBER: int = 100
const SLAYER_RECRUIT_GOLD: int = 75
const SLAYER_RECRUIT_CD_SEC: float = 30.0

var grid_manager: GridManager = null
var buildings_root: Node3D = null
var economy_manager: EconomyManager = null

var _buildings: Dictionary = {}
var _next_building_id: int = 1
var _repair_progress: Dictionary = {}
var _hp_sync_left: Dictionary = {}
var _slayer_recruit_ready_at: Dictionary = {}
var _match_started: bool = false


func _ready() -> void:
	NetworkManager.peer_disconnected.connect(_on_peer_disconnected)


func setup(grid: GridManager, root: Node3D, economy: EconomyManager = null) -> void:
	grid_manager = grid
	buildings_root = root
	economy_manager = economy
	if economy_manager == null:
		economy_manager = get_parent().get_node_or_null("EconomyManager") as EconomyManager


func begin_match() -> void:
	if not _is_authority():
		return
	_clear_all_buildings(false)
	_repair_progress.clear()
	_hp_sync_left.clear()
	_slayer_recruit_ready_at.clear()
	_next_building_id = 1
	_match_started = true


func begin_sandbox() -> void:
	if NetworkManager.has_active_peer():
		return
	_match_started = true
	GameManager.local_team = GameManager.Team.HUMAN


func request_debug_resources() -> void:
	if economy_manager != null:
		economy_manager.request_debug_resources()


func send_snapshot_to(peer_id: int) -> void:
	if not _is_authority():
		return
	if not NetworkManager.has_active_peer():
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	for building_id: Variant in _buildings.keys():
		var record: Dictionary = _buildings[building_id]
		rpc_building_spawned.rpc_id(
			peer_id,
			int(record["building_id"]),
			str(record["data_id"]),
			int(record["owner_peer_id"]),
			record["origin_cell"],
			float(record["hp"]),
			float(record["max_hp"]),
			bool(record["constructing"]),
			float(record["construction_left"]),
			float(record["construction_total"]),
			bool(record["upgrading"]),
			float(record["upgrade_left"]),
			float(record["upgrade_total"]),
			int(record["invested_lumber"]),
			int(record["invested_gold"])
		)


func collapse_owned_buildings(peer_id: int) -> void:
	if not _is_authority():
		return
	var ids: Array = _buildings.keys()
	for building_id_variant: Variant in ids:
		var building_id: int = int(building_id_variant)
		if not _buildings.has(building_id):
			continue
		var record: Dictionary = _buildings[building_id]
		if int(record["owner_peer_id"]) != peer_id:
			continue
		_remove_building_record(record, true)


func server_apply_combat_damage(
	building_id: int,
	final_damage: float,
	_attacker_peer_id: int,
	_from_vampire: bool
) -> Dictionary:
	if not _is_authority():
		return {"missing": true, "destroyed": false}
	var ability_manager: AbilityManager = _ability_manager()
	if ability_manager != null and ability_manager.is_building_invulnerable(building_id):
		return {"missing": false, "destroyed": false, "hp": float(_record_or_empty(building_id).get("hp", 0.0))}
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return {"missing": true, "destroyed": false}
	record["hp"] = maxf(float(record["hp"]) - final_damage, 0.0)
	record["last_damaged_time"] = Time.get_ticks_msec() / 1000.0
	_buildings[building_id] = record
	_apply_record_to_entity(record)
	_queue_hp_sync(building_id, HP_SYNC_INTERVAL)
	if float(record["hp"]) > 0.0:
		return {"missing": false, "destroyed": false, "hp": float(record["hp"])}
	_remove_building_record(record, true)
	return {"missing": false, "destroyed": true, "hp": 0.0}


func consume_farm_chunks(building_id: int, final_damage: float, gold_cap: int) -> Dictionary:
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return {"gold": 0, "xp": 0.0}
	var remainder: float = float(record.get("vampire_damage_remainder", 0.0)) + final_damage
	var gold_from_damage: int = int(record.get("vampire_gold_from_damage", 0))
	var gold_gain: int = 0
	var xp_gain: float = 0.0
	while remainder >= 30.0 and gold_from_damage < gold_cap:
		remainder -= 30.0
		gold_gain += 1
		xp_gain += 2.0
		gold_from_damage += 1
	record["vampire_damage_remainder"] = remainder
	record["vampire_gold_from_damage"] = gold_from_damage
	_buildings[building_id] = record
	return {"gold": gold_gain, "xp": xp_gain}


func get_building(building_id: int) -> BuildingEntity:
	if buildings_root == null:
		return null
	var entity: BuildingEntity = buildings_root.get_node_or_null("Bldg_%d" % building_id) as BuildingEntity
	if entity == null or entity.is_queued_for_deletion():
		return null
	return entity


func get_all_records() -> Array:
	var records: Array = []
	for building_id: Variant in _buildings.keys():
		records.append((_buildings[building_id] as Dictionary).duplicate(true))
	return records


func get_record(building_id: int) -> Dictionary:
	if _buildings.has(building_id):
		return (_buildings[building_id] as Dictionary).duplicate(true)
	var entity: BuildingEntity = get_building(building_id)
	if entity == null:
		return {}
	return {
		"building_id": entity.building_id,
		"data_id": entity.data_id,
		"owner_peer_id": entity.owner_peer_id,
		"team": entity.team,
		"origin_cell": entity.origin_cell,
		"hp": entity.hp,
		"max_hp": entity.max_hp,
		"constructing": entity.constructing,
		"construction_left": entity.construction_left,
		"upgrading": entity.upgrading,
		"upgrade_left": entity.upgrade_left,
		"invested_lumber": entity.invested_lumber,
		"invested_gold": entity.invested_gold,
	}


func evaluate_placement(data_id: String, origin_cell: Vector2i, peer_id: int) -> Dictionary:
	if not STARTER_BUILDING_IDS.has(data_id):
		return {"ok": false, "reason": "That building is not a starter structure"}
	if not _match_allows_actions():
		return {"ok": false, "reason": "Building is locked during this match phase"}
	if _team_for_peer(peer_id) != GameManager.Team.HUMAN:
		return {"ok": false, "reason": "Only Humans can place buildings"}
	var builder: UnitController = _human_unit_for_peer(peer_id)
	if builder == null or not builder.is_alive:
		return {"ok": false, "reason": "No living Human builder"}
	var data: BuildingData = GameDatabase.get_building(data_id)
	if data == null:
		return {"ok": false, "reason": "Unknown building"}
	var units: Array = _living_units()
	var placement: Dictionary = grid_manager.can_place_building(data_id, origin_cell, builder.global_position, units)
	if not bool(placement.get("ok", false)):
		return placement
	if not _has_resources(peer_id, data.lumber_cost, data.gold_cost):
		return {"ok": false, "reason": "Not enough Lumber or Gold"}
	if not _within_limit(peer_id, data):
		return {"ok": false, "reason": "Build limit reached for %s" % data.display_name}
	return {"ok": true, "reason": ""}


func request_place(data_id: String, origin_cell: Vector2i) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_place_building.rpc_id(1, data_id, origin_cell)
	else:
		_server_place(1, data_id, origin_cell)


func request_upgrade(building_id: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_upgrade_building.rpc_id(1, building_id)
	else:
		_server_upgrade(1, building_id)


func request_sell(building_id: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_sell_building.rpc_id(1, building_id)
	else:
		_server_sell(1, building_id)


func request_recruit_slayer(guild_id: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_recruit_slayer.rpc_id(1, guild_id)
	else:
		_server_recruit_slayer(1, guild_id)


func server_place_for(peer_id: int, data_id: String, origin_cell: Vector2i) -> bool:
	if not _is_authority():
		return false
	var check: Dictionary = evaluate_placement(data_id, origin_cell, peer_id)
	if not bool(check.get("ok", false)):
		return false
	_server_place(peer_id, data_id, origin_cell)
	return true


func server_upgrade_for(peer_id: int, building_id: int) -> bool:
	if not _is_authority():
		return false
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return false
	if int(record.get("owner_peer_id", 0)) != peer_id:
		return false
	if bool(record.get("constructing", false)) or bool(record.get("upgrading", false)):
		return false
	var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
	if data == null or data.upgrade_to_id.is_empty():
		return false
	var next_data: BuildingData = GameDatabase.get_building(data.upgrade_to_id)
	if next_data == null:
		return false
	if not _has_resources(peer_id, next_data.lumber_cost, next_data.gold_cost):
		return false
	_server_upgrade(peer_id, building_id)
	return true


func server_ability_heal(building_id: int, amount: float) -> void:
	if not _is_authority() or amount <= 0.0:
		return
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return
	record["hp"] = minf(float(record["hp"]) + amount, float(record["max_hp"]))
	_buildings[building_id] = record
	_apply_record_to_entity(record)
	_queue_hp_sync(building_id, 0.0)


func slayer_recruit_ready(peer_id: int) -> bool:
	var ready_at: float = float(_slayer_recruit_ready_at.get(peer_id, 0.0))
	return Time.get_ticks_msec() / 1000.0 >= ready_at


func server_repair(unit: UnitController, building_id: int, delta: float) -> bool:
	if not _is_authority() or unit == null:
		return false
	if unit.role_id != "human" or not unit.is_alive:
		return false
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return false
	if int(record["team"]) != GameManager.Team.HUMAN:
		return false
	if float(record["hp"]) >= float(record["max_hp"]) - 0.01:
		return false
	var entity: BuildingEntity = get_building(building_id)
	if entity == null:
		return false
	if entity.distance_to_unit(unit.global_position) > REPAIR_RANGE:
		return false
	var peer_id: int = unit.owner_peer_id
	if _lumber_of(peer_id) <= 0 and float(_repair_progress.get(unit.owner_peer_id, 0.0)) <= 0.0:
		_reject(peer_id, "Not enough Lumber to repair")
		return false

	var missing: float = float(record["max_hp"]) - float(record["hp"])
	var repair_mult: float = 1.0
	var ability_manager: AbilityManager = _ability_manager()
	if ability_manager != null:
		repair_mult = ability_manager.repair_rate_multiplier(building_id)
	var repair_amount: float = minf(REPAIR_HP_PER_SEC * repair_mult * delta, missing)
	var progress: float = float(_repair_progress.get(peer_id, 0.0)) + repair_amount
	var lumber_needed: int = int(floor(progress / REPAIR_HP_PER_LUMBER))
	if lumber_needed > _lumber_of(peer_id):
		var affordable_hp: float = float(_lumber_of(peer_id)) * REPAIR_HP_PER_LUMBER - float(_repair_progress.get(peer_id, 0.0))
		repair_amount = minf(repair_amount, maxf(affordable_hp, 0.0))
		progress = float(_repair_progress.get(peer_id, 0.0)) + repair_amount
		lumber_needed = int(floor(progress / REPAIR_HP_PER_LUMBER))
	if repair_amount <= 0.0:
		_reject(peer_id, "Not enough Lumber to repair")
		return false
	if lumber_needed > 0:
		if economy_manager != null:
			economy_manager.spend(peer_id, lumber_needed, 0)
		progress -= float(lumber_needed) * REPAIR_HP_PER_LUMBER
	_repair_progress[peer_id] = progress
	record["hp"] = minf(float(record["hp"]) + repair_amount, float(record["max_hp"]))
	_buildings[building_id] = record
	_apply_record_to_entity(record)
	_queue_hp_sync(building_id, delta)
	return float(record["hp"]) < float(record["max_hp"]) - 0.01


func _physics_process(delta: float) -> void:
	if not _is_authority() or not _match_started:
		return
	var ids: Array = _buildings.keys()
	for building_id_variant: Variant in ids:
		var building_id: int = int(building_id_variant)
		if not _buildings.has(building_id):
			continue
		var record: Dictionary = _buildings[building_id]
		var changed: bool = false
		if bool(record["constructing"]):
			var total: float = maxf(float(record["construction_total"]), 0.01)
			record["construction_left"] = maxf(float(record["construction_left"]) - delta, 0.0)
			var ratio: float = 1.0 - (float(record["construction_left"]) / total)
			var start_hp: float = float(record["max_hp"]) * CONSTRUCTION_START_RATIO
			record["hp"] = lerpf(start_hp, float(record["max_hp"]), clampf(ratio, 0.0, 1.0))
			if float(record["construction_left"]) <= 0.0:
				record["constructing"] = false
				record["hp"] = float(record["max_hp"])
			changed = true
		if bool(record["upgrading"]):
			record["upgrade_left"] = maxf(float(record["upgrade_left"]) - delta, 0.0)
			if float(record["upgrade_left"]) <= 0.0:
				_complete_upgrade(record)
			changed = true
		_buildings[building_id] = record
		_apply_record_to_entity(record)
		if changed:
			_queue_hp_sync(building_id, delta)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_place_building(data_id: String, cell: Vector2i) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_place(sender_id, data_id, cell)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_upgrade_building(building_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_upgrade(sender_id, building_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_sell_building(building_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_sell(sender_id, building_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_recruit_slayer(guild_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_recruit_slayer(sender_id, guild_id)


@rpc("authority", "call_local", "reliable")
func rpc_building_spawned(
	building_id: int,
	data_id: String,
	owner_peer_id: int,
	origin_cell: Vector2i,
	hp: float,
	max_hp: float,
	constructing: bool,
	construction_left: float,
	construction_total: float,
	upgrading: bool,
	upgrade_left: float,
	upgrade_total: float,
	invested_lumber: int,
	invested_gold: int
) -> void:
	if get_building(building_id) != null:
		return
	var record: Dictionary = {
		"building_id": building_id,
		"data_id": data_id,
		"owner_peer_id": owner_peer_id,
		"team": GameManager.Team.HUMAN,
		"origin_cell": origin_cell,
		"hp": hp,
		"max_hp": max_hp,
		"constructing": constructing,
		"construction_left": construction_left,
		"construction_total": construction_total,
		"upgrading": upgrading,
		"upgrade_left": upgrade_left,
		"upgrade_total": upgrade_total,
		"last_damaged_time": -1000.0,
		"invested_lumber": invested_lumber,
		"invested_gold": invested_gold,
		"vampire_damage_remainder": 0.0,
		"vampire_gold_from_damage": 0,
	}
	_buildings[building_id] = record
	_next_building_id = maxi(_next_building_id, building_id + 1)
	if not _is_authority():
		_occupy_record(record)
	_spawn_entity(record)
	_apply_spawn_fog(building_id)


@rpc("authority", "call_local", "reliable")
func rpc_building_hp_updated(
	building_id: int,
	hp: float,
	max_hp: float,
	construction_left: float,
	upgrade_left: float
) -> void:
	if _is_authority():
		return
	var entity: BuildingEntity = get_building(building_id)
	if entity == null:
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog != null and not fog.should_apply_building_update(building_id, entity.team):
		fog.remember_pending_building_hp(building_id, hp, max_hp, construction_left, upgrade_left)
	else:
		entity.apply_hp(hp, max_hp, construction_left, upgrade_left)
	if _buildings.has(building_id):
		var record: Dictionary = _buildings[building_id]
		record["hp"] = hp
		record["max_hp"] = max_hp
		record["construction_left"] = construction_left
		record["upgrade_left"] = upgrade_left
		record["constructing"] = construction_left > 0.0
		record["upgrading"] = upgrade_left > 0.0
		_buildings[building_id] = record


@rpc("authority", "call_local", "reliable")
func rpc_building_upgrade_started(building_id: int, upgrade_total: float) -> void:
	if _is_authority():
		return
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.set_upgrade_started(upgrade_total)
	if _buildings.has(building_id):
		var record: Dictionary = _buildings[building_id]
		record["upgrading"] = true
		record["upgrade_total"] = upgrade_total
		record["upgrade_left"] = upgrade_total
		_buildings[building_id] = record


@rpc("authority", "call_local", "reliable")
func rpc_building_upgraded(building_id: int, data_id: String, hp: float, max_hp: float) -> void:
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.apply_upgrade(data_id, hp, max_hp)
	if _buildings.has(building_id):
		var record: Dictionary = _buildings[building_id]
		record["data_id"] = data_id
		record["hp"] = hp
		record["max_hp"] = max_hp
		record["upgrading"] = false
		record["upgrade_left"] = 0.0
		record["constructing"] = false
		_buildings[building_id] = record


@rpc("authority", "call_local", "reliable")
func rpc_building_removed(building_id: int) -> void:
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		var entity_only: BuildingEntity = get_building(building_id)
		if entity_only != null:
			entity_only.queue_free()
		return
	if not _is_authority():
		_release_record(record)
	_buildings.erase(building_id)
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.queue_free()


@rpc("authority", "call_local", "reliable")
func rpc_action_rejected(reason: String) -> void:
	action_rejected.emit(reason)


func _server_place(peer_id: int, data_id: String, origin_cell: Vector2i) -> void:
	var check: Dictionary = evaluate_placement(data_id, origin_cell, peer_id)
	if not bool(check.get("ok", false)):
		_reject(peer_id, str(check.get("reason", "Cannot place building")))
		return
	var data: BuildingData = GameDatabase.get_building(data_id)
	_spend(peer_id, data.lumber_cost, data.gold_cost)
	var building_id: int = _next_building_id
	_next_building_id += 1
	var record: Dictionary = {
		"building_id": building_id,
		"data_id": data_id,
		"owner_peer_id": peer_id,
		"team": GameManager.Team.HUMAN,
		"origin_cell": origin_cell,
		"hp": data.max_hp * CONSTRUCTION_START_RATIO,
		"max_hp": data.max_hp,
		"constructing": true,
		"construction_left": data.build_time,
		"construction_total": data.build_time,
		"upgrading": false,
		"upgrade_left": 0.0,
		"upgrade_total": data.upgrade_time,
		"last_damaged_time": -1000.0,
		"invested_lumber": data.lumber_cost,
		"invested_gold": data.gold_cost,
		"vampire_damage_remainder": 0.0,
		"vampire_gold_from_damage": 0,
	}
	_buildings[building_id] = record
	_occupy_record(record)
	_spawn_entity(record)
	_repath_units_near_record(record)
	if NetworkManager.has_active_peer():
		rpc_building_spawned.rpc(
			building_id,
			data_id,
			peer_id,
			origin_cell,
			float(record["hp"]),
			float(record["max_hp"]),
			true,
			float(record["construction_left"]),
			float(record["construction_total"]),
			false,
			0.0,
			float(record["upgrade_total"]),
			int(record["invested_lumber"]),
			int(record["invested_gold"])
		)


func _server_upgrade(peer_id: int, building_id: int) -> void:
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		_reject(peer_id, "Building not found")
		return
	if int(record["owner_peer_id"]) != peer_id:
		_reject(peer_id, "You do not own that building")
		return
	if bool(record["constructing"]):
		_reject(peer_id, "Wait until construction finishes")
		return
	if bool(record["upgrading"]):
		_reject(peer_id, "That building is already upgrading")
		return
	var data: BuildingData = GameDatabase.get_building(str(record["data_id"]))
	if data == null or data.upgrade_to_id.is_empty():
		_reject(peer_id, "That building cannot be upgraded")
		return
	var next_data: BuildingData = GameDatabase.get_building(data.upgrade_to_id)
	if next_data == null:
		_reject(peer_id, "Upgrade target is missing")
		return
	if not _has_resources(peer_id, next_data.lumber_cost, next_data.gold_cost):
		_reject(peer_id, "Not enough Lumber or Gold")
		return
	_spend(peer_id, next_data.lumber_cost, next_data.gold_cost)
	record["invested_lumber"] = int(record["invested_lumber"]) + next_data.lumber_cost
	record["invested_gold"] = int(record["invested_gold"]) + next_data.gold_cost
	record["upgrading"] = true
	record["upgrade_total"] = data.upgrade_time
	record["upgrade_left"] = data.upgrade_time
	record["upgrade_to_id"] = data.upgrade_to_id
	_buildings[building_id] = record
	_apply_record_to_entity(record)
	if NetworkManager.has_active_peer():
		rpc_building_upgrade_started.rpc(building_id, data.upgrade_time)


func _server_recruit_slayer(peer_id: int, guild_id: int) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Recruiting is locked during this match phase")
		return
	if _team_for_peer(peer_id) != GameManager.Team.HUMAN:
		_reject(peer_id, "Only Humans can recruit a Vampire Slayer")
		return
	var record: Dictionary = _record_or_empty(guild_id)
	if record.is_empty():
		_reject(peer_id, "Slayer's Guild not found")
		return
	if int(record["owner_peer_id"]) != peer_id:
		_reject(peer_id, "You do not own that Slayer's Guild")
		return
	if str(record["data_id"]) != "slayer_guild":
		_reject(peer_id, "Only a Slayer's Guild can recruit")
		return
	if bool(record["constructing"]):
		_reject(peer_id, "Wait until the guild finishes construction")
		return
	if _living_slayer_for_peer(peer_id) != null:
		_reject(peer_id, "You already have a living Vampire Slayer")
		return
	if not slayer_recruit_ready(peer_id):
		_reject(peer_id, "Slayer re-recruit is on cooldown")
		return
	if not _has_resources(peer_id, SLAYER_RECRUIT_LUMBER, SLAYER_RECRUIT_GOLD):
		_reject(peer_id, "Need 100 Lumber and 75 Gold to recruit")
		return
	_spend(peer_id, SLAYER_RECRUIT_LUMBER, SLAYER_RECRUIT_GOLD)
	var guild: BuildingEntity = get_building(guild_id)
	var spawn_pos: Vector3 = grid_manager.cell_to_world(record["origin_cell"]) if grid_manager != null else Vector3.ZERO
	if guild != null:
		spawn_pos = guild.footprint_center() + Vector3(2.0, 0.0, 0.0)
	if not GameManager.spawn_player_unit(peer_id, "slayer", spawn_pos, 0.0, {}):
		_reject(peer_id, "Failed to spawn Vampire Slayer")
		if economy_manager != null:
			economy_manager.add_resources(peer_id, SLAYER_RECRUIT_LUMBER, SLAYER_RECRUIT_GOLD)
		return
	if economy_manager != null:
		economy_manager.apply_slayer_upgrades_to_peer(peer_id)


func note_slayer_death(peer_id: int) -> void:
	if not _is_authority():
		return
	_slayer_recruit_ready_at[peer_id] = Time.get_ticks_msec() / 1000.0 + SLAYER_RECRUIT_CD_SEC


func _server_sell(peer_id: int, building_id: int) -> void:
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		_reject(peer_id, "Building not found")
		return
	if int(record["owner_peer_id"]) != peer_id:
		_reject(peer_id, "You do not own that building")
		return
	if bool(record["upgrading"]):
		_reject(peer_id, "Cannot sell while upgrading")
		return
	var now: float = Time.get_ticks_msec() / 1000.0
	if now - float(record["last_damaged_time"]) < SELL_DAMAGE_LOCK_SEC:
		_reject(peer_id, "Cannot sell a building that was damaged in the last 5 seconds")
		return
	var refund_lumber: int = int(floor(float(record["invested_lumber"]) * 0.5))
	var refund_gold: int = int(floor(float(record["invested_gold"]) * 0.5))
	if economy_manager != null:
		economy_manager.add_resources(peer_id, refund_lumber, refund_gold)
	_release_record(record)
	_buildings.erase(building_id)
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.queue_free()
	_repath_units_near_record(record)
	if NetworkManager.has_active_peer():
		rpc_building_removed.rpc(building_id)


func _complete_upgrade(record: Dictionary) -> void:
	var next_id: String = str(record.get("upgrade_to_id", ""))
	var next_data: BuildingData = GameDatabase.get_building(next_id)
	if next_data == null:
		record["upgrading"] = false
		record["upgrade_left"] = 0.0
		return
	var old_max: float = maxf(float(record["max_hp"]), 0.01)
	var ratio: float = clampf(float(record["hp"]) / old_max, 0.0, 1.0)
	record["data_id"] = next_id
	record["max_hp"] = next_data.max_hp
	record["hp"] = next_data.max_hp * ratio
	record["upgrading"] = false
	record["upgrade_left"] = 0.0
	record.erase("upgrade_to_id")
	var building_id: int = int(record["building_id"])
	_buildings[building_id] = record
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.apply_upgrade(next_id, float(record["hp"]), float(record["max_hp"]))
	if NetworkManager.has_active_peer():
		rpc_building_upgraded.rpc(building_id, next_id, float(record["hp"]), float(record["max_hp"]))


func _spawn_entity(record: Dictionary) -> void:
	if buildings_root == null or get_building(int(record["building_id"])) != null:
		return
	var scene: PackedScene = load(BUILDING_SCENE_PATH) as PackedScene
	var entity: BuildingEntity = scene.instantiate() as BuildingEntity
	buildings_root.add_child(entity)
	entity.configure(record)
	entity.bind_combat(_combat_manager())
	_apply_spawn_fog(int(record["building_id"]))


func _apply_spawn_fog(building_id: int) -> void:
	var entity: BuildingEntity = get_building(building_id)
	if entity == null:
		return
	if entity.team == GameManager.local_team:
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog == null or not fog.is_locally_explored(entity.footprint_center()):
		entity.set_fog_visible(false)


func _fog_manager() -> FogOfWarManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager


func _combat_manager() -> CombatManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/CombatManager") as CombatManager


func _ability_manager() -> AbilityManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/AbilityManager") as AbilityManager


func _living_slayer_for_peer(peer_id: int) -> UnitController:
	for unit_variant: Variant in _living_units():
		var unit: UnitController = unit_variant as UnitController
		if unit != null and unit.owner_peer_id == peer_id and unit.role_id == "slayer":
			return unit
	return null


func _remove_building_record(record: Dictionary, broadcast: bool) -> void:
	var building_id: int = int(record["building_id"])
	_release_record(record)
	_buildings.erase(building_id)
	var entity: BuildingEntity = get_building(building_id)
	if entity != null:
		entity.queue_free()
	_repath_units_near_record(record)
	if broadcast and NetworkManager.has_active_peer():
		rpc_building_removed.rpc(building_id)


func _apply_record_to_entity(record: Dictionary) -> void:
	var entity: BuildingEntity = get_building(int(record["building_id"]))
	if entity == null:
		return
	entity.data_id = str(record["data_id"])
	entity.invested_lumber = int(record["invested_lumber"])
	entity.invested_gold = int(record["invested_gold"])
	entity.last_damaged_time = float(record["last_damaged_time"])
	entity.construction_total = float(record["construction_total"])
	entity.upgrade_total = float(record["upgrade_total"])
	entity.apply_hp(
		float(record["hp"]),
		float(record["max_hp"]),
		float(record["construction_left"]) if bool(record["constructing"]) else 0.0,
		float(record["upgrade_left"]) if bool(record["upgrading"]) else 0.0
	)


func _occupy_record(record: Dictionary) -> void:
	if grid_manager == null:
		return
	var data: BuildingData = GameDatabase.get_building(str(record["data_id"]))
	var footprint: Vector2i = Vector2i(1, 1)
	if data != null:
		footprint = data.footprint
	var origin: Vector2i = record["origin_cell"]
	grid_manager.occupy_footprint(origin, footprint, int(record["building_id"]))


func _release_record(record: Dictionary) -> void:
	if grid_manager == null:
		return
	var data: BuildingData = GameDatabase.get_building(str(record["data_id"]))
	var footprint: Vector2i = Vector2i(1, 1)
	if data != null:
		footprint = data.footprint
	grid_manager.release_footprint(record["origin_cell"], footprint)


func _queue_hp_sync(building_id: int, delta: float) -> void:
	var left: float = float(_hp_sync_left.get(building_id, 0.0)) - delta
	if left > 0.0:
		_hp_sync_left[building_id] = left
		return
	_hp_sync_left[building_id] = HP_SYNC_INTERVAL
	if not NetworkManager.has_active_peer():
		return
	var record: Dictionary = _record_or_empty(building_id)
	if record.is_empty():
		return
	rpc_building_hp_updated.rpc(
		building_id,
		float(record["hp"]),
		float(record["max_hp"]),
		float(record["construction_left"]) if bool(record["constructing"]) else 0.0,
		float(record["upgrade_left"]) if bool(record["upgrading"]) else 0.0
	)


func _repath_units_near_record(record: Dictionary) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null or grid_manager == null:
		return
	var data: BuildingData = GameDatabase.get_building(str(record["data_id"]))
	var footprint: Vector2i = Vector2i(1, 1)
	if data != null:
		footprint = data.footprint
	var origin: Vector2i = record["origin_cell"]
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null:
			continue
		for offset_y: int in range(footprint.y):
			for offset_x: int in range(footprint.x):
				unit.notify_grid_cell_changed(origin + Vector2i(offset_x, offset_y))


func _clear_all_buildings(broadcast: bool) -> void:
	var ids: Array = _buildings.keys()
	for building_id_variant: Variant in ids:
		var building_id: int = int(building_id_variant)
		var record: Dictionary = _buildings[building_id]
		_release_record(record)
		var entity: BuildingEntity = get_building(building_id)
		if entity != null:
			entity.queue_free()
		if broadcast and NetworkManager.has_active_peer():
			rpc_building_removed.rpc(building_id)
	_buildings.clear()


func _on_peer_disconnected(peer_id: int) -> void:
	if not _is_authority():
		return
	var ids: Array = _buildings.keys()
	for building_id_variant: Variant in ids:
		var building_id: int = int(building_id_variant)
		if not _buildings.has(building_id):
			continue
		var record: Dictionary = _buildings[building_id]
		if int(record["owner_peer_id"]) != peer_id:
			continue
		_release_record(record)
		_buildings.erase(building_id)
		var entity: BuildingEntity = get_building(building_id)
		if entity != null:
			entity.queue_free()
		_repath_units_near_record(record)
		if NetworkManager.has_active_peer():
			rpc_building_removed.rpc(building_id)
	_repair_progress.erase(peer_id)


func _spend(peer_id: int, lumber: int, gold: int) -> void:
	if economy_manager != null:
		economy_manager.spend(peer_id, lumber, gold)


func _has_resources(peer_id: int, lumber: int, gold: int) -> bool:
	if economy_manager != null:
		return economy_manager.has_resources(peer_id, lumber, gold)
	return _lumber_of(peer_id) >= lumber and _gold_of(peer_id) >= gold


func _lumber_of(peer_id: int) -> int:
	if economy_manager != null:
		return economy_manager.lumber_of(peer_id)
	if not _is_authority() and NetworkManager.has_active_peer() and peer_id == multiplayer.get_unique_id():
		return GameManager.local_lumber
	return GameManager.local_lumber


func _gold_of(peer_id: int) -> int:
	if economy_manager != null:
		return economy_manager.gold_of(peer_id)
	if not _is_authority() and NetworkManager.has_active_peer() and peer_id == multiplayer.get_unique_id():
		return GameManager.local_gold
	return GameManager.local_gold


func _reject(peer_id: int, reason: String) -> void:
	if not NetworkManager.has_active_peer():
		action_rejected.emit(reason)
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_action_rejected.rpc_id(peer_id, reason)


func _within_limit(peer_id: int, data: BuildingData) -> bool:
	if data.limit_group.is_empty() or data.max_per_player <= 0:
		return true
	var count: int = 0
	for building_id: Variant in _buildings.keys():
		var record: Dictionary = _buildings[building_id]
		if int(record["owner_peer_id"]) != peer_id:
			continue
		var owned: BuildingData = GameDatabase.get_building(str(record["data_id"]))
		if owned != null and owned.limit_group == data.limit_group:
			count += 1
	return count < data.max_per_player


func _human_unit_for_peer(peer_id: int) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	var named: UnitController = units_root.get_node_or_null("Unit_%d" % peer_id) as UnitController
	if named != null and named.role_id == "human":
		return named
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.owner_peer_id == peer_id and unit.role_id == "human":
			return unit
	return null


func _living_units() -> Array:
	var units: Array = []
	var world: Node = get_tree().current_scene
	if world == null:
		return units
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return units
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive:
			units.append(unit)
	return units


func _record_or_empty(building_id: int) -> Dictionary:
	if _buildings.has(building_id):
		return _buildings[building_id]
	return {}


func _team_for_peer(peer_id: int) -> int:
	if GameManager.players.has(peer_id):
		var entry: Dictionary = GameManager.players[peer_id]
		var team: int = int(entry.get("team", -1))
		if team == GameManager.Team.HUMAN or team == GameManager.Team.VAMPIRE:
			return team
	if peer_id == multiplayer.get_unique_id() or not NetworkManager.has_active_peer():
		return GameManager.local_team
	return GameManager.Team.HUMAN


func _match_allows_actions() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return (
		GameManager.match_state == GameManager.MatchState.HEADSTART
		or GameManager.match_state == GameManager.MatchState.HUNT
	)


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return multiplayer.is_server()
