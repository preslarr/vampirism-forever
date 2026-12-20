class_name ArtLibrary
extends RefCounted

const ANIM_IDLE: String = "Idle"
const ANIM_RUN: String = "Run"
const ANIM_ATTACK: String = "Attack"
const ANIM_CHOP: String = "Chop"
const ANIM_CAST: String = "Cast"
const ANIM_DIE: String = "Die"
const REQUIRED_ANIMS: Array[String] = [
	ANIM_IDLE, ANIM_RUN, ANIM_ATTACK, ANIM_CHOP, ANIM_CAST, ANIM_DIE
]

const UNIT_MODELS: Dictionary = {
	"human": "res://assets/models/units/human_builder.glb",
	"slayer": "res://assets/models/units/vampire_slayer.glb",
	"elder_vampire": "res://assets/models/units/elder_vampire.glb",
	"familiar": "res://assets/models/units/familiar.glb",
}

const BUILDING_MODELS: Dictionary = {
	"wall_t1": "res://assets/models/buildings/wall_t1.glb",
	"wall_t2": "res://assets/models/buildings/wall_t2.glb",
	"wall_t3": "res://assets/models/buildings/wall_t3.glb",
	"tower_t1": "res://assets/models/buildings/tower_t1.glb",
	"tower_t2": "res://assets/models/buildings/tower_t2.glb",
	"tower_t3": "res://assets/models/buildings/tower_t3.glb",
	"tower_frost": "res://assets/models/buildings/tower_frost.glb",
	"watchtower": "res://assets/models/buildings/watchtower.glb",
	"lumber_t1": "res://assets/models/buildings/lumber_t1.glb",
	"lumber_t2": "res://assets/models/buildings/lumber_t2.glb",
	"econ_t1": "res://assets/models/buildings/econ_t1.glb",
	"econ_t2": "res://assets/models/buildings/econ_t2.glb",
	"econ_t3": "res://assets/models/buildings/econ_t3.glb",
	"econ_t4": "res://assets/models/buildings/econ_t4.glb",
	"slayer_guild": "res://assets/models/buildings/slayer_guild.glb",
}

const TREE_MODELS: Array[String] = [
	"res://assets/models/environment/tree_oak.glb",
	"res://assets/models/environment/tree_pine.glb",
]
const CLIFF_MODELS: Array[String] = [
	"res://assets/models/environment/cliff_rock.glb",
	"res://assets/models/environment/cliff_rock_b.glb",
]
const GATE_MODEL: String = "res://assets/models/environment/sanctum_gate.glb"
const SANCTUM_MODEL: String = "res://assets/models/environment/blood_sanctum.glb"

const HUMAN_KEEP_GEAR: Array[String] = ["Knife", "Rogue_Cape"]
const SLAYER_KEEP_GEAR: Array[String] = ["1H_Sword", "Round_Shield", "Knight_Helmet", "Knight_Cape"]
const HIDE_NAME_MARKERS: Array[String] = [
	"Crossbow", "Throwable", "Knife_Offhand", "2H_Sword", "1H_Sword_Offhand",
	"Badge_Shield", "Rectangle_Shield", "Spike_Shield",
]


static func attach_unit_visual(
	visual_root: Node3D,
	role_id: String,
	team: int,
	collision_radius: float,
	subclass_id: String = ""
) -> AnimationPlayer:
	_clear_children(visual_root)
	var feet_offset: float = -(collision_radius + 0.7)
	var model: Node3D = _instantiate_model(str(UNIT_MODELS.get(role_id, "")))
	if model == null:
		model = _build_procedural_unit(role_id)
	model.name = "UnitModel"
	visual_root.add_child(model)
	_hide_unused_gear(model, role_id)
	model.rotation_degrees.y = 180.0
	_fit_unit_model(model, role_id)
	model.position.y += feet_offset
	var fallback: Color = _unit_fallback_color(role_id)
	if role_id == "elder_vampire" and not subclass_id.is_empty():
		fallback = VampireSubclasses.tint_for(subclass_id)
	FogOfWarManager.apply_fog_to_tree(model, fallback)
	_add_team_ring(visual_root, team, feet_offset)
	if role_id == "elder_vampire" and not subclass_id.is_empty():
		_add_subclass_aura(visual_root, subclass_id, feet_offset)
	var player: AnimationPlayer = _find_animation_player(model)
	if player == null:
		player = AnimationPlayer.new()
		player.name = "AnimationPlayer"
		model.add_child(player)
	_ensure_unit_animations(player, model, role_id)
	return player


