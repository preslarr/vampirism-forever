class_name EconomyManager
extends Node

signal resources_changed(lumber: int, gold: int)
signal shop_state_changed()
signal action_rejected(reason: String)
signal harvest_popup(world_pos: Vector3, amount: int)

const ECONOMY_TICK_SEC: float = 1.0
const HARVEST_LUMBER: int = 5
const HARVEST_INTERVAL_SEC: float = 1.0
const HARVEST_RANGE: float = 3.5
const SANCTUM_SHOP_RANGE: float = 14.0
const SANCTUM_CENTER_WORLD: Vector3 = Vector3(96.0, 0.0, 96.0)
const BLOOD_VIAL_DURATION: float = 4.0
const BLOOD_WARD_LIFETIME: float = 90.0
const CARAPACE_ARMOR_PER_RANK: float = 2.0
const DEBUG_RESOURCE_GRANT: int = 500
const BLOOD_SHOP_IDS: Array[String] = [
	"claws",
	"carapace",
	"boots",
	"siege_fangs",
	"blood_vial",
	"blood_ward",
]
const SLAYER_UPGRADE_IDS: Array[String] = [
	"slayer_bolts",
	"slayer_plate",
	"slayer_boots",
]
const SLAYER_PLATE_ARMOR_PER_RANK: float = 2.0

var grid_manager: GridManager = null
var building_manager: BuildingManager = null
var wards_root: Node3D = null

var local_shop_ranks: Dictionary = {}
var local_shop_cooldowns: Dictionary = {}
var local_slayer_ranks: Dictionary = {}

var _player_lumber: Dictionary = {}
var _player_gold: Dictionary = {}
var _gold_frac: Dictionary = {}
var _shop_ranks: Dictionary = {}
var _shop_cooldowns: Dictionary = {}
var _slayer_ranks: Dictionary = {}
var _harvest_progress: Dictionary = {}
var _vial_left: Dictionary = {}
var _vial_remaining_heal: Dictionary = {}
var _wards: Dictionary = {}
var _next_ward_id: int = 1
var _tick_left: float = ECONOMY_TICK_SEC
var _match_started: bool = false


func _ready() -> void:
	NetworkManager.peer_disconnected.connect(_on_peer_disconnected)
	_reset_local_shop_state()


func setup(grid: GridManager, buildings: BuildingManager, wards: Node3D) -> void:
	grid_manager = grid
	building_manager = buildings
	wards_root = wards


func begin_match() -> void:
	if not _is_authority():
		return
	_clear_wards(false)
	_player_lumber.clear()
	_player_gold.clear()
	_gold_frac.clear()
	_shop_ranks.clear()
	_shop_cooldowns.clear()
	_slayer_ranks.clear()
	_harvest_progress.clear()
	_vial_left.clear()
	_vial_remaining_heal.clear()
	_next_ward_id = 1
	_tick_left = ECONOMY_TICK_SEC
	_match_started = true
	for peer_id: int in _roster_peer_ids():
		_set_starting_resources(peer_id)
		_ensure_shop_state(peer_id)
		_ensure_slayer_state(peer_id)
		_sync_resources(peer_id)
		_sync_shop_state(peer_id)
		_sync_slayer_state(peer_id)


func begin_sandbox() -> void:
	if NetworkManager.has_active_peer():
		return
	_match_started = true
	_set_starting_resources(1)
	_ensure_shop_state(1)
	_ensure_slayer_state(1)
	GameManager.local_team = GameManager.Team.HUMAN
	_sync_resources(1)
	_sync_shop_state(1)
	_sync_slayer_state(1)


func request_debug_resources() -> void:
	if not OS.is_debug_build():
		return
	if not _is_authority():
		return
	if NetworkManager.has_active_peer() and not multiplayer.is_server():
		return
	var peer_id: int = 1
	if NetworkManager.has_active_peer():
		peer_id = multiplayer.get_unique_id()
	_ensure_player(peer_id)
	_player_lumber[peer_id] = int(_player_lumber[peer_id]) + DEBUG_RESOURCE_GRANT
	_player_gold[peer_id] = int(_player_gold[peer_id]) + DEBUG_RESOURCE_GRANT
	GameManager.note_gold_earned(peer_id, DEBUG_RESOURCE_GRANT)
	_sync_resources(peer_id)


