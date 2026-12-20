class_name AbilityManager
extends Node

signal ability_state_changed()
signal action_rejected(reason: String)
enum BuffFlag {
	ROOTED = 1,
	SLOWED = 2,
	ETHEREAL_MIST = 4,
	FRENZY = 8,
	ASCENDED = 16,
	SHIELD = 32,
	BUILDING_INVULN = 64,
	BLOOD_SCENT = 128,
}

const SLOT_COUNT: int = 4
const SIPHON_BUILDING_BONUS: Array[float] = [35.0, 55.0, 80.0]
const BLOOD_FRENZY_LIFESTEAL: Array[float] = [0.30, 0.40]
const BLOOD_FRENZY_MOVE: float = 0.25
const DARK_ASCENSION_AS: float = 0.35
const DARK_ASCENSION_TEMP_HP: float = 0.30
const MIST_MOVE_BONUS: float = 0.40
const HUNTERS_DASH_MOVE: float = 0.25
const EMERGENCY_REPAIR_MULT: float = 2.0
const DARK_BOLT_SLOW_DURATION: float = 2.0
const BLOOD_SCENT_VISION: float = 6.0

var grid_manager: GridManager = null
var building_manager: BuildingManager = null
var combat_manager: CombatManager = null
var economy_manager: EconomyManager = null
var pathfinding: PathfindingManager = null

var local_cooldowns: Array[float] = [0.0, 0.0, 0.0, 0.0]
var local_ability_ranks: Array[int] = [0, 0, 0, 0]
var local_skill_points: int = 0
var local_sun_flare_cd: float = 0.0
var local_synced_unit_id: int = -1
var _local_unit_states: Dictionary = {}

var _unit_cooldowns: Dictionary = {}
var _unit_buffs: Dictionary = {}
var _building_invuln: Dictionary = {}
var _building_repair_boost: Dictionary = {}
var _sun_flare_cd: Dictionary = {}
var _reveal_zones: Array[Dictionary] = []
var _match_started: bool = false


func setup(
	grid: GridManager,
	buildings: BuildingManager,
	combat: CombatManager,
	economy: EconomyManager,
	pathfinder: PathfindingManager
) -> void:
	grid_manager = grid
	building_manager = buildings
	combat_manager = combat
	economy_manager = economy
	pathfinding = pathfinder


func begin_match() -> void:
	if not _is_authority():
		return
	_unit_cooldowns.clear()
	_unit_buffs.clear()
	_building_invuln.clear()
	_building_repair_boost.clear()
	_sun_flare_cd.clear()
	_reveal_zones.clear()
	_match_started = true
	_reset_local_state()


func begin_sandbox() -> void:
	if NetworkManager.has_active_peer():
		return
	_match_started = true
	_reset_local_state()


func cooldown_left(unit: UnitController, slot: int) -> float:
	if unit == null or slot < 0 or slot >= SLOT_COUNT:
		return 0.0
	if _is_authority():
		return _cooldown_of(unit.unit_id, slot)
	if _local_unit_states.has(unit.unit_id):
		var state: Dictionary = _local_unit_states[unit.unit_id]
		var cds: Array = state.get("cooldowns", local_cooldowns)
		if slot < cds.size():
			return float(cds[slot])
	if unit.unit_id == local_synced_unit_id:
		return local_cooldowns[slot]
	return 0.0


func sun_flare_cooldown(building_id: int) -> float:
	if not _is_authority() and NetworkManager.has_active_peer():
		return local_sun_flare_cd
	return float(_sun_flare_cd.get(building_id, 0.0))


func is_rooted(unit: UnitController) -> bool:
	return unit != null and (unit.buff_flags & BuffFlag.ROOTED) != 0


func is_ethereal(unit: UnitController) -> bool:
	return unit != null and (unit.buff_flags & BuffFlag.ETHEREAL_MIST) != 0


func has_blood_scent(unit: UnitController) -> bool:
	if unit == null:
		return false
	if (unit.buff_flags & BuffFlag.BLOOD_SCENT) != 0:
		return true
	var buff: Dictionary = _buff_dict(unit.unit_id)
	return float(buff.get("scent_left", 0.0)) > 0.0


func is_building_invulnerable(building_id: int) -> bool:
	return float(_building_invuln.get(building_id, 0.0)) > 0.0


func repair_rate_multiplier(building_id: int) -> float:
	if float(_building_repair_boost.get(building_id, 0.0)) > 0.0:
		return EMERGENCY_REPAIR_MULT
	return 1.0


func reveal_zones() -> Array[Dictionary]:
	return _reveal_zones.duplicate(true)


