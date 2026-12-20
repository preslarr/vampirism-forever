class_name CombatManager
extends Node

const ARMOR_SCALE: float = 6.0
const DAMAGE_GOLD_CHUNK: float = 30.0
const SANCTUM_CENTER_WORLD: Vector3 = Vector3(96.0, 0.0, 96.0)
const SANCTUM_HEAL_RADIUS: float = 10.0
const ASSIST_RANGE: float = 20.0
const FAMILIAR_ANTI_FEED_SEC: float = 10.0
const ELDER_SANCTUM_REGEN: float = 60.0
const FAMILIAR_SANCTUM_REGEN: float = 50.0

var grid_manager: GridManager = null
var building_manager: BuildingManager = null
var economy_manager: EconomyManager = null
var ability_manager: AbilityManager = null

var _projectiles: Array[Dictionary] = []
var _familiar_bounty_ready_at: Dictionary = {}
var _unit_plagues: Dictionary = {}
var _building_plagues: Dictionary = {}
var _match_started: bool = false


func setup(grid: GridManager, buildings: BuildingManager, economy: EconomyManager) -> void:
	grid_manager = grid
	building_manager = buildings
	economy_manager = economy
	var world: Node = get_tree().current_scene
	if world != null:
		ability_manager = world.get_node_or_null("Systems/AbilityManager") as AbilityManager


func bind_ability_manager(abilities: AbilityManager) -> void:
	ability_manager = abilities


func begin_match() -> void:
	if not _is_authority():
		return
	_projectiles.clear()
	_familiar_bounty_ready_at.clear()
	_unit_plagues.clear()
	_building_plagues.clear()
	_match_started = true


func mitigate(raw_damage: float, armor: float) -> float:
	return maxf(1.0, raw_damage * (100.0 / (100.0 + ARMOR_SCALE * armor)))


func blood_moon_siege_mult(attacker: UnitController) -> float:
	var day_night: DayNightManager = _day_night_manager()
	if day_night == null:
		return 1.0
	return day_night.siege_multiplier_for(attacker)


func find_unit(unit_id: int) -> UnitController:
	var units_root: Node = _units_root()
	if units_root == null:
		return null
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.unit_id == unit_id and not unit.is_queued_for_deletion():
			return unit
	return null


func living_units() -> Array[UnitController]:
	var result: Array[UnitController] = []
	var units_root: Node = _units_root()
	if units_root == null:
		return result
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.is_alive and not unit.is_queued_for_deletion():
			result.append(unit)
	return result


func closest_enemy_in_range(
	from_pos: Vector3,
	attack_range: float,
	attacker_team: int,
	true_sight: bool = false
) -> UnitController:
	var best: UnitController = null
	var best_distance: float = INF
	var fog: FogOfWarManager = _fog_manager()
	for unit: UnitController in living_units():
		if unit.team == attacker_team:
			continue
		var distance: float = _xz_distance(from_pos, unit.global_position)
		if distance > attack_range:
			continue
		if unit.is_ethereal() and not true_sight:
			continue
		if fog != null and not unit.is_ethereal() and not fog.team_can_see_unit(attacker_team, unit):
			continue
		if fog != null and unit.is_ethereal() and true_sight and not fog.team_can_see_unit(attacker_team, unit):
			continue
		if distance < best_distance:
			best_distance = distance
			best = unit
	return best


func apply_unit_attack(attacker: UnitController, target: UnitController) -> void:
	if not _combat_allowed() or attacker == null or target == null:
		return
	if not attacker.is_alive or not target.is_alive:
		return
	if attacker.team == target.team:
		return
	var raw: float = attacker.attack_damage * _familiar_aura_damage_mult(attacker)
	raw = _apply_ambush_bonus(attacker, raw)
	if attacker.is_ranged:
		_queue_unit_projectile(attacker, target, raw)
		return
	apply_unit_damage(target, raw, attacker.owner_peer_id, attacker.unit_id, true, 0.0, 0.0)
	_broadcast_melee_hit(attacker, target.global_position)
	_apply_necro_plague_to_unit(attacker, target)
	if attacker.lifesteal_percent > 0.0:
		var healed: float = mitigate(raw, _effective_armor(target)) * attacker.lifesteal_percent
		attacker.hp = minf(attacker.max_hp, attacker.hp + healed)


