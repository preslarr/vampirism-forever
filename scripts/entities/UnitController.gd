class_name UnitController
extends CharacterBody3D

enum MoveState { IDLE, MOVING, REPAIRING, ATTACKING_BUILDING, ATTACKING_UNIT, HARVESTING }
enum CommandKind { NONE, MOVE, REPAIR, ATTACK_BUILDING, ATTACK_UNIT, HARVEST }
enum AnimState { IDLE = 0, RUN = 1, ATTACK = 2, CHOP = 3, CAST = 4, DIE = 5 }

const ARRIVE_DISTANCE: float = 0.18
const SEPARATION_RADIUS_PAD: float = 0.05
const INTERP_SPEED: float = 14.0
const SNAP_DISTANCE: float = 8.0
const CHASE_REPATH_SEC: float = 0.25

@export var role_id: String = "human"
@export var owner_peer_id: int = 1
@export var unit_id: int = 1
@export var vampire_subclass: String = "blood_lord"

var is_alive: bool = true
var collision_radius: float = 0.6
var move_speed: float = 6.2
var move_state: MoveState = MoveState.IDLE
var grid_manager: GridManager = null
var pathfinding: PathfindingManager = null
var building_manager: BuildingManager = null
var economy_manager: EconomyManager = null
var combat_manager: CombatManager = null
var ability_manager: AbilityManager = null
var attack_range: float = 2.0
var attack_damage: float = 10.0
var attack_cooldown: float = 1.2
var is_ranged: bool = false
var projectile_speed: float = 30.0
var armor: float = 0.0
var siege_mult: float = 1.0
var lifesteal_percent: float = 0.0
var vision_radius: float = 14.0
var ambush_left: float = 0.0
var team: int = 0
var hp: float = 150.0
var max_hp: float = 150.0
var level: int = 1
var xp: float = 0.0
var skill_points: int = 0
var ability_ranks: Array[int] = [0, 0, 0, 0]
var anim_state: int = 0
var buff_flags: int = 0
var net_pos: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var invuln_left: float = 0.0
var slow_left: float = 0.0
var slow_percent: float = 0.0
var last_attacker_peer_id: int = -1
var last_attacker_unit_id: int = -1
var spawn_snapshot: Dictionary = {}

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _visual_root: Node3D = null
var _stats: UnitStatsData = null
var _synchronizer: MultiplayerSynchronizer = null
var _command_kind: CommandKind = CommandKind.NONE
var _command_target: Vector3 = Vector3.ZERO
var _target_building_id: int = -1
var _target_unit_id: int = -1
var _harvest_cell: Vector2i = Vector2i(-1, -1)
var _pending_building_action: MoveState = MoveState.IDLE
var _attack_cd_left: float = 0.0
var _chase_repath_left: float = 0.0
var _anim_player: AnimationPlayer = null
var _cast_anim_left: float = 0.0


func _enter_tree() -> void:
	set_multiplayer_authority(1)
	_configure_synchronizer()


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	if unit_id <= 0:
		unit_id = owner_peer_id
	_apply_base_stats()
	if not spawn_snapshot.is_empty():
		apply_saved_progress(spawn_snapshot)
	collision_layer = 2 if role_id == "human" or role_id == "slayer" else 4
	collision_mask = 1 | 8 | 16 | 32
	net_pos = global_position
	net_yaw = rotation.y
	_build_body()
	net_pos = global_position
	net_yaw = rotation.y
	_configure_synchronizer()
	_apply_spawn_fog_visibility()
	if _is_network_client():
		set_physics_process(false)


func bind_world(grid: GridManager, pathfinder: PathfindingManager) -> void:
	grid_manager = grid
	pathfinding = pathfinder
	var world: Node = _world_node()
	if world != null:
		building_manager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
		economy_manager = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
		combat_manager = world.get_node_or_null("Systems/CombatManager") as CombatManager
		ability_manager = world.get_node_or_null("Systems/AbilityManager") as AbilityManager
	if grid_manager != null and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)


func publish_net_state() -> void:
	_publish_net_state()


