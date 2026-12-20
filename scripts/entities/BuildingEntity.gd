class_name BuildingEntity
extends StaticBody3D

const BUILDING_SCENE_PATH: String = "res://scenes/buildings/Building.tscn"
const HP_BAR_WIDTH: float = 1.6
const PROGRESS_BAR_WIDTH: float = 1.6

var building_id: int = 0
var data_id: String = "wall_t1"
var owner_peer_id: int = 1
var team: int = 0
var origin_cell: Vector2i = Vector2i.ZERO
var footprint: Vector2i = Vector2i(1, 1)
var hp: float = 300.0
var max_hp: float = 300.0
var constructing: bool = false
var construction_left: float = 0.0
var construction_total: float = 1.0
var upgrading: bool = false
var upgrade_left: float = 0.0
var upgrade_total: float = 3.0
var last_damaged_time: float = -1000.0
var invested_lumber: int = 0
var invested_gold: int = 0

var _mesh_instance: MeshInstance3D = null
var _visual_root: Node3D = null
var _visual_data_id: String = ""
var _collision_shape: CollisionShape3D = null
var _announced_spawn: bool = false
var _hp_bar_root: Node3D = null
var _hp_fill: MeshInstance3D = null
var _progress_root: Node3D = null
var _progress_fill: MeshInstance3D = null
var _data: BuildingData = null
var _combat_manager: CombatManager = null
var _attack_cd_left: float = 0.0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 0
	_ensure_visuals()
	if building_id > 0:
		refresh_visuals()
	if not tree_exiting.is_connected(_on_building_exiting):
		tree_exiting.connect(_on_building_exiting)
	if _combat_manager == null:
		var world: Node = get_tree().current_scene
		if world != null:
			bind_combat(world.get_node_or_null("Systems/CombatManager") as CombatManager)


func bind_combat(combat: CombatManager) -> void:
	_combat_manager = combat


func configure(record: Dictionary) -> void:
	building_id = int(record.get("building_id", 0))
	data_id = str(record.get("data_id", "wall_t1"))
	owner_peer_id = int(record.get("owner_peer_id", 1))
	team = int(record.get("team", 0))
	origin_cell = record.get("origin_cell", Vector2i.ZERO)
	hp = float(record.get("hp", 1.0))
	max_hp = float(record.get("max_hp", 1.0))
	constructing = bool(record.get("constructing", false))
	construction_left = float(record.get("construction_left", 0.0))
	construction_total = float(record.get("construction_total", 1.0))
	upgrading = bool(record.get("upgrading", false))
	upgrade_left = float(record.get("upgrade_left", 0.0))
	upgrade_total = float(record.get("upgrade_total", 3.0))
	last_damaged_time = float(record.get("last_damaged_time", -1000.0))
	invested_lumber = int(record.get("invested_lumber", 0))
	invested_gold = int(record.get("invested_gold", 0))
	name = "Bldg_%d" % building_id
	_data = GameDatabase.get_building(data_id)
	if _data != null:
		footprint = _data.footprint
	_ensure_visuals()
	_place_on_grid()
	refresh_visuals()
	if not _announced_spawn:
		_announced_spawn = true
		AudioDirector.play_world(AudioDirector.SFX_BUILDING_PLACE, footprint_center())


func apply_hp(next_hp: float, next_max_hp: float, next_construction_left: float, next_upgrade_left: float) -> void:
	hp = next_hp
	max_hp = next_max_hp
	construction_left = next_construction_left
	upgrade_left = next_upgrade_left
	constructing = construction_left > 0.0
	upgrading = upgrade_left > 0.0
	refresh_visuals()


func apply_upgrade(next_data_id: String, next_hp: float, next_max_hp: float) -> void:
	data_id = next_data_id
	hp = next_hp
	max_hp = next_max_hp
	upgrading = false
	upgrade_left = 0.0
	constructing = false
	construction_left = 0.0
	_data = GameDatabase.get_building(data_id)
	if _data != null:
		footprint = _data.footprint
	refresh_visuals()
	AudioDirector.play_world(AudioDirector.SFX_BUILDING_UPGRADE, footprint_center())


func set_upgrade_started(next_upgrade_total: float) -> void:
	upgrading = true
	upgrade_total = next_upgrade_total
	upgrade_left = next_upgrade_total
	refresh_visuals()


func footprint_center() -> Vector3:
	return Vector3(
		(float(origin_cell.x) + float(footprint.x) * 0.5) * 2.0,
		0.0,
		(float(origin_cell.y) + float(footprint.y) * 0.5) * 2.0
	)


func distance_to_unit(unit_pos: Vector3) -> float:
	var min_x: float = float(origin_cell.x) * 2.0
	var min_z: float = float(origin_cell.y) * 2.0
	var max_x: float = float(origin_cell.x + footprint.x) * 2.0
	var max_z: float = float(origin_cell.y + footprint.y) * 2.0
	var closest_x: float = clampf(unit_pos.x, min_x, max_x)
	var closest_z: float = clampf(unit_pos.z, min_z, max_z)
	return Vector2(unit_pos.x - closest_x, unit_pos.z - closest_z).length()


func is_damaged() -> bool:
	return hp < max_hp - 0.01


func set_fog_visible(show_building: bool) -> void:
	visible = show_building
	collision_layer = 8 if show_building else 0


func _tower_can_see(target: UnitController) -> bool:
	if target == null:
		return false
	var world: Node = get_tree().current_scene
	if world == null:
		return true
	var fog: FogOfWarManager = world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager
	if fog == null:
		if _data != null and target.is_ethereal() and not _data.true_sight:
			return false
		return true
	if target.is_ethereal():
		if _data == null or not _data.true_sight:
			return false
		return fog.team_can_see_unit(team, target) or fog.team_has_vision(team, target.global_position)
	return fog.team_can_see_unit(team, target)


