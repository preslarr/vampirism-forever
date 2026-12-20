class_name MapBlueprint
extends RefCounted

const GRID_WIDTH: int = 96
const GRID_HEIGHT: int = 96
const CELL_SIZE: float = 2.0
const CLIFF_HEIGHT: float = 3.2
const RIDGE_HEIGHT: float = 5.4
const SANCTUM_CLIFF_HEIGHT: float = 4.8
const GATE_HEIGHT: float = 3.6

const SPAWN_PADS: Array[Vector2i] = [
	Vector2i(48, 34),
	Vector2i(48, 62),
	Vector2i(34, 48),
	Vector2i(62, 48),
	Vector2i(38, 38),
	Vector2i(58, 38),
	Vector2i(38, 58),
	Vector2i(58, 58),
]

const GATE_CELLS: Array[Vector2i] = [
	Vector2i(47, 42),
	Vector2i(48, 42),
	Vector2i(47, 53),
	Vector2i(48, 53),
	Vector2i(53, 47),
	Vector2i(53, 48),
	Vector2i(42, 47),
	Vector2i(42, 48),
]

const GROVE_CLEARINGS: Array[Vector2i] = [
	Vector2i(23, 27),
	Vector2i(51, 25),
	Vector2i(69, 23),
	Vector2i(27, 47),
	Vector2i(71, 67),
	Vector2i(23, 71),
	Vector2i(47, 69),
	Vector2i(73, 74),
]

const GROVE_TREES: Array[Vector2i] = [
	Vector2i(22, 26), Vector2i(23, 26), Vector2i(22, 27), Vector2i(23, 27),
	Vector2i(50, 24), Vector2i(51, 24), Vector2i(50, 25), Vector2i(51, 25),
	Vector2i(68, 22), Vector2i(69, 22), Vector2i(68, 23), Vector2i(69, 23),
	Vector2i(26, 46), Vector2i(27, 46), Vector2i(26, 47), Vector2i(27, 47),
	Vector2i(70, 66), Vector2i(71, 66), Vector2i(70, 67), Vector2i(71, 67),
	Vector2i(22, 70), Vector2i(23, 70), Vector2i(22, 71), Vector2i(23, 71),
	Vector2i(46, 68), Vector2i(47, 68), Vector2i(48, 68), Vector2i(49, 68),
	Vector2i(72, 74), Vector2i(73, 74), Vector2i(72, 75),
]

var pockets: Array[Dictionary] = []


func _init() -> void:
	pockets = _build_pocket_defs()


func build_cells() -> PackedByteArray:
	var cells: PackedByteArray = PackedByteArray()
	cells.resize(GRID_WIDTH * GRID_HEIGHT)
	cells.fill(GridManager.CellType.CLIFF)

	_paint_sanctum(cells)
	_paint_no_build_buffer(cells)
	_paint_spawn_pads(cells)
	_paint_canyon_roads(cells)
	_paint_grove_clearings(cells)
	for pocket: Dictionary in pockets:
		_paint_pocket(cells, pocket)
	_paint_gauntlet_corridors(cells)
	for pocket: Dictionary in pockets:
		_restamp_pocket_shell(cells, pocket)
	_connect_choke_throats(cells)
	for pocket: Dictionary in pockets:
		_restamp_pocket_shell(cells, pocket)
	_mark_roads_and_clearings(cells)
	_paint_sanctum(cells)
	_paint_no_build_buffer(cells)
	_paint_spawn_pads(cells)
	_paint_trees(cells)
	_paint_boundary(cells)
	return cells


func collect_trees(cells: PackedByteArray) -> Array[Vector2i]:
	var trees: Array[Vector2i] = []
	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			if int(cells[y * GRID_WIDTH + x]) == GridManager.CellType.TREE:
				trees.append(Vector2i(x, y))
	return trees