func apply_saved_progress(snapshot: Dictionary) -> void:
	level = int(snapshot.get("level", level))
	xp = float(snapshot.get("xp", xp))
	skill_points = int(snapshot.get("skill_points", skill_points))
	max_hp = float(snapshot.get("max_hp", max_hp))
	hp = max_hp
	attack_damage = float(snapshot.get("attack_damage", attack_damage))
	armor = float(snapshot.get("armor", armor))
	move_speed = float(snapshot.get("move_speed", move_speed))
	siege_mult = float(snapshot.get("siege_mult", siege_mult))
	var ranks_variant: Variant = snapshot.get("ability_ranks", ability_ranks)
	if ranks_variant is Array:
		ability_ranks = []
		for rank_variant: Variant in ranks_variant:
			ability_ranks.append(int(rank_variant))
		while ability_ranks.size() < 4:
			ability_ranks.append(0)


func progress_snapshot() -> Dictionary:
	return {
		"level": level,
		"xp": xp,
		"skill_points": skill_points,
		"max_hp": max_hp,
		"attack_damage": attack_damage,
		"armor": armor,
		"move_speed": move_speed,
		"siege_mult": siege_mult,
		"ability_ranks": ability_ranks.duplicate(),
	}


func apply_slow(percent: float, duration: float) -> void:
	slow_percent = maxf(slow_percent, percent)
	slow_left = maxf(slow_left, duration)


func grant_ambush_window(duration: float = VampireSubclasses.AMBUSH_WINDOW_SEC) -> void:
	if role_id != "elder_vampire":
		return
	if VampireSubclasses.normalize(vampire_subclass) != VampireSubclasses.SHADOW_STALKER:
		return
	ambush_left = maxf(ambush_left, duration)


func has_ambush() -> bool:
	return ambush_left > 0.0


func consume_ambush() -> bool:
	if ambush_left <= 0.0:
		return false
	ambush_left = 0.0
	return true


func _play_subclass_spawn_audio() -> void:
	var spec: Dictionary = VampireSubclasses.spec_for(vampire_subclass)
	var sfx_id: String = str(spec.get("spawn_sfx", AudioDirector.SFX_ABILITY_CAST))
	var pitch: float = float(spec.get("spawn_pitch", 1.0))
	AudioDirector.play_world_pitched(sfx_id, global_position, pitch)


func effective_move_speed() -> float:
	var speed: float = move_speed
	if ability_manager != null:
		speed *= ability_manager.move_speed_mult(self)
	if slow_left > 0.0:
		speed *= maxf(1.0 - slow_percent, 0.05)
	return maxf(speed, 0.05)


func effective_attack_cooldown() -> float:
	var mult: float = 1.0
	if ability_manager != null:
		mult = ability_manager.attack_speed_mult(self)
	return maxf(attack_cooldown / maxf(mult, 0.05), 0.05)


func is_ethereal() -> bool:
	return ability_manager != null and ability_manager.is_ethereal(self)


func is_rooted() -> bool:
	return ability_manager != null and ability_manager.is_rooted(self)


func _world_node() -> Node:
	var parent_node: Node = get_parent()
	if parent_node != null and parent_node.get_parent() != null:
		var world: Node = parent_node.get_parent()
		if world.get_node_or_null("Systems/BuildingManager") != null:
			return world
	return get_tree().current_scene


func is_locally_owned() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return owner_peer_id == multiplayer.get_unique_id()


func synchronizer() -> MultiplayerSynchronizer:
	return _synchronizer


func chase_target_id() -> int:
	return _target_unit_id


func is_fog_visible() -> bool:
	if _visual_root == null:
		return team == GameManager.local_team
	return _visual_root.visible


func notify_cast() -> void:
	_cast_anim_left = 0.55
	anim_state = AnimState.CAST


func animation_player() -> AnimationPlayer:
	return _anim_player


func apply_fog_visibility(is_visible: bool) -> void:
	var was_visible: bool = is_fog_visible()
	if _visual_root != null:
		_visual_root.visible = is_visible
	if is_visible:
		collision_layer = 2 if role_id == "human" or role_id == "slayer" else 4
		if not was_visible:
			global_position = net_pos
			rotation.y = net_yaw
	else:
		collision_layer = 0


