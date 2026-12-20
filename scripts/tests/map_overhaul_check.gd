extends Node

const GAME_WORLD_PATH: String = "res://scenes/main/GameWorld.tscn"

var _failures: PackedStringArray = PackedStringArray()
var _notes: PackedStringArray = PackedStringArray()


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_check_layout_and_pathing()
	await _check_game_world_load()
	_print_report()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check_layout_and_pathing() -> void:
	var blueprint: MapBlueprint = MapBlueprint.new()
	var cells: PackedByteArray = blueprint.build_cells()
	_expect(cells.size() == GridManager.GRID_WIDTH * GridManager.GRID_HEIGHT, "Map cell count must be 96x96")
	_expect(blueprint.pockets.size() == 8, "Map must keep exactly 8 base pockets")

	var archetypes: Dictionary = {}
	for pocket: Dictionary in blueprint.pockets:
		archetypes[str(pocket.get("archetype", ""))] = true
	_expect(archetypes.has("tight"), "Need tight single-choke coves")
	_expect(archetypes.has("gauntlet"), "Need curved/L gauntlet pockets")
	_expect(archetypes.has("eco"), "Need high-risk eco pockets")

	var host: Node = Node.new()
	host.name = "MapCheckHost"
	add_child(host)
	var grid: GridManager = GridManager.new()
	grid.name = "GridManager"
	host.add_child(grid)
	var pathfinding: PathfindingManager = PathfindingManager.new()
	pathfinding.name = "PathfindingManager"
	host.add_child(pathfinding)
	var trees: Array[Vector2i] = blueprint.collect_trees(cells)
	grid.load_cells(cells, trees)
	pathfinding.setup(grid)

	_check_spawns(grid)
	_check_human_reach(grid, pathfinding, blueprint)
	_check_headstart_sanctum_lock(grid, pathfinding)
	grid.open_sanctum_gates()
	pathfinding.rebuild()
	_check_vampire_reach(grid, pathfinding, blueprint)
	_check_siege_when_walled(grid, pathfinding, blueprint)
	_check_map_meshes(blueprint, cells, host)

	host.free()


func _check_spawns(grid: GridManager) -> void:
	for pad: Vector2i in MapBlueprint.SPAWN_PADS:
		var cell_type: int = grid.get_cell(pad)
		_expect(
			cell_type != GridManager.CellType.CLIFF and cell_type != GridManager.CellType.TREE,
			"Human spawn %s overlaps cliff/tree" % str(pad)
		)
		_expect(grid.is_walkable(pad), "Human spawn %s must be walkable" % str(pad))
	_expect(grid.get_cell(Vector2i(48, 48)) == GridManager.CellType.SANCTUM_FLOOR, "Sanctum center must stay SANCTUM_FLOOR")
	_expect(grid.is_walkable(Vector2i(48, 48)), "Vampire sanctum spawn must be walkable")


func _check_human_reach(grid: GridManager, pathfinding: PathfindingManager, blueprint: MapBlueprint) -> void:
	for pad: Vector2i in MapBlueprint.SPAWN_PADS:
		for pocket: Dictionary in blueprint.pockets:
			var sample: Vector2i = blueprint.pocket_sample_cell(pocket)
			var result: Dictionary = pathfinding.find_unit_path(
				grid.cell_to_world(pad),
				grid.cell_to_world(sample),
				false
			)
			var waypoints: PackedVector3Array = result.get("waypoints", PackedVector3Array())
			_expect(
				_path_reaches(grid, waypoints, sample),
				"Human spawn %s cannot reach %s" % [str(pad), str(pocket.get("name", "?"))]
			)


func _check_headstart_sanctum_lock(grid: GridManager, pathfinding: PathfindingManager) -> void:
	var result: Dictionary = pathfinding.find_unit_path(
		grid.cell_to_world(Vector2i(48, 48)),
		grid.cell_to_world(Vector2i(48, 34)),
		true
	)
	var waypoints: PackedVector3Array = result.get("waypoints", PackedVector3Array())
	_expect(
		not _path_reaches(grid, waypoints, Vector2i(48, 34)),
		"Vampires must not leave the Sanctum while gates are locked"
	)


func _check_vampire_reach(grid: GridManager, pathfinding: PathfindingManager, blueprint: MapBlueprint) -> void:
	for pocket: Dictionary in blueprint.pockets:
		var sample: Vector2i = blueprint.pocket_sample_cell(pocket)
		var result: Dictionary = pathfinding.find_unit_path(
			grid.cell_to_world(Vector2i(48, 48)),
			grid.cell_to_world(sample),
			true
		)
		var waypoints: PackedVector3Array = result.get("waypoints", PackedVector3Array())
		_expect(
			_path_reaches(grid, waypoints, sample),
			"Vampire cannot path from Sanctum to %s after gates open" % str(pocket.get("name", "?"))
		)


func _check_siege_when_walled(grid: GridManager, pathfinding: PathfindingManager, blueprint: MapBlueprint) -> void:
	var next_id: int = 1
	for pocket: Dictionary in blueprint.pockets:
		var chokes: Array[Vector2i] = blueprint.pocket_choke_cells(pocket)
		_expect(not chokes.is_empty(), "%s must declare choke cells" % str(pocket.get("name", "?")))
		for choke: Vector2i in chokes:
			grid.occupy_footprint(choke, Vector2i(1, 1), next_id)
			next_id += 1
		pathfinding.rebuild()
		var sample: Vector2i = blueprint.pocket_sample_cell(pocket)
		var walk_result: Dictionary = pathfinding.find_unit_path(
			grid.cell_to_world(Vector2i(48, 48)),
			grid.cell_to_world(sample),
			false
		)
		var walk_points: PackedVector3Array = walk_result.get("waypoints", PackedVector3Array())
		_expect(
			not _path_reaches(grid, walk_points, sample),
			"Walled %s should block walk pathing" % str(pocket.get("name", "?"))
		)
		var siege_result: Dictionary = pathfinding.find_unit_path(
			grid.cell_to_world(Vector2i(48, 48)),
			grid.cell_to_world(sample),
			true
		)
		var blocking_id: int = int(siege_result.get("blocking_building_id", -1))
		_expect(
			blocking_id != -1,
			"Vampire siege path to walled %s must target a blocking wall" % str(pocket.get("name", "?"))
		)
		for choke: Vector2i in chokes:
			grid.release_footprint(choke, Vector2i(1, 1))
		pathfinding.rebuild()


func _check_map_meshes(blueprint: MapBlueprint, cells: PackedByteArray, host: Node) -> void:
	var map_root: Node3D = Node3D.new()
	map_root.name = "MapRoot"
	host.add_child(map_root)
	blueprint.spawn_greybox(map_root, cells)
	var mesh_count: int = 0
	var missing: int = 0
	var stack: Array[Node] = [map_root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child: Node in node.get_children():
			stack.append(child)
		var mesh_instance: MeshInstance3D = node as MeshInstance3D
		if mesh_instance == null:
			continue
		mesh_count += 1
		if not FogOfWarManager.mesh_uses_fog_shader(mesh_instance):
			missing += 1
			if missing <= 8:
				_failures.append("Map mesh missing fog shader: %s" % mesh_instance.get_path())
	_expect(mesh_count > 0, "Map must spawn terrain/cliff/tree meshes")
	_expect(missing == 0, "All map meshes must use WorldFog.gdshader (%d missing of %d)" % [missing, mesh_count])
	_notes.append("Fog-shaded map meshes: %d" % mesh_count)
	_notes.append("Tree cells: %d" % blueprint.collect_trees(cells).size())


func _check_game_world_load() -> void:
	var packed: PackedScene = load(GAME_WORLD_PATH) as PackedScene
	_expect(packed != null, "GameWorld.tscn must load")
	if packed == null:
		return
	var world: Node = packed.instantiate()
	_expect(world != null, "GameWorld.tscn must instantiate")
	if world == null:
		return
	add_child(world)
	await get_tree().process_frame
	await get_tree().process_frame
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	_expect(grid != null and not grid.cells.is_empty(), "GameWorld must build GridManager cells")
	if grid != null:
		_expect(grid.get_cell(Vector2i(48, 48)) == GridManager.CellType.SANCTUM_FLOOR, "Loaded GameWorld sanctum mismatch")
		_expect(grid.is_walkable(Vector2i(10, 10)), "NW pocket interior should be walkable in GameWorld")
	var map_root: Node = world.get_node_or_null("MapRoot")
	_expect(map_root != null and map_root.get_child_count() > 0, "GameWorld MapRoot must spawn map geometry")
	world.queue_free()
	await get_tree().process_frame


func _path_reaches(grid: GridManager, waypoints: PackedVector3Array, target: Vector2i) -> bool:
	if waypoints.is_empty():
		return false
	var last: Vector2i = grid.world_to_cell(waypoints[waypoints.size() - 1])
	return last == target or (absi(last.x - target.x) + absi(last.y - target.y) <= 1)


func _expect(condition: bool, message: String) -> void:
	if condition:
		return
	_failures.append(message)


func _print_report() -> void:
	print("=== Map Overhaul Check ===")
	for note: String in _notes:
		print("NOTE: %s" % note)
	if _failures.is_empty():
		print("PASS: layout, pathfinding, siege, fog, and GameWorld load")
		return
	print("FAIL: %d issue(s)" % _failures.size())
	for failure: String in _failures:
		print(" - %s" % failure)