func apply_building_attack(attacker: UnitController, building_id: int) -> void:
	if not _combat_allowed() or attacker == null or building_manager == null:
		return
	if not attacker.is_alive:
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null or building.team == attacker.team:
		return
	var raw: float = attacker.attack_damage * _familiar_aura_damage_mult(attacker)
	raw = _apply_ambush_bonus(attacker, raw)
	if attacker.team == GameManager.Team.VAMPIRE:
		raw *= attacker.siege_mult
	var siphon_bonus: float = 0.0
	if ability_manager != null and not attacker.is_ranged:
		siphon_bonus = ability_manager.consume_siphon_building_bonus(attacker)
		raw += siphon_bonus
	if attacker.is_ranged:
		_queue_building_projectile(attacker, building, raw)
		return
	_resolve_building_hit(attacker.owner_peer_id, attacker.unit_id, building_id, raw, true)
	_broadcast_melee_hit(attacker, building.footprint_center())
	_apply_necro_plague_to_building(attacker, building)
	if siphon_bonus > 0.0 and attacker.is_alive:
		attacker.hp = minf(attacker.max_hp, attacker.hp + siphon_bonus * 0.5)


func apply_tower_attack(building: BuildingEntity, target: UnitController) -> void:
	if not _combat_allowed() or building == null or target == null:
		return
	if building.constructing or not target.is_alive:
		return
	var data: BuildingData = GameDatabase.get_building(building.data_id)
	if data == null or data.attack_damage <= 0.0:
		return
	var from_pos: Vector3 = building.footprint_center()
	from_pos.y = data.mesh_height
	var to_pos: Vector3 = target.global_position
	var distance: float = _xz_distance(from_pos, to_pos)
	var speed: float = maxf(data.projectile_speed, 0.01)
	var duration: float = maxf(distance / speed, 0.05)
	_projectiles.append({
		"remaining": duration,
		"from": from_pos,
		"to": to_pos,
		"duration": duration,
		"raw_damage": data.attack_damage,
		"attacker_peer_id": building.owner_peer_id,
		"attacker_unit_id": -1,
		"target_kind": "unit",
		"target_id": target.unit_id,
		"is_melee": false,
		"slow_percent": data.slow_percent,
		"slow_duration": data.slow_duration,
		"style": "tower",
	})
	_broadcast_projectile(from_pos, to_pos, duration, "tower")


func apply_unit_damage(
	target: UnitController,
	raw_damage: float,
	attacker_peer_id: int,
	attacker_unit_id: int,
	_is_melee: bool,
	slow_percent: float,
	slow_duration: float
) -> float:
	if target == null or not target.is_alive:
		return 0.0
	if target.invuln_left > 0.0:
		return 0.0
	var adjusted_raw: float = raw_damage
	if ability_manager != null:
		adjusted_raw *= ability_manager.mist_damage_mult(target)
	var final_damage: float = mitigate(adjusted_raw, _effective_armor(target))
	if ability_manager != null:
		final_damage = ability_manager.absorb_shield_damage(target, final_damage)
	if final_damage <= 0.0:
		return 0.0
	target.hp = maxf(target.hp - final_damage, 0.0)
	target.last_attacker_peer_id = attacker_peer_id
	target.last_attacker_unit_id = attacker_unit_id
	if slow_percent > 0.0 and slow_duration > 0.0:
		target.apply_slow(slow_percent, slow_duration)
	if target.hp <= 0.0:
		GameManager.on_unit_killed(target, attacker_peer_id)
	return final_damage


func grant_xp(unit: UnitController, amount: float) -> void:
	if unit == null or amount <= 0.0:
		return
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	if stats == null or not stats.can_level:
		return
	unit.xp += amount
	while unit.level < 10:
		var needed: float = 100.0 * float(unit.level)
		if unit.xp < needed:
			break
		unit.xp -= needed
		unit.level += 1
		unit.max_hp += stats.hp_per_level
		unit.hp = minf(unit.max_hp, unit.hp + stats.hp_per_level)
		unit.attack_damage += stats.damage_per_level
		unit.skill_points += 1


func tick_unit_regen(unit: UnitController, delta: float) -> void:
	if unit == null or not unit.is_alive:
		return
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	if stats == null:
		return
	var regen: float = stats.hp_regen
	if unit.role_id == "elder_vampire" and _in_sanctum_heal_radius(unit.global_position):
		regen = ELDER_SANCTUM_REGEN
	elif unit.role_id == "familiar" and _in_sanctum_heal_radius(unit.global_position):
		regen = FAMILIAR_SANCTUM_REGEN
	unit.hp = minf(unit.max_hp, unit.hp + regen * delta)