func spawn_greybox(map_root: Node3D, cells: PackedByteArray) -> void:
	_spawn_ground(map_root)
	_spawn_terrain_details(map_root, cells)
	var cliff_root: Node3D = Node3D.new()
	cliff_root.name = "Cliffs"
	map_root.add_child(cliff_root)
	var tree_root: Node3D = Node3D.new()
	tree_root.name = "Trees"
	map_root.add_child(tree_root)
	var gate_root: Node3D = Node3D.new()
	gate_root.name = "SanctumGates"
	map_root.add_child(gate_root)
	var decor_root: Node3D = Node3D.new()
	decor_root.name = "Decor"
	map_root.add_child(decor_root)

	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			var cell_type: int = int(cells[y * GRID_WIDTH + x])
			if cell_type == GridManager.CellType.CLIFF:
				_spawn_cliff(cliff_root, cells, cell)
			elif cell_type == GridManager.CellType.TREE:
				_spawn_tree(tree_root, cell)
			elif cell_type == GridManager.CellType.SANCTUM_GATE:
				_spawn_gate(gate_root, cell)

	_spawn_sanctum_basin(decor_root)
	_spawn_altar(map_root)


func pocket_sample_cell(pocket: Dictionary) -> Vector2i:
	return pocket.get("sample", Vector2i(48, 48)) as Vector2i


func pocket_choke_cells(pocket: Dictionary) -> Array[Vector2i]:
	var typed: Array[Vector2i] = []
	var raw: Array = pocket.get("chokes", [])
	for item: Variant in raw:
		typed.append(item as Vector2i)
	return typed


func _build_pocket_defs() -> Array[Dictionary]:
	var defs: Array[Dictionary] = []
	defs.append(_pocket(
		"NW Raven Cove",
		"tight",
		Rect2i(5, 5, 11, 11),
		[Vector2i(10, 16), Vector2i(11, 16)],
		[
			Vector2i(5, 5), Vector2i(6, 5), Vector2i(7, 5),
			Vector2i(5, 6), Vector2i(6, 6), Vector2i(5, 7), Vector2i(7, 6),
		],
		Vector2i(10, 10),
		[Vector2i(10, 17), Vector2i(11, 17), Vector2i(12, 18)]
	))
	defs.append(_pocket(
		"N Moonwell",
		"gauntlet",
		Rect2i(40, 5, 16, 10),
		[Vector2i(47, 15), Vector2i(48, 15)],
		[
			Vector2i(41, 5), Vector2i(42, 5), Vector2i(43, 5), Vector2i(41, 6),
			Vector2i(42, 6), Vector2i(53, 5), Vector2i(54, 5), Vector2i(54, 6),
		],
		Vector2i(47, 9),
		[Vector2i(47, 16), Vector2i(48, 16), Vector2i(47, 17), Vector2i(48, 17)]
	))
	defs.append(_pocket(
		"NE Ashen L",
		"gauntlet",
		Rect2i(79, 5, 12, 12),
		[Vector2i(78, 11), Vector2i(78, 12)],
		[
			Vector2i(89, 5), Vector2i(90, 5), Vector2i(90, 6),
			Vector2i(88, 5), Vector2i(90, 7), Vector2i(89, 6),
		],
		Vector2i(84, 10),
		[Vector2i(77, 11), Vector2i(76, 11), Vector2i(75, 12), Vector2i(74, 12)]
	))
	defs.append(_pocket(
		"W Briar Pinch",
		"tight",
		Rect2i(5, 41, 10, 11),
		[Vector2i(15, 46)],
		[
			Vector2i(5, 41), Vector2i(6, 41), Vector2i(5, 42),
			Vector2i(5, 50), Vector2i(5, 51), Vector2i(6, 51), Vector2i(7, 41),
		],
		Vector2i(9, 46),
		[Vector2i(16, 46), Vector2i(17, 46), Vector2i(18, 46)]
	))
	defs.append(_pocket(
		"E Twin Gate",
		"eco",
		Rect2i(77, 37, 14, 20),
		[
			Vector2i(76, 45), Vector2i(76, 46), Vector2i(76, 47),
			Vector2i(83, 57), Vector2i(84, 57),
		],
		[
			Vector2i(88, 38), Vector2i(89, 38), Vector2i(90, 38),
			Vector2i(88, 39), Vector2i(89, 39), Vector2i(90, 39),
			Vector2i(88, 54), Vector2i(89, 54), Vector2i(90, 54),
			Vector2i(89, 55), Vector2i(90, 55), Vector2i(90, 53),
			Vector2i(87, 38), Vector2i(87, 54),
		],
		Vector2i(83, 46),
		[
			Vector2i(75, 46), Vector2i(74, 46),
			Vector2i(83, 58), Vector2i(84, 58), Vector2i(83, 59),
		]
	))
	defs.append(_pocket(
		"SW Widow Bend",
		"gauntlet",
		Rect2i(5, 79, 12, 12),
		[Vector2i(17, 83), Vector2i(17, 84)],
		[
			Vector2i(5, 89), Vector2i(6, 90), Vector2i(5, 90),
			Vector2i(7, 90), Vector2i(5, 88), Vector2i(6, 89),
		],
		Vector2i(10, 85),
		[Vector2i(18, 83), Vector2i(19, 83), Vector2i(20, 82), Vector2i(21, 81)]
	))
	defs.append(_pocket(
		"S Harvest Basin",
		"eco",
		Rect2i(38, 78, 20, 13),
		[Vector2i(46, 77), Vector2i(47, 77), Vector2i(48, 77), Vector2i(49, 77)],
		[
			Vector2i(39, 88), Vector2i(40, 88), Vector2i(41, 88),
			Vector2i(39, 89), Vector2i(40, 89), Vector2i(41, 89),
			Vector2i(54, 88), Vector2i(55, 88), Vector2i(56, 88),
			Vector2i(54, 89), Vector2i(55, 89), Vector2i(56, 89),
			Vector2i(40, 87), Vector2i(55, 87),
		],
		Vector2i(47, 84),
		[Vector2i(47, 76), Vector2i(48, 76), Vector2i(47, 75)]
	))
	defs.append(_pocket(
		"SE Thorn Nest",
		"tight",
		Rect2i(80, 80, 11, 11),
		[Vector2i(84, 79), Vector2i(85, 79)],
		[
			Vector2i(89, 89), Vector2i(90, 89), Vector2i(90, 90),
			Vector2i(88, 90), Vector2i(89, 90), Vector2i(90, 88),
		],
		Vector2i(85, 85),
		[Vector2i(84, 78), Vector2i(85, 78), Vector2i(84, 77)]
	))
	return defs