func drop_hidden_chase(last_known: Vector3) -> void:
	_target_unit_id = -1
	_pending_building_action = MoveState.IDLE
	_command_kind = CommandKind.MOVE
	_command_target = last_known
	_follow_path_to(last_known)


@rpc("authority", "call_local", "reliable")
func rpc_set_fog_visibility(is_visible: bool) -> void:
	apply_fog_visibility(is_visible)


func command_move(target_pos: Vector3) -> void:
	if not is_alive or pathfinding == null:
		return
	if is_rooted():
		return
	_command_kind = CommandKind.MOVE
	_command_target = target_pos
	_target_building_id = -1
	_target_unit_id = -1
	_harvest_cell = Vector2i(-1, -1)
	_pending_building_action = MoveState.IDLE
	if economy_manager != null:
		economy_manager.clear_harvest(self)
	_follow_path_to(target_pos)


func command_harvest(tree_cell: Vector2i) -> void:
	if not is_alive or role_id != "human" or grid_manager == null or pathfinding == null:
		return
	if grid_manager.get_cell(tree_cell) != GridManager.CellType.TREE:
		return
	_command_kind = CommandKind.HARVEST
	_target_building_id = -1
	_target_unit_id = -1
	_harvest_cell = tree_cell
	_command_target = grid_manager.cell_to_world(tree_cell)
	_pending_building_action = MoveState.HARVESTING
	if _distance_to_tree(tree_cell) <= EconomyManager.HARVEST_RANGE:
		move_state = MoveState.HARVESTING
		_waypoints = PackedVector3Array()
		return
	_follow_path_to(_command_target)


func command_repair(building_id: int) -> void:
	if not is_alive or role_id != "human" or building_manager == null:
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null or building.team != team or not building.is_damaged():
		return
	_command_kind = CommandKind.REPAIR
	_target_building_id = building_id
	_target_unit_id = -1
	_harvest_cell = Vector2i(-1, -1)
	_command_target = building.footprint_center()
	_pending_building_action = MoveState.REPAIRING
	if economy_manager != null:
		economy_manager.clear_harvest(self)
	if building.distance_to_unit(global_position) <= BuildingManager.REPAIR_RANGE:
		move_state = MoveState.REPAIRING
		_waypoints = PackedVector3Array()
		return
	_follow_path_to(_command_target)


func command_attack_building(building_id: int) -> void:
	if not is_alive or building_manager == null:
		return
	if is_ethereal() or is_rooted():
		return
	var building: BuildingEntity = building_manager.get_building(building_id)
	if building == null or building.team == team:
		return
	_command_kind = CommandKind.ATTACK_BUILDING
	_target_building_id = building_id
	_target_unit_id = -1
	_harvest_cell = Vector2i(-1, -1)
	_command_target = building.footprint_center()
	_pending_building_action = MoveState.ATTACKING_BUILDING
	if economy_manager != null:
		economy_manager.clear_harvest(self)
	if building.distance_to_unit(global_position) <= attack_range:
		move_state = MoveState.ATTACKING_BUILDING
		_waypoints = PackedVector3Array()
		return
	_follow_path_to(_command_target)


func command_attack_unit(target_unit_id: int) -> void:
	if not is_alive or combat_manager == null:
		return
	if is_ethereal() or is_rooted():
		return
	var target: UnitController = combat_manager.find_unit(target_unit_id)
	if target == null or not target.is_alive or target.team == team:
		return
	_command_kind = CommandKind.ATTACK_UNIT
	_target_unit_id = target_unit_id
	_target_building_id = -1
	_harvest_cell = Vector2i(-1, -1)
	_command_target = target.global_position
	_pending_building_action = MoveState.ATTACKING_UNIT
	if economy_manager != null:
		economy_manager.clear_harvest(self)
	if _in_unit_attack_range(target):
		move_state = MoveState.ATTACKING_UNIT
		_waypoints = PackedVector3Array()
		return
	_follow_path_to(_command_target)


func command_stop() -> void:
	_command_kind = CommandKind.NONE
	_target_building_id = -1
	_target_unit_id = -1
	_harvest_cell = Vector2i(-1, -1)
	_pending_building_action = MoveState.IDLE
	if economy_manager != null:
		economy_manager.clear_harvest(self)
	_waypoints = PackedVector3Array()
	_waypoint_index = 0
	move_state = MoveState.IDLE
	velocity = Vector3.ZERO


