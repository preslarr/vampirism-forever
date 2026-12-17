class_name MapBlueprint
extends RefCounted

const GRID_WIDTH: int = 96
const GRID_HEIGHT: int = 96
const CELL_SIZE: float = 2.0
const CLIFF_HEIGHT: float = 3.0
const GATE_HEIGHT: float = 3.4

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

var pockets: Array[Dictionary] = []


func _init() -> void:
	pockets = _build_pocket_defs()


func build_cells() -> PackedByteArray:
	var cells: PackedByteArray = PackedByteArray()
	cells.resize(GRID_WIDTH * GRID_HEIGHT)
	cells.fill(GridManager.CellType.GROUND)

	_paint_boundary(cells)
	_paint_sanctum(cells)
	_paint_no_build_buffer(cells)
	_paint_spawn_pads(cells)
	for pocket: Dictionary in pockets:
		_paint_pocket(cells, pocket)
	_paint_groves(cells)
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
	var cliff_root: Node3D = Node3D.new()
	cliff_root.name = "Cliffs"
	map_root.add_child(cliff_root)
	var tree_root: Node3D = Node3D.new()
	tree_root.name = "Trees"
	map_root.add_child(tree_root)
	var gate_root: Node3D = Node3D.new()
	gate_root.name = "SanctumGates"
	map_root.add_child(gate_root)

	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			var cell_type: int = int(cells[y * GRID_WIDTH + x])
			if cell_type == GridManager.CellType.CLIFF:
				_spawn_cliff(cliff_root, cell)
			elif cell_type == GridManager.CellType.TREE:
				_spawn_tree(tree_root, cell)
			elif cell_type == GridManager.CellType.SANCTUM_GATE:
				_spawn_gate(gate_root, cell)

	_spawn_altar(map_root)


func _build_pocket_defs() -> Array[Dictionary]:
	var defs: Array[Dictionary] = []
	defs.append(_corner_pocket("NW", Rect2i(4, 4, 14, 14), "south", [
		Vector2i(4, 4), Vector2i(5, 4), Vector2i(6, 4),
		Vector2i(4, 5), Vector2i(5, 5), Vector2i(4, 6),
	]))
	defs.append(_corner_pocket("NE", Rect2i(78, 4, 14, 14), "south", [
		Vector2i(91, 4), Vector2i(90, 4), Vector2i(89, 4),
		Vector2i(91, 5), Vector2i(90, 5), Vector2i(91, 6),
	]))
	defs.append(_corner_pocket("SW", Rect2i(4, 78, 14, 14), "north", [
		Vector2i(4, 91), Vector2i(5, 91), Vector2i(6, 91),
		Vector2i(4, 90), Vector2i(5, 90), Vector2i(4, 89),
	]))
	defs.append(_corner_pocket("SE", Rect2i(78, 78, 14, 14), "north", [
		Vector2i(91, 91), Vector2i(90, 91), Vector2i(89, 91),
		Vector2i(91, 90), Vector2i(90, 90), Vector2i(91, 89),
	]))
	defs.append(_cardinal_pocket("N", Rect2i(40, 8, 16, 12), "south", _rect_trees(43, 47, 8, 9)))
	defs.append(_cardinal_pocket("S", Rect2i(40, 76, 16, 12), "north", _rect_trees(43, 47, 86, 87)))
	defs.append(_cardinal_pocket("W", Rect2i(8, 40, 12, 16), "east", _rect_trees(8, 9, 43, 47)))
	defs.append(_cardinal_pocket("E", Rect2i(76, 40, 12, 16), "west", _rect_trees(86, 87, 43, 47)))
	return defs


func _corner_pocket(pocket_name: String, rect: Rect2i, choke_side: String, trees: Array) -> Dictionary:
	var typed_trees: Array[Vector2i] = []
	for tree_variant: Variant in trees:
		typed_trees.append(tree_variant as Vector2i)
	return {
		"name": pocket_name,
		"rect": rect,
		"choke_side": choke_side,
		"choke_width": 2,
		"trees": typed_trees,
	}