func _pocket(
	pocket_name: String,
	archetype: String,
	rect: Rect2i,
	chokes: Array,
	trees: Array,
	sample: Vector2i,
	throat: Array
) -> Dictionary:
	var typed_chokes: Array[Vector2i] = []
	for choke_variant: Variant in chokes:
		typed_chokes.append(choke_variant as Vector2i)
	var typed_trees: Array[Vector2i] = []
	for tree_variant: Variant in trees:
		typed_trees.append(tree_variant as Vector2i)
	var typed_throat: Array[Vector2i] = []
	for throat_variant: Variant in throat:
		typed_throat.append(throat_variant as Vector2i)
	return {
		"name": pocket_name,
		"archetype": archetype,
		"rect": rect,
		"chokes": typed_chokes,
		"choke_width": typed_chokes.size(),
		"trees": typed_trees,
		"sample": sample,
		"throat": typed_throat,
	}


func _paint_boundary(cells: PackedByteArray) -> void:
	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			if x < 3 or x > 92 or y < 3 or y > 92:
				_set_cell(cells, Vector2i(x, y), GridManager.CellType.CLIFF)


func _paint_sanctum(cells: PackedByteArray) -> void:
	for y: int in range(42, 54):
		for x: int in range(42, 54):
			var on_ring: bool = x == 42 or x == 53 or y == 42 or y == 53
			if on_ring:
				_set_cell(cells, Vector2i(x, y), GridManager.CellType.CLIFF)
			else:
				_set_cell(cells, Vector2i(x, y), GridManager.CellType.SANCTUM_FLOOR)
	for gate: Vector2i in GATE_CELLS:
		_set_cell(cells, gate, GridManager.CellType.SANCTUM_GATE)


func _paint_no_build_buffer(cells: PackedByteArray) -> void:
	for y: int in range(36, 60):
		for x: int in range(36, 60):
			var cell: Vector2i = Vector2i(x, y)
			if x >= 42 and x <= 53 and y >= 42 and y <= 53:
				continue
			_set_cell(cells, cell, GridManager.CellType.NO_BUILD)


func _paint_spawn_pads(cells: PackedByteArray) -> void:
	for pad: Vector2i in SPAWN_PADS:
		_set_cell(cells, pad, GridManager.CellType.NO_BUILD)