func award_human_kill_bounty(victim: UnitController, killer_peer_id: int) -> void:
	if victim == null or economy_manager == null:
		return
	var killer_gold: int = 0
	var team_gold: int = 0
	if victim.role_id == "familiar":
		var now: float = Time.get_ticks_msec() / 1000.0
		var ready_at: float = float(_familiar_bounty_ready_at.get(victim.owner_peer_id, 0.0))
		if now < ready_at:
			return
		_familiar_bounty_ready_at[victim.owner_peer_id] = now + FAMILIAR_ANTI_FEED_SEC
		killer_gold = 40
		team_gold = 15
	elif victim.role_id == "elder_vampire":
		killer_gold = 150
		team_gold = 50
	else:
		return
	if _team_for_peer(killer_peer_id) == GameManager.Team.HUMAN:
		economy_manager.add_resources(killer_peer_id, 0, killer_gold)
	for peer_id: int in _human_peer_ids():
		if peer_id == killer_peer_id:
			continue
		economy_manager.add_resources(peer_id, 0, team_gold)


func award_vampire_kill_rewards(victim: UnitController, killer: UnitController, killer_peer_id: int) -> void:
	if victim == null or economy_manager == null:
		return
	if victim.role_id == "human":
		if killer != null and killer.team == GameManager.Team.VAMPIRE:
			economy_manager.add_resources(killer_peer_id, 0, 100)
			grant_xp(killer, 200.0)
		for unit: UnitController in living_units():
			if unit.team != GameManager.Team.VAMPIRE:
				continue
			if unit.owner_peer_id == killer_peer_id:
				continue
			if _xz_distance(unit.global_position, victim.global_position) > ASSIST_RANGE:
				continue
			economy_manager.add_resources(unit.owner_peer_id, 0, 30)
			grant_xp(unit, 75.0)
		return
	if victim.role_id == "slayer":
		if killer != null and killer.team == GameManager.Team.VAMPIRE:
			economy_manager.add_resources(killer_peer_id, 0, 60)
			grant_xp(killer, 120.0)


func _physics_process(delta: float) -> void:
	if not _is_authority() or not _match_started or not _combat_allowed():
		return
	_tick_projectiles(delta)
	_tick_plagues(delta)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_spawn_projectile_vfx(from_pos: Vector3, to_pos: Vector3, duration: float, style: String) -> void:
	_spawn_projectile_visual(from_pos, to_pos, duration, style)


func _resolve_building_hit(
	attacker_peer_id: int,
	attacker_unit_id: int,
	building_id: int,
	raw_damage: float,
	is_melee: bool
) -> void:
	if building_manager == null:
		return
	if ability_manager != null and ability_manager.is_building_invulnerable(building_id):
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null:
		return
	var data: BuildingData = GameDatabase.get_building(building.data_id)
	var armor: float = 0.0
	if data != null:
		armor = data.armor
	var attacker: UnitController = find_unit(attacker_unit_id)
	var adjusted_raw: float = raw_damage * blood_moon_siege_mult(attacker)
	var final_damage: float = mitigate(adjusted_raw, armor)
	var result: Dictionary = building_manager.server_apply_combat_damage(
		building_id,
		final_damage,
		attacker_peer_id,
		attacker != null and attacker.team == GameManager.Team.VAMPIRE
	)
	if bool(result.get("missing", false)):
		return
	if attacker != null and attacker.team == GameManager.Team.VAMPIRE:
		_award_building_farm(attacker, building_id, final_damage, data)
		if bool(result.get("destroyed", false)):
			_award_building_kill(attacker, data)
	if is_melee and data != null and data.thorns_damage > 0.0 and attacker != null and attacker.is_alive:
		apply_unit_damage(
			attacker,
			data.thorns_damage,
			building.owner_peer_id,
			-1,
			false,
			0.0,
			0.0
		)


func _award_building_farm(attacker: UnitController, building_id: int, final_damage: float, data: BuildingData) -> void:
	if economy_manager == null or building_manager == null or data == null:
		return
	var farm: Dictionary = building_manager.consume_farm_chunks(building_id, final_damage, data.vampire_gold_cap)
	var gold_gain: int = int(farm.get("gold", 0))
	var xp_gain: float = float(farm.get("xp", 0.0))
	if gold_gain > 0:
		economy_manager.add_resources(attacker.owner_peer_id, 0, gold_gain)
	if xp_gain > 0.0:
		grant_xp(attacker, xp_gain)