static func apply_subclass_identity(visual_root: Node3D, subclass_id: String) -> void:
	if visual_root == null:
		return
	_add_subclass_aura(visual_root, subclass_id, -1.45)


static func _add_subclass_aura(visual_root: Node3D, subclass_id: String, feet_offset: float) -> void:
	var existing: Node = visual_root.get_node_or_null("SubclassAura")
	if existing != null:
		existing.free()
	var aura: MeshInstance3D = MeshInstance3D.new()
	aura.name = "SubclassAura"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.70
	torus.outer_radius = 0.98
	torus.rings = 12
	torus.ring_segments = 16
	aura.mesh = torus
	aura.position = Vector3(0.0, feet_offset + 0.05, 0.0)
	aura.rotation_degrees.x = 90.0
	var color: Color = VampireSubclasses.aura_for(subclass_id)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = Color(color.r, color.g, color.b)
	material.emission_energy_multiplier = 0.8
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	aura.material_override = material
	visual_root.add_child(aura)


static func attach_building_visual(
	parent: Node3D,
	data_id: String,
	footprint: Vector2i,
	height: float,
	color: Color
) -> Node3D:
	var existing: Node = parent.get_node_or_null("BuildingVisual")
	if existing != null:
		existing.free()
	var visual: Node3D = _instantiate_model(str(BUILDING_MODELS.get(data_id, "")))
	if visual == null:
		visual = _build_procedural_building(data_id, footprint, height, color)
	visual.name = "BuildingVisual"
	parent.add_child(visual)
	if BUILDING_MODELS.has(data_id) and ResourceLoader.exists(str(BUILDING_MODELS[data_id])):
		visual.rotation_degrees.x = -90.0
		_fit_static_model(visual, float(maxi(footprint.x, footprint.y)) * 1.85, height)
	FogOfWarManager.apply_fog_to_tree(visual, color)
	return visual


static func attach_tree_visual(parent: Node3D, cell: Vector2i) -> void:
	var path: String = TREE_MODELS[absi(cell.x * 13 + cell.y * 7) % TREE_MODELS.size()]
	var visual: Node3D = _instantiate_model(path)
	if visual == null:
		visual = _build_procedural_tree()
	visual.name = "TreeVisual"
	parent.add_child(visual)
	if ResourceLoader.exists(path):
		visual.rotation_degrees.x = -90.0
		visual.rotation_degrees.y = float((cell.x * 37 + cell.y * 17) % 360)
		_fit_static_model(visual, 1.7, 3.1)
	FogOfWarManager.apply_fog_to_tree(visual, Color(0.18, 0.42, 0.16))


static func attach_cliff_visual(parent: Node3D, cell: Vector2i, size: Vector3) -> void:
	var path: String = CLIFF_MODELS[absi(cell.x + cell.y * 3) % CLIFF_MODELS.size()]
	var visual: Node3D = _instantiate_model(path)
	if visual == null:
		visual = _build_procedural_cliff(size)
	visual.name = "CliffVisual"
	parent.add_child(visual)
	if ResourceLoader.exists(path):
		visual.rotation_degrees.x = -90.0
		visual.rotation_degrees.y = float((cell.x * 19 + cell.y * 11) % 360)
		_fit_static_model(visual, size.x * 0.98, size.y)
		visual.position.y -= size.y * 0.5
	FogOfWarManager.apply_fog_to_tree(visual, Color(0.32, 0.27, 0.24))


