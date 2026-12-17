class_name UnitController
extends CharacterBody3D

enum MoveState { IDLE, MOVING }

const ARRIVE_DISTANCE: float = 0.18
const SEPARATION_RADIUS_PAD: float = 0.05

@export var role_id: String = "human"
@export var owner_peer_id: int = 1

var is_alive: bool = true
var collision_radius: float = 0.6
var move_speed: float = 6.2
var move_state: MoveState = MoveState.IDLE
var grid_manager: GridManager = null
var pathfinding: PathfindingManager = null

var _waypoints: PackedVector3Array = PackedVector3Array()
var _waypoint_index: int = 0
var _visual_root: Node3D = null
var _stats: UnitStatsData = null


func _ready() -> void:
	motion_mode = MOTION_MODE_FLOATING
	_stats = GameDatabase.get_unit(role_id)
	if _stats != null:
		move_speed = _stats.move_speed
		collision_radius = _stats.collision_radius
	collision_layer = 2 if role_id == "human" or role_id == "slayer" else 4
	collision_mask = 1 | 8 | 16 | 32
	_build_body()


func bind_world(grid: GridManager, pathfinder: PathfindingManager) -> void:
	grid_manager = grid
	pathfinding = pathfinder


func command_move(target_pos: Vector3) -> void:
	if not is_alive or pathfinding == null:
		return
	var allow_siege: bool = role_id == "elder_vampire" or role_id == "familiar"
	var result: Dictionary = pathfinding.find_unit_path(global_position, target_pos, allow_siege)
	_waypoints = result["waypoints"]
	_waypoint_index = 0
	if _waypoints.size() > 1:
		_waypoint_index = 1
	move_state = MoveState.MOVING if _waypoints.size() > 0 else MoveState.IDLE


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if not is_alive:
		velocity = Vector3.ZERO
		return
	if move_state != MoveState.MOVING or _waypoints.is_empty():
		velocity = Vector3.ZERO
		_apply_separation(delta)
		_clamp_to_walkable()
		return

	var target: Vector3 = _waypoints[_waypoint_index]
	var to_target: Vector3 = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	if to_target.length() <= ARRIVE_DISTANCE:
		_waypoint_index += 1
		if _waypoint_index >= _waypoints.size():
			move_state = MoveState.IDLE
			velocity = Vector3.ZERO
			_clamp_to_walkable()
			return
		target = _waypoints[_waypoint_index]
		to_target = Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)

	var direction: Vector3 = to_target.normalized()
	velocity = direction * move_speed
	velocity += _separation_vector()
	velocity.y = 0.0
	if velocity.length() > move_speed:
		velocity = velocity.normalized() * move_speed
	var previous: Vector3 = global_position
	move_and_slide()
	global_position.y = collision_radius + 0.7
	if grid_manager != null and not grid_manager.is_walkable(grid_manager.world_to_cell(global_position)):
		global_position = previous
		velocity = Vector3.ZERO
	_face_direction(direction)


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

	var body_mesh: MeshInstance3D = MeshInstance3D.new()
	var capsule_mesh: CapsuleMesh = CapsuleMesh.new()
	capsule_mesh.radius = collision_radius
	capsule_mesh.height = capsule.height
	body_mesh.mesh = capsule_mesh
	var color: Color = Color.CORNFLOWER_BLUE
	if _stats != null:
		color = _stats.mesh_color
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	body_mesh.material_override = material
	_visual_root.add_child(body_mesh)

	var nose: MeshInstance3D = MeshInstance3D.new()
	var nose_mesh: BoxMesh = BoxMesh.new()
	nose_mesh.size = Vector3(0.18, 0.18, 0.55)
	nose.mesh = nose_mesh
	nose.position = Vector3(0.0, 0.25, -collision_radius - 0.15)
	var nose_material: StandardMaterial3D = StandardMaterial3D.new()
	nose_material.albedo_color = Color(0.95, 0.85, 0.25)
	nose.material_override = nose_material
	_visual_root.add_child(nose)

	global_position.y = collision_radius + 0.7


func _face_direction(direction: Vector3) -> void:
	if direction.length() < 0.01:
		return
	var look_target: Vector3 = global_position + Vector3(direction.x, 0.0, direction.z)
	look_at(look_target, Vector3.UP)


func _separation_vector() -> Vector3:
	var parent_units: Node = get_parent()
	if parent_units == null:
		return Vector3.ZERO
	var push: Vector3 = Vector3.ZERO
	for child: Node in parent_units.get_children():
		var other: UnitController = child as UnitController
		if other == null or other == self or not other.is_alive:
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