func _award_building_kill(attacker: UnitController, data: BuildingData) -> void:
	if data == null or economy_manager == null:
		return
	economy_manager.add_resources(attacker.owner_peer_id, 0, data.vampire_kill_gold)
	grant_xp(attacker, 1.5 * float(data.vampire_kill_gold))
	GameManager.note_building_destroyed(attacker.owner_peer_id)


func _queue_unit_projectile(attacker: UnitController, target: UnitController, raw_damage: float) -> void:
	var from_pos: Vector3 = attacker.global_position
	var to_pos: Vector3 = target.global_position
	var distance: float = maxf(_xz_distance(from_pos, to_pos), 0.01)
	var speed: float = maxf(attacker.projectile_speed, 0.01)
	var duration: float = maxf(distance / speed, 0.05)
	_projectiles.append({
		"remaining": duration,
		"from": from_pos,
		"to": to_pos,
		"duration": duration,
		"raw_damage": raw_damage,
		"attacker_peer_id": attacker.owner_peer_id,
		"attacker_unit_id": attacker.unit_id,
		"target_kind": "unit",
		"target_id": target.unit_id,
		"is_melee": false,
		"slow_percent": 0.0,
		"slow_duration": 0.0,
		"style": "bolt",
	})
	_broadcast_projectile(from_pos, to_pos, duration, "bolt")


func _queue_building_projectile(attacker: UnitController, building: BuildingEntity, raw_damage: float) -> void:
	var from_pos: Vector3 = attacker.global_position
	var to_pos: Vector3 = building.footprint_center()
	to_pos.y = 1.2
	var distance: float = maxf(building.distance_to_unit(attacker.global_position), 0.01)
	var speed: float = maxf(attacker.projectile_speed, 0.01)
	var duration: float = maxf(distance / speed, 0.05)
	_projectiles.append({
		"remaining": duration,
		"from": from_pos,
		"to": to_pos,
		"duration": duration,
		"raw_damage": raw_damage,
		"attacker_peer_id": attacker.owner_peer_id,
		"attacker_unit_id": attacker.unit_id,
		"target_kind": "building",
		"target_id": building.building_id,
		"is_melee": false,
		"slow_percent": 0.0,
		"slow_duration": 0.0,
		"style": "bolt",
	})
	_broadcast_projectile(from_pos, to_pos, duration, "bolt")


func _tick_projectiles(delta: float) -> void:
	var remaining_shots: Array[Dictionary] = []
	for shot: Dictionary in _projectiles:
		shot["remaining"] = float(shot["remaining"]) - delta
		if float(shot["remaining"]) > 0.0:
			remaining_shots.append(shot)
			continue
		_resolve_projectile(shot)
	_projectiles = remaining_shots


func _resolve_projectile(shot: Dictionary) -> void:
	var target_kind: String = str(shot.get("target_kind", "unit"))
	var attacker_unit_id: int = int(shot.get("attacker_unit_id", -1))
	var attacker_peer_id: int = int(shot.get("attacker_peer_id", 0))
	var raw_damage: float = float(shot.get("raw_damage", 0.0))
	if target_kind == "building":
		_resolve_building_hit(
			attacker_peer_id,
			attacker_unit_id,
			int(shot.get("target_id", -1)),
			raw_damage,
			false
		)
		return
	var target: UnitController = find_unit(int(shot.get("target_id", -1)))
	if target == null or not target.is_alive:
		return
	apply_unit_damage(
		target,
		raw_damage,
		attacker_peer_id,
		attacker_unit_id,
		false,
		float(shot.get("slow_percent", 0.0)),
		float(shot.get("slow_duration", 0.0))
	)
	var attacker: UnitController = find_unit(attacker_unit_id)
	if attacker != null and attacker.is_alive and attacker.lifesteal_percent > 0.0:
		var healed: float = mitigate(raw_damage, target.armor) * attacker.lifesteal_percent
		attacker.hp = minf(attacker.max_hp, attacker.hp + healed)


func _broadcast_projectile(from_pos: Vector3, to_pos: Vector3, duration: float, style: String) -> void:
	if not NetworkManager.has_active_peer():
		_spawn_projectile_visual(from_pos, to_pos, duration, style)
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog == null:
		rpc_spawn_projectile_vfx.rpc(from_pos, to_pos, duration, style)
		return
	fog.send_rpc_to_seeing_peers_at(from_pos, to_pos, func(peer_id: int) -> void:
		rpc_spawn_projectile_vfx.rpc_id(peer_id, from_pos, to_pos, duration, style)
	)


