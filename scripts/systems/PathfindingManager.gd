class_name PathfindingManager
extends Node

const BUILDING_SIEGE_WEIGHT: float = 40.0

var grid_manager: GridManager = null
var walk_grid: AStarGrid2D = AStarGrid2D.new()
var siege_grid: AStarGrid2D = AStarGrid2D.new()


func setup(grid: GridManager) -> void:
	grid_manager = grid
	_configure_grid(walk_grid)
	_configure_grid(siege_grid)
	rebuild()
	if not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)


func rebuild() -> void:
	if grid_manager == null:
		return
	for y: int in range(GridManager.GRID_HEIGHT):
		for x: int in range(GridManager.GRID_WIDTH):
			_apply_cell(Vector2i(x, y))


func find_unit_path(start_pos: Vector3, target_pos: Vector3, allow_siege: bool) -> Dictionary:
	var start_cell: Vector2i = grid_manager.world_to_cell(start_pos)
	var target_cell: Vector2i = grid_manager.world_to_cell(target_pos)
	start_cell = _find_nearest_open_cell(start_cell, allow_siege)
	target_cell = _find_nearest_open_cell(target_cell, allow_siege)

	var id_path: Array[Vector2i] = _id_path(walk_grid, start_cell, target_cell, false)
	if not id_path.is_empty():
		return {
			"waypoints": _smooth_path(id_path),
			"blocking_building_id": -1,
		}

	if allow_siege:
		var siege_path: Array[Vector2i] = _id_path(siege_grid, start_cell, target_cell, false)
		var approach_cells: Array[Vector2i] = []
		for cell: Vector2i in siege_path:
			if grid_manager.has_building_at(cell):
				return {
					"waypoints": _smooth_path(approach_cells),
					"blocking_building_id": grid_manager.get_building_id_at(cell),
				}
			approach_cells.append(cell)

	var partial: Array[Vector2i] = _id_path(walk_grid, start_cell, target_cell, true)
	return {
		"waypoints": _smooth_path(partial),
		"blocking_building_id": -1,
	}


func path_crosses_near_cell(waypoints: PackedVector3Array, from_index: int, cell: Vector2i) -> bool:
	if grid_manager == null or waypoints.is_empty():
		return false
	var start_index: int = maxi(from_index, 0)
	for i: int in range(start_index, waypoints.size()):
		var waypoint_cell: Vector2i = grid_manager.world_to_cell(waypoints[i])
		if absi(waypoint_cell.x - cell.x) <= 2 and absi(waypoint_cell.y - cell.y) <= 2:
			return true
	return false


func _configure_grid(grid: AStarGrid2D) -> void:
	grid.region = Rect2i(0, 0, GridManager.GRID_WIDTH, GridManager.GRID_HEIGHT)
	grid.cell_size = Vector2(GridManager.CELL_SIZE, GridManager.CELL_SIZE)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()


func _apply_cell(cell: Vector2i) -> void:
	walk_grid.set_point_solid(cell, grid_manager.is_walk_solid(cell))
	walk_grid.set_point_weight_scale(cell, 1.0)
	var siege_solid: bool = grid_manager.is_siege_solid(cell)
	siege_grid.set_point_solid(cell, siege_solid)
	if grid_manager.get_cell(cell) == GridManager.CellType.BUILDING:
		siege_grid.set_point_weight_scale(cell, BUILDING_SIEGE_WEIGHT)
	else:
		siege_grid.set_point_weight_scale(cell, 1.0)


func _on_grid_changed(cell: Vector2i) -> void:
	_apply_cell(cell)


func _id_path(grid: AStarGrid2D, start_cell: Vector2i, target_cell: Vector2i, allow_partial: bool) -> Array[Vector2i]:
	var raw_path: Array = grid.get_id_path(start_cell, target_cell, allow_partial)
	var typed_path: Array[Vector2i] = []
	for item: Variant in raw_path:
		typed_path.append(item as Vector2i)
	return typed_path


func _find_nearest_open_cell(cell: Vector2i, allow_siege: bool) -> Vector2i:
	var clamped: Vector2i = Vector2i(
		clampi(cell.x, 0, GridManager.GRID_WIDTH - 1),
		clampi(cell.y, 0, GridManager.GRID_HEIGHT - 1)
	)
	if _cell_open_for_search(clamped, allow_siege):
		return clamped

	var best: Vector2i = clamped
	var best_distance: float = INF
	var found: bool = false
	for radius: int in range(1, GridManager.GRID_WIDTH):
		for y: int in range(clamped.y - radius, clamped.y + radius + 1):
			for x: int in range(clamped.x - radius, clamped.x + radius + 1):
				if absi(x - clamped.x) != radius and absi(y - clamped.y) != radius:
					continue
				var candidate: Vector2i = Vector2i(x, y)
				if not grid_manager.in_bounds(candidate):
					continue
				if not _cell_open_for_search(candidate, allow_siege):
					continue
				var distance: float = Vector2(candidate - clamped).length()
				if distance < best_distance:
					best_distance = distance
					best = candidate
					found = true
		if found:
			return best
	return best


func _cell_open_for_search(cell: Vector2i, allow_siege: bool) -> bool:
	if allow_siege:
		return not grid_manager.is_siege_solid(cell)
	return grid_manager.is_walkable(cell)


func _smooth_path(id_path: Array[Vector2i]) -> PackedVector3Array:
	var waypoints: PackedVector3Array = PackedVector3Array()
	if id_path.is_empty():
		return waypoints
	waypoints.append(grid_manager.cell_to_world(id_path[0]))
	if id_path.size() == 1:
		return waypoints

	var anchor: int = 0
	while anchor < id_path.size() - 1:
		var farthest: int = anchor + 1
		var probe: int = anchor + 2
		while probe < id_path.size() and _has_line_of_sight(id_path[anchor], id_path[probe]):
			farthest = probe
			probe += 1
		waypoints.append(grid_manager.cell_to_world(id_path[farthest]))
		anchor = farthest
	return waypoints


func _has_line_of_sight(start_cell: Vector2i, end_cell: Vector2i) -> bool:
	var covered: Array[Vector2i] = _supercover(start_cell, end_cell)
	for cell: Vector2i in covered:
		if grid_manager.is_walk_solid(cell):
			return false
	return true


func _supercover(start_cell: Vector2i, end_cell: Vector2i) -> Array[Vector2i]:
	var covered: Array[Vector2i] = []
	var x0: int = start_cell.x
	var y0: int = start_cell.y
	var x1: int = end_cell.x
	var y1: int = end_cell.y
	var dx: int = absi(x1 - x0)
	var dy: int = absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx - dy
	covered.append(Vector2i(x0, y0))
	while x0 != x1 or y0 != y1:
		var e2: int = err * 2
		var stepped_x: bool = false
		var stepped_y: bool = false
		if e2 > -dy:
			err -= dy
			x0 += sx
			stepped_x = true
		if e2 < dx:
			err += dx
			y0 += sy
			stepped_y = true
		if stepped_x and stepped_y:
			_append_unique(covered, Vector2i(x0 - sx, y0))
			_append_unique(covered, Vector2i(x0, y0 - sy))
		_append_unique(covered, Vector2i(x0, y0))
	return covered


func _append_unique(cells: Array[Vector2i], cell: Vector2i) -> void:
	if not cells.has(cell):
		cells.append(cell)