func send_snapshot_to(peer_id: int) -> void:
	if not _is_authority():
		return
	if not NetworkManager.has_active_peer():
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	if _player_lumber.has(peer_id):
		rpc_owner_resources_changed.rpc_id(peer_id, int(_player_lumber[peer_id]), int(_player_gold[peer_id]))
	_sync_shop_state(peer_id)
	_sync_slayer_state(peer_id)
	for ward_id_variant: Variant in _wards.keys():
		var ward: Dictionary = _wards[ward_id_variant]
		rpc_blood_ward_spawned.rpc_id(
			peer_id,
			int(ward["ward_id"]),
			int(ward["owner_peer_id"]),
			ward["position"]
		)


func has_resources(peer_id: int, lumber: int, gold: int) -> bool:
	return lumber_of(peer_id) >= lumber and gold_of(peer_id) >= gold


func spend(peer_id: int, lumber: int, gold: int) -> void:
	if not _is_authority():
		return
	_ensure_player(peer_id)
	_player_lumber[peer_id] = int(_player_lumber[peer_id]) - lumber
	_player_gold[peer_id] = int(_player_gold[peer_id]) - gold
	_sync_resources(peer_id)


func add_resources(peer_id: int, lumber: int, gold: int) -> void:
	if not _is_authority():
		return
	_ensure_player(peer_id)
	_player_lumber[peer_id] = int(_player_lumber[peer_id]) + lumber
	_player_gold[peer_id] = int(_player_gold[peer_id]) + gold
	if gold > 0:
		GameManager.note_gold_earned(peer_id, gold)
	_sync_resources(peer_id)


func reset_converted_familiar(peer_id: int) -> void:
	if not _is_authority():
		return
	_player_lumber[peer_id] = GameManager.FAMILIAR_START_LUMBER
	_player_gold[peer_id] = GameManager.FAMILIAR_START_GOLD
	_gold_frac[peer_id] = 0.0
	_shop_ranks.erase(peer_id)
	_shop_cooldowns.erase(peer_id)
	_slayer_ranks.erase(peer_id)
	_ensure_shop_state(peer_id)
	_ensure_slayer_state(peer_id)
	_vial_left.erase(peer_id)
	_vial_remaining_heal.erase(peer_id)
	GameManager.note_gold_earned(peer_id, GameManager.FAMILIAR_START_GOLD)
	_sync_resources(peer_id)
	_sync_shop_state(peer_id)


func lumber_of(peer_id: int) -> int:
	if not _is_authority() and NetworkManager.has_active_peer() and peer_id == multiplayer.get_unique_id():
		return GameManager.local_lumber
	_ensure_player(peer_id)
	return int(_player_lumber.get(peer_id, 0))


func gold_of(peer_id: int) -> int:
	if not _is_authority() and NetworkManager.has_active_peer() and peer_id == multiplayer.get_unique_id():
		return GameManager.local_gold
	_ensure_player(peer_id)
	return int(_player_gold.get(peer_id, 0))


func request_buy_shop_item(upgrade_id: String) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_buy_shop_item.rpc_id(1, upgrade_id)
	else:
		_server_buy_shop_item(1, upgrade_id)


func server_buy_shop_for(peer_id: int, upgrade_id: String) -> void:
	if not _is_authority():
		return
	_server_buy_shop_item(peer_id, upgrade_id)


func request_buy_slayer_upgrade(upgrade_id: String) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_buy_slayer_upgrade.rpc_id(1, upgrade_id)
	else:
		_server_buy_slayer_upgrade(1, upgrade_id)


