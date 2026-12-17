extends Node3D

const HUMAN_SPAWN_CELL: Vector2i = Vector2i(48, 34)
const CLICK_RAY_LENGTH: float = 400.0

@onready var map_root: Node3D = $MapRoot
@onready var grid_manager: GridManager = $Systems/GridManager
@onready var pathfinding: PathfindingManager = $Systems/PathfindingManager
@onready var units_root: Node3D = $Units
@onready var vfx_root: Node3D = $VFX
@onready var camera_rig: Node3D = $IsometricCamera
@onready var hud_root: Control = $UI/HUD
@onready var ui_stub: Control = $UI/HUD/UiStub

var selected_unit: UnitController = null
var blueprint: MapBlueprint = MapBlueprint.new()


func _ready() -> void:
	_configure_environment()
	_configure_ui()
	var cells: PackedByteArray = blueprint.build_cells()
	var trees: Array[Vector2i] = blueprint.collect_trees(cells)
	grid_manager.map_root = map_root
	grid_manager.load_cells(cells, trees)
	blueprint.spawn_greybox(map_root, cells)
	pathfinding.setup(grid_manager)
	_spawn_test_human()
	if camera_rig.has_method("set_follow_target"):
		camera_rig.call("set_follow_target", selected_unit)


func _unhandled_input(event: InputEvent) -> void:
	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button == null or not mouse_button.pressed:
		return
	if mouse_button.button_index == MOUSE_BUTTON_LEFT:
		_try_select(mouse_button.position)
	elif mouse_button.button_index == MOUSE_BUTTON_RIGHT:
		_issue_move(mouse_button.position)


func _configure_environment() -> void:
	var environment_node: WorldEnvironment = $WorldEnvironment
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.45, 0.62, 0.82)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.72, 0.74, 0.78)
	environment.ambient_light_energy = 0.7
	environment_node.environment = environment

	var light: DirectionalLight3D = $DirectionalLight3D
	light.rotation_degrees = Vector3(-48.0, 35.0, 0.0)
	light.shadow_enabled = true
	light.light_energy = 1.15


func _configure_ui() -> void:
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_stub.mouse_filter = Control.MOUSE_FILTER_STOP


func _spawn_test_human() -> void:
	var unit_scene: PackedScene = load("res://scenes/units/Unit.tscn") as PackedScene
	var unit: UnitController = unit_scene.instantiate() as UnitController
	unit.name = "TestHuman"
	unit.role_id = "human"
	unit.owner_peer_id = 1
	var spawn: Vector3 = grid_manager.cell_to_world(HUMAN_SPAWN_CELL)
	unit.position = spawn
	units_root.add_child(unit)
	unit.bind_world(grid_manager, pathfinding)
	selected_unit = unit


func _try_select(screen_pos: Vector2) -> void:
	var hit: Dictionary = _raycast(screen_pos, 1 | 2 | 16 | 32)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	var unit: UnitController = collider as UnitController
	if unit != null:
		selected_unit = unit


func _issue_move(screen_pos: Vector2) -> void:
	var world_pos: Vector3 = _world_point_from_screen(screen_pos)
	_spawn_click_ring(world_pos)
	if selected_unit != null:
		selected_unit.command_move(world_pos)


func _world_point_from_screen(screen_pos: Vector2) -> Vector3:
	var hit: Dictionary = _raycast(screen_pos, 1 | 16 | 32)
	if not hit.is_empty():
		return hit["position"]
	var camera: Camera3D = camera_rig.get_node("Camera3D") as Camera3D
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var direction: Vector3 = camera.project_ray_normal(screen_pos)
	var plane: Plane = Plane(Vector3.UP, 0.0)
	var intersection: Variant = plane.intersects_ray(origin, direction)
	if intersection is Vector3:
		return intersection
	return origin


func _raycast(screen_pos: Vector2, mask: int) -> Dictionary:
	var camera: Camera3D = camera_rig.get_node("Camera3D") as Camera3D
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var direction: Vector3 = camera.project_ray_normal(screen_pos)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin,
		origin + direction * CLICK_RAY_LENGTH
	)
	query.collision_mask = mask
	query.collide_with_areas = false
	query.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(query)


func _spawn_click_ring(world_pos: Vector3) -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.85
	ring.mesh = torus
	ring.position = Vector3(world_pos.x, 0.12, world_pos.z)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.15, 1.0, 0.2)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = material
	vfx_root.add_child(ring)
	var tween: Tween = create_tween()
	tween.tween_property(ring, "scale", Vector3(1.8, 1.0, 1.8), 0.9)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.9)
	tween.tween_callback(ring.queue_free)
