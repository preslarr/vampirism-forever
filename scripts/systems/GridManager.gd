class_name GridManager
extends Node

signal grid_changed(cell: Vector2i)

enum CellType {
	GROUND = 0,
	CLIFF = 1,
	TREE = 2,
	NO_BUILD = 3,
	SANCTUM_FLOOR = 4,
	SANCTUM_GATE = 5,
	BUILDING = 6,
}

const CELL_SIZE: float = 2.0
const GRID_WIDTH: int = 96
const GRID_HEIGHT: int = 96
const BUILD_RANGE: float = 6.5

var cells: PackedByteArray = PackedByteArray()
var building_occupancy: Dictionary = {}
var tree_positions: Array[Vector2i] = []
var map_root: Node3D = null


func _ready() -> void:
	if cells.is_empty():
		cells.resize(GRID_WIDTH * GRID_HEIGHT)
		cells.fill(CellType.GROUND)


func load_cells(source_cells: PackedByteArray, trees: Array[Vector2i]) -> void:
	cells = source_cells.duplicate()
	tree_positions = trees.duplicate()
	building_occupancy.clear()


func cell_index(cell: Vector2i) -> int:
	return cell.y * GRID_WIDTH + cell.x


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < GRID_WIDTH and cell.y < GRID_HEIGHT


func get_cell(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return CellType.CLIFF
	return int(cells[cell_index(cell)])


func set_cell(cell: Vector2i, cell_type: int) -> void:
	if not in_bounds(cell):
		return
	cells[cell_index(cell)] = cell_type
	grid_changed.emit(cell)


func world_to_cell(pos: Vector3) -> Vector2i:
	return Vector2i(int(floor(pos.x / CELL_SIZE)), int(floor(pos.z / CELL_SIZE)))


func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((float(cell.x) + 0.5) * CELL_SIZE, 0.0, (float(cell.y) + 0.5) * CELL_SIZE)


func footprint_to_world_center(origin: Vector2i, footprint: Vector2i) -> Vector3:
	return Vector3(
		(float(origin.x) + float(footprint.x) * 0.5) * CELL_SIZE,
		0.0,
		(float(origin.y) + float(footprint.y) * 0.5) * CELL_SIZE
	)


func is_walk_solid(cell: Vector2i) -> bool:
	var cell_type: int = get_cell(cell)
	return (
		cell_type == CellType.CLIFF
		or cell_type == CellType.TREE
		or cell_type == CellType.SANCTUM_GATE
		or cell_type == CellType.BUILDING
	)


func is_siege_solid(cell: Vector2i) -> bool:
	var cell_type: int = get_cell(cell)
	return (
		cell_type == CellType.CLIFF
		or cell_type == CellType.TREE
		or cell_type == CellType.SANCTUM_GATE
	)


func is_walkable(cell: Vector2i) -> bool:
	return in_bounds(cell) and not is_walk_solid(cell)


func occupy_footprint(origin: Vector2i, footprint: Vector2i, building_id: int) -> void:
	for offset_y: int in range(footprint.y):
		for offset_x: int in range(footprint.x):
			var cell: Vector2i = origin + Vector2i(offset_x, offset_y)
			if not in_bounds(cell):
				continue
			building_occupancy[cell] = building_id
			set_cell(cell, CellType.BUILDING)


func release_footprint(origin: Vector2i, footprint: Vector2i) -> void:
	for offset_y: int in range(footprint.y):
		for offset_x: int in range(footprint.x):
			var cell: Vector2i = origin + Vector2i(offset_x, offset_y)
			if not in_bounds(cell):
				continue
			building_occupancy.erase(cell)
			if get_cell(cell) == CellType.BUILDING:
				set_cell(cell, CellType.GROUND)


func has_building_at(cell: Vector2i) -> bool:
	return building_occupancy.has(cell)


func get_building_id_at(cell: Vector2i) -> int:
	if building_occupancy.has(cell):
		return int(building_occupancy[cell])
	return -1


func can_place_building(
	building_id: String,
	origin_cell: Vector2i,
	builder_pos: Vector3,
	units: Array
) -> Dictionary:
	var data: BuildingData = GameDatabase.get_building(building_id)
	if data == null:
		return {"ok": false, "reason": "Unknown building"}

	var footprint: Vector2i = data.footprint
	for offset_y: int in range(footprint.y):
		for offset_x: int in range(footprint.x):
			var cell: Vector2i = origin_cell + Vector2i(offset_x, offset_y)
			if not in_bounds(cell) or get_cell(cell) != CellType.GROUND:
				return {"ok": false, "reason": "Footprint must be on buildable ground"}
			if building_occupancy.has(cell):
				return {"ok": false, "reason": "Cell is already occupied"}

	var center: Vector3 = footprint_to_world_center(origin_cell, footprint)
	var delta: Vector2 = Vector2(builder_pos.x - center.x, builder_pos.z - center.z)
	if delta.length() > BUILD_RANGE:
		return {"ok": false, "reason": "Builder is out of range"}

	for unit_variant: Variant in units:
		var unit: Node3D = unit_variant as Node3D
		if unit == null:
			continue
		if unit.get("is_alive") == false:
			continue
		var radius: float = 0.6
		if unit.get("collision_radius") != null:
			radius = float(unit.get("collision_radius"))
		if _unit_overlaps_footprint(unit.global_position, radius, origin_cell, footprint):
			return {"ok": false, "reason": "A unit is standing on the footprint"}

	if data.requires_tree_nearby and not _has_tree_within_chebyshev(origin_cell, footprint, 3):
		return {"ok": false, "reason": "Woodcutter's Hut must be within 3 cells of a tree"}

	return {"ok": true, "reason": ""}


func open_sanctum_gates() -> void:
	var changed: Array[Vector2i] = []
	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			if get_cell(cell) == CellType.SANCTUM_GATE:
				cells[cell_index(cell)] = CellType.NO_BUILD
				changed.append(cell)
	if map_root != null:
		var gates: Node = map_root.get_node_or_null("SanctumGates")
		if gates != null:
			gates.queue_free()
	for cell: Vector2i in changed:
		grid_changed.emit(cell)


func _has_tree_within_chebyshev(origin: Vector2i, footprint: Vector2i, max_distance: int) -> bool:
	for tree: Vector2i in tree_positions:
		for offset_y: int in range(footprint.y):
			for offset_x: int in range(footprint.x):
				var cell: Vector2i = origin + Vector2i(offset_x, offset_y)
				var distance: int = maxi(absi(tree.x - cell.x), absi(tree.y - cell.y))
				if distance <= max_distance:
					return true
	return false


func _unit_overlaps_footprint(
	unit_pos: Vector3,
	radius: float,
	origin: Vector2i,
	footprint: Vector2i
) -> bool:
	var min_x: float = float(origin.x) * CELL_SIZE
	var min_z: float = float(origin.y) * CELL_SIZE
	var max_x: float = float(origin.x + footprint.x) * CELL_SIZE
	var max_z: float = float(origin.y + footprint.y) * CELL_SIZE
	var closest_x: float = clampf(unit_pos.x, min_x, max_x)
	var closest_z: float = clampf(unit_pos.z, min_z, max_z)
	var dx: float = unit_pos.x - closest_x
	var dz: float = unit_pos.z - closest_z
	return (dx * dx + dz * dz) <= radius * radius