static func attach_cliff_terrace(parent: Node3D, cell: Vector2i, size: Vector3) -> void:
	var terrace: MeshInstance3D = MeshInstance3D.new()
	terrace.name = "CliffTerrace"
	var cap: BoxMesh = BoxMesh.new()
	cap.size = Vector3(size.x * 0.72, 0.38, size.z * 0.72)
	terrace.mesh = cap
	terrace.position = Vector3(0.08, size.y * 0.5 + 0.12, -0.06)
	terrace.rotation_degrees.y = float((cell.x * 13 + cell.y * 7) % 25)
	FogOfWarManager.apply_fog_shader(terrace, Color(0.40, 0.35, 0.30))
	parent.add_child(terrace)

	if (cell.x * 17 + cell.y * 9) % 11 == 0:
		var overlook: MeshInstance3D = MeshInstance3D.new()
		overlook.name = "CliffOverlook"
		var rock: BoxMesh = BoxMesh.new()
		rock.size = Vector3(0.85, 0.95, 0.7)
		overlook.mesh = rock
		overlook.position = Vector3(-0.28, size.y * 0.5 + 0.62, 0.18)
		FogOfWarManager.apply_fog_shader(overlook, Color(0.36, 0.31, 0.27))
		parent.add_child(overlook)


static func attach_sanctum_buttress(parent: Node3D, size: Vector3) -> void:
	var buttress: MeshInstance3D = MeshInstance3D.new()
	buttress.name = "SanctumButtress"
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(size.x * 0.42, size.y * 0.55, size.z * 0.42)
	buttress.mesh = mesh
	buttress.position = Vector3(0.0, size.y * 0.18, 0.0)
	FogOfWarManager.apply_fog_shader(buttress, Color(0.30, 0.12, 0.14))
	parent.add_child(buttress)


static func attach_gate_visual(parent: Node3D, size: Vector3) -> void:
	var visual: Node3D = _instantiate_model(GATE_MODEL)
	if visual == null:
		visual = _build_procedural_gate(size)
	visual.name = "GateVisual"
	parent.add_child(visual)
	if ResourceLoader.exists(GATE_MODEL):
		visual.rotation_degrees.x = -90.0
		_fit_static_model(visual, size.x * 0.98, size.y)
		visual.position.y -= size.y * 0.5
	FogOfWarManager.apply_fog_to_tree(visual, Color(0.48, 0.12, 0.14))


static func attach_sanctum_visual(parent: Node3D) -> void:
	var visual: Node3D = _instantiate_model(SANCTUM_MODEL)
	if visual == null:
		visual = _build_procedural_sanctum()
	visual.name = "SanctumVisual"
	parent.add_child(visual)
	if ResourceLoader.exists(SANCTUM_MODEL):
		visual.rotation_degrees.x = -90.0
		_fit_static_model(visual, 6.4, 4.6)
	FogOfWarManager.apply_fog_to_tree(visual, Color(0.52, 0.08, 0.12))


static func play_unit_animation(player: AnimationPlayer, anim_state: int) -> void:
	if player == null:
		return
	var clip: String = animation_name_for_state(anim_state)
	if not player.has_animation(clip):
		return
	if player.current_animation == clip and player.is_playing():
		return
	player.play(clip)


static func animation_name_for_state(anim_state: int) -> String:
	match anim_state:
		1:
			return ANIM_RUN
		2:
			return ANIM_ATTACK
		3:
			return ANIM_CHOP
		4:
			return ANIM_CAST
		5:
			return ANIM_DIE
		_:
			return ANIM_IDLE


static func player_has_required_anims(player: AnimationPlayer) -> bool:
	if player == null:
		return false
	for clip: String in REQUIRED_ANIMS:
		if not player.has_animation(clip):
			return false
	return true


static func _instantiate_model(path: String) -> Node3D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		return null
	return packed.instantiate() as Node3D