func _cardinal_pocket(pocket_name: String, rect: Rect2i, choke_side: String, trees: Array[Vector2i]) -> Dictionary:
	return {
		"name": pocket_name,
		"rect": rect,
		"choke_side": choke_side,
		"choke_width": 3,
		"trees": trees,
	}


func _rect_trees(x0: int, x1: int, y0: int, y1: int) -> Array[Vector2i]:
	var trees: Array[Vector2i] = []
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			trees.append(Vector2i(x, y))
	return trees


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
			if _get_cell(cells, cell) == GridManager.CellType.GROUND:
				_set_cell(cells, cell, GridManager.CellType.NO_BUILD)


func _paint_spawn_pads(cells: PackedByteArray) -> void:
	for pad: Vector2i in SPAWN_PADS:
		_set_cell(cells, pad, GridManager.CellType.NO_BUILD)


func _paint_pocket(cells: PackedByteArray, pocket: Dictionary) -> void:
	var rect: Rect2i = pocket["rect"]
	var choke_side: String = str(pocket["choke_side"])
	var choke_width: int = int(pocket["choke_width"])
	var choke_cells: Array[Vector2i] = _choke_cells(rect, choke_side, choke_width)

	var shell_min: Vector2i = rect.position - Vector2i(1, 1)
	var shell_max: Vector2i = rect.position + rect.size
	for y: int in range(shell_min.y, shell_max.y + 1):
		for x: int in range(shell_min.x, shell_max.x + 1):
			var cell: Vector2i = Vector2i(x, y)
			var inside: bool = rect.has_point(cell)
			if inside:
				_set_cell(cells, cell, GridManager.CellType.GROUND)
			elif not choke_cells.has(cell):
				_set_cell(cells, cell, GridManager.CellType.CLIFF)

	for choke: Vector2i in choke_cells:
		_set_cell(cells, choke, GridManager.CellType.GROUND)
		for depth: int in range(1, 3):
			var road: Vector2i = choke + _outward_step(choke_side) * depth
			if _get_cell(cells, road) == GridManager.CellType.GROUND:
				_set_cell(cells, road, GridManager.CellType.NO_BUILD)

	var trees: Array = pocket["trees"]
	for tree_variant: Variant in trees:
		var tree: Vector2i = tree_variant as Vector2i
		_set_cell(cells, tree, GridManager.CellType.TREE)


func _paint_groves(cells: PackedByteArray) -> void:
	var groves: Array[Rect2i] = [
		Rect2i(27, 27, 4, 2),
		Rect2i(65, 27, 4, 2),
		Rect2i(27, 67, 4, 2),
		Rect2i(65, 67, 4, 2),
	]
	for grove: Rect2i in groves:
		for y: int in range(grove.position.y, grove.position.y + grove.size.y):
			for x: int in range(grove.position.x, grove.position.x + grove.size.x):
				_set_cell(cells, Vector2i(x, y), GridManager.CellType.TREE)


func _choke_cells(rect: Rect2i, choke_side: String, choke_width: int) -> Array[Vector2i]:
	var cells_out: Array[Vector2i] = []
	if choke_side == "south" or choke_side == "north":
		var start_x: int = rect.position.x + int(ceil(float(rect.size.x - choke_width) / 2.0))
		var wall_y: int = rect.position.y + rect.size.y if choke_side == "south" else rect.position.y - 1
		for i: int in range(choke_width):
			cells_out.append(Vector2i(start_x + i, wall_y))
	else:
		var start_y: int = rect.position.y + int(ceil(float(rect.size.y - choke_width) / 2.0))
		var wall_x: int = rect.position.x + rect.size.x if choke_side == "east" else rect.position.x - 1
		for i: int in range(choke_width):
			cells_out.append(Vector2i(wall_x, start_y + i))
	return cells_out


func _outward_step(choke_side: String) -> Vector2i:
	match choke_side:
		"south":
			return Vector2i(0, 1)
		"north":
			return Vector2i(0, -1)
		"east":
			return Vector2i(1, 0)
		"west":
			return Vector2i(-1, 0)
		_:
			return Vector2i.ZERO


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
	mesh_instance.material_override = _material(Color(0.36, 0.48, 0.28))
	body.add_child(mesh_instance)
	map_root.add_child(body)