func _paint_canyon_roads(cells: PackedByteArray) -> void:
	_carve_poly(cells, [Vector2i(38, 38), Vector2i(30, 34), Vector2i(24, 28), Vector2i(18, 22), Vector2i(12, 18)], 3)
	_carve_disk(cells, Vector2i(24, 28), 3)
	_carve_poly(cells, [Vector2i(47, 36), Vector2i(47, 30), Vector2i(51, 26), Vector2i(52, 22), Vector2i(48, 18)], 3)
	_carve_disk(cells, Vector2i(51, 26), 3)
	_carve_poly(cells, [Vector2i(58, 38), Vector2i(66, 32), Vector2i(70, 24), Vector2i(70, 16), Vector2i(74, 12)], 3)
	_carve_disk(cells, Vector2i(70, 24), 3)
	_carve_poly(cells, [Vector2i(36, 48), Vector2i(28, 48), Vector2i(22, 46), Vector2i(18, 46)], 3)
	_carve_disk(cells, Vector2i(28, 48), 3)
	_carve_poly(cells, [Vector2i(59, 48), Vector2i(66, 48), Vector2i(72, 46), Vector2i(75, 46)], 3)
	_carve_poly(cells, [Vector2i(58, 58), Vector2i(66, 64), Vector2i(74, 68), Vector2i(82, 64), Vector2i(83, 59)], 3)
	_carve_disk(cells, Vector2i(74, 68), 3)
	_carve_poly(cells, [Vector2i(38, 58), Vector2i(30, 64), Vector2i(24, 72), Vector2i(20, 80), Vector2i(18, 83)], 3)
	_carve_disk(cells, Vector2i(24, 72), 3)
	_carve_poly(cells, [Vector2i(47, 59), Vector2i(47, 66), Vector2i(47, 72), Vector2i(47, 76)], 3)
	_carve_disk(cells, Vector2i(47, 70), 3)
	_carve_poly(cells, [Vector2i(58, 58), Vector2i(66, 66), Vector2i(74, 72), Vector2i(82, 76), Vector2i(84, 78)], 3)
	_carve_disk(cells, Vector2i(74, 72), 3)
	_carve_disk(cells, Vector2i(32, 32), 3)
	_carve_disk(cells, Vector2i(63, 32), 3)
	_carve_disk(cells, Vector2i(32, 63), 3)
	_carve_disk(cells, Vector2i(63, 63), 3)


func _paint_grove_clearings(cells: PackedByteArray) -> void:
	for clearing: Vector2i in GROVE_CLEARINGS:
		_carve_disk(cells, clearing, 3, GridManager.CellType.GROUND)


func _paint_pocket(cells: PackedByteArray, pocket: Dictionary) -> void:
	_restamp_pocket_shell(cells, pocket)


func _restamp_pocket_shell(cells: PackedByteArray, pocket: Dictionary) -> void:
	var rect: Rect2i = pocket["rect"]
	var chokes: Array[Vector2i] = pocket_choke_cells(pocket)
	var x0: int = rect.position.x
	var y0: int = rect.position.y
	var x1: int = rect.position.x + rect.size.x - 1
	var y1: int = rect.position.y + rect.size.y - 1
	for y: int in range(y0 - 1, y1 + 2):
		for x: int in range(x0 - 1, x1 + 2):
			var cell: Vector2i = Vector2i(x, y)
			if not _is_playable(cell):
				continue
			var inside: bool = x >= x0 and x <= x1 and y >= y0 and y <= y1
			if inside:
				_set_cell(cells, cell, GridManager.CellType.GROUND)
			elif not chokes.has(cell):
				_set_cell(cells, cell, GridManager.CellType.CLIFF)
	for choke: Vector2i in chokes:
		_set_cell(cells, choke, GridManager.CellType.GROUND)


func _paint_gauntlet_corridors(cells: PackedByteArray) -> void:
	_carve_poly(cells, [Vector2i(47, 16), Vector2i(47, 18), Vector2i(50, 20), Vector2i(52, 22), Vector2i(51, 25)], 2)
	_carve_poly(cells, [Vector2i(77, 11), Vector2i(74, 11), Vector2i(72, 12), Vector2i(70, 14), Vector2i(70, 18), Vector2i(70, 22)], 2)
	_carve_poly(cells, [Vector2i(18, 83), Vector2i(20, 83), Vector2i(22, 81), Vector2i(22, 78), Vector2i(21, 76)], 2)