func _spawn_projectile_visual(from_pos: Vector3, to_pos: Vector3, duration: float, style: String) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var vfx_root: Node3D = world.get_node_or_null("VFX") as Node3D
	if vfx_root == null:
		return
	var bolt: MeshInstance3D = MeshInstance3D.new()
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 0.16
	mesh.height = 0.32
	bolt.mesh = mesh
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if style == "tower":
		material.albedo_color = Color(0.95, 0.86, 0.35)
	else:
		material.albedo_color = Color(0.75, 0.82, 1.0)
	bolt.material_override = material
	bolt.position = from_pos
	vfx_root.add_child(bolt)
	if style == "tower":
		AudioDirector.play_world(AudioDirector.SFX_TOWER_SHOT, from_pos)
	else:
		AudioDirector.play_world(AudioDirector.SFX_MELEE_HIT, from_pos)
	var tween: Tween = create_tween()
	tween.tween_property(bolt, "position", to_pos, maxf(duration, 0.05))
	tween.tween_callback(bolt.queue_free)


func _in_sanctum_heal_radius(world_pos: Vector3) -> bool:
	return _xz_distance(world_pos, SANCTUM_CENTER_WORLD) <= SANCTUM_HEAL_RADIUS


func _xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _units_root() -> Node:
	var node: Node = self
	while node != null:
		if node.get_node_or_null("Units") != null and node.get_node_or_null("Systems") != null:
			return node.get_node_or_null("Units")
		node = node.get_parent()
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Units")


func _fog_manager() -> FogOfWarManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager


func _human_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in GameManager.players.keys():
		var peer_id: int = int(key)
		if _team_for_peer(peer_id) == GameManager.Team.HUMAN:
			ids.append(peer_id)
	if ids.is_empty() and not NetworkManager.has_active_peer():
		ids.append(1)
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


func _combat_allowed() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return (
		GameManager.match_state == GameManager.MatchState.HEADSTART
		or GameManager.match_state == GameManager.MatchState.HUNT
	)


func apply_necro_plague_unit(attacker: UnitController, target: UnitController) -> void:
	_apply_necro_plague_to_unit(attacker, target)


func apply_necro_plague_building(attacker: UnitController, building: BuildingEntity) -> void:
	_apply_necro_plague_to_building(attacker, building)


func _apply_ambush_bonus(attacker: UnitController, raw: float) -> float:
	if attacker == null or not attacker.has_ambush():
		return raw
	var spec: Dictionary = VampireSubclasses.spec_for(attacker.vampire_subclass)
	var bonus: float = float(spec.get("ambush_bonus", 0.0))
	attacker.consume_ambush()
	if bonus <= 0.0:
		return raw
	return raw * (1.0 + bonus)


func _apply_necro_plague_to_unit(attacker: UnitController, target: UnitController) -> void:
	if attacker == null or target == null or not target.is_alive:
		return
	if attacker.role_id != "elder_vampire":
		return
	if VampireSubclasses.normalize(attacker.vampire_subclass) != VampireSubclasses.NECRO_ALCHEMIST:
		return
	var spec: Dictionary = VampireSubclasses.spec_for(attacker.vampire_subclass)
	_unit_plagues[target.unit_id] = {
		"dps": float(spec.get("plague_dps", 0.0)),
		"left": VampireSubclasses.PLAGUE_DURATION_SEC,
		"accum": 0.0,
		"attacker_peer_id": attacker.owner_peer_id,
		"attacker_unit_id": attacker.unit_id,
	}


func _apply_necro_plague_to_building(attacker: UnitController, building: BuildingEntity) -> void:
	if attacker == null or building == null:
		return
	if attacker.role_id != "elder_vampire":
		return
	if VampireSubclasses.normalize(attacker.vampire_subclass) != VampireSubclasses.NECRO_ALCHEMIST:
		return
	var spec: Dictionary = VampireSubclasses.spec_for(attacker.vampire_subclass)
	_building_plagues[building.building_id] = {
		"dps": float(spec.get("plague_dps", 0.0)) * 0.7,
		"left": VampireSubclasses.PLAGUE_DURATION_SEC,
		"accum": 0.0,
		"attacker_peer_id": attacker.owner_peer_id,
		"attacker_unit_id": attacker.unit_id,
	}


