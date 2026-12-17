extends Node3D

const HUMAN_SPAWN_CELL: Vector2i = Vector2i(48, 34)
const CLICK_RAY_LENGTH: float = 400.0
const UNIT_SCENE_PATH: String = "res://scenes/units/Unit.tscn"

@onready var map_root: Node3D = $MapRoot
@onready var grid_manager: GridManager = $Systems/GridManager
@onready var pathfinding: PathfindingManager = $Systems/PathfindingManager
@onready var units_root: Node3D = $Units
@onready var unit_spawner: MultiplayerSpawner = $UnitSpawner
@onready var vfx_root: Node3D = $VFX
@onready var camera_rig: Node3D = $IsometricCamera
@onready var hud_root: Control = $UI/HUD

var selected_unit: UnitController = null
var blueprint: MapBlueprint = MapBlueprint.new()


func _ready() -> void:
	_configure_environment()
	_configure_ui()
	_configure_spawner()
	var cells: PackedByteArray = blueprint.build_cells()
	var trees: Array[Vector2i] = blueprint.collect_trees(cells)
	grid_manager.map_root = map_root
	grid_manager.load_cells(cells, trees)
	blueprint.spawn_greybox(map_root, cells)
	pathfinding.setup(grid_manager)
	_sync_sanctum_gates_to_match_state()
	units_root.child_entered_tree.connect(_on_unit_entered)
	GameManager.match_state_updated.connect(_on_match_state_updated)
	if _awaiting_handshake():
		GameManager.rpc_client_world_ready.rpc_id(1)
	else:
		_spawn_test_human()
		if camera_rig.has_method("set_follow_target"):
			camera_rig.call("set_follow_target", selected_unit)
	_refresh_hud_selection()


func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event != null and key_event.pressed and not key_event.echo and key_event.physical_keycode == KEY_F8:
		GameManager.request_skip_headstart()
		return
	if _inputs_locked():
		return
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


func _configure_spawner() -> void:
	unit_spawner.spawn_path = NodePath("../Units")
	unit_spawner.add_spawnable_scene(UNIT_SCENE_PATH)
	unit_spawner.spawn_function = _spawn_unit_from_data


func _spawn_unit_from_data(data: Variant) -> Node:
	var info: Dictionary = data as Dictionary
	var unit_scene: PackedScene = load(UNIT_SCENE_PATH) as PackedScene
	var unit: UnitController = unit_scene.instantiate() as UnitController
	var peer_id: int = int(info.get("owner_peer_id", 1))
	unit.name = "Unit_%d" % peer_id
	unit.role_id = str(info.get("role_id", "human"))
	unit.owner_peer_id = peer_id
	var spawn_pos: Vector3 = info.get("position", Vector3.ZERO)
	unit.position = spawn_pos
	return unit


func _on_unit_entered(node: Node) -> void:
	var unit: UnitController = node as UnitController
	if unit == null:
		return
	unit.bind_world(grid_manager, pathfinding)
	if unit.is_locally_owned():
		selected_unit = unit
		if camera_rig.has_method("set_follow_target"):
			camera_rig.call("set_follow_target", unit)
		_refresh_hud_selection()


func _spawn_test_human() -> void:
	var unit_scene: PackedScene = load(UNIT_SCENE_PATH) as PackedScene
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
	var hit: Dictionary = _raycast(screen_pos, 1 | 2 | 4 | 16 | 32)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	var unit: UnitController = collider as UnitController
	if unit != null and unit.is_locally_owned():
		selected_unit = unit
		_refresh_hud_selection()


func _issue_move(screen_pos: Vector2) -> void:
	var world_pos: Vector3 = _world_point_from_screen(screen_pos)
	_spawn_click_ring(world_pos)
	_command_selected_move(world_pos)


func _command_selected_move(world_pos: Vector3) -> void:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return
	if NetworkManager.has_active_peer():
		selected_unit.rpc_cmd_move.rpc_id(1, world_pos, false)
	else:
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


func _on_match_state_updated(state: int, _timer: float, _winner_team: int) -> void:
	if state == GameManager.MatchState.HUNT or state == GameManager.MatchState.MATCH_OVER:
		grid_manager.open_sanctum_gates()
	_refresh_hud_selection()


func _sync_sanctum_gates_to_match_state() -> void:
	if GameManager.match_state == GameManager.MatchState.HUNT or GameManager.match_state == GameManager.MatchState.MATCH_OVER:
		grid_manager.open_sanctum_gates()


func _refresh_hud_selection() -> void:
	if hud_root != null and hud_root.has_method("set_selected_unit"):
		hud_root.call("set_selected_unit", selected_unit)


func _awaiting_handshake() -> bool:
	return NetworkManager.has_active_peer() and GameManager.match_state == GameManager.MatchState.LOADING


func _inputs_locked() -> bool:
	if not NetworkManager.has_active_peer():
		return false
	return GameManager.match_state == GameManager.MatchState.LOADING