func _connect_choke_throats(cells: PackedByteArray) -> void:
	for pocket: Dictionary in pockets:
		var throat: Array = pocket.get("throat", [])
		var width: int = 2
		if pocket_choke_cells(pocket).size() >= 3:
			width = 3
		for throat_variant: Variant in throat:
			var cell: Vector2i = throat_variant as Vector2i
			_carve_disk(cells, cell, 0 if width <= 2 else 1, GridManager.CellType.NO_BUILD)
			if width >= 2:
				_set_cell(cells, cell, GridManager.CellType.NO_BUILD)
				_set_cell(cells, cell + Vector2i(1, 0), GridManager.CellType.NO_BUILD)
				_set_cell(cells, cell + Vector2i(0, 1), GridManager.CellType.NO_BUILD)


func _mark_roads_and_clearings(cells: PackedByteArray) -> void:
	var interior: Dictionary = {}
	var chokes: Dictionary = {}
	for pocket: Dictionary in pockets:
		var rect: Rect2i = pocket["rect"]
		for y: int in range(rect.position.y, rect.position.y + rect.size.y):
			for x: int in range(rect.position.x, rect.position.x + rect.size.x):
				interior[Vector2i(x, y)] = true
		for choke: Vector2i in pocket_choke_cells(pocket):
			chokes[choke] = true
	var clearings: Dictionary = {}
	for clearing: Vector2i in GROVE_CLEARINGS:
		for y: int in range(clearing.y - 3, clearing.y + 4):
			for x: int in range(clearing.x - 3, clearing.x + 4):
				if (x - clearing.x) * (x - clearing.x) + (y - clearing.y) * (y - clearing.y) <= 9:
					clearings[Vector2i(x, y)] = true

	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			var cell_type: int = _get_cell(cells, cell)
			if (
				cell_type == GridManager.CellType.CLIFF
				or cell_type == GridManager.CellType.TREE
				or cell_type == GridManager.CellType.SANCTUM_FLOOR
				or cell_type == GridManager.CellType.SANCTUM_GATE
			):
				continue
			if interior.has(cell) or chokes.has(cell) or clearings.has(cell):
				_set_cell(cells, cell, GridManager.CellType.GROUND)
			else:
				_set_cell(cells, cell, GridManager.CellType.NO_BUILD)


func _paint_trees(cells: PackedByteArray) -> void:
	for pocket: Dictionary in pockets:
		var trees: Array = pocket.get("trees", [])
		var rect: Rect2i = pocket["rect"]
		for tree_variant: Variant in trees:
			var tree: Vector2i = tree_variant as Vector2i
			if rect.has_point(tree):
				_set_cell(cells, tree, GridManager.CellType.TREE)
	for grove: Vector2i in GROVE_TREES:
		var cell_type: int = _get_cell(cells, grove)
		if cell_type == GridManager.CellType.GROUND or cell_type == GridManager.CellType.NO_BUILD:
			_set_cell(cells, grove, GridManager.CellType.TREE)


func _carve_poly(cells: PackedByteArray, points: Array, width: int) -> void:
	for i: int in range(points.size() - 1):
		_carve_line(cells, points[i] as Vector2i, points[i + 1] as Vector2i, width)


func _carve_line(cells: PackedByteArray, start: Vector2i, finish: Vector2i, width: int) -> void:
	var steps: int = maxi(maxi(absi(finish.x - start.x), absi(finish.y - start.y)), 1)
	var half: int = int(width / 2)
	for i: int in range(steps + 1):
		var x: int = int(round(float(start.x) + float(finish.x - start.x) * float(i) / float(steps)))
		var y: int = int(round(float(start.y) + float(finish.y - start.y) * float(i) / float(steps)))
		for oy: int in range(-half, width - half):
			for ox: int in range(-half, width - half):
				var cell: Vector2i = Vector2i(x + ox, y + oy)
				if _is_playable(cell):
					_set_cell(cells, cell, GridManager.CellType.GROUND)