func apply_slayer_upgrades_to_peer(peer_id: int) -> void:
	if not _is_authority():
		return
	_ensure_slayer_state(peer_id)
	var slayer: UnitController = _slayer_unit_for_peer(peer_id)
	if slayer == null or not slayer.is_alive:
		return
	var ranks: Dictionary = _slayer_ranks[peer_id]
	for upgrade_id: String in SLAYER_UPGRADE_IDS:
		var rank: int = int(ranks.get(upgrade_id, 0))
		if rank <= 0:
			continue
		var data: ShopUpgradeData = GameDatabase.get_shop_upgrade(upgrade_id)
		if data == null:
			continue
		for _i: int in range(rank):
			_apply_slayer_permanent(slayer, data)


func slayer_rank_of(peer_id: int, upgrade_id: String) -> int:
	if not _is_authority() and NetworkManager.has_active_peer() and peer_id == multiplayer.get_unique_id():
		return int(local_slayer_ranks.get(upgrade_id, 0))
	_ensure_slayer_state(peer_id)
	return int((_slayer_ranks[peer_id] as Dictionary).get(upgrade_id, 0))


func server_harvest(unit: UnitController, tree_cell: Vector2i, delta: float) -> bool:
	if not _is_authority() or unit == null:
		return false
	if unit.role_id != "human" or not unit.is_alive:
		return false
	if grid_manager == null or grid_manager.get_cell(tree_cell) != GridManager.CellType.TREE:
		return false
	if _distance_to_tree(unit.global_position, tree_cell) > HARVEST_RANGE:
		return false
	var key: String = str(unit.get_instance_id())
	var progress: float = float(_harvest_progress.get(key, 0.0)) + delta
	while progress >= HARVEST_INTERVAL_SEC:
		progress -= HARVEST_INTERVAL_SEC
		add_resources(unit.owner_peer_id, HARVEST_LUMBER, 0)
		_emit_harvest_popup(grid_manager.cell_to_world(tree_cell), HARVEST_LUMBER)
	_harvest_progress[key] = progress
	return true


func clear_harvest(unit: UnitController) -> void:
	if unit == null:
		return
	_harvest_progress.erase(str(unit.get_instance_id()))


func ward_records() -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for ward_id_variant: Variant in _wards.keys():
		records.append((_wards[ward_id_variant] as Dictionary).duplicate(true))
	return records


func unit_in_shop_range(unit: UnitController) -> bool:
	if unit == null or not unit.is_alive:
		return false
	var delta: Vector2 = Vector2(
		unit.global_position.x - SANCTUM_CENTER_WORLD.x,
		unit.global_position.z - SANCTUM_CENTER_WORLD.z
	)
	return delta.length() <= SANCTUM_SHOP_RANGE


func local_vampire_unit() -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	var local_peer: int = 1
	if NetworkManager.has_active_peer():
		local_peer = multiplayer.get_unique_id()
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null:
			continue
		if unit.owner_peer_id == local_peer and (unit.role_id == "elder_vampire" or unit.role_id == "familiar"):
			return unit
	return null


func _process(delta: float) -> void:
	if _is_authority():
		return
	for upgrade_id_variant: Variant in local_shop_cooldowns.keys():
		var upgrade_id: String = str(upgrade_id_variant)
		var left: float = float(local_shop_cooldowns[upgrade_id])
		if left > 0.0:
			local_shop_cooldowns[upgrade_id] = maxf(left - delta, 0.0)


