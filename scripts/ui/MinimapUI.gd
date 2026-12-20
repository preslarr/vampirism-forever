extends Control

signal pan_requested(world_pos: Vector3)
signal move_requested(world_pos: Vector3)

const MAP_SIZE: float = 192.0
const MINIMAP_FOG_SHADER_PATH: String = "res://assets/shaders/MinimapFog.gdshader"

var _terrain: TextureRect = null
var _fog_overlay: TextureRect = null
var _markers: Control = null
var _dragging: bool = false
var _terrain_built: bool = false
var _terrain_signature: int = 0
var _terrain_refresh_left: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_build_layers()
	set_process(true)


func _process(delta: float) -> void:
	_terrain_refresh_left -= delta
	if not _terrain_built or _terrain_refresh_left <= 0.0:
		_rebuild_terrain()
		_terrain_refresh_left = 0.45
	_refresh_fog()
	if _markers != null:
		_markers.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button != null:
		if mouse_button.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mouse_button.pressed
			if mouse_button.pressed:
				pan_requested.emit(_world_from_local(mouse_button.position))
				accept_event()
			return
		if mouse_button.button_index == MOUSE_BUTTON_RIGHT and mouse_button.pressed:
			move_requested.emit(_world_from_local(mouse_button.position))
			accept_event()
			return
	var mouse_motion: InputEventMouseMotion = event as InputEventMouseMotion
	if mouse_motion != null and _dragging:
		pan_requested.emit(_world_from_local(mouse_motion.position))
		accept_event()


func _build_layers() -> void:
	var background: ColorRect = ColorRect.new()
	background.name = "Background"
	background.color = Color(0.05, 0.05, 0.06, 0.94)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	_terrain = TextureRect.new()
	_terrain.name = "Terrain"
	_terrain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_terrain.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_terrain.stretch_mode = TextureRect.STRETCH_SCALE
	_terrain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_terrain)

	_fog_overlay = TextureRect.new()
	_fog_overlay.name = "FogOverlay"
	_fog_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fog_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_fog_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	_fog_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fog_material: ShaderMaterial = ShaderMaterial.new()
	fog_material.shader = load(MINIMAP_FOG_SHADER_PATH) as Shader
	_fog_overlay.material = fog_material
	add_child(_fog_overlay)

	_markers = Control.new()
	_markers.name = "Markers"
	_markers.set_anchors_preset(Control.PRESET_FULL_RECT)
	_markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_markers.draw.connect(_on_markers_draw)
	add_child(_markers)


func _rebuild_terrain() -> void:
	var grid: GridManager = _grid_manager()
	if grid == null or grid.cells.is_empty():
		return
	var signature: int = _grid_signature(grid)
	if _terrain_built and signature == _terrain_signature:
		return
	var image: Image = Image.create(GridManager.GRID_WIDTH, GridManager.GRID_HEIGHT, false, Image.FORMAT_RGBA8)
	for y: int in range(GridManager.GRID_HEIGHT):
		for x: int in range(GridManager.GRID_WIDTH):
			image.set_pixel(x, y, _cell_color(grid, Vector2i(x, y)))
	_terrain.texture = ImageTexture.create_from_image(image)
	_terrain_built = true
	_terrain_signature = signature


func _refresh_fog() -> void:
	var fog: FogOfWarManager = _fog_manager()
	if fog == null or _fog_overlay == null:
		return
	var texture: ImageTexture = fog.fog_texture()
	_fog_overlay.texture = texture
	var fog_material: ShaderMaterial = _fog_overlay.material as ShaderMaterial
	if fog_material != null:
		fog_material.set_shader_parameter("fog_tex", texture)


func _on_markers_draw() -> void:
	_draw_buildings()
	_draw_units()
	_draw_wards()
	_draw_scent_ping()
	_draw_camera_frustum()


func _draw_buildings() -> void:
	var world: Node = _world_root()
	if world == null:
		return
	var buildings_root: Node = world.get_node_or_null("Buildings")
	if buildings_root == null:
		return
	var fog: FogOfWarManager = _fog_manager()
	for child: Node in buildings_root.get_children():
		var building: BuildingEntity = child as BuildingEntity
		if building == null or not building.visible:
			continue
		var color: Color = Color(0.35, 0.7, 1.0) if building.team == GameManager.Team.HUMAN else Color(0.9, 0.25, 0.2)
		if building.team != GameManager.local_team and fog != null and not fog.is_locally_visible(building.footprint_center()):
			color = color.darkened(0.35)
		_draw_world_rect(building.footprint_center(), 3.2, color)


func _draw_units() -> void:
	var world: Node = _world_root()
	if world == null:
		return
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return
	var fog: FogOfWarManager = _fog_manager()
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or not unit.is_alive:
			continue
		if fog != null and not fog.local_unit_visible(unit):
			continue
		if unit.team != GameManager.local_team and not unit.is_fog_visible():
			continue
		var color: Color = Color(0.35, 0.85, 1.0)
		if unit.team == GameManager.Team.VAMPIRE:
			color = Color(0.95, 0.25, 0.28)
		elif unit.role_id == "slayer":
			color = Color(0.85, 0.88, 0.95)
		_draw_world_dot(unit.global_position, 2.4, color)


func _draw_wards() -> void:
	var world: Node = _world_root()
	if world == null:
		return
	var wards_root: Node = world.get_node_or_null("Wards")
	if wards_root == null:
		return
	for child: Node in wards_root.get_children():
		var ward: Node3D = child as Node3D
		if ward == null or not ward.visible:
			continue
		_draw_world_dot(ward.global_position, 2.0, Color(0.85, 0.15, 0.35))