func _carve_disk(cells: PackedByteArray, center: Vector2i, radius: int, cell_type: int = GridManager.CellType.GROUND) -> void:
	for y: int in range(center.y - radius, center.y + radius + 1):
		for x: int in range(center.x - radius, center.x + radius + 1):
			if (x - center.x) * (x - center.x) + (y - center.y) * (y - center.y) <= radius * radius:
				var cell: Vector2i = Vector2i(x, y)
				if _is_playable(cell):
					_set_cell(cells, cell, cell_type)


func _spawn_ground(map_root: Node3D) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(192.0, 0.2, 192.0)
	shape.shape = box
	shape.position = Vector3(96.0, -0.1, 96.0)
	body.add_child(shape)
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(192.0, 0.2, 192.0)
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(96.0, -0.1, 96.0)
	mesh_instance.material_override = _material(Color(0.27, 0.38, 0.22))
	body.add_child(mesh_instance)
	map_root.add_child(body)


func _spawn_terrain_details(map_root: Node3D, cells: PackedByteArray) -> void:
	var detail_root: Node3D = Node3D.new()
	detail_root.name = "TerrainDetails"
	map_root.add_child(detail_root)
	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			var cell_type: int = _get_cell(cells, cell)
			var color: Color = Color(0.0, 0.0, 0.0, 0.0)
			var height: float = 0.04
			if cell_type == GridManager.CellType.NO_BUILD:
				if x >= 36 and x <= 59 and y >= 36 and y <= 59:
					color = Color(0.42, 0.40, 0.34)
				else:
					color = Color(0.46, 0.38, 0.24)
			elif cell_type == GridManager.CellType.SANCTUM_FLOOR:
				color = Color(0.28, 0.10, 0.12)
				height = 0.06
			elif cell_type == GridManager.CellType.GROUND:
				if _near_tree(cells, cell):
					color = Color(0.24, 0.40, 0.22)
				elif _near_cliff(cells, cell):
					color = Color(0.34, 0.36, 0.26)
				else:
					continue
			else:
				continue
			_spawn_detail_tile(detail_root, cell, color, height)


func _spawn_detail_tile(parent: Node3D, cell: Vector2i, color: Color, height: float) -> void:
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = "Tile_%d_%d" % [cell.x, cell.y]
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(CELL_SIZE * 0.98, height, CELL_SIZE * 0.98)
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(
		(float(cell.x) + 0.5) * CELL_SIZE,
		height * 0.5,
		(float(cell.y) + 0.5) * CELL_SIZE
	)
	mesh_instance.material_override = _material(color)
	parent.add_child(mesh_instance)


func _spawn_cliff(parent: Node3D, cells: PackedByteArray, cell: Vector2i) -> void:
	var height: float = _cliff_height(cells, cell)
	var center: Vector3 = Vector3(
		(float(cell.x) + 0.5) * CELL_SIZE,
		height * 0.5,
		(float(cell.y) + 0.5) * CELL_SIZE
	)
	var size: Vector3 = Vector3(CELL_SIZE, height, CELL_SIZE)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Cliff_%d_%d" % [cell.x, cell.y]
	body.collision_layer = 32
	body.collision_mask = 0
	body.position = center
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	ArtLibrary.attach_cliff_visual(body, cell, size)
	if _is_ridge_cliff(cells, cell):
		ArtLibrary.attach_cliff_terrace(body, cell, size)
	if _is_sanctum_ring(cell):
		ArtLibrary.attach_sanctum_buttress(body, size)
	parent.add_child(body)


func _spawn_gate(parent: Node3D, cell: Vector2i) -> void:
	var center: Vector3 = Vector3(
		(float(cell.x) + 0.5) * CELL_SIZE,
		GATE_HEIGHT * 0.5,
		(float(cell.y) + 0.5) * CELL_SIZE
	)
	var size: Vector3 = Vector3(CELL_SIZE, GATE_HEIGHT, CELL_SIZE)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Gate_%d_%d" % [cell.x, cell.y]
	body.collision_layer = 32
	body.collision_mask = 0
	body.position = center
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	ArtLibrary.attach_gate_visual(body, size)
	parent.add_child(body)


func _spawn_tree(parent: Node3D, cell: Vector2i) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Tree_%d_%d" % [cell.x, cell.y]
	body.collision_layer = 16
	body.collision_mask = 0
	body.position = Vector3((float(cell.x) + 0.5) * CELL_SIZE, 0.0, (float(cell.y) + 0.5) * CELL_SIZE)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = 0.7
	cylinder.height = 2.4
	shape.shape = cylinder
	shape.position = Vector3(0.0, 1.2, 0.0)
	body.add_child(shape)
	ArtLibrary.attach_tree_visual(body, cell)
	parent.add_child(body)