func _physics_process(delta: float) -> void:
	if not _is_authority() or not _match_started or not _economy_allows_ticks():
		return
	_tick_shop_cooldowns(delta)
	_tick_vials(delta)
	_tick_wards(delta)
	_tick_left -= delta
	if _tick_left > 0.0:
		return
	_tick_left += ECONOMY_TICK_SEC
	_tick_building_income()
	for peer_id: int in _roster_peer_ids():
		_sync_shop_state(peer_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_buy_shop_item(upgrade_id: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_buy_shop_item(sender_id, upgrade_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_buy_slayer_upgrade(upgrade_id: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_buy_slayer_upgrade(sender_id, upgrade_id)


@rpc("authority", "call_local", "reliable")
func rpc_owner_resources_changed(lumber: int, gold: int) -> void:
	GameManager.local_lumber = lumber
	GameManager.local_gold = gold
	resources_changed.emit(lumber, gold)


@rpc("authority", "call_local", "reliable")
func rpc_owner_shop_state_changed(ranks: Dictionary, cooldowns: Dictionary) -> void:
	local_shop_ranks = ranks.duplicate(true)
	local_shop_cooldowns = cooldowns.duplicate(true)
	shop_state_changed.emit()


@rpc("authority", "call_local", "reliable")
func rpc_owner_slayer_state_changed(ranks: Dictionary) -> void:
	local_slayer_ranks = ranks.duplicate(true)
	shop_state_changed.emit()


@rpc("authority", "call_local", "reliable")
func rpc_action_rejected(reason: String) -> void:
	action_rejected.emit(reason)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_harvest_popup(world_pos: Vector3, amount: int) -> void:
	harvest_popup.emit(world_pos, amount)


@rpc("authority", "call_local", "reliable")
func rpc_blood_ward_spawned(ward_id: int, owner_peer_id: int, world_pos: Vector3) -> void:
	if _wards.has(ward_id) and wards_root != null and wards_root.get_node_or_null("Ward_%d" % ward_id) != null:
		return
	_wards[ward_id] = {
		"ward_id": ward_id,
		"owner_peer_id": owner_peer_id,
		"position": world_pos,
		"hp": 100.0,
		"max_hp": 100.0,
		"lifetime_left": BLOOD_WARD_LIFETIME,
	}
	_next_ward_id = maxi(_next_ward_id, ward_id + 1)
	_spawn_ward_visual(ward_id, world_pos)


@rpc("authority", "call_local", "reliable")
func rpc_blood_ward_removed(ward_id: int) -> void:
	_wards.erase(ward_id)
	if wards_root == null:
		return
	var node: Node = wards_root.get_node_or_null("Ward_%d" % ward_id)
	if node != null:
		node.queue_free()


func _server_buy_shop_item(peer_id: int, upgrade_id: String) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Shop is locked during this match phase")
		return
	if _team_for_peer(peer_id) != GameManager.Team.VAMPIRE:
		_reject(peer_id, "Only Vampires can use the Blood Shop")
		return
	if not BLOOD_SHOP_IDS.has(upgrade_id):
		_reject(peer_id, "Unknown Blood Shop item")
		return
	var unit: UnitController = _vampire_unit_for_peer(peer_id)
	if unit == null or not unit.is_alive:
		_reject(peer_id, "No living Vampire")
		return
	if not unit_in_shop_range(unit):
		_reject(peer_id, "Move within 14m of the Blood Sanctum to buy")
		return
	var data: ShopUpgradeData = GameDatabase.get_shop_upgrade(upgrade_id)
	if data == null:
		_reject(peer_id, "Unknown Blood Shop item")
		return
	_ensure_shop_state(peer_id)
	var ranks: Dictionary = _shop_ranks[peer_id]
	var cooldowns: Dictionary = _shop_cooldowns[peer_id]
	var rank: int = int(ranks.get(upgrade_id, 0))
	if data.is_consumable:
		if float(cooldowns.get(upgrade_id, 0.0)) > 0.0:
			_reject(peer_id, "%s is on cooldown" % data.display_name)
			return
	elif rank >= data.max_rank:
		_reject(peer_id, "%s is already max rank" % data.display_name)
		return
	var cost: int = _shop_cost(data, rank)
	if gold_of(peer_id) < cost:
		_reject(peer_id, "Not enough Gold")
		return
	spend(peer_id, 0, cost)
	if data.is_consumable:
		cooldowns[upgrade_id] = data.cooldown
		_apply_consumable(unit, data)
	else:
		ranks[upgrade_id] = rank + 1
		_apply_permanent(unit, data)
	_shop_ranks[peer_id] = ranks
	_shop_cooldowns[peer_id] = cooldowns
	_sync_shop_state(peer_id)


func _apply_permanent(unit: UnitController, data: ShopUpgradeData) -> void:
	match data.stat_key:
		"damage":
			unit.attack_damage += data.bonus_per_rank
		"hp_armor":
			unit.max_hp += data.bonus_per_rank
			unit.hp += data.bonus_per_rank
			unit.armor += CARAPACE_ARMOR_PER_RANK
		"move_speed":
			unit.move_speed += data.bonus_per_rank
		"siege_mult":
			unit.siege_mult += data.bonus_per_rank
		_:
			pass


func _server_buy_slayer_upgrade(peer_id: int, upgrade_id: String) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Slayer Armory is locked during this match phase")
		return
	if _team_for_peer(peer_id) != GameManager.Team.HUMAN:
		_reject(peer_id, "Only Humans can buy Slayer Armory upgrades")
		return
	if not SLAYER_UPGRADE_IDS.has(upgrade_id):
		_reject(peer_id, "Unknown Slayer Armory upgrade")
		return
	if not _owns_completed_slayer_guild(peer_id):
		_reject(peer_id, "Build a completed Slayer's Guild first")
		return
	var data: ShopUpgradeData = GameDatabase.get_shop_upgrade(upgrade_id)
	if data == null:
		_reject(peer_id, "Unknown Slayer Armory upgrade")
		return
	_ensure_slayer_state(peer_id)
	var ranks: Dictionary = _slayer_ranks[peer_id]
	var rank: int = int(ranks.get(upgrade_id, 0))
	if rank >= data.max_rank:
		_reject(peer_id, "%s is already max rank" % data.display_name)
		return
	var cost: int = _shop_cost(data, rank)
	if gold_of(peer_id) < cost:
		_reject(peer_id, "Not enough Gold")
		return
	spend(peer_id, 0, cost)
	ranks[upgrade_id] = rank + 1
	_slayer_ranks[peer_id] = ranks
	var slayer: UnitController = _slayer_unit_for_peer(peer_id)
	if slayer != null and slayer.is_alive:
		_apply_slayer_permanent(slayer, data)
	_sync_slayer_state(peer_id)


func _apply_slayer_permanent(unit: UnitController, data: ShopUpgradeData) -> void:
	match data.stat_key:
		"damage":
			unit.attack_damage += data.bonus_per_rank
		"hp_armor":
			unit.max_hp += data.bonus_per_rank
			unit.hp += data.bonus_per_rank
			unit.armor += SLAYER_PLATE_ARMOR_PER_RANK
		"move_speed":
			unit.move_speed += data.bonus_per_rank
		_:
			pass


func _apply_consumable(unit: UnitController, data: ShopUpgradeData) -> void:
	match data.stat_key:
		"heal_vial":
			var heal_amount: float = unit.max_hp * data.bonus_per_rank
			_vial_left[unit.owner_peer_id] = BLOOD_VIAL_DURATION
			_vial_remaining_heal[unit.owner_peer_id] = heal_amount
		"ward":
			_spawn_ward(unit, data.bonus_per_rank)
		_:
			pass


func _spawn_ward(unit: UnitController, ward_hp: float) -> void:
	var ward_id: int = _next_ward_id
	_next_ward_id += 1
	var pos: Vector3 = Vector3(unit.global_position.x, 0.0, unit.global_position.z)
	_wards[ward_id] = {
		"ward_id": ward_id,
		"owner_peer_id": unit.owner_peer_id,
		"position": pos,
		"hp": ward_hp,
		"max_hp": ward_hp,
		"lifetime_left": BLOOD_WARD_LIFETIME,
	}
	_spawn_ward_visual(ward_id, pos)
	if NetworkManager.has_active_peer():
		rpc_blood_ward_spawned.rpc(ward_id, unit.owner_peer_id, pos)


func _spawn_ward_visual(ward_id: int, world_pos: Vector3) -> void:
	if wards_root == null:
		return
	if wards_root.get_node_or_null("Ward_%d" % ward_id) != null:
		return
	var ward: Node3D = Node3D.new()
	ward.name = "Ward_%d" % ward_id
	ward.position = world_pos
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.35
	mesh.bottom_radius = 0.5
	mesh.height = 1.6
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(0.0, 0.8, 0.0)
	FogOfWarManager.apply_fog_shader(mesh_instance, Color(0.72, 0.08, 0.16))
	ward.add_child(mesh_instance)
	wards_root.add_child(ward)


func _tick_building_income() -> void:
	if building_manager == null:
		return
	var lumber_by_peer: Dictionary = {}
	var gold_by_peer: Dictionary = {}
	for peer_id: int in _roster_peer_ids():
		if _team_for_peer(peer_id) != GameManager.Team.HUMAN:
			continue
		lumber_by_peer[peer_id] = 0.0
		gold_by_peer[peer_id] = 0.0
	var records: Array = building_manager.get_all_records()
	for record_variant: Variant in records:
		var record: Dictionary = record_variant
		if bool(record.get("constructing", false)):
			continue
		var owner_id: int = int(record.get("owner_peer_id", 0))
		if not lumber_by_peer.has(owner_id):
			continue
		var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
		if data == null:
			continue
		lumber_by_peer[owner_id] = float(lumber_by_peer[owner_id]) + data.lumber_per_sec
		gold_by_peer[owner_id] = float(gold_by_peer[owner_id]) + data.gold_per_sec
	for peer_id: int in lumber_by_peer.keys():
		_ensure_player(peer_id)
		var lumber_gain: int = int(round(float(lumber_by_peer[peer_id])))
		var gold_gain_frac: float = float(_gold_frac.get(peer_id, 0.0)) + float(gold_by_peer[peer_id])
		var gold_gain: int = int(floor(gold_gain_frac))
		_gold_frac[peer_id] = gold_gain_frac - float(gold_gain)
		if lumber_gain != 0 or gold_gain != 0:
			_player_lumber[peer_id] = int(_player_lumber[peer_id]) + lumber_gain
			_player_gold[peer_id] = int(_player_gold[peer_id]) + gold_gain
			if gold_gain > 0:
				GameManager.note_gold_earned(peer_id, gold_gain)
			_sync_resources(peer_id)


func _tick_shop_cooldowns(delta: float) -> void:
	for peer_id_variant: Variant in _shop_cooldowns.keys():
		var peer_id: int = int(peer_id_variant)
		var cooldowns: Dictionary = _shop_cooldowns[peer_id]
		var changed: bool = false
		for upgrade_id_variant: Variant in cooldowns.keys():
			var upgrade_id: String = str(upgrade_id_variant)
			var left: float = float(cooldowns[upgrade_id])
			if left <= 0.0:
				continue
			cooldowns[upgrade_id] = maxf(left - delta, 0.0)
			changed = true
		if changed:
			_shop_cooldowns[peer_id] = cooldowns


func _tick_vials(delta: float) -> void:
	var peer_ids: Array = _vial_left.keys()
	for peer_id_variant: Variant in peer_ids:
		var peer_id: int = int(peer_id_variant)
		var left: float = float(_vial_left.get(peer_id, 0.0))
		if left <= 0.0:
			_vial_left.erase(peer_id)
			_vial_remaining_heal.erase(peer_id)
			continue
		var unit: UnitController = _vampire_unit_for_peer(peer_id)
		var step: float = minf(delta, left)
		var remaining_heal: float = float(_vial_remaining_heal.get(peer_id, 0.0))
		var heal_now: float = 0.0
		if left > 0.0:
			heal_now = remaining_heal * (step / left)
		if unit != null and unit.is_alive:
			unit.hp = minf(unit.max_hp, unit.hp + heal_now)
		_vial_remaining_heal[peer_id] = maxf(remaining_heal - heal_now, 0.0)
		_vial_left[peer_id] = left - step
		if float(_vial_left[peer_id]) <= 0.0:
			_vial_left.erase(peer_id)
			_vial_remaining_heal.erase(peer_id)


func _tick_wards(delta: float) -> void:
	var ids: Array = _wards.keys()
	for ward_id_variant: Variant in ids:
		var ward_id: int = int(ward_id_variant)
		if not _wards.has(ward_id):
			continue
		var ward: Dictionary = _wards[ward_id]
		ward["lifetime_left"] = float(ward["lifetime_left"]) - delta
		_wards[ward_id] = ward
		if float(ward["lifetime_left"]) > 0.0 and float(ward["hp"]) > 0.0:
			continue
		_wards.erase(ward_id)
		if wards_root != null:
			var node: Node = wards_root.get_node_or_null("Ward_%d" % ward_id)
			if node != null:
				node.queue_free()
		if NetworkManager.has_active_peer():
			rpc_blood_ward_removed.rpc(ward_id)


func _emit_harvest_popup(world_pos: Vector3, amount: int) -> void:
	if not NetworkManager.has_active_peer():
		harvest_popup.emit(world_pos, amount)
		return
	rpc_harvest_popup.rpc(world_pos, amount)


func _shop_cost(data: ShopUpgradeData, rank: int) -> int:
	if data.costs.is_empty():
		return 0
	if data.is_consumable:
		return int(data.costs[0])
	var index: int = clampi(rank, 0, data.costs.size() - 1)
	return int(data.costs[index])


func _distance_to_tree(unit_pos: Vector3, tree_cell: Vector2i) -> float:
	if grid_manager == null:
		return INF
	var tree_pos: Vector3 = grid_manager.cell_to_world(tree_cell)
	return Vector2(unit_pos.x - tree_pos.x, unit_pos.z - tree_pos.z).length()


func _set_starting_resources(peer_id: int) -> void:
	if _team_for_peer(peer_id) == GameManager.Team.VAMPIRE:
		_player_lumber[peer_id] = GameManager.VAMPIRE_START_LUMBER
		_player_gold[peer_id] = GameManager.VAMPIRE_START_GOLD
	else:
		_player_lumber[peer_id] = GameManager.HUMAN_START_LUMBER
		_player_gold[peer_id] = GameManager.HUMAN_START_GOLD
	_gold_frac[peer_id] = 0.0


func _ensure_player(peer_id: int) -> void:
	if not _player_lumber.has(peer_id):
		_set_starting_resources(peer_id)


func _ensure_shop_state(peer_id: int) -> void:
	if not _shop_ranks.has(peer_id):
		var ranks: Dictionary = {}
		var cooldowns: Dictionary = {}
		for upgrade_id: String in BLOOD_SHOP_IDS:
			ranks[upgrade_id] = 0
			cooldowns[upgrade_id] = 0.0
		_shop_ranks[peer_id] = ranks
		_shop_cooldowns[peer_id] = cooldowns


func _ensure_slayer_state(peer_id: int) -> void:
	if not _slayer_ranks.has(peer_id):
		var ranks: Dictionary = {}
		for upgrade_id: String in SLAYER_UPGRADE_IDS:
			ranks[upgrade_id] = 0
		_slayer_ranks[peer_id] = ranks


func _sync_slayer_state(peer_id: int) -> void:
	_ensure_slayer_state(peer_id)
	var ranks: Dictionary = (_slayer_ranks[peer_id] as Dictionary).duplicate(true)
	if not NetworkManager.has_active_peer():
		local_slayer_ranks = ranks
		shop_state_changed.emit()
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_owner_slayer_state_changed.rpc_id(peer_id, ranks)


func _owns_completed_slayer_guild(peer_id: int) -> bool:
	if building_manager == null:
		return false
	for record_variant: Variant in building_manager.get_all_records():
		var record: Dictionary = record_variant
		if int(record.get("owner_peer_id", 0)) != peer_id:
			continue
		if str(record.get("data_id", "")) != "slayer_guild":
			continue
		if bool(record.get("constructing", false)):
			continue
		return true
	return false


func _slayer_unit_for_peer(peer_id: int) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.owner_peer_id == peer_id and unit.role_id == "slayer":
			return unit
	return null


func _sync_resources(peer_id: int) -> void:
	_ensure_player(peer_id)
	var lumber: int = int(_player_lumber[peer_id])
	var gold: int = int(_player_gold[peer_id])
	if not NetworkManager.has_active_peer():
		GameManager.local_lumber = lumber
		GameManager.local_gold = gold
		resources_changed.emit(lumber, gold)
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_owner_resources_changed.rpc_id(peer_id, lumber, gold)


func _sync_shop_state(peer_id: int) -> void:
	_ensure_shop_state(peer_id)
	var ranks: Dictionary = (_shop_ranks[peer_id] as Dictionary).duplicate(true)
	var cooldowns: Dictionary = (_shop_cooldowns[peer_id] as Dictionary).duplicate(true)
	if not NetworkManager.has_active_peer():
		local_shop_ranks = ranks
		local_shop_cooldowns = cooldowns
		shop_state_changed.emit()
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_owner_shop_state_changed.rpc_id(peer_id, ranks, cooldowns)


func _reject(peer_id: int, reason: String) -> void:
	if not NetworkManager.has_active_peer():
		action_rejected.emit(reason)
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_action_rejected.rpc_id(peer_id, reason)


func _vampire_unit_for_peer(peer_id: int) -> UnitController:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return null
	var named: UnitController = units_root.get_node_or_null("Unit_%d" % peer_id) as UnitController
	if named != null and (named.role_id == "elder_vampire" or named.role_id == "familiar"):
		return named
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or unit.owner_peer_id != peer_id:
			continue
		if unit.role_id == "elder_vampire" or unit.role_id == "familiar":
			return unit
	return null


func _roster_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in GameManager.players.keys():
		ids.append(int(key))
	if ids.is_empty():
		ids.append(1)
	ids.sort()
	return ids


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


func _economy_allows_ticks() -> bool:
	return _match_allows_actions()


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return multiplayer.is_server()


func _reset_local_shop_state() -> void:
	local_shop_ranks.clear()
	local_shop_cooldowns.clear()
	local_slayer_ranks.clear()
	for upgrade_id: String in BLOOD_SHOP_IDS:
		local_shop_ranks[upgrade_id] = 0
		local_shop_cooldowns[upgrade_id] = 0.0
	for upgrade_id: String in SLAYER_UPGRADE_IDS:
		local_slayer_ranks[upgrade_id] = 0


func _clear_wards(broadcast: bool) -> void:
	var ids: Array = _wards.keys()
	for ward_id_variant: Variant in ids:
		var ward_id: int = int(ward_id_variant)
		if wards_root != null:
			var node: Node = wards_root.get_node_or_null("Ward_%d" % ward_id)
			if node != null:
				node.queue_free()
		if broadcast and NetworkManager.has_active_peer():
			rpc_blood_ward_removed.rpc(ward_id)
	_wards.clear()


func _on_peer_disconnected(peer_id: int) -> void:
	if not _is_authority():
		return
	_player_lumber.erase(peer_id)
	_player_gold.erase(peer_id)
	_gold_frac.erase(peer_id)
	_shop_ranks.erase(peer_id)
	_shop_cooldowns.erase(peer_id)
	_slayer_ranks.erase(peer_id)
	_vial_left.erase(peer_id)
	_vial_remaining_heal.erase(peer_id)
	var ids: Array = _wards.keys()
	for ward_id_variant: Variant in ids:
		var ward_id: int = int(ward_id_variant)
		if not _wards.has(ward_id):
			continue
		var ward: Dictionary = _wards[ward_id]
		if int(ward["owner_peer_id"]) != peer_id:
			continue
		_wards.erase(ward_id)
		if wards_root != null:
			var node: Node = wards_root.get_node_or_null("Ward_%d" % ward_id)
			if node != null:
				node.queue_free()
		if NetworkManager.has_active_peer():
			rpc_blood_ward_removed.rpc(ward_id)