static func _fit_unit_model(model: Node3D, role_id: String) -> void:
	var target_height: float = 1.85
	if role_id == "elder_vampire":
		target_height = 2.15
	elif role_id == "familiar":
		target_height = 1.7
	elif role_id == "slayer":
		target_height = 1.95
	var aabb: AABB = _local_aabb(model)
	var height: float = maxf(aabb.size.y, 0.05)
	var scale_factor: float = target_height / height
	model.scale = Vector3.ONE * scale_factor
	aabb = _local_aabb(model)
	model.position.x -= aabb.position.x + aabb.size.x * 0.5
	model.position.z -= aabb.position.z + aabb.size.z * 0.5
	model.position.y -= aabb.position.y


static func _fit_static_model(model: Node3D, target_xz: float, target_height: float) -> void:
	var aabb: AABB = _local_aabb(model)
	var xz: float = maxf(aabb.size.x, aabb.size.z)
	var height: float = maxf(aabb.size.y, 0.001)
	var scale_xz: float = target_xz / maxf(xz, 0.001)
	var scale_y: float = target_height / height
	var scale_factor: float = minf(scale_xz, scale_y * 1.15)
	model.scale = Vector3.ONE * scale_factor
	aabb = _local_aabb(model)
	model.position.x -= aabb.position.x + aabb.size.x * 0.5
	model.position.z -= aabb.position.z + aabb.size.z * 0.5
	model.position.y -= aabb.position.y