func _spawn_sanctum_basin(parent: Node3D) -> void:
	var dais: MeshInstance3D = MeshInstance3D.new()
	dais.name = "SanctumDais"
	var dais_mesh: CylinderMesh = CylinderMesh.new()
	dais_mesh.top_radius = 4.6
	dais_mesh.bottom_radius = 5.1
	dais_mesh.height = 0.12
	dais.mesh = dais_mesh
	dais.position = Vector3(96.0, 0.08, 96.0)
	dais.material_override = _material(Color(0.34, 0.12, 0.14))
	parent.add_child(dais)

	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.name = "SanctumBasinRing"
	var ring_mesh: CylinderMesh = CylinderMesh.new()
	ring_mesh.top_radius = 8.4
	ring_mesh.bottom_radius = 8.8
	ring_mesh.height = 0.08
	ring.mesh = ring_mesh
	ring.position = Vector3(96.0, 0.05, 96.0)
	ring.material_override = _material(Color(0.22, 0.08, 0.10))
	parent.add_child(ring)


func _spawn_altar(map_root: Node3D) -> void:
	var altar: StaticBody3D = StaticBody3D.new()
	altar.name = "BloodSanctumAltar"
	altar.collision_layer = 8
	altar.collision_mask = 0
	altar.position = Vector3(97.0, 0.0, 97.0)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = 0.9
	cylinder.height = 1.2
	shape.shape = cylinder
	shape.position = Vector3(0.0, 0.6, 0.0)
	altar.add_child(shape)
	ArtLibrary.attach_sanctum_visual(altar)
	map_root.add_child(altar)


func _cliff_height(cells: PackedByteArray, cell: Vector2i) -> float:
	if cell.x < 3 or cell.x > 92 or cell.y < 3 or cell.y > 92:
		return RIDGE_HEIGHT
	if _is_sanctum_ring(cell):
		return SANCTUM_CLIFF_HEIGHT
	if _is_ridge_cliff(cells, cell):
		return 4.3
	return CLIFF_HEIGHT


func _is_ridge_cliff(cells: PackedByteArray, cell: Vector2i) -> bool:
	var offsets: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	for offset: Vector2i in offsets:
		if _get_cell(cells, cell + offset) != GridManager.CellType.CLIFF:
			return false
	return true


func _is_sanctum_ring(cell: Vector2i) -> bool:
	if cell.x < 42 or cell.x > 53 or cell.y < 42 or cell.y > 53:
		return false
	return cell.x == 42 or cell.x == 53 or cell.y == 42 or cell.y == 53


func _near_tree(cells: PackedByteArray, cell: Vector2i) -> bool:
	for oy: int in range(-1, 2):
		for ox: int in range(-1, 2):
			if ox == 0 and oy == 0:
				continue
			if _get_cell(cells, cell + Vector2i(ox, oy)) == GridManager.CellType.TREE:
				return true
	return false


func _near_cliff(cells: PackedByteArray, cell: Vector2i) -> bool:
	var offsets: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	for offset: Vector2i in offsets:
		if _get_cell(cells, cell + offset) == GridManager.CellType.CLIFF:
			return true
	return false


func _material(color: Color) -> ShaderMaterial:
	return FogOfWarManager.make_fog_material(color)


func _is_playable(cell: Vector2i) -> bool:
	return cell.x >= 3 and cell.y >= 3 and cell.x <= 92 and cell.y <= 92


func _set_cell(cells: PackedByteArray, cell: Vector2i, cell_type: int) -> void:
	if cell.x < 0 or cell.y < 0 or cell.x >= GRID_WIDTH or cell.y >= GRID_HEIGHT:
		return
	cells[cell.y * GRID_WIDTH + cell.x] = cell_type


func _get_cell(cells: PackedByteArray, cell: Vector2i) -> int:
	if cell.x < 0 or cell.y < 0 or cell.x >= GRID_WIDTH or cell.y >= GRID_HEIGHT:
		return GridManager.CellType.CLIFF
	return int(cells[cell.y * GRID_WIDTH + cell.x])