func refresh_visuals() -> void:
	_ensure_visuals()
	if _data == null:
		_data = GameDatabase.get_building(data_id)
	var height: float = 2.0
	var color: Color = Color.GRAY
	if _data != null:
		height = _data.mesh_height
		color = _data.color
		footprint = _data.footprint
	var size: Vector3 = Vector3(float(footprint.x) * 1.9, height, float(footprint.y) * 1.9)
	if _visual_root != null and _visual_data_id != data_id:
		ArtLibrary.attach_building_visual(_visual_root, data_id, footprint, height, color)
		_visual_data_id = data_id
	if _visual_root == null:
		return
	if constructing:
		_visual_root.scale = Vector3(1.0, 0.55, 1.0)
	else:
		_visual_root.scale = Vector3.ONE

	var shape: BoxShape3D = _collision_shape.shape as BoxShape3D
	if shape == null:
		shape = BoxShape3D.new()
		_collision_shape.shape = shape
	shape.size = size
	_collision_shape.position = Vector3(0.0, height * 0.5, 0.0)

	var show_hp: bool = is_damaged()
	_hp_bar_root.visible = show_hp
	_hp_bar_root.position = Vector3(0.0, height + 0.35, 0.0)
	var hp_ratio: float = 0.0
	if max_hp > 0.0:
		hp_ratio = clampf(hp / max_hp, 0.0, 1.0)
	_hp_fill.scale = Vector3(maxf(hp_ratio, 0.02), 1.0, 1.0)
	_hp_fill.position = Vector3((-HP_BAR_WIDTH * 0.5) + (HP_BAR_WIDTH * hp_ratio * 0.5), 0.0, 0.02)

	var show_progress: bool = constructing or upgrading
	_progress_root.visible = show_progress
	_progress_root.position = Vector3(0.0, height + 0.62, 0.0)
	var progress_ratio: float = 1.0
	if constructing and construction_total > 0.0:
		progress_ratio = clampf(1.0 - (construction_left / construction_total), 0.0, 1.0)
	elif upgrading and upgrade_total > 0.0:
		progress_ratio = clampf(1.0 - (upgrade_left / upgrade_total), 0.0, 1.0)
	_progress_fill.scale = Vector3(maxf(progress_ratio, 0.02), 1.0, 1.0)
	_progress_fill.position = Vector3((-PROGRESS_BAR_WIDTH * 0.5) + (PROGRESS_BAR_WIDTH * progress_ratio * 0.5), 0.0, 0.02)


func _physics_process(delta: float) -> void:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		return
	if constructing or _combat_manager == null:
		return
	if _data == null:
		_data = GameDatabase.get_building(data_id)
	if _data == null or _data.attack_damage <= 0.0:
		return
	_attack_cd_left = maxf(_attack_cd_left - delta, 0.0)
	if _attack_cd_left > 0.0:
		return
	var target: UnitController = _combat_manager.closest_enemy_in_range(
		footprint_center(),
		_data.attack_range,
		team,
		_data.true_sight
	)
	if target == null:
		return
	_combat_manager.apply_tower_attack(self, target)
	_attack_cd_left = _data.attack_cooldown


func _process(delta: float) -> void:
	if constructing and construction_left > 0.0:
		construction_left = maxf(construction_left - delta, 0.0)
		if construction_left <= 0.0:
			constructing = false
		refresh_visuals()
	elif upgrading and upgrade_left > 0.0:
		upgrade_left = maxf(upgrade_left - delta, 0.0)
		refresh_visuals()


func _place_on_grid() -> void:
	var center: Vector3 = Vector3(
		(float(origin_cell.x) + float(footprint.x) * 0.5) * 2.0,
		0.0,
		(float(origin_cell.y) + float(footprint.y) * 0.5) * 2.0
	)
	global_position = center


func _ensure_visuals() -> void:
	if _mesh_instance != null:
		return
	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "CollisionShape3D"
	add_child(_collision_shape)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "Mesh"
	_mesh_instance.visible = false
	add_child(_mesh_instance)

	_hp_bar_root = _make_bar("HpBar", Color(0.15, 0.15, 0.16), Color(0.25, 0.82, 0.32), HP_BAR_WIDTH)
	_hp_fill = _hp_bar_root.get_node("Fill") as MeshInstance3D
	add_child(_hp_bar_root)

	_progress_root = _make_bar("ProgressBar", Color(0.12, 0.12, 0.14), Color(0.92, 0.78, 0.28), PROGRESS_BAR_WIDTH)
	_progress_fill = _progress_root.get_node("Fill") as MeshInstance3D
	add_child(_progress_root)


func _make_bar(bar_name: String, back_color: Color, fill_color: Color, width: float) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = bar_name
	var back: MeshInstance3D = MeshInstance3D.new()
	back.name = "Back"
	var back_mesh: BoxMesh = BoxMesh.new()
	back_mesh.size = Vector3(width, 0.12, 0.08)
	back.mesh = back_mesh
	back.material_override = _bar_material(back_color)
	root.add_child(back)
	var fill: MeshInstance3D = MeshInstance3D.new()
	fill.name = "Fill"
	var fill_mesh: BoxMesh = BoxMesh.new()
	fill_mesh.size = Vector3(width, 0.08, 0.1)
	fill.mesh = fill_mesh
	fill.material_override = _bar_material(fill_color)
	root.add_child(fill)
	return root


func _on_building_exiting() -> void:
	if _announced_spawn:
		AudioDirector.play_world(AudioDirector.SFX_BUILDING_DESTROY, footprint_center())


func _bar_material(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material