func request_cast_ability(unit_id: int, slot: int, target_pos: Vector3, target_id: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_cast_ability.rpc_id(1, unit_id, slot, target_pos, target_id)
	else:
		_server_cast_ability(1, unit_id, slot, target_pos, target_id)


func request_level_ability(unit_id: int, slot: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_level_ability.rpc_id(1, unit_id, slot)
	else:
		_server_level_ability(1, unit_id, slot)


func request_sun_flare(building_id: int) -> void:
	if NetworkManager.has_active_peer():
		rpc_request_sun_flare.rpc_id(1, building_id)
	else:
		_server_sun_flare(1, building_id)


func server_cast_for(peer_id: int, unit_id: int, slot: int, target_pos: Vector3, target_id: int) -> void:
	if not _is_authority():
		return
	_server_cast_ability(peer_id, unit_id, slot, target_pos, target_id)


func server_level_for(peer_id: int, unit_id: int, slot: int) -> void:
	if not _is_authority():
		return
	_server_level_ability(peer_id, unit_id, slot)


func sync_unit_abilities(unit: UnitController) -> void:
	if unit == null or not _is_authority():
		return
	_sync_owner_state(unit.owner_peer_id, unit)


func consume_siphon_building_bonus(attacker: UnitController) -> float:
	if attacker == null:
		return 0.0
	var buff: Dictionary = _buff_dict(attacker.unit_id)
	var charges: int = int(buff.get("siphon_charges", 0))
	if charges <= 0:
		return 0.0
	charges -= 1
	buff["siphon_charges"] = charges
	var bonus: float = float(buff.get("siphon_bonus", 0.0))
	if charges <= 0:
		buff.erase("siphon_bonus")
	_unit_buffs[attacker.unit_id] = buff
	return bonus


func absorb_shield_damage(target: UnitController, damage: float) -> float:
	if target == null or damage <= 0.0:
		return damage
	var buff: Dictionary = _buff_dict(target.unit_id)
	var shield: float = float(buff.get("shield_hp", 0.0))
	if shield <= 0.0:
		return damage
	var absorbed: float = minf(shield, damage)
	shield -= absorbed
	buff["shield_hp"] = shield
	if shield <= 0.0:
		buff.erase("shield_hp")
		_clear_flag(target, BuffFlag.SHIELD)
	_unit_buffs[target.unit_id] = buff
	return maxf(damage - absorbed, 0.0)


func mist_damage_mult(target: UnitController) -> float:
	if not is_ethereal(target):
		return 1.0
	var buff: Dictionary = _buff_dict(target.unit_id)
	return maxf(1.0 - float(buff.get("mist_dr", 0.5)), 0.0)


func attack_speed_mult(unit: UnitController) -> float:
	if unit == null:
		return 1.0
	var buff: Dictionary = _buff_dict(unit.unit_id)
	var mult: float = 1.0
	if float(buff.get("frenzy_left", 0.0)) > 0.0:
		mult += float(buff.get("frenzy_as", 0.0))
	if float(buff.get("ascend_left", 0.0)) > 0.0:
		mult += DARK_ASCENSION_AS
	return maxf(mult, 0.05)


func move_speed_mult(unit: UnitController) -> float:
	if unit == null:
		return 1.0
	var buff: Dictionary = _buff_dict(unit.unit_id)
	var mult: float = 1.0
	if float(buff.get("mist_left", 0.0)) > 0.0:
		mult += MIST_MOVE_BONUS
	if float(buff.get("frenzy_left", 0.0)) > 0.0:
		mult += BLOOD_FRENZY_MOVE
	if float(buff.get("dash_move_left", 0.0)) > 0.0:
		mult += float(buff.get("dash_move_bonus", HUNTERS_DASH_MOVE))
	if float(buff.get("scent_left", 0.0)) > 0.0:
		mult += float(buff.get("scent_move", 0.0))
	return mult


func can_cast(unit: UnitController) -> bool:
	if unit == null or not unit.is_alive:
		return false
	if is_rooted(unit):
		return false
	if is_ethereal(unit):
		return false
	return true


func _physics_process(delta: float) -> void:
	if not _is_authority() or not _match_started:
		if not _is_authority():
			_tick_local_client_cds(delta)
		return
	_tick_cooldowns(delta)
	_tick_buffs(delta)
	_tick_building_timers(delta)
	_tick_reveal_zones(delta)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_cast_ability(unit_id: int, slot: int, target_pos: Vector3, target_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_cast_ability(sender_id, unit_id, slot, target_pos, target_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_level_ability(unit_id: int, slot: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_level_ability(sender_id, unit_id, slot)


@rpc("any_peer", "call_local", "reliable")
func rpc_request_sun_flare(building_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	_server_sun_flare(sender_id, building_id)


@rpc("authority", "call_local", "reliable")
func rpc_owner_ability_state(
	unit_id: int,
	cooldowns: Array,
	ranks: Array,
	skill_points: int,
	sun_flare_cd: float
) -> void:
	local_synced_unit_id = unit_id
	local_cooldowns = _to_float_array(cooldowns, SLOT_COUNT)
	local_ability_ranks = _to_int_array(ranks, SLOT_COUNT)
	local_skill_points = skill_points
	local_sun_flare_cd = sun_flare_cd
	if unit_id >= 0:
		_local_unit_states[unit_id] = {
			"cooldowns": local_cooldowns.duplicate(),
			"ranks": local_ability_ranks.duplicate(),
			"skill_points": local_skill_points,
		}
	_apply_local_progress_to_unit(unit_id)
	ability_state_changed.emit()


@rpc("authority", "call_local", "reliable")
func rpc_action_rejected(reason: String) -> void:
	action_rejected.emit(reason)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_spawn_ability_vfx(style: String, from_pos: Vector3, to_pos: Vector3, radius: float, duration: float) -> void:
	var fog: FogOfWarManager = _fog_manager()
	if fog != null:
		fog.note_client_reveal(style, from_pos, to_pos, radius, duration)
	_spawn_ability_visual(style, from_pos, to_pos, radius, duration)


func _server_cast_ability(peer_id: int, unit_id: int, slot: int, target_pos: Vector3, target_id: int) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Abilities are locked during this match phase")
		return
	if slot < 0 or slot >= SLOT_COUNT:
		return
	var unit: UnitController = _find_unit(unit_id)
	if unit == null or not unit.is_alive:
		_reject(peer_id, "Unit not found")
		return
	if unit.owner_peer_id != peer_id:
		_reject(peer_id, "You do not own that unit")
		return
	if not can_cast(unit):
		_reject(peer_id, "Cannot cast right now")
		return
	var ability: AbilityData = _ability_for_slot(unit, slot)
	if ability == null:
		_reject(peer_id, "Unknown ability")
		return
	ability = VampireSubclasses.resolved_ability(unit, ability)
	var rank: int = _rank_of(unit, slot)
	if rank < 1:
		_reject(peer_id, "Ability is locked")
		return
	if _cooldown_of(unit_id, slot) > 0.0:
		_reject(peer_id, "%s is on cooldown" % ability.display_name)
		return
	if not _validate_target(unit, ability, target_pos, target_id):
		_reject(peer_id, "Invalid ability target")
		return
	if not _execute_ability(unit, ability, rank, target_pos, target_id):
		_reject(peer_id, "Ability failed")
		return
	unit.notify_cast()
	_start_cooldown(unit, slot, ability, rank)
	_sync_owner_state(peer_id, unit)


func _server_level_ability(peer_id: int, unit_id: int, slot: int) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Abilities are locked during this match phase")
		return
	if slot < 0 or slot >= SLOT_COUNT:
		return
	var unit: UnitController = _find_unit(unit_id)
	if unit == null or not unit.is_alive:
		_reject(peer_id, "Unit not found")
		return
	if unit.owner_peer_id != peer_id:
		_reject(peer_id, "You do not own that unit")
		return
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	if stats == null or not stats.can_level:
		_reject(peer_id, "That unit cannot level abilities")
		return
	if unit.skill_points <= 0:
		_reject(peer_id, "No skill points available")
		return
	var ability: AbilityData = _ability_for_slot(unit, slot)
	if ability == null:
		_reject(peer_id, "Unknown ability")
		return
	ability = VampireSubclasses.resolved_ability(unit, ability)
	var rank: int = _rank_of(unit, slot)
	if rank >= ability.max_rank:
		_reject(peer_id, "%s is max rank" % ability.display_name)
		return
	if ability.unlock_level > unit.level:
		_reject(peer_id, "%s unlocks at level %d" % [ability.display_name, ability.unlock_level])
		return
	if slot == 3 and unit.level < 4:
		_reject(peer_id, "Ultimate unlocks at level 4")
		return
	_ensure_ranks(unit)
	unit.ability_ranks[slot] = rank + 1
	unit.skill_points -= 1
	_sync_owner_state(peer_id, unit)


func _server_sun_flare(peer_id: int, building_id: int) -> void:
	if not _match_allows_actions():
		_reject(peer_id, "Abilities are locked during this match phase")
		return
	if building_manager == null:
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		_reject(peer_id, "Watchtower not found")
		return
	if building.owner_peer_id != peer_id:
		_reject(peer_id, "You do not own that Watchtower")
		return
	if building.data_id != "watchtower":
		_reject(peer_id, "Only Watchtowers can cast Sun Flare")
		return
	if building.constructing:
		_reject(peer_id, "Watchtower is still constructing")
		return
	if float(_sun_flare_cd.get(building_id, 0.0)) > 0.0:
		_reject(peer_id, "Sun Flare is on cooldown")
		return
	var ability: AbilityData = GameDatabase.get_ability("sun_flare")
	if ability == null:
		return
	var center: Vector3 = building.footprint_center()
	_add_reveal_zone(center, ability.radius, GameManager.Team.HUMAN, ability.values_secondary[0], true)
	_sun_flare_cd[building_id] = ability.cooldowns[0]
	_broadcast_vfx("sun_flare", center, center, ability.radius, ability.values_secondary[0], GameManager.Team.HUMAN)
	_sync_owner_state(peer_id, null)


func _execute_ability(
	unit: UnitController,
	ability: AbilityData,
	rank: int,
	target_pos: Vector3,
	target_id: int
) -> bool:
	match ability.id:
		"blink_step":
			return _cast_blink_step(unit, ability, target_pos)
		"emergency_repair":
			return _cast_emergency_repair(unit, ability, target_id)
		"silver_flare":
			return _cast_silver_flare(unit, ability, target_pos)
		"sanctuary_ward":
			return _cast_sanctuary_ward(unit, ability, target_id)
		"silver_volley":
			return _cast_silver_volley(unit, ability, rank, target_pos)
		"silver_net":
			return _cast_silver_net(unit, ability, target_id)
		"hunters_dash":
			return _cast_hunters_dash(unit, ability, target_pos)
		"stake_of_dawn":
			return _cast_stake_of_dawn(unit, ability, target_id)
		"shadow_strike":
			return _cast_shadow_strike(unit, ability, rank, target_pos)
		"sanguine_cleave":
			return _cast_sanguine_cleave(unit, ability, rank)
		"mist_form":
			return _cast_mist_form(unit, ability, rank)
		"blood_frenzy":
			return _cast_blood_frenzy(unit, ability, rank)
		"dark_bolt":
			return _cast_dark_bolt(unit, ability, rank, target_pos)
		"siphon_barrier":
			return _cast_siphon_barrier(unit, ability, rank)
		"blood_scent":
			return _cast_blood_scent(unit, ability, rank)
		"dark_ascension":
			return _cast_dark_ascension(unit, ability, rank)
		_:
			return false


func _cast_blink_step(unit: UnitController, ability: AbilityData, target_pos: Vector3) -> bool:
	if grid_manager == null:
		return false
	unit.command_stop()
	var dest: Vector3 = _blink_destination(unit.global_position, target_pos, ability.cast_range)
	unit.global_position = Vector3(dest.x, unit.collision_radius + 0.7, dest.z)
	unit.publish_net_state()
	_broadcast_vfx("blink", unit.global_position, dest, 1.2, 0.35)
	return true


func _cast_emergency_repair(_unit: UnitController, ability: AbilityData, building_id: int) -> bool:
	if building_manager == null:
		return false
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		return false
	var heal: float = _value_at(ability.values_primary, 1)
	var duration: float = _value_at(ability.values_secondary, 1)
	building_manager.server_ability_heal(building_id, heal)
	_building_repair_boost[building_id] = duration
	_broadcast_vfx("repair", building.footprint_center(), building.footprint_center(), 2.0, 0.5)
	return true


func _cast_silver_flare(unit: UnitController, ability: AbilityData, target_pos: Vector3) -> bool:
	var duration: float = _value_at(ability.values_secondary, 1)
	_add_reveal_zone(target_pos, ability.radius, GameManager.Team.HUMAN, duration, true)
	_broadcast_vfx("flare", unit.global_position, target_pos, ability.radius, duration, GameManager.Team.HUMAN)
	return true


func _cast_sanctuary_ward(_unit: UnitController, ability: AbilityData, building_id: int) -> bool:
	if building_manager == null:
		return false
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		return false
	var duration: float = _value_at(ability.values_secondary, 1)
	_building_invuln[building_id] = duration
	_broadcast_vfx("ward", building.footprint_center(), building.footprint_center(), 2.2, duration)
	return true


func _cast_silver_volley(unit: UnitController, ability: AbilityData, rank: int, target_pos: Vector3) -> bool:
	var direction: Vector3 = _direction_xz(unit.global_position, target_pos)
	if direction.length() < 0.001:
		direction = Vector3(0.0, 0.0, -1.0)
	var end_pos: Vector3 = unit.global_position + direction * ability.cast_range
	var damage: float = _value_at(ability.values_primary, rank)
	var mist_bonus: float = _value_at(ability.values_secondary, rank)
	_broadcast_vfx("volley", unit.global_position, end_pos, 0.4, 0.25)
	if combat_manager == null:
		return true
	for enemy: UnitController in combat_manager.living_units():
		if enemy.team == unit.team:
			continue
		if not _point_near_segment(enemy.global_position, unit.global_position, end_pos, 1.1):
			continue
		var raw: float = damage
		if is_ethereal(enemy):
			raw += mist_bonus
		combat_manager.apply_unit_damage(enemy, raw, unit.owner_peer_id, unit.unit_id, false, 0.0, 0.0)
	return true


func _cast_silver_net(unit: UnitController, ability: AbilityData, target_id: int) -> bool:
	if combat_manager == null:
		return false
	var target: UnitController = combat_manager.find_unit(target_id)
	if target == null or not target.is_alive:
		return false
	var damage: float = _value_at(ability.values_primary, 1)
	var root_duration: float = _value_at(ability.values_secondary, 1)
	combat_manager.apply_unit_damage(target, damage, unit.owner_peer_id, unit.unit_id, false, 0.0, 0.0)
	_apply_root(target, root_duration)
	_broadcast_vfx("net", unit.global_position, target.global_position, 1.0, 0.4)
	return true


func _cast_hunters_dash(unit: UnitController, ability: AbilityData, target_pos: Vector3) -> bool:
	unit.command_stop()
	var direction: Vector3 = _direction_xz(unit.global_position, target_pos)
	if direction.length() < 0.001:
		direction = Vector3(0.0, 0.0, -1.0)
	var dest: Vector3 = _dash_destination(unit.global_position, direction, ability.cast_range, false)
	unit.global_position = Vector3(dest.x, unit.collision_radius + 0.7, dest.z)
	unit.publish_net_state()
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["dash_move_left"] = _value_at(ability.values_secondary, 1)
	buff["dash_move_bonus"] = _value_at(ability.values_primary, 1)
	_unit_buffs[unit.unit_id] = buff
	_broadcast_vfx("dash", unit.global_position, dest, 1.0, 0.3)
	return true


func _cast_stake_of_dawn(unit: UnitController, ability: AbilityData, target_id: int) -> bool:
	if combat_manager == null:
		return false
	var target: UnitController = combat_manager.find_unit(target_id)
	if target == null or not target.is_alive:
		return false
	var base_damage: float = _value_at(ability.values_primary, 1)
	var missing_ratio: float = _value_at(ability.values_secondary, 1)
	var missing_hp: float = maxf(target.max_hp - target.hp, 0.0)
	var raw: float = base_damage + missing_hp * missing_ratio
	combat_manager.apply_unit_damage(target, raw, unit.owner_peer_id, unit.unit_id, false, 0.0, 0.0)
	_broadcast_vfx("stake", unit.global_position, target.global_position, 0.8, 0.35)
	return true


func _cast_shadow_strike(unit: UnitController, ability: AbilityData, rank: int, target_pos: Vector3) -> bool:
	unit.command_stop()
	var direction: Vector3 = _direction_xz(unit.global_position, target_pos)
	if direction.length() < 0.001:
		direction = Vector3(0.0, 0.0, -1.0)
	var damage: float = _value_at(ability.values_primary, rank)
	var traveled: float = 0.0
	var step: float = 0.5
	var pos: Vector3 = unit.global_position
	var hit: bool = false
	while traveled < ability.cast_range:
		var next: Vector3 = pos + direction * step
		var cell: Vector2i = grid_manager.world_to_cell(next) if grid_manager != null else Vector2i.ZERO
		if grid_manager != null and grid_manager.is_siege_solid(cell):
			break
		if grid_manager != null and grid_manager.has_building_at(cell):
			var building_id: int = grid_manager.get_building_id_at(cell)
			_damage_building(unit, building_id, damage, 1.0)
			if building_manager != null:
				combat_manager_plague_building(unit, building_id)
			pos = next
			hit = true
			break
		if combat_manager != null:
			for enemy: UnitController in combat_manager.living_units():
				if enemy.team == unit.team or not enemy.is_alive:
					continue
				if _xz_distance(next, enemy.global_position) <= enemy.collision_radius + 0.6:
					combat_manager.apply_unit_damage(
						enemy, damage, unit.owner_peer_id, unit.unit_id, true, 0.0, 0.0
					)
					combat_manager.apply_necro_plague_unit(unit, enemy)
					pos = next
					hit = true
					break
		if hit:
			break
		if grid_manager != null and grid_manager.is_walk_solid(cell) and not grid_manager.has_building_at(cell):
			break
		pos = next
		traveled += step
	unit.global_position = Vector3(pos.x, unit.collision_radius + 0.7, pos.z)
	unit.publish_net_state()
	unit.grant_ambush_window()
	_broadcast_vfx("shadow_strike", unit.global_position, pos, 1.0, 0.3)
	return true


func _cast_sanguine_cleave(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	var damage: float = _value_at(ability.values_primary, rank)
	var heal_ratio: float = _value_at(ability.values_secondary, rank)
	var dealt: float = 0.0
	if combat_manager != null:
		for enemy: UnitController in combat_manager.living_units():
			if enemy.team == unit.team:
				continue
			if _xz_distance(unit.global_position, enemy.global_position) > ability.radius:
				continue
			dealt += combat_manager.apply_unit_damage(
				enemy, damage, unit.owner_peer_id, unit.unit_id, true, 0.0, 0.0
			)
			combat_manager.apply_necro_plague_unit(unit, enemy)
	if building_manager != null:
		for record_variant: Variant in building_manager.get_all_records():
			var record: Dictionary = record_variant
			if int(record.get("team", 0)) == unit.team:
				continue
			var building: BuildingEntity = building_manager.get_building(int(record["building_id"]))
			if building == null:
				continue
			if building.distance_to_unit(unit.global_position) > ability.radius:
				continue
			dealt += _damage_building(unit, building.building_id, damage, ability.building_damage_mult)
			if combat_manager != null:
				combat_manager.apply_necro_plague_building(unit, building)
	if heal_ratio > 0.0 and dealt > 0.0:
		unit.hp = minf(unit.max_hp, unit.hp + dealt * heal_ratio)
	_broadcast_vfx("cleave", unit.global_position, unit.global_position, ability.radius, 0.4)
	return true


func _cast_mist_form(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	unit.command_stop()
	var duration: float = _value_at(ability.values_secondary, rank)
	var dr: float = _value_at(ability.values_primary, rank)
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["mist_left"] = duration
	buff["mist_dr"] = dr
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.ETHEREAL_MIST)
	_broadcast_vfx("mist", unit.global_position, unit.global_position, 1.5, duration)
	return true


func _cast_blood_frenzy(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	var duration: float = _value_at(ability.values_secondary, rank)
	var as_bonus: float = _value_at(ability.values_primary, rank)
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["frenzy_left"] = duration
	buff["frenzy_as"] = as_bonus
	var lifesteal_index: int = clampi(rank - 1, 0, BLOOD_FRENZY_LIFESTEAL.size() - 1)
	if not buff.has("frenzy_base_lifesteal"):
		buff["frenzy_base_lifesteal"] = unit.lifesteal_percent
	unit.lifesteal_percent = float(buff["frenzy_base_lifesteal"]) + BLOOD_FRENZY_LIFESTEAL[lifesteal_index]
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.FRENZY)
	_broadcast_vfx("frenzy", unit.global_position, unit.global_position, 2.0, duration)
	return true


func _cast_dark_bolt(unit: UnitController, ability: AbilityData, rank: int, target_pos: Vector3) -> bool:
	var direction: Vector3 = _direction_xz(unit.global_position, target_pos)
	if direction.length() < 0.001:
		direction = Vector3(0.0, 0.0, -1.0)
	var end_pos: Vector3 = unit.global_position + direction * ability.cast_range
	var damage: float = _value_at(ability.values_primary, rank)
	var slow: float = _value_at(ability.values_secondary, rank)
	_broadcast_vfx("dark_bolt", unit.global_position, end_pos, 0.5, 0.3)
	if combat_manager != null:
		for enemy: UnitController in combat_manager.living_units():
			if enemy.team == unit.team:
				continue
			if not _point_near_segment(enemy.global_position, unit.global_position, end_pos, 1.0):
				continue
			combat_manager.apply_unit_damage(
				enemy, damage, unit.owner_peer_id, unit.unit_id, false, slow, DARK_BOLT_SLOW_DURATION
			)
			return true
	if building_manager != null and grid_manager != null:
		var cells: Array[Vector2i] = _cells_on_segment(unit.global_position, end_pos)
		for cell: Vector2i in cells:
			if not grid_manager.has_building_at(cell):
				continue
			var building_id: int = grid_manager.get_building_id_at(cell)
			var building: BuildingEntity = building_manager.get_building(building_id)
			if building == null or building.team == unit.team:
				continue
			_damage_building(unit, building_id, damage, 1.0)
			return true
	return true


func _cast_siphon_barrier(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	var shield: float = _value_at(ability.values_primary, rank)
	var duration: float = _value_at(ability.values_secondary, rank)
	var bonus_index: int = clampi(rank - 1, 0, SIPHON_BUILDING_BONUS.size() - 1)
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["shield_hp"] = shield
	buff["shield_left"] = duration
	buff["siphon_charges"] = 3
	buff["siphon_bonus"] = SIPHON_BUILDING_BONUS[bonus_index]
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.SHIELD)
	_broadcast_vfx("shield", unit.global_position, unit.global_position, 1.4, duration)
	return true


func _cast_blood_scent(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	var duration: float = _value_at(ability.values_secondary, rank)
	var move_bonus: float = _value_at(ability.values_primary, rank)
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["scent_left"] = duration
	buff["scent_move"] = move_bonus
	buff["scent_vision"] = BLOOD_SCENT_VISION
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.BLOOD_SCENT)
	var nearest: UnitController = _nearest_human(unit.global_position)
	var pulse_to: Vector3 = unit.global_position + Vector3(0.0, 0.0, -8.0)
	if nearest != null:
		pulse_to = nearest.global_position
	_add_reveal_zone(unit.global_position, ability.radius + BLOOD_SCENT_VISION, GameManager.Team.VAMPIRE, duration, false)
	_broadcast_vfx("scent", unit.global_position, pulse_to, 2.0, duration, GameManager.Team.VAMPIRE)
	return true


func _cast_dark_ascension(unit: UnitController, ability: AbilityData, rank: int) -> bool:
	var duration: float = _value_at(ability.values_secondary, rank)
	var damage_bonus: float = _value_at(ability.values_primary, rank)
	var buff: Dictionary = _buff_dict(unit.unit_id)
	var bonus_hp: float = unit.max_hp * DARK_ASCENSION_TEMP_HP
	buff["ascend_left"] = duration
	buff["ascend_damage"] = damage_bonus
	buff["ascend_bonus_hp"] = bonus_hp
	buff["ascend_base_damage"] = unit.attack_damage
	unit.max_hp += bonus_hp
	unit.hp = minf(unit.max_hp, unit.hp + bonus_hp)
	unit.attack_damage *= 1.0 + damage_bonus
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.ASCENDED)
	_broadcast_vfx("ascension", unit.global_position, unit.global_position, 2.4, duration)
	return true


func _validate_target(unit: UnitController, ability: AbilityData, target_pos: Vector3, target_id: int) -> bool:
	match ability.target_type:
		AbilityData.TargetType.INSTANT:
			return true
		AbilityData.TargetType.POINT, AbilityData.TargetType.DIRECTION:
			if ability.cast_range <= 0.0:
				return true
			return _xz_distance(unit.global_position, target_pos) <= ability.cast_range + 0.75
		AbilityData.TargetType.UNIT_ENEMY:
			if combat_manager == null:
				return false
			var enemy: UnitController = combat_manager.find_unit(target_id)
			if enemy == null or not enemy.is_alive or enemy.team == unit.team:
				return false
			var fog: FogOfWarManager = _fog_manager()
			if fog != null and not fog.team_can_see_unit(unit.team, enemy):
				return false
			return _xz_distance(unit.global_position, enemy.global_position) <= ability.cast_range + enemy.collision_radius
		AbilityData.TargetType.BUILDING_ALLY:
			if building_manager == null:
				return false
			var building: BuildingEntity = building_manager.get_building(target_id)
			if building == null or building.team != unit.team:
				return false
			if ability.id == "sanctuary_ward":
				var is_wall: bool = building.data_id.begins_with("wall_")
				var is_tower: bool = building.data_id.begins_with("tower_") or building.data_id == "watchtower"
				if not is_wall and not is_tower:
					return false
			return building.distance_to_unit(unit.global_position) <= ability.cast_range
		_:
			return false


func _blink_destination(from_pos: Vector3, target_pos: Vector3, max_range: float) -> Vector3:
	if grid_manager == null:
		return from_pos
	var direction: Vector3 = _direction_xz(from_pos, target_pos)
	if direction.length() < 0.001:
		return from_pos
	var desired: float = minf(_xz_distance(from_pos, target_pos), max_range)
	var last_good: Vector3 = from_pos
	var traveled: float = 0.0
	var step: float = 0.25
	while traveled < desired:
		var next: Vector3 = from_pos + direction * (traveled + step)
		var cell: Vector2i = grid_manager.world_to_cell(next)
		var cell_type: int = grid_manager.get_cell(cell)
		if cell_type == GridManager.CellType.CLIFF or cell_type == GridManager.CellType.SANCTUM_GATE:
			break
		if cell_type == GridManager.CellType.TREE:
			break
		if grid_manager.is_walkable(cell) or cell_type == GridManager.CellType.BUILDING:
			if grid_manager.is_walkable(cell):
				last_good = grid_manager.cell_to_world(cell)
			elif cell_type == GridManager.CellType.BUILDING:
				# Crossing buildings is allowed; keep scanning for a walkable landing cell.
				pass
		traveled += step
	# Prefer nearest walkable cell to the clamped point.
	var candidate: Vector3 = from_pos + direction * traveled
	var cell_end: Vector2i = grid_manager.world_to_cell(candidate)
	if grid_manager.is_walkable(cell_end):
		return grid_manager.cell_to_world(cell_end)
	return last_good if last_good != from_pos else from_pos


func _dash_destination(from_pos: Vector3, direction: Vector3, max_range: float, allow_buildings: bool) -> Vector3:
	if grid_manager == null:
		return from_pos + direction * max_range
	var last_good: Vector3 = from_pos
	var traveled: float = 0.0
	var step: float = 0.25
	while traveled < max_range:
		var next: Vector3 = from_pos + direction * (traveled + step)
		var cell: Vector2i = grid_manager.world_to_cell(next)
		if grid_manager.is_siege_solid(cell):
			break
		if not allow_buildings and grid_manager.has_building_at(cell):
			break
		if grid_manager.is_walkable(cell):
			last_good = grid_manager.cell_to_world(cell)
		traveled += step
	return last_good


func _damage_building(attacker: UnitController, building_id: int, raw_damage: float, mult: float) -> float:
	if building_manager == null or combat_manager == null:
		return 0.0
	if is_building_invulnerable(building_id):
		return 0.0
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		return 0.0
	var data: BuildingData = GameDatabase.get_building(building.data_id)
	var armor: float = 0.0 if data == null else data.armor
	var raw: float = raw_damage * mult
	if attacker.team == GameManager.Team.VAMPIRE:
		raw *= attacker.siege_mult
		raw *= combat_manager.blood_moon_siege_mult(attacker)
	var final_damage: float = combat_manager.mitigate(raw, armor)
	var result: Dictionary = building_manager.server_apply_combat_damage(
		building_id,
		final_damage,
		attacker.owner_peer_id,
		attacker.team == GameManager.Team.VAMPIRE
	)
	if bool(result.get("missing", false)):
		return 0.0
	return final_damage


func _apply_root(unit: UnitController, duration: float) -> void:
	if unit == null:
		return
	unit.command_stop()
	var buff: Dictionary = _buff_dict(unit.unit_id)
	buff["root_left"] = maxf(float(buff.get("root_left", 0.0)), duration)
	_unit_buffs[unit.unit_id] = buff
	_set_flag(unit, BuffFlag.ROOTED)


func _start_cooldown(unit: UnitController, slot: int, ability: AbilityData, rank: int) -> void:
	var cds: Array = _cooldown_array(unit.unit_id)
	cds[slot] = _value_at(ability.cooldowns, rank)
	_unit_cooldowns[unit.unit_id] = cds


func _tick_cooldowns(delta: float) -> void:
	for unit_id_variant: Variant in _unit_cooldowns.keys():
		var unit_id: int = int(unit_id_variant)
		var cds: Array = _unit_cooldowns[unit_id]
		for slot: int in range(SLOT_COUNT):
			var left: float = float(cds[slot])
			if left <= 0.0:
				continue
			cds[slot] = maxf(left - delta, 0.0)
		_unit_cooldowns[unit_id] = cds
	for building_id_variant: Variant in _sun_flare_cd.keys():
		var building_id: int = int(building_id_variant)
		var left: float = float(_sun_flare_cd[building_id])
		if left <= 0.0:
			continue
		_sun_flare_cd[building_id] = maxf(left - delta, 0.0)


func _tick_buffs(delta: float) -> void:
	var ids: Array = _unit_buffs.keys()
	for unit_id_variant: Variant in ids:
		var unit_id: int = int(unit_id_variant)
		var unit: UnitController = _find_unit(unit_id)
		var buff: Dictionary = _buff_dict(unit_id)
		var changed: bool = false
		changed = _tick_buff_timer(buff, "root_left", delta) or changed
		changed = _tick_buff_timer(buff, "mist_left", delta) or changed
		changed = _tick_buff_timer(buff, "frenzy_left", delta) or changed
		changed = _tick_buff_timer(buff, "ascend_left", delta) or changed
		changed = _tick_buff_timer(buff, "shield_left", delta) or changed
		changed = _tick_buff_timer(buff, "dash_move_left", delta) or changed
		changed = _tick_buff_timer(buff, "scent_left", delta) or changed
		if unit != null:
			if float(buff.get("root_left", 0.0)) <= 0.0:
				_clear_flag(unit, BuffFlag.ROOTED)
			else:
				_set_flag(unit, BuffFlag.ROOTED)
				unit.command_stop()
			if float(buff.get("mist_left", 0.0)) <= 0.0:
				if (unit.buff_flags & BuffFlag.ETHEREAL_MIST) != 0:
					unit.grant_ambush_window()
				_clear_flag(unit, BuffFlag.ETHEREAL_MIST)
				buff.erase("mist_dr")
			if float(buff.get("frenzy_left", 0.0)) <= 0.0:
				_clear_flag(unit, BuffFlag.FRENZY)
				if buff.has("frenzy_base_lifesteal"):
					unit.lifesteal_percent = float(buff["frenzy_base_lifesteal"])
					buff.erase("frenzy_base_lifesteal")
				buff.erase("frenzy_as")
			if float(buff.get("ascend_left", 0.0)) <= 0.0 and buff.has("ascend_bonus_hp"):
				_clear_flag(unit, BuffFlag.ASCENDED)
				var bonus_hp: float = float(buff.get("ascend_bonus_hp", 0.0))
				unit.max_hp = maxf(unit.max_hp - bonus_hp, 1.0)
				unit.hp = minf(unit.hp, unit.max_hp)
				if buff.has("ascend_base_damage"):
					unit.attack_damage = float(buff["ascend_base_damage"])
				buff.erase("ascend_bonus_hp")
				buff.erase("ascend_base_damage")
				buff.erase("ascend_damage")
			if float(buff.get("shield_left", 0.0)) <= 0.0:
				_clear_flag(unit, BuffFlag.SHIELD)
				buff.erase("shield_hp")
			if unit.slow_left > 0.0:
				_set_flag(unit, BuffFlag.SLOWED)
			else:
				_clear_flag(unit, BuffFlag.SLOWED)
			if float(buff.get("scent_left", 0.0)) <= 0.0:
				_clear_flag(unit, BuffFlag.BLOOD_SCENT)
			else:
				_set_flag(unit, BuffFlag.BLOOD_SCENT)
		_unit_buffs[unit_id] = buff
		if buff.is_empty():
			_unit_buffs.erase(unit_id)


func _tick_building_timers(delta: float) -> void:
	_tick_dict_timers(_building_invuln, delta)
	_tick_dict_timers(_building_repair_boost, delta)


func _tick_reveal_zones(delta: float) -> void:
	var remaining: Array[Dictionary] = []
	for zone: Dictionary in _reveal_zones:
		zone["left"] = float(zone.get("left", 0.0)) - delta
		if float(zone["left"]) > 0.0:
			remaining.append(zone)
	_reveal_zones = remaining


func _tick_local_client_cds(delta: float) -> void:
	for slot: int in range(SLOT_COUNT):
		if local_cooldowns[slot] > 0.0:
			local_cooldowns[slot] = maxf(local_cooldowns[slot] - delta, 0.0)
	if local_sun_flare_cd > 0.0:
		local_sun_flare_cd = maxf(local_sun_flare_cd - delta, 0.0)
	for unit_id_variant: Variant in _local_unit_states.keys():
		var unit_id: int = int(unit_id_variant)
		var state: Dictionary = _local_unit_states[unit_id]
		var cds: Array = state.get("cooldowns", [])
		var changed: bool = false
		for slot: int in range(mini(cds.size(), SLOT_COUNT)):
			var left: float = float(cds[slot])
			if left <= 0.0:
				continue
			cds[slot] = maxf(left - delta, 0.0)
			changed = true
		if changed:
			state["cooldowns"] = cds
			_local_unit_states[unit_id] = state
			if unit_id == local_synced_unit_id:
				local_cooldowns = _to_float_array(cds, SLOT_COUNT)


func _tick_buff_timer(buff: Dictionary, key: String, delta: float) -> bool:
	if not buff.has(key):
		return false
	var left: float = float(buff[key])
	if left <= 0.0:
		buff.erase(key)
		return true
	left = maxf(left - delta, 0.0)
	if left <= 0.0:
		buff.erase(key)
	else:
		buff[key] = left
	return true


func _tick_dict_timers(store: Dictionary, delta: float) -> void:
	var ids: Array = store.keys()
	for id_variant: Variant in ids:
		var id: int = int(id_variant)
		var left: float = float(store.get(id, 0.0)) - delta
		if left <= 0.0:
			store.erase(id)
		else:
			store[id] = left


func _sync_owner_state(peer_id: int, unit: UnitController) -> void:
	var cds: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var ranks: Array[int] = [0, 0, 0, 0]
	var skill_points: int = 0
	var unit_id: int = -1
	if unit != null:
		unit_id = unit.unit_id
		cds = _to_float_array(_cooldown_array(unit.unit_id), SLOT_COUNT)
		_ensure_ranks(unit)
		ranks = unit.ability_ranks.duplicate()
		skill_points = unit.skill_points
	var sun_cd: float = 0.0
	for building_id_variant: Variant in _sun_flare_cd.keys():
		sun_cd = maxf(sun_cd, float(_sun_flare_cd[building_id_variant]))
	if not NetworkManager.has_active_peer():
		local_synced_unit_id = unit_id
		local_cooldowns = cds
		local_ability_ranks = ranks
		local_skill_points = skill_points
		local_sun_flare_cd = sun_cd
		ability_state_changed.emit()
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_owner_ability_state.rpc_id(peer_id, unit_id, cds, ranks, skill_points, sun_cd)


func _broadcast_vfx(
	style: String,
	from_pos: Vector3,
	to_pos: Vector3,
	radius: float,
	duration: float,
	always_team: int = -1
) -> void:
	if not NetworkManager.has_active_peer():
		var fog_local: FogOfWarManager = _fog_manager()
		if fog_local != null:
			fog_local.note_client_reveal(style, from_pos, to_pos, radius, duration)
		_spawn_ability_visual(style, from_pos, to_pos, radius, duration)
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog == null:
		rpc_spawn_ability_vfx.rpc(style, from_pos, to_pos, radius, duration)
		return
	if always_team >= 0:
		fog.send_rpc_to_team_or_seeing(to_pos, always_team, func(peer_id: int) -> void:
			rpc_spawn_ability_vfx.rpc_id(peer_id, style, from_pos, to_pos, radius, duration)
		)
		return
	fog.send_rpc_to_seeing_peers_at(from_pos, to_pos, func(peer_id: int) -> void:
		rpc_spawn_ability_vfx.rpc_id(peer_id, style, from_pos, to_pos, radius, duration)
	)


func _spawn_ability_visual(style: String, from_pos: Vector3, to_pos: Vector3, radius: float, duration: float) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var vfx_root: Node3D = world.get_node_or_null("VFX") as Node3D
	if vfx_root == null:
		return
	AudioDirector.play_world(AudioDirector.SFX_ABILITY_CAST, from_pos)
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match style:
		"blink", "dash", "shadow_strike":
			var sphere: SphereMesh = SphereMesh.new()
			sphere.radius = 0.45
			sphere.height = 0.9
			mesh_instance.mesh = sphere
			material.albedo_color = Color(0.55, 0.75, 1.0, 0.7)
			mesh_instance.position = from_pos + Vector3(0.0, 1.0, 0.0)
		"repair", "ward":
			var torus: TorusMesh = TorusMesh.new()
			torus.inner_radius = maxf(radius * 0.35, 0.4)
			torus.outer_radius = maxf(radius * 0.55, 0.7)
			mesh_instance.mesh = torus
			material.albedo_color = Color(0.95, 0.82, 0.25, 0.65)
			mesh_instance.position = to_pos + Vector3(0.0, 0.4, 0.0)
		"flare", "sun_flare":
			var disc: CylinderMesh = CylinderMesh.new()
			disc.top_radius = maxf(radius, 1.0)
			disc.bottom_radius = maxf(radius, 1.0)
			disc.height = 0.12
			mesh_instance.mesh = disc
			material.albedo_color = Color(1.0, 0.92, 0.45, 0.35)
			mesh_instance.position = to_pos + Vector3(0.0, 0.2, 0.0)
		"volley", "dark_bolt", "stake", "net":
			var bolt: SphereMesh = SphereMesh.new()
			bolt.radius = 0.22
			bolt.height = 0.44
			mesh_instance.mesh = bolt
			material.albedo_color = Color(0.85, 0.9, 1.0, 0.9) if style != "dark_bolt" else Color(0.45, 0.1, 0.55, 0.9)
			mesh_instance.position = from_pos + Vector3(0.0, 1.1, 0.0)
		"cleave":
			var ring: CylinderMesh = CylinderMesh.new()
			ring.top_radius = maxf(radius, 1.0)
			ring.bottom_radius = maxf(radius, 1.0)
			ring.height = 0.2
			mesh_instance.mesh = ring
			material.albedo_color = Color(0.75, 0.12, 0.18, 0.4)
			mesh_instance.position = from_pos + Vector3(0.0, 0.25, 0.0)
		"mist", "shield", "frenzy", "ascension", "scent":
			var aura: SphereMesh = SphereMesh.new()
			aura.radius = maxf(radius, 1.2)
			aura.height = maxf(radius, 1.2) * 2.0
			mesh_instance.mesh = aura
			if style == "mist":
				material.albedo_color = Color(0.7, 0.75, 0.85, 0.25)
			elif style == "shield":
				material.albedo_color = Color(0.35, 0.55, 0.95, 0.3)
			elif style == "ascension":
				material.albedo_color = Color(0.55, 0.08, 0.65, 0.35)
			elif style == "scent":
				material.albedo_color = Color(0.85, 0.2, 0.25, 0.28)
			else:
				material.albedo_color = Color(0.8, 0.1, 0.15, 0.3)
			mesh_instance.position = from_pos + Vector3(0.0, 1.0, 0.0)
		_:
			var fallback: SphereMesh = SphereMesh.new()
			fallback.radius = 0.4
			fallback.height = 0.8
			mesh_instance.mesh = fallback
			material.albedo_color = Color(1.0, 1.0, 1.0, 0.5)
			mesh_instance.position = from_pos
	mesh_instance.material_override = material
	vfx_root.add_child(mesh_instance)
	var tween: Tween = create_tween()
	if style == "volley" or style == "dark_bolt" or style == "stake" or style == "net":
		tween.tween_property(mesh_instance, "position", to_pos + Vector3(0.0, 1.0, 0.0), maxf(duration, 0.12))
	else:
		tween.tween_property(mesh_instance, "transparency", 1.0, maxf(minf(duration, 1.2), 0.2))
	tween.tween_callback(mesh_instance.queue_free)


func _add_reveal_zone(pos: Vector3, radius: float, team: int, duration: float, true_sight: bool) -> void:
	_reveal_zones.append({
		"position": pos,
		"radius": radius,
		"team": team,
		"left": duration,
		"true_sight": true_sight,
	})


func _ability_for_slot(unit: UnitController, slot: int) -> AbilityData:
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	if stats == null or slot < 0 or slot >= stats.ability_ids.size():
		return null
	return GameDatabase.get_ability(stats.ability_ids[slot])


func combat_manager_plague_building(unit: UnitController, building_id: int) -> void:
	if combat_manager == null or building_manager == null:
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		return
	combat_manager.apply_necro_plague_building(unit, building)


func _rank_of(unit: UnitController, slot: int) -> int:
	_ensure_ranks(unit)
	if slot < 0 or slot >= unit.ability_ranks.size():
		return 0
	return int(unit.ability_ranks[slot])


func _ensure_ranks(unit: UnitController) -> void:
	while unit.ability_ranks.size() < SLOT_COUNT:
		unit.ability_ranks.append(0)


func _cooldown_of(unit_id: int, slot: int) -> float:
	var cds: Array = _cooldown_array(unit_id)
	if slot < 0 or slot >= cds.size():
		return 0.0
	return float(cds[slot])


func _cooldown_array(unit_id: int) -> Array:
	if not _unit_cooldowns.has(unit_id):
		_unit_cooldowns[unit_id] = [0.0, 0.0, 0.0, 0.0]
	return _unit_cooldowns[unit_id]


func _buff_dict(unit_id: int) -> Dictionary:
	if not _unit_buffs.has(unit_id):
		_unit_buffs[unit_id] = {}
	return _unit_buffs[unit_id]


func _set_flag(unit: UnitController, flag: int) -> void:
	unit.buff_flags = unit.buff_flags | flag


func _clear_flag(unit: UnitController, flag: int) -> void:
	unit.buff_flags = unit.buff_flags & ~flag


func _find_unit(unit_id: int) -> UnitController:
	if combat_manager != null:
		return combat_manager.find_unit(unit_id)
	return null


func _fog_manager() -> FogOfWarManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager


func _nearest_human(from_pos: Vector3) -> UnitController:
	if combat_manager == null:
		return null
	var best: UnitController = null
	var best_distance: float = INF
	for unit: UnitController in combat_manager.living_units():
		if unit.role_id != "human":
			continue
		var distance: float = _xz_distance(from_pos, unit.global_position)
		if distance < best_distance:
			best_distance = distance
			best = unit
	return best


func _value_at(values: Array, rank: int) -> float:
	if values.is_empty():
		return 0.0
	var index: int = clampi(rank - 1, 0, values.size() - 1)
	return float(values[index])


func _direction_xz(from_pos: Vector3, to_pos: Vector3) -> Vector3:
	var direction: Vector3 = Vector3(to_pos.x - from_pos.x, 0.0, to_pos.z - from_pos.z)
	if direction.length() <= 0.001:
		return Vector3.ZERO
	return direction.normalized()


func _xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _point_near_segment(point: Vector3, a: Vector3, b: Vector3, thickness: float) -> bool:
	var ab: Vector2 = Vector2(b.x - a.x, b.z - a.z)
	var ap: Vector2 = Vector2(point.x - a.x, point.z - a.z)
	var length_sq: float = ab.length_squared()
	if length_sq <= 0.001:
		return ap.length() <= thickness
	var t: float = clampf(ap.dot(ab) / length_sq, 0.0, 1.0)
	var closest: Vector2 = Vector2(a.x, a.z) + ab * t
	return closest.distance_to(Vector2(point.x, point.z)) <= thickness


func _cells_on_segment(from_pos: Vector3, to_pos: Vector3) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if grid_manager == null:
		return cells
	var steps: int = maxi(int(_xz_distance(from_pos, to_pos) / 0.5), 1)
	for i: int in range(steps + 1):
		var t: float = float(i) / float(steps)
		var pos: Vector3 = from_pos.lerp(to_pos, t)
		var cell: Vector2i = grid_manager.world_to_cell(pos)
		if cells.is_empty() or cells[cells.size() - 1] != cell:
			cells.append(cell)
	return cells


func _is_local_unit(unit: UnitController) -> bool:
	if unit == null:
		return false
	if not NetworkManager.has_active_peer():
		return true
	return unit.owner_peer_id == multiplayer.get_unique_id()


func _to_float_array(source: Array, size: int) -> Array[float]:
	var result: Array[float] = []
	for i: int in range(size):
		if i < source.size():
			result.append(float(source[i]))
		else:
			result.append(0.0)
	return result


func _to_int_array(source: Array, size: int) -> Array[int]:
	var result: Array[int] = []
	for i: int in range(size):
		if i < source.size():
			result.append(int(source[i]))
		else:
			result.append(0)
	return result


func _reject(peer_id: int, reason: String) -> void:
	if not NetworkManager.has_active_peer():
		action_rejected.emit(reason)
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_action_rejected.rpc_id(peer_id, reason)


func _apply_local_progress_to_unit(unit_id: int) -> void:
	if unit_id < 0:
		return
	var unit: UnitController = _find_unit(unit_id)
	if unit == null:
		return
	unit.ability_ranks = local_ability_ranks.duplicate()
	unit.skill_points = local_skill_points


func _reset_local_state() -> void:
	local_cooldowns = [0.0, 0.0, 0.0, 0.0]
	local_ability_ranks = [0, 0, 0, 0]
	local_skill_points = 0
	local_sun_flare_cd = 0.0
	local_synced_unit_id = -1
	_local_unit_states.clear()
	ability_state_changed.emit()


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