func _draw_scent_ping() -> void:
	var fog: FogOfWarManager = _fog_manager()
	if fog == null:
		return
	var ping: Dictionary = fog.scent_ping()
	if not bool(ping.get("active", false)):
		return
	var from_pos: Vector3 = ping.get("from", Vector3.ZERO)
	var to_pos: Vector3 = ping.get("to", Vector3.ZERO)
	var from_px: Vector2 = _world_to_minimap(from_pos)
	var to_px: Vector2 = _world_to_minimap(to_pos)
	_markers.draw_line(from_px, to_px, Color(0.95, 0.25, 0.3, 0.95), 2.0)
	_markers.draw_circle(to_px, 3.5, Color(1.0, 0.35, 0.3, 0.95))


func _draw_camera_frustum() -> void:
	var world: Node = _world_root()
	if world == null:
		return
	var camera_rig: Node = world.get_node_or_null("IsometricCamera")
	if camera_rig == null or not camera_rig.has_method("ground_frustum_corners"):
		return
	var corners: PackedVector2Array = camera_rig.call("ground_frustum_corners")
	if corners.size() < 4:
		return
	var points: PackedVector2Array = PackedVector2Array()
	for corner: Vector2 in corners:
		points.append(_world_xz_to_minimap(corner))
	points.append(points[0])
	_markers.draw_polyline(points, Color(1.0, 1.0, 1.0, 0.85), 1.4)


func _draw_world_dot(world_pos: Vector3, radius: float, color: Color) -> void:
	_markers.draw_circle(_world_to_minimap(world_pos), radius, color)


func _draw_world_rect(world_pos: Vector3, size_px: float, color: Color) -> void:
	var center: Vector2 = _world_to_minimap(world_pos)
	var half: float = size_px * 0.5
	_markers.draw_rect(Rect2(center.x - half, center.y - half, size_px, size_px), color)


func _world_from_local(local_pos: Vector2) -> Vector3:
	var size: Vector2 = get_size()
	var u: float = 0.0 if size.x <= 0.0 else clampf(local_pos.x / size.x, 0.0, 1.0)
	var v: float = 0.0 if size.y <= 0.0 else clampf(local_pos.y / size.y, 0.0, 1.0)
	return Vector3(u * MAP_SIZE, 0.0, v * MAP_SIZE)


func _world_to_minimap(world_pos: Vector3) -> Vector2:
	return _world_xz_to_minimap(Vector2(world_pos.x, world_pos.z))


func _world_xz_to_minimap(world_xz: Vector2) -> Vector2:
	var size: Vector2 = get_size()
	return Vector2((world_xz.x / MAP_SIZE) * size.x, (world_xz.y / MAP_SIZE) * size.y)


func _grid_signature(grid: GridManager) -> int:
	var signature: int = 17
	for i: int in range(grid.cells.size()):
		signature = int((signature * 33 + int(grid.cells[i])) % 2147483647)
	return signature


func _cell_color(grid: GridManager, cell: Vector2i) -> Color:
	var cell_type: int = grid.get_cell(cell)
	match cell_type:
		GridManager.CellType.CLIFF:
			if cell.x < 3 or cell.x > 92 or cell.y < 3 or cell.y > 92:
				return Color(0.18, 0.16, 0.15)
			if _is_sanctum_ring(cell):
				return Color(0.34, 0.14, 0.16)
			return Color(0.30, 0.26, 0.23)
		GridManager.CellType.TREE:
			return Color(0.12, 0.40, 0.16)
		GridManager.CellType.SANCTUM_FLOOR:
			return Color(0.50, 0.12, 0.16)
		GridManager.CellType.SANCTUM_GATE:
			return Color(0.72, 0.16, 0.14)
		GridManager.CellType.NO_BUILD:
			if cell.x >= 36 and cell.x <= 59 and cell.y >= 36 and cell.y <= 59:
				return Color(0.46, 0.42, 0.34)
			return Color(0.52, 0.42, 0.26)
		GridManager.CellType.BUILDING:
			return Color(0.58, 0.50, 0.32)
		_:
			if _is_choke_cell(cell):
				return Color(0.58, 0.50, 0.28)
			return Color(0.34, 0.50, 0.28)


func _is_sanctum_ring(cell: Vector2i) -> bool:
	if cell.x < 42 or cell.x > 53 or cell.y < 42 or cell.y > 53:
		return false
	return cell.x == 42 or cell.x == 53 or cell.y == 42 or cell.y == 53


func _is_choke_cell(cell: Vector2i) -> bool:
	var world: Node = _world_root()
	if world == null:
		return false
	var blueprint_variant: Variant = world.get("blueprint")
	if blueprint_variant == null:
		return false
	var blueprint: MapBlueprint = blueprint_variant as MapBlueprint
	if blueprint == null:
		return false
	for pocket: Dictionary in blueprint.pockets:
		var chokes: Array = pocket.get("chokes", [])
		if chokes.has(cell):
			return true
	return false


func _world_root() -> Node:
	var scene: Node = get_tree().current_scene
	if scene != null and scene.get_node_or_null("Systems/GridManager") != null:
		return scene
	var found: Node = get_tree().root.find_child("GameWorld", true, false)
	if found != null:
		return found
	return scene


func _grid_manager() -> GridManager:
	var world: Node = _world_root()
	if world == null:
		return null
	return world.get_node_or_null("Systems/GridManager") as GridManager


func _fog_manager() -> FogOfWarManager:
	var world: Node = _world_root()
	if world == null:
		return null
	return world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager
