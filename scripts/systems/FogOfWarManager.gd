class_name FogOfWarManager
extends Node

const GRID_WIDTH: int = 96
const GRID_HEIGHT: int = 96
const CELL_SIZE: float = 2.0
const MAP_SIZE: float = 192.0
const TICK_SEC: float = 0.1
const BLOOD_WARD_VISION: float = 14.0
const BLOOD_SCENT_VISION: float = 6.0
const FOG_LERP: float = 0.55
const WORLD_FOG_SHADER_PATH: String = "res://assets/shaders/WorldFog.gdshader"

var grid_manager: GridManager = null
var building_manager: BuildingManager = null
var economy_manager: EconomyManager = null
var combat_manager: CombatManager = null
var ability_manager: AbilityManager = null

var human_vision: PackedByteArray = PackedByteArray()
var vampire_vision: PackedByteArray = PackedByteArray()
var human_true_sight: PackedByteArray = PackedByteArray()
var vampire_true_sight: PackedByteArray = PackedByteArray()

var fog_image: Image = null
var fog_image_texture: ImageTexture = null

var _tick_left: float = 0.0
var _match_started: bool = false
var _last_unit_visibility: Dictionary = {}
var _explored_human: PackedByteArray = PackedByteArray()
var _explored_vampire: PackedByteArray = PackedByteArray()
var _client_vision: PackedByteArray = PackedByteArray()
var _client_explored: PackedByteArray = PackedByteArray()
var _client_reveal_zones: Array[Dictionary] = []
var _building_memory: Dictionary = {}
var _pending_building_hp: Dictionary = {}
var _scent_ping_left: float = 0.0
var _scent_ping_from: Vector3 = Vector3.ZERO
var _scent_ping_to: Vector3 = Vector3.ZERO
var _fog_shader: Shader = null


func _ready() -> void:
	_ensure_grids()
	_ensure_fog_texture()
	_fog_shader = load(WORLD_FOG_SHADER_PATH) as Shader


func setup(
	grid: GridManager,
	buildings: BuildingManager,
	economy: EconomyManager,
	combat: CombatManager,
	abilities: AbilityManager
) -> void:
	grid_manager = grid
	building_manager = buildings
	economy_manager = economy
	combat_manager = combat
	ability_manager = abilities
	_ensure_grids()
	_ensure_fog_texture()
	_bind_fog_texture()
	_rebuild_client_fog(true)


func begin_match() -> void:
	_match_started = true
	_tick_left = 0.0
	_last_unit_visibility.clear()
	_building_memory.clear()
	_pending_building_hp.clear()
	_client_reveal_zones.clear()
	_scent_ping_left = 0.0
	_ensure_grids()
	_explored_human.fill(0)
	_explored_vampire.fill(0)
	_client_explored.fill(0)
	if fog_image != null:
		fog_image.fill(Color(0.0, 0.0, 0.0, 1.0))
		if fog_image_texture != null:
			fog_image_texture.update(fog_image)
	_bind_fog_texture()
	if _is_authority():
		_server_tick()
	_rebuild_client_fog(true)
	_apply_local_unit_visibility()
	_apply_building_and_ward_visibility()


func begin_sandbox() -> void:
	if NetworkManager.has_active_peer():
		return
	begin_match()


func on_unit_spawned(unit: UnitController) -> void:
	if unit == null:
		return
	if _is_authority():
		if not _match_started:
			_match_started = true
		_stamp_server_vision()
		_enforce_unit_visibility_for(unit)
	unit.apply_fog_visibility(local_unit_visible(unit) or unit.team == _local_team())


static func make_fog_material(base_color: Color) -> ShaderMaterial:
	var material: ShaderMaterial = ShaderMaterial.new()
	var shader: Shader = load(WORLD_FOG_SHADER_PATH) as Shader
	material.shader = shader
	material.set_shader_parameter("base_color", base_color)
	material.set_shader_parameter("map_size", Vector2(MAP_SIZE, MAP_SIZE))
	return material


static func apply_fog_shader(mesh_instance: MeshInstance3D, base_color: Color) -> void:
	if mesh_instance == null:
		return
	if mesh_instance.mesh == null:
		mesh_instance.material_override = _fog_material_from_source(mesh_instance.material_override, base_color)
		return
	var sources: Array[Material] = []
	for surface_idx: int in range(mesh_instance.mesh.get_surface_count()):
		sources.append(mesh_instance.get_active_material(surface_idx))
	mesh_instance.material_override = null
	for surface_idx: int in range(sources.size()):
		mesh_instance.set_surface_override_material(
			surface_idx,
			_fog_material_from_source(sources[surface_idx], base_color)
		)


static func apply_fog_to_tree(root: Node, fallback_color: Color) -> void:
	if root == null:
		return
	var mesh_instance: MeshInstance3D = root as MeshInstance3D
	if mesh_instance != null:
		apply_fog_shader(mesh_instance, fallback_color)
	for child: Node in root.get_children():
		apply_fog_to_tree(child, fallback_color)


static func mesh_uses_fog_shader(mesh_instance: MeshInstance3D) -> bool:
	if mesh_instance == null:
		return false
	var override_material: ShaderMaterial = mesh_instance.material_override as ShaderMaterial
	if override_material != null and override_material.shader != null:
		if override_material.shader.resource_path == WORLD_FOG_SHADER_PATH:
			return true
	if mesh_instance.mesh == null:
		return override_material != null
	for surface_idx: int in range(mesh_instance.mesh.get_surface_count()):
		var surface_material: ShaderMaterial = mesh_instance.get_surface_override_material(surface_idx) as ShaderMaterial
		if surface_material == null or surface_material.shader == null:
			return false
		if surface_material.shader.resource_path != WORLD_FOG_SHADER_PATH:
			return false
	return mesh_instance.mesh.get_surface_count() > 0 or override_material != null


static func _fog_material_from_source(source: Material, fallback_color: Color) -> ShaderMaterial:
	var material: ShaderMaterial = make_fog_material(fallback_color)
	var base_material: BaseMaterial3D = source as BaseMaterial3D
	if base_material == null:
		return material
	var tint: Color = fallback_color
	if fallback_color.is_equal_approx(Color.WHITE):
		tint = base_material.albedo_color
	else:
		tint = fallback_color
	material.set_shader_parameter("base_color", tint)
	if base_material.albedo_texture != null:
		material.set_shader_parameter("albedo_tex", base_material.albedo_texture)
		material.set_shader_parameter("base_color", base_material.albedo_color)
	return material


func fog_texture() -> ImageTexture:
	_ensure_fog_texture()
	return fog_image_texture


func scent_ping() -> Dictionary:
	return {
		"active": _scent_ping_left > 0.0,
		"from": _scent_ping_from,
		"to": _scent_ping_to,
		"left": _scent_ping_left,
	}


func note_client_reveal(style: String, from_pos: Vector3, to_pos: Vector3, radius: float, duration: float) -> void:
	if style == "flare" or style == "sun_flare":
		_client_reveal_zones.append({
			"position": to_pos,
			"radius": radius,
			"left": duration,
			"true_sight": true,
		})
	elif style == "scent":
		_scent_ping_from = from_pos
		_scent_ping_to = to_pos
		_scent_ping_left = duration
		_client_reveal_zones.append({
			"position": from_pos,
			"radius": radius + BLOOD_SCENT_VISION,
			"left": duration,
			"true_sight": false,
		})


func team_has_vision(team: int, world_pos: Vector3) -> bool:
	var grid: PackedByteArray = _vision_grid_for_team(team)
	return _grid_covers(grid, world_pos)


func effective_vision_radius(unit: UnitController) -> float:
	if unit == null:
		return 0.0
	return _unit_vision_radius(unit)


func team_can_see_unit(viewer_team: int, unit: UnitController) -> bool:
	if unit == null or not unit.is_alive:
		return false
	if unit.team == viewer_team:
		return true
	if _unit_is_mist(unit):
		return _true_sight_covers(viewer_team, unit.global_position)
	return team_has_vision(viewer_team, unit.global_position)


func is_locally_visible(world_pos: Vector3) -> bool:
	return _grid_covers(_client_vision, world_pos)


func is_locally_explored(world_pos: Vector3) -> bool:
	return _grid_covers(_client_explored, world_pos)


func local_unit_visible(unit: UnitController) -> bool:
	if unit == null or not unit.is_alive:
		return false
	if unit.team == _local_team():
		return true
	return team_can_see_unit(_local_team(), unit) if _is_authority() else _client_can_see_unit(unit)


func should_apply_building_update(building_id: int, team: int) -> bool:
	if team == _local_team():
		return true
	var building: BuildingEntity = null
	if building_manager != null:
		building = building_manager.get_building(building_id)
	if building == null:
		return is_locally_explored(Vector3.ZERO)
	if not _building_explored(building):
		return false
	return _building_currently_seen(building)


func remember_pending_building_hp(
	building_id: int,
	hp: float,
	max_hp: float,
	construction_left: float,
	upgrade_left: float
) -> void:
	_pending_building_hp[building_id] = {
		"hp": hp,
		"max_hp": max_hp,
		"construction_left": construction_left,
		"upgrade_left": upgrade_left,
	}


func send_rpc_to_seeing_peers(world_pos: Vector3, send_to_peer: Callable) -> void:
	send_rpc_to_seeing_peers_at(world_pos, world_pos, send_to_peer)


func send_rpc_to_seeing_peers_at(from_pos: Vector3, to_pos: Vector3, send_to_peer: Callable) -> void:
	if not send_to_peer.is_valid():
		return
	if not NetworkManager.has_active_peer():
		send_to_peer.call(1)
		return
	for peer_id: int in _connected_peer_ids():
		var team: int = _team_for_peer(peer_id)
		if _team_sees_event(team, from_pos, to_pos):
			send_to_peer.call(peer_id)


func send_rpc_to_team_or_seeing(world_pos: Vector3, always_team: int, send_to_peer: Callable) -> void:
	if not send_to_peer.is_valid():
		return
	if not NetworkManager.has_active_peer():
		send_to_peer.call(1)
		return
	for peer_id: int in _connected_peer_ids():
		var team: int = _team_for_peer(peer_id)
		if team == always_team or team_has_vision(team, world_pos):
			send_to_peer.call(peer_id)


func _process(delta: float) -> void:
	_tick_client_reveals(delta)
	if _scent_ping_left > 0.0:
		_scent_ping_left = maxf(_scent_ping_left - delta, 0.0)
	_tick_left -= delta
	if _tick_left > 0.0:
		_apply_building_and_ward_visibility()
		return
	_tick_left += TICK_SEC
	if _is_authority() and _match_started:
		_server_tick()
	_rebuild_client_fog(false)
	_apply_local_unit_visibility()
	_apply_building_and_ward_visibility()


func _server_tick() -> void:
	_stamp_server_vision()
	_enforce_unit_visibility()
	_drop_hidden_chases()
	_accumulate_explored_from_server()


func _stamp_server_vision() -> void:
	human_vision.fill(0)
	vampire_vision.fill(0)
	human_true_sight.fill(0)
	vampire_true_sight.fill(0)
	if combat_manager != null:
		for unit: UnitController in combat_manager.living_units():
			var radius: float = _unit_vision_radius(unit)
			if unit.team == GameManager.Team.HUMAN:
				_stamp_circle(human_vision, unit.global_position, radius)
			else:
				_stamp_circle(vampire_vision, unit.global_position, radius)
	if building_manager != null:
		for record_variant: Variant in building_manager.get_all_records():
			var record: Dictionary = record_variant
			if int(record.get("team", 0)) != GameManager.Team.HUMAN:
				continue
			var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
			if data == null:
				continue
			var origin: Vector2i = record.get("origin_cell", Vector2i.ZERO)
			var center: Vector3 = Vector3(96.0, 0.0, 96.0)
			if grid_manager != null:
				center = grid_manager.footprint_to_world_center(origin, data.footprint)
			_stamp_circle(human_vision, center, data.vision_radius)
			if data.true_sight:
				_stamp_circle(human_true_sight, center, data.vision_radius)
	if economy_manager != null:
		for ward: Dictionary in economy_manager.ward_records():
			var ward_pos: Vector3 = ward.get("position", Vector3.ZERO)
			_stamp_circle(vampire_vision, ward_pos, BLOOD_WARD_VISION)
	if ability_manager != null:
		for zone: Dictionary in ability_manager.reveal_zones():
			var zone_pos: Vector3 = zone.get("position", Vector3.ZERO)
			var zone_radius: float = float(zone.get("radius", 0.0))
			var zone_team: int = int(zone.get("team", GameManager.Team.HUMAN))
			if zone_team == GameManager.Team.HUMAN:
				_stamp_circle(human_vision, zone_pos, zone_radius)
				if bool(zone.get("true_sight", false)):
					_stamp_circle(human_true_sight, zone_pos, zone_radius)
			else:
				_stamp_circle(vampire_vision, zone_pos, zone_radius)
				if bool(zone.get("true_sight", false)):
					_stamp_circle(vampire_true_sight, zone_pos, zone_radius)


func _enforce_unit_visibility() -> void:
	if combat_manager == null:
		return
	for unit: UnitController in combat_manager.living_units():
		_enforce_unit_visibility_for(unit)


func _enforce_unit_visibility_for(unit: UnitController) -> void:
	if unit == null:
		return
	var peers: Array[int] = _connected_peer_ids()
	for peer_id: int in peers:
		var peer_team: int = _team_for_peer(peer_id)
		var can_see: bool = true
		if peer_team != unit.team:
			can_see = team_can_see_unit(peer_team, unit)
		if unit.synchronizer() != null and NetworkManager.has_active_peer():
			unit.synchronizer().set_visibility_for(peer_id, can_see)
		var key: String = "%d:%d" % [unit.unit_id, peer_id]
		var previous: bool = bool(_last_unit_visibility.get(key, not can_see))
		if previous != can_see or not _last_unit_visibility.has(key):
			_last_unit_visibility[key] = can_see
			if NetworkManager.has_active_peer():
				unit.rpc_set_fog_visibility.rpc_id(peer_id, can_see)
			elif peer_id == 1:
				unit.rpc_set_fog_visibility(can_see)


func _drop_hidden_chases() -> void:
	if combat_manager == null:
		return
	for unit: UnitController in combat_manager.living_units():
		var target_id: int = unit.chase_target_id()
		if target_id < 0:
			continue
		var target: UnitController = combat_manager.find_unit(target_id)
		if target == null or not target.is_alive:
			continue
		if team_can_see_unit(unit.team, target):
			continue
		unit.drop_hidden_chase(target.global_position)


func _rebuild_client_fog(snap: bool) -> void:
	_ensure_fog_texture()
	_client_vision.fill(0)
	_stamp_client_vision()
	var local_explored: PackedByteArray = _explored_for_team(_local_team())
	for y: int in range(GRID_HEIGHT):
		for x: int in range(GRID_WIDTH):
			var index: int = y * GRID_WIDTH + x
			var target_r: float = 255.0 if int(_client_vision[index]) == 1 else 0.0
			var current: Color = fog_image.get_pixel(x, y)
			var current_r: float = current.r * 255.0
			var next_r: float = target_r if snap else lerpf(current_r, target_r, FOG_LERP)
			if int(_client_vision[index]) == 1:
				_client_explored[index] = 1
				local_explored[index] = 1
			var next_g: float = 255.0 if int(_client_explored[index]) == 1 or int(local_explored[index]) == 1 else current.g * 255.0
			if next_g < next_r:
				next_g = next_r
			fog_image.set_pixel(x, y, Color(next_r / 255.0, next_g / 255.0, 0.0, 1.0))
	_store_explored_for_team(_local_team(), local_explored)
	fog_image_texture.update(fog_image)
	_bind_fog_texture()


func _stamp_client_vision() -> void:
	var local_team: int = _local_team()
	var units_root: Node = _units_root()
	if units_root != null:
		for child: Node in units_root.get_children():
			var unit: UnitController = child as UnitController
			if unit == null or not unit.is_alive or unit.team != local_team:
				continue
			_stamp_circle(_client_vision, unit.global_position, _unit_vision_radius(unit))
	if building_manager != null and local_team == GameManager.Team.HUMAN:
		for record_variant: Variant in building_manager.get_all_records():
			var record: Dictionary = record_variant
			if int(record.get("team", 0)) != GameManager.Team.HUMAN:
				continue
			var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
			if data == null:
				continue
			var origin: Vector2i = record.get("origin_cell", Vector2i.ZERO)
			var center: Vector3 = Vector3(96.0, 0.0, 96.0)
			if grid_manager != null:
				center = grid_manager.footprint_to_world_center(origin, data.footprint)
			_stamp_circle(_client_vision, center, data.vision_radius)
	if economy_manager != null and local_team == GameManager.Team.VAMPIRE:
		for ward: Dictionary in economy_manager.ward_records():
			_stamp_circle(_client_vision, ward.get("position", Vector3.ZERO), BLOOD_WARD_VISION)
	if ability_manager != null and _is_authority():
		for zone: Dictionary in ability_manager.reveal_zones():
			if int(zone.get("team", -1)) != local_team:
				continue
			_stamp_circle(_client_vision, zone.get("position", Vector3.ZERO), float(zone.get("radius", 0.0)))
	for zone: Dictionary in _client_reveal_zones:
		_stamp_circle(_client_vision, zone.get("position", Vector3.ZERO), float(zone.get("radius", 0.0)))


func _apply_local_unit_visibility() -> void:
	var units_root: Node = _units_root()
	if units_root == null:
		return
	var local_team: int = _local_team()
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null:
			continue
		var visible_now: bool = unit.is_alive and (unit.team == local_team or _client_can_see_unit(unit))
		unit.apply_fog_visibility(visible_now)


func _apply_building_and_ward_visibility() -> void:
	if building_manager != null and building_manager.buildings_root != null:
		for child: Node in building_manager.buildings_root.get_children():
			var building: BuildingEntity = child as BuildingEntity
			if building == null:
				continue
			_update_building_fog(building)
	if economy_manager == null or economy_manager.wards_root == null:
		return
	var local_team: int = _local_team()
	for ward: Dictionary in economy_manager.ward_records():
		var ward_id: int = int(ward.get("ward_id", 0))
		var node: Node3D = economy_manager.wards_root.get_node_or_null("Ward_%d" % ward_id) as Node3D
		if node == null:
			continue
		if local_team == GameManager.Team.VAMPIRE:
			node.visible = true
			continue
		node.visible = is_locally_visible(ward.get("position", Vector3.ZERO))


func _update_building_fog(building: BuildingEntity) -> void:
	if building.team == _local_team():
		building.set_fog_visible(true)
		_store_building_memory(building)
		_flush_pending_building_hp(building)
		return
	var explored: bool = _building_explored(building)
	if not explored:
		building.set_fog_visible(false)
		return
	building.set_fog_visible(true)
	if _building_currently_seen(building):
		_store_building_memory(building)
		_flush_pending_building_hp(building)
	else:
		_restore_building_memory(building)


func _flush_pending_building_hp(building: BuildingEntity) -> void:
	if not _pending_building_hp.has(building.building_id):
		return
	var pending: Dictionary = _pending_building_hp[building.building_id]
	building.apply_hp(
		float(pending.get("hp", building.hp)),
		float(pending.get("max_hp", building.max_hp)),
		float(pending.get("construction_left", building.construction_left)),
		float(pending.get("upgrade_left", building.upgrade_left))
	)
	_pending_building_hp.erase(building.building_id)
	_store_building_memory(building)


func _store_building_memory(building: BuildingEntity) -> void:
	_building_memory[building.building_id] = {
		"data_id": building.data_id,
		"hp": building.hp,
		"max_hp": building.max_hp,
		"construction_left": building.construction_left,
		"upgrade_left": building.upgrade_left,
	}


func _restore_building_memory(building: BuildingEntity) -> void:
	if not _building_memory.has(building.building_id):
		return
	var memory: Dictionary = _building_memory[building.building_id]
	var remembered_id: String = str(memory.get("data_id", building.data_id))
	if remembered_id != building.data_id:
		building.apply_upgrade(
			remembered_id,
			float(memory.get("hp", building.hp)),
			float(memory.get("max_hp", building.max_hp))
		)
	else:
		building.apply_hp(
			float(memory.get("hp", building.hp)),
			float(memory.get("max_hp", building.max_hp)),
			float(memory.get("construction_left", building.construction_left)),
			float(memory.get("upgrade_left", building.upgrade_left))
		)


func _building_explored(building: BuildingEntity) -> bool:
	for offset_y: int in range(building.footprint.y):
		for offset_x: int in range(building.footprint.x):
			var cell: Vector2i = building.origin_cell + Vector2i(offset_x, offset_y)
			if _cell_explored(cell):
				return true
	return false


func _building_currently_seen(building: BuildingEntity) -> bool:
	for offset_y: int in range(building.footprint.y):
		for offset_x: int in range(building.footprint.x):
			var cell: Vector2i = building.origin_cell + Vector2i(offset_x, offset_y)
			if _cell_visible(cell):
				return true
	return false


func _client_can_see_unit(unit: UnitController) -> bool:
	if unit == null or not unit.is_alive:
		return false
	if unit.team == _local_team():
		return true
	if _unit_is_mist(unit):
		return _client_true_sight_covers(unit.global_position)
	return is_locally_visible(unit.global_position)


func _client_true_sight_covers(world_pos: Vector3) -> bool:
	var local_team: int = _local_team()
	if local_team == GameManager.Team.HUMAN and building_manager != null:
		for record_variant: Variant in building_manager.get_all_records():
			var record: Dictionary = record_variant
			var data: BuildingData = GameDatabase.get_building(str(record.get("data_id", "")))
			if data == null or not data.true_sight:
				continue
			var origin: Vector2i = record.get("origin_cell", Vector2i.ZERO)
			var center: Vector3 = grid_manager.footprint_to_world_center(origin, data.footprint) if grid_manager != null else Vector3.ZERO
			if _xz_distance(center, world_pos) <= data.vision_radius:
				return true
	if ability_manager != null and _is_authority():
		for zone: Dictionary in ability_manager.reveal_zones():
			if int(zone.get("team", -1)) != local_team:
				continue
			if not bool(zone.get("true_sight", false)):
				continue
			if _xz_distance(zone.get("position", Vector3.ZERO), world_pos) <= float(zone.get("radius", 0.0)):
				return true
	for zone: Dictionary in _client_reveal_zones:
		if not bool(zone.get("true_sight", false)):
			continue
		if _xz_distance(zone.get("position", Vector3.ZERO), world_pos) <= float(zone.get("radius", 0.0)):
			return true
	return false


func _unit_vision_radius(unit: UnitController) -> float:
	var stats: UnitStatsData = GameDatabase.get_unit(unit.role_id)
	var radius: float = 14.0
	if stats != null:
		radius = stats.vision_radius
	if unit.vision_radius > 0.0:
		radius = unit.vision_radius
	if (unit.buff_flags & AbilityManager.BuffFlag.BLOOD_SCENT) != 0:
		radius += BLOOD_SCENT_VISION
	elif ability_manager != null and ability_manager.has_blood_scent(unit):
		radius += BLOOD_SCENT_VISION
	var day_night: DayNightManager = _day_night_manager()
	if day_night != null:
		radius += day_night.vision_bonus_for(unit)
	return radius


func _unit_is_mist(unit: UnitController) -> bool:
	if unit == null:
		return false
	if (unit.buff_flags & AbilityManager.BuffFlag.ETHEREAL_MIST) != 0:
		return true
	return ability_manager != null and ability_manager.is_ethereal(unit)


func _true_sight_covers(team: int, world_pos: Vector3) -> bool:
	var grid: PackedByteArray = human_true_sight if team == GameManager.Team.HUMAN else vampire_true_sight
	return _grid_covers(grid, world_pos)


func _team_sees_event(team: int, from_pos: Vector3, to_pos: Vector3) -> bool:
	return team_has_vision(team, from_pos) or team_has_vision(team, to_pos)


func _stamp_circle(grid: PackedByteArray, world_pos: Vector3, radius: float) -> void:
	if radius <= 0.0 or grid_manager == null:
		return
	var cell_radius: int = int(ceil(radius / CELL_SIZE)) + 1
	var center: Vector2i = grid_manager.world_to_cell(world_pos)
	for y: int in range(center.y - cell_radius, center.y + cell_radius + 1):
		for x: int in range(center.x - cell_radius, center.x + cell_radius + 1):
			var cell: Vector2i = Vector2i(x, y)
			if not grid_manager.in_bounds(cell):
				continue
			var cell_world: Vector3 = grid_manager.cell_to_world(cell)
			if _xz_distance(cell_world, world_pos) <= radius:
				grid[grid_manager.cell_index(cell)] = 1


func _grid_covers(grid: PackedByteArray, world_pos: Vector3) -> bool:
	if grid_manager == null or grid.is_empty():
		return false
	var cell: Vector2i = grid_manager.world_to_cell(world_pos)
	if not grid_manager.in_bounds(cell):
		return false
	return int(grid[grid_manager.cell_index(cell)]) == 1


func _cell_visible(cell: Vector2i) -> bool:
	if grid_manager == null or not grid_manager.in_bounds(cell) or _client_vision.is_empty():
		return false
	return int(_client_vision[grid_manager.cell_index(cell)]) == 1