static func _local_aabb(root: Node3D) -> AABB:
	var result: AABB = AABB()
	var started: bool = false
	var stack: Array[Dictionary] = [{"node": root, "xf": Transform3D.IDENTITY}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var node: Node = item["node"]
		var xf: Transform3D = item["xf"]
		var node_3d: Node3D = node as Node3D
		if node_3d != null and node != root:
			xf = xf * node_3d.transform
		var mesh_i: MeshInstance3D = node as MeshInstance3D
		if mesh_i != null and mesh_i.mesh != null:
			var world: AABB = xf * mesh_i.mesh.get_aabb()
			if not started:
				result = world
				started = true
			else:
				result = result.merge(world)
		for child: Node in node.get_children():
			stack.append({"node": child, "xf": xf})
	if not started:
		return AABB(Vector3(-0.5, 0.0, -0.5), Vector3.ONE)
	return result


static func _hide_unused_gear(model: Node, role_id: String) -> void:
	var keep: Array[String] = []
	if role_id == "human":
		keep = HUMAN_KEEP_GEAR
	elif role_id == "slayer":
		keep = SLAYER_KEEP_GEAR
	var stack: Array[Node] = [model]
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		var attachment: BoneAttachment3D = current as BoneAttachment3D
		if attachment != null:
			var allowed: bool = keep.has(attachment.name)
			if role_id == "elder_vampire" or role_id == "familiar":
				allowed = true
			attachment.visible = allowed
		else:
			for marker: String in HIDE_NAME_MARKERS:
				if current.name.contains(marker) and not keep.has(current.name):
					current.visible = false
		for child: Node in current.get_children():
			stack.append(child)


static func _add_team_ring(visual_root: Node3D, team: int, feet_offset: float) -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	ring.name = "TeamRing"
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.62
	torus.rings = 12
	torus.ring_segments = 16
	ring.mesh = torus
	ring.position = Vector3(0.0, feet_offset + 0.04, 0.0)
	ring.rotation_degrees.x = 90.0
	var color: Color = Color(0.25, 0.55, 1.0) if team == GameManager.Team.HUMAN else Color(0.85, 0.12, 0.18)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.65
	ring.material_override = material
	visual_root.add_child(ring)


static func _ensure_unit_animations(player: AnimationPlayer, model: Node3D, role_id: String) -> void:
	_alias_imported_clips(player, role_id)
	if player_has_required_anims(player):
		_set_looping(player)
		return
	_build_procedural_library(player, model)
	_set_looping(player)


static func _alias_imported_clips(player: AnimationPlayer, role_id: String) -> void:
	var mapping: Dictionary = {
		ANIM_IDLE: ["Idle", "Idle_Combat", "2H_Melee_Idle", "Unarmed_Idle"],
		ANIM_RUN: ["Running_A", "Running_B", "Walking_A"],
		ANIM_ATTACK: _attack_candidates(role_id),
		ANIM_CHOP: ["2H_Melee_Attack_Chop", "1H_Melee_Attack_Chop", "Unarmed_Melee_Attack_Punch_A"],
		ANIM_CAST: ["Spellcast_Shoot", "Spellcasting", "Spellcast_Raise", "Spellcast_Long"],
		ANIM_DIE: ["Death_A", "Death_B", "Death_C_Skeletons"],
	}
	var library: AnimationLibrary = AnimationLibrary.new()
	if player.has_animation_library(""):
		library = player.get_animation_library("")
	else:
		player.add_animation_library("", library)
	for dest_variant: Variant in mapping.keys():
		var dest: String = str(dest_variant)
		if library.has_animation(dest):
			continue
		var source: Animation = _first_animation(player, mapping[dest])
		if source == null:
			continue
		library.add_animation(dest, source.duplicate(true) as Animation)


static func _attack_candidates(role_id: String) -> Array[String]:
	if role_id == "slayer":
		return ["2H_Ranged_Shoot", "1H_Ranged_Shoot", "2H_Ranged_Shooting", "1H_Melee_Attack_Slice_Horizontal"]
	if role_id == "familiar":
		return ["Spellcast_Shoot", "1H_Melee_Attack_Stab", "Unarmed_Melee_Attack_Punch_A"]
	if role_id == "elder_vampire":
		return ["1H_Melee_Attack_Slice_Horizontal", "Unarmed_Melee_Attack_Punch_A", "1H_Melee_Attack_Chop"]
	return ["1H_Melee_Attack_Chop", "1H_Melee_Attack_Slice_Horizontal", "Unarmed_Melee_Attack_Punch_A"]


static func _first_animation(player: AnimationPlayer, candidates: Array) -> Animation:
	for candidate_variant: Variant in candidates:
		var candidate: String = str(candidate_variant)
		if player.has_animation(candidate):
			return player.get_animation(candidate)
	return null


static func _set_looping(player: AnimationPlayer) -> void:
	for clip: String in [ANIM_IDLE, ANIM_RUN, ANIM_ATTACK, ANIM_CHOP, ANIM_CAST]:
		if not player.has_animation(clip):
			continue
		var animation: Animation = player.get_animation(clip)
		animation.loop_mode = Animation.LOOP_LINEAR
	if player.has_animation(ANIM_DIE):
		player.get_animation(ANIM_DIE).loop_mode = Animation.LOOP_NONE


static func _build_procedural_library(player: AnimationPlayer, model: Node3D) -> void:
	var library: AnimationLibrary = AnimationLibrary.new()
	if player.has_animation_library(""):
		library = player.get_animation_library("")
	library.add_animation(ANIM_IDLE, _make_bob_anim(model, 1.1, 0.04, 8.0))
	library.add_animation(ANIM_RUN, _make_bob_anim(model, 0.45, 0.10, 22.0))
	library.add_animation(ANIM_ATTACK, _make_swing_anim(model, 0.4, 28.0))
	library.add_animation(ANIM_CHOP, _make_swing_anim(model, 0.5, 40.0))
	library.add_animation(ANIM_CAST, _make_cast_anim(model, 0.55))
	library.add_animation(ANIM_DIE, _make_die_anim(model, 0.7))
	if not player.has_animation_library(""):
		player.add_animation_library("", library)


static func _make_bob_anim(model: Node3D, length: float, amplitude: float, _speed: float) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var track: int = animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track, NodePath("."))
	var base: Vector3 = model.position
	animation.position_track_insert_key(track, 0.0, base)
	animation.position_track_insert_key(track, length * 0.5, base + Vector3(0.0, amplitude, 0.0))
	animation.position_track_insert_key(track, length, base)
	return animation


static func _make_swing_anim(model: Node3D, length: float, degrees: float) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
	animation.track_set_path(track, NodePath("."))
	animation.rotation_track_insert_key(track, 0.0, model.quaternion)
	var swung: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(-degrees), model.rotation.y, 0.0))
	animation.rotation_track_insert_key(track, length * 0.45, swung)
	animation.rotation_track_insert_key(track, length, model.quaternion)
	return animation