func notify_grid_cell_changed(cell: Vector2i) -> void:
	_on_grid_changed(cell)


@rpc("any_peer", "call_local", "reliable")
func rpc_cmd_move(target_pos: Vector3, attack_move: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != owner_peer_id:
		return
	if not is_alive:
		return
	if multiplayer.multiplayer_peer != null:
		var state: int = GameManager.match_state
		if state != GameManager.MatchState.HEADSTART and state != GameManager.MatchState.HUNT:
			return
	var _ignored_attack_move: bool = attack_move
	command_move(target_pos)


@rpc("any_peer", "call_local", "reliable")
func rpc_cmd_attack_unit(target_unit_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != owner_peer_id:
		return
	if not is_alive:
		return
	if not _match_allows_commands():
		return
	if combat_manager == null:
		return
	var target: UnitController = combat_manager.find_unit(target_unit_id)
	if target == null or not target.is_alive or target.team == team:
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog != null and not fog.team_can_see_unit(team, target):
		return
	command_attack_unit(target_unit_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_cmd_repair_building(building_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != owner_peer_id:
		return
	if not is_alive:
		return
	if not _match_allows_commands():
		return
	command_repair(building_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_cmd_attack_building(building_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != owner_peer_id:
		return
	if not is_alive:
		return
	if not _match_allows_commands():
		return
	command_attack_building(building_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_cmd_harvest_tree(tree_cell: Vector2i) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != owner_peer_id:
		return
	if not is_alive:
		return
	if role_id != "human":
		return
	if grid_manager == null or grid_manager.get_cell(tree_cell) != GridManager.CellType.TREE:
		return
	if not _match_allows_commands():
		return
	command_harvest(tree_cell)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_tick_status(delta)
	_refresh_anim_state(delta)
	if combat_manager != null:
		combat_manager.tick_unit_regen(self, delta)
	if not is_alive:
		velocity = Vector3.ZERO
		_publish_net_state()
		return
	if is_rooted():
		velocity = Vector3.ZERO
		_publish_net_state()
		return
	if move_state == MoveState.REPAIRING:
		_tick_repair(delta)
		_apply_separation(delta)
		_clamp_to_walkable()
		_publish_net_state()
		return
	if move_state == MoveState.ATTACKING_BUILDING:
		_tick_attack_building(delta)
		_apply_separation(delta)
		_clamp_to_walkable()
		_publish_net_state()
		return
	if move_state == MoveState.ATTACKING_UNIT:
		_tick_attack_unit(delta)
		_apply_separation(delta)
		_clamp_to_walkable()
		_publish_net_state()
		return
	if move_state == MoveState.HARVESTING:
		_tick_harvest(delta)
		_apply_separation(delta)
		_clamp_to_walkable()
		_publish_net_state()
		return
	if move_state != MoveState.MOVING or _waypoints.is_empty():
		if _pending_building_action != MoveState.IDLE:
			_try_begin_pending_building_action()
			if (
				move_state != MoveState.REPAIRING
				and move_state != MoveState.ATTACKING_BUILDING
				and move_state != MoveState.ATTACKING_UNIT
				and move_state != MoveState.HARVESTING
				and move_state != MoveState.MOVING
			):
				_follow_path_to(_command_target)
		velocity = Vector3.ZERO
		_apply_separation(delta)
		_clamp_to_walkable()
		_publish_net_state()
		return

	var target: Vector3 = _waypoints[_waypoint_index]
	var to_target: Vector3 = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	if to_target.length() <= ARRIVE_DISTANCE:
		_waypoint_index += 1
		if _waypoint_index >= _waypoints.size():
			velocity = Vector3.ZERO
			_try_begin_pending_building_action()
			if move_state == MoveState.MOVING:
				move_state = MoveState.IDLE
			_clamp_to_walkable()
			_publish_net_state()
			return
		target = _waypoints[_waypoint_index]
		to_target = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)

	var direction: Vector3 = to_target.normalized()
	var speed: float = effective_move_speed()
	velocity = direction * speed
	velocity += _separation_vector()
	velocity.y = 0.0
	if velocity.length() > speed:
		velocity = velocity.normalized() * speed
	var previous: Vector3 = global_position
	move_and_slide()
	global_position.y = collision_radius + 0.7
	if grid_manager != null and not grid_manager.is_walkable(grid_manager.world_to_cell(global_position)):
		global_position = previous
		velocity = Vector3.ZERO
	_face_direction(direction)
	_publish_net_state()


func _process(delta: float) -> void:
	if _cast_anim_left > 0.0 and _is_network_client():
		_cast_anim_left = maxf(_cast_anim_left - delta, 0.0)
	ArtLibrary.play_unit_animation(_anim_player, anim_state)
	if not _is_network_client():
		return
	var weight: float = 1.0 - exp(-INTERP_SPEED * delta)
	if global_position.distance_to(net_pos) > SNAP_DISTANCE:
		global_position = net_pos
		rotation.y = net_yaw
	else:
		global_position = global_position.lerp(net_pos, weight)
		rotation.y = lerp_angle(rotation.y, net_yaw, weight)
	if _visual_root != null:
		_visual_root.position = _visual_root.position.lerp(Vector3.ZERO, weight)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, 0.0, weight)


func _apply_base_stats() -> void:
	_stats = GameDatabase.get_unit(role_id)
	if _stats == null:
		return
	move_speed = _stats.move_speed
	collision_radius = _stats.collision_radius
	team = _stats.team
	max_hp = _stats.max_hp
	hp = max_hp
	attack_range = _stats.attack_range
	attack_damage = _stats.attack_damage
	attack_cooldown = _stats.attack_cooldown
	is_ranged = _stats.is_ranged
	projectile_speed = _stats.projectile_speed
	armor = _stats.armor
	vision_radius = _stats.vision_radius
	if role_id == "elder_vampire":
		VampireSubclasses.apply_to_unit(self)
	if _stats.can_level:
		ability_ranks = [1, 0, 0, 0]
		skill_points = 0
	else:
		# Human / Slayer kits unlock all four abilities immediately.
		ability_ranks = [1, 1, 1, 1]
		skill_points = 0


func _configure_synchronizer() -> void:
	_synchronizer = get_node_or_null("MultiplayerSynchronizer") as MultiplayerSynchronizer
	if _synchronizer == null:
		_synchronizer = MultiplayerSynchronizer.new()
		_synchronizer.name = "MultiplayerSynchronizer"
		add_child(_synchronizer)
	_synchronizer.root_path = NodePath("..")
	_synchronizer.replication_interval = 0.05
	_synchronizer.public_visibility = false
	var config: SceneReplicationConfig = SceneReplicationConfig.new()
	_add_sync_property(config, "net_pos")
	_add_sync_property(config, "net_yaw")
	_add_sync_property(config, "hp")
	_add_sync_property(config, "max_hp")
	_add_sync_property(config, "attack_damage")
	_add_sync_property(config, "armor")
	_add_sync_property(config, "move_speed")
	_add_sync_property(config, "siege_mult")
	_add_sync_property(config, "level")
	_add_sync_property(config, "xp")
	_add_sync_property(config, "skill_points")
	_add_sync_property(config, "is_alive")
	_add_sync_property(config, "anim_state")
	_add_sync_property(config, "buff_flags")
	_add_sync_property(config, "vampire_subclass")
	_add_sync_property(config, "vision_radius")
	_add_sync_property(config, "attack_cooldown")
	_synchronizer.replication_config = config


func _add_sync_property(config: SceneReplicationConfig, property_name: String) -> void:
	var path: NodePath = NodePath(".:" + property_name)
	config.add_property(path)
	config.property_set_spawn(path, true)
	config.property_set_replication_mode(path, SceneReplicationConfig.REPLICATION_MODE_ALWAYS)


func _publish_net_state() -> void:
	net_pos = global_position
	net_yaw = rotation.y


func _is_network_client() -> bool:
	return multiplayer.multiplayer_peer != null and not multiplayer.is_server()


func _build_body() -> void:
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = collision_radius
	capsule.height = collision_radius * 2.0 + 1.4
	shape_node.shape = capsule
	add_child(shape_node)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	_anim_player = ArtLibrary.attach_unit_visual(_visual_root, role_id, team, collision_radius, vampire_subclass)
	if role_id == "elder_vampire":
		_play_subclass_spawn_audio()

	global_position.y = collision_radius + 0.7
	_apply_spawn_fog_visibility()
	_refresh_anim_state(0.0)
	ArtLibrary.play_unit_animation(_anim_player, anim_state)


func _refresh_anim_state(delta: float) -> void:
	if _cast_anim_left > 0.0:
		_cast_anim_left = maxf(_cast_anim_left - delta, 0.0)
	if not is_alive:
		anim_state = AnimState.DIE
		return
	if _cast_anim_left > 0.0:
		anim_state = AnimState.CAST
		return
	match move_state:
		MoveState.MOVING:
			anim_state = AnimState.RUN
		MoveState.ATTACKING_BUILDING, MoveState.ATTACKING_UNIT:
			anim_state = AnimState.ATTACK
		MoveState.HARVESTING, MoveState.REPAIRING:
			anim_state = AnimState.CHOP
		_:
			anim_state = AnimState.IDLE


func _apply_spawn_fog_visibility() -> void:
	var show_at_spawn: bool = true
	if NetworkManager.has_active_peer():
		show_at_spawn = team == GameManager.local_team
	apply_fog_visibility(show_at_spawn)


func _fog_manager() -> FogOfWarManager:
	var world: Node = _world_node()
	if world == null:
		return null
	return world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager


func _face_direction(direction: Vector3) -> void:
	if direction.length() < 0.01:
		return
	var look_target: Vector3 = global_position + Vector3(direction.x, 0.0, direction.z)
	look_at(look_target, Vector3.UP)


func _follow_path_to(target_pos: Vector3) -> void:
	var allow_siege: bool = role_id == "elder_vampire" or role_id == "familiar"
	var result: Dictionary = pathfinding.find_unit_path(global_position, target_pos, allow_siege)
	_waypoints = result["waypoints"]
	_waypoint_index = 0
	if _waypoints.size() > 1:
		_waypoint_index = 1
	var blocking_building_id: int = int(result.get("blocking_building_id", -1))
	if blocking_building_id != -1 and allow_siege:
		_command_kind = CommandKind.ATTACK_BUILDING
		_target_building_id = blocking_building_id
		_target_unit_id = -1
		_pending_building_action = MoveState.ATTACKING_BUILDING
		var blocking: BuildingEntity = null
		if building_manager != null:
			blocking = building_manager.get_building(blocking_building_id)
		if blocking != null:
			_command_target = blocking.footprint_center()
			if blocking.distance_to_unit(global_position) <= attack_range:
				move_state = MoveState.ATTACKING_BUILDING
				_waypoints = PackedVector3Array()
				return
	move_state = MoveState.MOVING if _waypoints.size() > 0 else MoveState.IDLE
	if move_state == MoveState.IDLE:
		_try_begin_pending_building_action()


func _try_begin_pending_building_action() -> void:
	if _pending_building_action == MoveState.REPAIRING:
		var repair_building: BuildingEntity = _current_building()
		if repair_building != null and repair_building.is_damaged() and repair_building.distance_to_unit(global_position) <= BuildingManager.REPAIR_RANGE:
			move_state = MoveState.REPAIRING
			_pending_building_action = MoveState.IDLE
			return
	if _pending_building_action == MoveState.ATTACKING_BUILDING:
		var attack_building: BuildingEntity = _current_building()
		if attack_building != null and attack_building.distance_to_unit(global_position) <= attack_range + 0.35:
			move_state = MoveState.ATTACKING_BUILDING
			_pending_building_action = MoveState.IDLE
			return
	if _pending_building_action == MoveState.ATTACKING_UNIT:
		var target: UnitController = _current_target_unit()
		if target != null and _in_unit_attack_range(target):
			move_state = MoveState.ATTACKING_UNIT
			_pending_building_action = MoveState.IDLE
			return
	if _pending_building_action == MoveState.HARVESTING:
		if _harvest_cell.x >= 0 and _distance_to_tree(_harvest_cell) <= EconomyManager.HARVEST_RANGE:
			move_state = MoveState.HARVESTING
			_pending_building_action = MoveState.IDLE
			return
	if move_state != MoveState.MOVING:
		move_state = MoveState.IDLE


func _tick_repair(delta: float) -> void:
	velocity = Vector3.ZERO
	var building: BuildingEntity = _current_building()
	if building == null or not building.is_damaged():
		command_stop()
		return
	if building.distance_to_unit(global_position) > BuildingManager.REPAIR_RANGE:
		_pending_building_action = MoveState.REPAIRING
		_follow_path_to(building.footprint_center())
		return
	_face_direction(building.global_position - global_position)
	if building_manager != null:
		var still_repairing: bool = building_manager.server_repair(self, building.building_id, delta)
		if not still_repairing:
			command_stop()


func _tick_harvest(delta: float) -> void:
	velocity = Vector3.ZERO
	if grid_manager == null or _harvest_cell.x < 0:
		command_stop()
		return
	if grid_manager.get_cell(_harvest_cell) != GridManager.CellType.TREE:
		command_stop()
		return
	if _distance_to_tree(_harvest_cell) > EconomyManager.HARVEST_RANGE:
		_pending_building_action = MoveState.HARVESTING
		_follow_path_to(grid_manager.cell_to_world(_harvest_cell))
		return
	_face_direction(grid_manager.cell_to_world(_harvest_cell) - global_position)
	if economy_manager != null:
		var still_harvesting: bool = economy_manager.server_harvest(self, _harvest_cell, delta)
		if not still_harvesting:
			command_stop()


func _distance_to_tree(tree_cell: Vector2i) -> float:
	if grid_manager == null:
		return INF
	var tree_pos: Vector3 = grid_manager.cell_to_world(tree_cell)
	return Vector2(global_position.x - tree_pos.x, global_position.z - tree_pos.z).length()


func _tick_attack_building(delta: float) -> void:
	velocity = Vector3.ZERO
	var building: BuildingEntity = _current_building()
	if building == null:
		command_stop()
		return
	if building.distance_to_unit(global_position) > attack_range + 0.45:
		_pending_building_action = MoveState.ATTACKING_BUILDING
		_follow_path_to(building.footprint_center())
		return
	_face_direction(building.global_position - global_position)
	_attack_cd_left = maxf(_attack_cd_left - delta, 0.0)
	if _attack_cd_left > 0.0 or combat_manager == null:
		return
	if is_ethereal():
		return
	combat_manager.apply_building_attack(self, building.building_id)
	_attack_cd_left = effective_attack_cooldown()


func _tick_attack_unit(delta: float) -> void:
	velocity = Vector3.ZERO
	var target: UnitController = _current_target_unit()
	if target == null or not target.is_alive:
		command_stop()
		return
	if is_ethereal():
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog != null and not fog.team_can_see_unit(team, target):
		drop_hidden_chase(target.global_position)
		return
	if not _in_unit_attack_range(target):
		_chase_repath_left -= delta
		if _chase_repath_left <= 0.0:
			_chase_repath_left = CHASE_REPATH_SEC
			_pending_building_action = MoveState.ATTACKING_UNIT
			_command_target = target.global_position
			_follow_path_to(_command_target)
		return
	_face_direction(target.global_position - global_position)
	_attack_cd_left = maxf(_attack_cd_left - delta, 0.0)
	if _attack_cd_left > 0.0 or combat_manager == null:
		return
	combat_manager.apply_unit_attack(self, target)
	_attack_cd_left = effective_attack_cooldown()


func _in_unit_attack_range(target: UnitController) -> bool:
	if target == null:
		return false
	var distance: float = Vector2(
		global_position.x - target.global_position.x,
		global_position.z - target.global_position.z
	).length()
	return distance <= attack_range + target.collision_radius


func _current_building() -> BuildingEntity:
	if building_manager == null or _target_building_id < 0:
		return null
	return building_manager.get_building(_target_building_id)


func _current_target_unit() -> UnitController:
	if combat_manager == null or _target_unit_id < 0:
		return null
	return combat_manager.find_unit(_target_unit_id)


func _tick_status(delta: float) -> void:
	if invuln_left > 0.0:
		invuln_left = maxf(invuln_left - delta, 0.0)
	if slow_left > 0.0:
		slow_left = maxf(slow_left - delta, 0.0)
		if slow_left <= 0.0:
			slow_percent = 0.0
	if ambush_left > 0.0:
		ambush_left = maxf(ambush_left - delta, 0.0)
	if _attack_cd_left > 0.0 and move_state != MoveState.ATTACKING_BUILDING and move_state != MoveState.ATTACKING_UNIT:
		_attack_cd_left = maxf(_attack_cd_left - delta, 0.0)


func _on_grid_changed(cell: Vector2i) -> void:
	if not multiplayer.is_server() and multiplayer.multiplayer_peer != null:
		return
	if pathfinding == null:
		return
	if move_state != MoveState.MOVING and _pending_building_action == MoveState.IDLE:
		return
	if not pathfinding.path_crosses_near_cell(_waypoints, _waypoint_index, cell):
		var near_unit: Vector2i = grid_manager.world_to_cell(global_position) if grid_manager != null else cell
		if absi(near_unit.x - cell.x) > 2 or absi(near_unit.y - cell.y) > 2:
			return
	if _command_kind == CommandKind.REPAIR:
		command_repair(_target_building_id)
	elif _command_kind == CommandKind.ATTACK_BUILDING:
		command_attack_building(_target_building_id)
	elif _command_kind == CommandKind.ATTACK_UNIT:
		command_attack_unit(_target_unit_id)
	elif _command_kind == CommandKind.HARVEST:
		command_harvest(_harvest_cell)
	elif _command_kind == CommandKind.MOVE:
		command_move(_command_target)


func _match_allows_commands() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	var state: int = GameManager.match_state
	return state == GameManager.MatchState.HEADSTART or state == GameManager.MatchState.HUNT


func _separation_vector() -> Vector3:
	if is_ethereal():
		return Vector3.ZERO
	var parent_units: Node = get_parent()
	if parent_units == null:
		return Vector3.ZERO
	var push: Vector3 = Vector3.ZERO
	for child: Node in parent_units.get_children():
		var other: UnitController = child as UnitController
		if other == null or other == self or not other.is_alive:
			continue
		if other.is_ethereal():
			continue
		var offset: Vector3 = Vector3(
			global_position.x - other.global_position.x,
			0.0,
			global_position.z - other.global_position.z
		)
		var distance: float = offset.length()
		var minimum: float = collision_radius + other.collision_radius + SEPARATION_RADIUS_PAD
		if distance > 0.001 and distance < minimum:
			push += offset.normalized() * (minimum - distance)
	return push


func _apply_separation(delta: float) -> void:
	var push: Vector3 = _separation_vector()
	if push.length() <= 0.001:
		return
	var previous: Vector3 = global_position
	global_position += push * delta
	global_position.y = collision_radius + 0.7
	_clamp_to_walkable()
	if grid_manager != null and not grid_manager.is_walkable(grid_manager.world_to_cell(global_position)):
		global_position = previous


func _clamp_to_walkable() -> void:
	if grid_manager == null:
		return
	global_position.x = clampf(global_position.x, 0.0, 192.0)
	global_position.z = clampf(global_position.z, 0.0, 192.0)
	var cell: Vector2i = grid_manager.world_to_cell(global_position)
	if grid_manager.is_walkable(cell):
		return
	var best: Vector3 = global_position
	var best_distance: float = INF
	for radius: int in range(1, 6):
		for y: int in range(cell.y - radius, cell.y + radius + 1):
			for x: int in range(cell.x - radius, cell.x + radius + 1):
				var candidate: Vector2i = Vector2i(x, y)
				if not grid_manager.is_walkable(candidate):
					continue
				var world: Vector3 = grid_manager.cell_to_world(candidate)
				var distance: float = Vector2(world.x - global_position.x, world.z - global_position.z).length()
				if distance < best_distance:
					best_distance = distance
					best = world
		if best_distance < INF:
			global_position.x = best.x
			global_position.z = best.z
			return