func _spawn_cliff(parent: Node3D, cell: Vector2i) -> void:
	var center: Vector3 = Vector3((float(cell.x) + 0.5) * CELL_SIZE, CLIFF_HEIGHT * 0.5, (float(cell.y) + 0.5) * CELL_SIZE)
	_spawn_box_body(
		parent,
		"Cliff_%d_%d" % [cell.x, cell.y],
		center,
		Vector3(CELL_SIZE, CLIFF_HEIGHT, CELL_SIZE),
		Color(0.28, 0.24, 0.22),
		32
	)


func _spawn_gate(parent: Node3D, cell: Vector2i) -> void:
	var center: Vector3 = Vector3((float(cell.x) + 0.5) * CELL_SIZE, GATE_HEIGHT * 0.5, (float(cell.y) + 0.5) * CELL_SIZE)
	_spawn_box_body(
		parent,
		"Gate_%d_%d" % [cell.x, cell.y],
		center,
		Vector3(CELL_SIZE, GATE_HEIGHT, CELL_SIZE),
		Color(0.45, 0.12, 0.12),
		32
	)


func _spawn_tree(parent: Node3D, cell: Vector2i) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Tree_%d_%d" % [cell.x, cell.y]
	body.collision_layer = 16
	body.collision_mask = 0
	var center_xz: Vector3 = Vector3((float(cell.x) + 0.5) * CELL_SIZE, 0.0, (float(cell.y) + 0.5) * CELL_SIZE)
	body.position = center_xz

	var shape: CollisionShape3D = CollisionShape3D.new()
	var cylinder: CylinderShape3D = CylinderShape3D.new()
	cylinder.radius = 0.7
	cylinder.height = 2.4
	shape.shape = cylinder
	shape.position = Vector3(0.0, 1.2, 0.0)
	body.add_child(shape)

	var trunk: MeshInstance3D = MeshInstance3D.new()
	var trunk_mesh: CylinderMesh = CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.28
	trunk_mesh.height = 1.3
	trunk.mesh = trunk_mesh
	trunk.position = Vector3(0.0, 0.65, 0.0)
	trunk.material_override = _material(Color(0.36, 0.22, 0.12))
	body.add_child(trunk)

	var crown: MeshInstance3D = MeshInstance3D.new()
	var crown_mesh: CylinderMesh = CylinderMesh.new()
	crown_mesh.top_radius = 0.05
	crown_mesh.bottom_radius = 0.85
	crown_mesh.height = 1.8
	crown.mesh = crown_mesh
	crown.position = Vector3(0.0, 1.9, 0.0)
	crown.material_override = _material(Color(0.16, 0.42, 0.18))
	body.add_child(crown)
	parent.add_child(body)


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
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.7
	mesh.bottom_radius = 0.9
	mesh.height = 1.2
	mesh_instance.mesh = mesh
	mesh_instance.position = Vector3(0.0, 0.6, 0.0)
	mesh_instance.material_override = _material(Color(0.55, 0.08, 0.1))
	altar.add_child(mesh_instance)
	map_root.add_child(altar)


func _spawn_box_body(
	parent: Node3D,
	node_name: String,
	center: Vector3,
	size: Vector3,
	color: Color,
	layer: int
) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = center
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material(color)
	body.add_child(mesh_instance)
	parent.add_child(body)


func _material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	return material


func _set_cell(cells: PackedByteArray, cell: Vector2i, cell_type: int) -> void:
	if cell.x < 0 or cell.y < 0 or cell.x >= GRID_WIDTH or cell.y >= GRID_HEIGHT:
		return
	cells[cell.y * GRID_WIDTH + cell.x] = cell_type


func _get_cell(cells: PackedByteArray, cell: Vector2i) -> int:
	if cell.x < 0 or cell.y < 0 or cell.x >= GRID_WIDTH or cell.y >= GRID_HEIGHT:
		return GridManager.CellType.CLIFF
	return int(cells[cell.y * GRID_WIDTH + cell.x])