static func _make_cast_anim(model: Node3D, length: float) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_LINEAR
	var track: int = animation.add_track(Animation.TYPE_POSITION_3D)
	animation.track_set_path(track, NodePath("."))
	var base: Vector3 = model.position
	animation.position_track_insert_key(track, 0.0, base)
	animation.position_track_insert_key(track, length * 0.4, base + Vector3(0.0, 0.18, 0.0))
	animation.position_track_insert_key(track, length, base)
	return animation


static func _make_die_anim(model: Node3D, length: float) -> Animation:
	var animation: Animation = Animation.new()
	animation.length = length
	animation.loop_mode = Animation.LOOP_NONE
	var track: int = animation.add_track(Animation.TYPE_ROTATION_3D)
	animation.track_set_path(track, NodePath("."))
	animation.rotation_track_insert_key(track, 0.0, model.quaternion)
	var fallen: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(82.0), model.rotation.y, 0.0))
	animation.rotation_track_insert_key(track, length, fallen)
	return animation


static func _find_animation_player(node: Node) -> AnimationPlayer:
	var player: AnimationPlayer = node as AnimationPlayer
	if player != null:
		return player
	for child: Node in node.get_children():
		var found: AnimationPlayer = _find_animation_player(child)
		if found != null:
			return found
	return null


static func _clear_children(node: Node) -> void:
	for child: Node in node.get_children():
		child.free()


static func _unit_fallback_color(role_id: String) -> Color:
	var stats: UnitStatsData = GameDatabase.get_unit(role_id)
	if stats != null:
		return stats.mesh_color
	return Color.WHITE