func _tick_plagues(delta: float) -> void:
	var unit_ids: Array = _unit_plagues.keys()
	for unit_id_variant: Variant in unit_ids:
		var unit_id: int = int(unit_id_variant)
		if not _unit_plagues.has(unit_id):
			continue
		var plague: Dictionary = _unit_plagues[unit_id]
		plague["left"] = float(plague.get("left", 0.0)) - delta
		plague["accum"] = float(plague.get("accum", 0.0)) + delta
		_unit_plagues[unit_id] = plague
		var target: UnitController = find_unit(unit_id)
		if target != null and target.is_alive and float(plague.get("accum", 0.0)) >= 0.5:
			apply_unit_damage(
				target,
				float(plague.get("dps", 0.0)) * float(plague.get("accum", 0.0)),
				int(plague.get("attacker_peer_id", 0)),
				int(plague.get("attacker_unit_id", -1)),
				false,
				0.0,
				0.0
			)
			plague["accum"] = 0.0
			_unit_plagues[unit_id] = plague
		if float(plague.get("left", 0.0)) <= 0.0 or target == null or not target.is_alive:
			_unit_plagues.erase(unit_id)
	var building_ids: Array = _building_plagues.keys()
	for building_id_variant: Variant in building_ids:
		var building_id: int = int(building_id_variant)
		if not _building_plagues.has(building_id):
			continue
		var plague: Dictionary = _building_plagues[building_id]
		plague["left"] = float(plague.get("left", 0.0)) - delta
		plague["accum"] = float(plague.get("accum", 0.0)) + delta
		_building_plagues[building_id] = plague
		if float(plague.get("accum", 0.0)) >= 0.5:
			_resolve_building_hit(
				int(plague.get("attacker_peer_id", 0)),
				int(plague.get("attacker_unit_id", -1)),
				building_id,
				float(plague.get("dps", 0.0)) * float(plague.get("accum", 0.0)),
				false
			)
			plague["accum"] = 0.0
			_building_plagues[building_id] = plague
		if float(plague.get("left", 0.0)) <= 0.0:
			_building_plagues.erase(building_id)


func _familiar_aura_damage_mult(attacker: UnitController) -> float:
	if attacker == null or attacker.role_id != "familiar":
		return 1.0
	var aura: Dictionary = _nearby_necro_aura(attacker)
	return float(aura.get("familiar_damage_mult", 1.0))


func _effective_armor(target: UnitController) -> float:
	if target == null:
		return 0.0
	var armor: float = target.armor
	if target.role_id == "familiar":
		var aura: Dictionary = _nearby_necro_aura(target)
		armor += float(aura.get("familiar_armor_bonus", 0.0))
	return armor


func _nearby_necro_aura(unit: UnitController) -> Dictionary:
	var fallback: Dictionary = {"familiar_damage_mult": 1.0, "familiar_armor_bonus": 0.0}
	if unit == null:
		return fallback
	for other: UnitController in living_units():
		if other.role_id != "elder_vampire":
			continue
		if VampireSubclasses.normalize(other.vampire_subclass) != VampireSubclasses.NECRO_ALCHEMIST:
			continue
		if _xz_distance(unit.global_position, other.global_position) > VampireSubclasses.FAMILIAR_AURA_RADIUS:
			continue
		return VampireSubclasses.spec_for(other.vampire_subclass)
	return fallback


func _broadcast_melee_hit(attacker: UnitController, world_pos: Vector3) -> void:
	AudioDirector.broadcast_world(AudioDirector.SFX_MELEE_HIT, world_pos)
	if attacker == null or attacker.role_id != "elder_vampire":
		return
	var spec: Dictionary = VampireSubclasses.spec_for(attacker.vampire_subclass)
	var pitch: float = float(spec.get("spawn_pitch", 1.0))
	if absf(pitch - 1.0) < 0.05:
		return
	AudioDirector.broadcast_world(str(spec.get("spawn_sfx", AudioDirector.SFX_MELEE_HIT)), world_pos)


func _day_night_manager() -> DayNightManager:
	var world: Node = get_tree().current_scene
	if world == null or world.get_node_or_null("Systems/DayNightManager") == null:
		var parent_world: Node = get_parent().get_parent() if get_parent() != null else null
		world = parent_world
	if world == null:
		return null
	return world.get_node_or_null("Systems/DayNightManager") as DayNightManager


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return multiplayer.is_server()