func _cell_explored(cell: Vector2i) -> bool:
	if grid_manager == null or not grid_manager.in_bounds(cell) or _client_explored.is_empty():
		return false
	return int(_client_explored[grid_manager.cell_index(cell)]) == 1


func _vision_grid_for_team(team: int) -> PackedByteArray:
	if _is_authority() and _match_started:
		return human_vision if team == GameManager.Team.HUMAN else vampire_vision
	if team == _local_team():
		return _client_vision
	return human_vision if team == GameManager.Team.HUMAN else vampire_vision


func _accumulate_explored_from_server() -> void:
	for i: int in range(human_vision.size()):
		if int(human_vision[i]) == 1:
			_explored_human[i] = 1
		if int(vampire_vision[i]) == 1:
			_explored_vampire[i] = 1


func _explored_for_team(team: int) -> PackedByteArray:
	return _explored_human if team == GameManager.Team.HUMAN else _explored_vampire


func _store_explored_for_team(team: int, explored: PackedByteArray) -> void:
	if team == GameManager.Team.HUMAN:
		_explored_human = explored
	else:
		_explored_vampire = explored


func _tick_client_reveals(delta: float) -> void:
	var remaining: Array[Dictionary] = []
	for zone: Dictionary in _client_reveal_zones:
		zone["left"] = float(zone.get("left", 0.0)) - delta
		if float(zone["left"]) > 0.0:
			remaining.append(zone)
	_client_reveal_zones = remaining


func _ensure_grids() -> void:
	var size: int = GRID_WIDTH * GRID_HEIGHT
	if human_vision.size() != size:
		human_vision.resize(size)
		vampire_vision.resize(size)
		human_true_sight.resize(size)
		vampire_true_sight.resize(size)
		_explored_human.resize(size)
		_explored_vampire.resize(size)
		_client_vision.resize(size)
		_client_explored.resize(size)
		human_vision.fill(0)
		vampire_vision.fill(0)
		human_true_sight.fill(0)
		vampire_true_sight.fill(0)
		_explored_human.fill(0)
		_explored_vampire.fill(0)
		_client_vision.fill(0)
		_client_explored.fill(0)


func _ensure_fog_texture() -> void:
	if fog_image == null:
		fog_image = Image.create(GRID_WIDTH, GRID_HEIGHT, false, Image.FORMAT_RG8)
		fog_image.fill(Color(0.0, 0.0, 0.0, 1.0))
	if fog_image_texture == null:
		fog_image_texture = ImageTexture.create_from_image(fog_image)


func _bind_fog_texture() -> void:
	if fog_image_texture == null:
		return
	RenderingServer.global_shader_parameter_set("fog_tex", fog_image_texture)


func _day_night_manager() -> DayNightManager:
	var world: Node = _world_node()
	if world == null:
		return null
	return world.get_node_or_null("Systems/DayNightManager") as DayNightManager


func _world_node() -> Node:
	var node: Node = self
	while node != null:
		if node.get_node_or_null("Units") != null and node.get_node_or_null("Systems") != null:
			return node
		node = node.get_parent()
	if get_tree() != null:
		return get_tree().current_scene
	return null


func _units_root() -> Node:
	var world: Node = _world_node()
	if world == null:
		return null
	return world.get_node_or_null("Units")


func _connected_peer_ids() -> Array[int]:
	var ids: Array[int] = [1]
	if not NetworkManager.has_active_peer():
		return ids
	for peer_id: int in multiplayer.get_peers():
		if not ids.has(peer_id):
			ids.append(peer_id)
	ids.sort()
	return ids


func _team_for_peer(peer_id: int) -> int:
	if GameManager.players.has(peer_id):
		var entry: Dictionary = GameManager.players[peer_id]
		var team: int = int(entry.get("team", -1))
		if team == GameManager.Team.HUMAN or team == GameManager.Team.VAMPIRE:
			return team
	if peer_id == multiplayer.get_unique_id() or not NetworkManager.has_active_peer():
		return GameManager.local_team
	return GameManager.Team.HUMAN


func _local_team() -> int:
	if not NetworkManager.has_active_peer():
		return GameManager.Team.HUMAN
	return GameManager.local_team


func _xz_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return multiplayer.is_server()