static func _mesh(
	mesh: Mesh,
	color: Color,
	pos: Vector3,
	rot_deg: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	instance.rotation_degrees = rot_deg
	FogOfWarManager.apply_fog_shader(instance, color)
	return instance


static func _build_procedural_unit(role_id: String) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "ProcUnit"
	var body_color: Color = _unit_fallback_color(role_id)
	var skin: Color = Color(0.86, 0.70, 0.55)
	var dark: Color = Color(0.12, 0.08, 0.10)
	if role_id == "elder_vampire" or role_id == "familiar":
		skin = Color(0.78, 0.74, 0.70)
	var torso: CylinderMesh = CylinderMesh.new()
	torso.top_radius = 0.28
	torso.bottom_radius = 0.32
	torso.height = 0.7
	root.add_child(_mesh(torso, body_color, Vector3(0.0, 1.05, 0.0)))
	var head: SphereMesh = SphereMesh.new()
	head.radius = 0.22
	head.height = 0.44
	root.add_child(_mesh(head, skin, Vector3(0.0, 1.58, 0.0)))
	var limb: CapsuleMesh = CapsuleMesh.new()
	limb.radius = 0.09
	limb.height = 0.55
	root.add_child(_mesh(limb, body_color, Vector3(-0.38, 1.05, 0.0), Vector3(0.0, 0.0, 18.0)))
	root.add_child(_mesh(limb, body_color, Vector3(0.38, 1.05, 0.0), Vector3(0.0, 0.0, -18.0)))
	root.add_child(_mesh(limb, dark, Vector3(-0.14, 0.42, 0.0)))
	root.add_child(_mesh(limb, dark, Vector3(0.14, 0.42, 0.0)))
	if role_id == "human":
		var hammer: BoxMesh = BoxMesh.new()
		hammer.size = Vector3(0.12, 0.12, 0.55)
		root.add_child(_mesh(hammer, Color(0.45, 0.32, 0.18), Vector3(0.42, 0.95, -0.2)))
	elif role_id == "slayer":
		var bow: BoxMesh = BoxMesh.new()
		bow.size = Vector3(0.08, 0.7, 0.12)
		root.add_child(_mesh(bow, Color(0.75, 0.78, 0.82), Vector3(0.4, 1.1, -0.15)))
		var helm: SphereMesh = SphereMesh.new()
		helm.radius = 0.24
		helm.height = 0.28
		root.add_child(_mesh(helm, Color(0.72, 0.74, 0.8), Vector3(0.0, 1.68, 0.0)))
	elif role_id == "elder_vampire":
		var cape: BoxMesh = BoxMesh.new()
		cape.size = Vector3(0.7, 0.95, 0.08)
		root.add_child(_mesh(cape, Color(0.28, 0.04, 0.08), Vector3(0.0, 1.05, 0.28)))
		var horn: CylinderMesh = CylinderMesh.new()
		horn.top_radius = 0.02
		horn.bottom_radius = 0.06
		horn.height = 0.28
		root.add_child(_mesh(horn, Color(0.15, 0.05, 0.06), Vector3(-0.12, 1.82, 0.0), Vector3(0.0, 0.0, 18.0)))
		root.add_child(_mesh(horn, Color(0.15, 0.05, 0.06), Vector3(0.12, 1.82, 0.0), Vector3(0.0, 0.0, -18.0)))
	else:
		var hood: SphereMesh = SphereMesh.new()
		hood.radius = 0.26
		hood.height = 0.3
		root.add_child(_mesh(hood, Color(0.32, 0.16, 0.42), Vector3(0.0, 1.66, 0.02)))
	return root


static func _build_procedural_building(data_id: String, footprint: Vector2i, height: float, color: Color) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "ProcBuilding"
	var width: float = float(footprint.x) * 1.7
	var depth: float = float(footprint.y) * 1.7
	if data_id.begins_with("wall"):
		var post: BoxMesh = BoxMesh.new()
		post.size = Vector3(0.22, height, 0.22)
		root.add_child(_mesh(post, color.darkened(0.15), Vector3(-width * 0.4, height * 0.5, 0.0)))
		root.add_child(_mesh(post, color.darkened(0.15), Vector3(width * 0.4, height * 0.5, 0.0)))
		var plank: BoxMesh = BoxMesh.new()
		plank.size = Vector3(width, height * 0.22, 0.18)
		root.add_child(_mesh(plank, color, Vector3(0.0, height * 0.35, 0.0)))
		root.add_child(_mesh(plank, color.lightened(0.08), Vector3(0.0, height * 0.7, 0.0)))
	elif data_id.begins_with("tower") or data_id == "watchtower":
		var shaft: CylinderMesh = CylinderMesh.new()
		shaft.top_radius = 0.55
		shaft.bottom_radius = 0.7
		shaft.height = height * 0.78
		root.add_child(_mesh(shaft, color, Vector3(0.0, height * 0.39, 0.0)))
		var roof: CylinderMesh = CylinderMesh.new()
		roof.top_radius = 0.05
		roof.bottom_radius = 0.85
		roof.height = height * 0.28
		var roof_color: Color = Color(0.45, 0.12, 0.12)
		if data_id == "tower_frost":
			roof_color = Color(0.55, 0.82, 0.95)
		elif data_id == "tower_t3":
			roof_color = Color(0.95, 0.86, 0.35)
		root.add_child(_mesh(roof, roof_color, Vector3(0.0, height * 0.86, 0.0)))
	elif data_id.begins_with("econ") or data_id.begins_with("lumber") or data_id == "slayer_guild":
		var body: BoxMesh = BoxMesh.new()
		body.size = Vector3(width, height * 0.62, depth)
		root.add_child(_mesh(body, color, Vector3(0.0, height * 0.31, 0.0)))
		var roof_mesh: CylinderMesh = CylinderMesh.new()
		roof_mesh.top_radius = 0.05
		roof_mesh.bottom_radius = maxf(width, depth) * 0.72
		roof_mesh.height = height * 0.42
		root.add_child(_mesh(roof_mesh, color.darkened(0.25), Vector3(0.0, height * 0.78, 0.0)))
	else:
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(width, height, depth)
		root.add_child(_mesh(box, color, Vector3(0.0, height * 0.5, 0.0)))
	return root


static func _build_procedural_tree() -> Node3D:
	var root: Node3D = Node3D.new()
	var trunk: CylinderMesh = CylinderMesh.new()
	trunk.top_radius = 0.16
	trunk.bottom_radius = 0.24
	trunk.height = 1.35
	root.add_child(_mesh(trunk, Color(0.34, 0.20, 0.10), Vector3(0.0, 0.67, 0.0)))
	var crown: CylinderMesh = CylinderMesh.new()
	crown.top_radius = 0.08
	crown.bottom_radius = 0.95
	crown.height = 1.7
	root.add_child(_mesh(crown, Color(0.14, 0.40, 0.16), Vector3(0.0, 1.95, 0.0)))
	var crown2: CylinderMesh = CylinderMesh.new()
	crown2.top_radius = 0.05
	crown2.bottom_radius = 0.7
	crown2.height = 1.2
	root.add_child(_mesh(crown2, Color(0.18, 0.48, 0.18), Vector3(0.0, 2.55, 0.0)))
	return root


static func _build_procedural_cliff(size: Vector3) -> Node3D:
	var root: Node3D = Node3D.new()
	var body: BoxMesh = BoxMesh.new()
	body.size = Vector3(size.x * 0.96, size.y * 0.86, size.z * 0.96)
	root.add_child(_mesh(body, Color(0.30, 0.26, 0.23), Vector3(0.0, -size.y * 0.07, 0.0)))
	var cap: BoxMesh = BoxMesh.new()
	cap.size = Vector3(size.x * 0.7, size.y * 0.22, size.z * 0.7)
	root.add_child(_mesh(cap, Color(0.38, 0.33, 0.28), Vector3(0.12, size.y * 0.38, -0.08)))
	return root


static func _build_procedural_gate(size: Vector3) -> Node3D:
	var root: Node3D = Node3D.new()
	var pillar: BoxMesh = BoxMesh.new()
	pillar.size = Vector3(0.28, size.y, 0.28)
	root.add_child(_mesh(pillar, Color(0.22, 0.08, 0.10), Vector3(-0.7, 0.0, 0.0)))
	root.add_child(_mesh(pillar, Color(0.22, 0.08, 0.10), Vector3(0.7, 0.0, 0.0)))
	var lintel: BoxMesh = BoxMesh.new()
	lintel.size = Vector3(size.x * 0.9, 0.28, 0.32)
	root.add_child(_mesh(lintel, Color(0.55, 0.12, 0.14), Vector3(0.0, size.y * 0.38, 0.0)))
	var door: BoxMesh = BoxMesh.new()
	door.size = Vector3(1.1, size.y * 0.7, 0.12)
	root.add_child(_mesh(door, Color(0.18, 0.05, 0.06), Vector3(0.0, -size.y * 0.1, 0.0)))
	return root


static func _build_procedural_sanctum() -> Node3D:
	var root: Node3D = Node3D.new()
	var base: CylinderMesh = CylinderMesh.new()
	base.top_radius = 1.6
	base.bottom_radius = 1.9
	base.height = 0.45
	root.add_child(_mesh(base, Color(0.18, 0.08, 0.10), Vector3(0.0, 0.22, 0.0)))
	var bowl: CylinderMesh = CylinderMesh.new()
	bowl.top_radius = 0.85
	bowl.bottom_radius = 0.7
	bowl.height = 0.7
	root.add_child(_mesh(bowl, Color(0.55, 0.07, 0.10), Vector3(0.0, 0.75, 0.0)))
	var pillar: CylinderMesh = CylinderMesh.new()
	pillar.top_radius = 0.16
	pillar.bottom_radius = 0.2
	pillar.height = 2.4
	root.add_child(_mesh(pillar, Color(0.28, 0.10, 0.12), Vector3(-1.5, 1.3, -1.5)))
	root.add_child(_mesh(pillar, Color(0.28, 0.10, 0.12), Vector3(1.5, 1.3, -1.5)))
	root.add_child(_mesh(pillar, Color(0.28, 0.10, 0.12), Vector3(-1.5, 1.3, 1.5)))
	root.add_child(_mesh(pillar, Color(0.28, 0.10, 0.12), Vector3(1.5, 1.3, 1.5)))
	return root
