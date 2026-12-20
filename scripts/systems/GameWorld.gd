extends Node3D

const HUMAN_SPAWN_CELL: Vector2i = Vector2i(48, 34)
const CLICK_RAY_LENGTH: float = 400.0
const UNIT_SCENE_PATH: String = "res://scenes/units/Unit.tscn"
const STARTER_HOTKEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7]

@onready var map_root: Node3D = $MapRoot
@onready var grid_manager: GridManager = $Systems/GridManager
@onready var pathfinding: PathfindingManager = $Systems/PathfindingManager
@onready var building_manager: BuildingManager = $Systems/BuildingManager
@onready var economy_manager: EconomyManager = $Systems/EconomyManager
@onready var combat_manager: CombatManager = $Systems/CombatManager
@onready var ability_manager: AbilityManager = $Systems/AbilityManager
@onready var fog_manager: FogOfWarManager = $Systems/FogOfWarManager
@onready var bot_manager: BotManager = $Systems/BotManager
@onready var day_night_manager: DayNightManager = $Systems/DayNightManager
@onready var units_root: Node3D = $Units
@onready var buildings_root: Node3D = $Buildings
@onready var wards_root: Node3D = $Wards
@onready var unit_spawner: MultiplayerSpawner = $UnitSpawner
@onready var vfx_root: Node3D = $VFX
@onready var camera_rig: Node3D = $IsometricCamera
@onready var hud_root: Control = $UI/HUD
@onready var build_menu: Control = $UI/BuildMenu
@onready var blood_shop: Control = $UI/BloodShop
@onready var end_game_panel: Control = $UI/EndGamePanel

var selected_unit: UnitController = null
var selected_building: BuildingEntity = null
var blueprint: MapBlueprint = MapBlueprint.new()

var _ghost_data_id: String = ""
var _ghost_cell: Vector2i = Vector2i.ZERO
var _ghost_valid: bool = false
var _ghost_reason: String = ""
var _ghost_root: Node3D = null
var _ghost_mesh: MeshInstance3D = null
var _pending_ability_slot: int = -1
var _ability_target_mode: bool = false
var _fog_started: bool = false


func _ready() -> void:
	_configure_environment()
	if day_night_manager != null:
		day_night_manager.bind_world(self)
	_configure_ui()
	_configure_spawner()
	var cells: PackedByteArray = blueprint.build_cells()
	var trees: Array[Vector2i] = blueprint.collect_trees(cells)
	grid_manager.map_root = map_root
	grid_manager.load_cells(cells, trees)
	blueprint.spawn_greybox(map_root, cells)
	pathfinding.setup(grid_manager)
	economy_manager.setup(grid_manager, building_manager, wards_root)
	building_manager.setup(grid_manager, buildings_root, economy_manager)
	combat_manager.setup(grid_manager, building_manager, economy_manager)
	ability_manager.setup(grid_manager, building_manager, combat_manager, economy_manager, pathfinding)
	combat_manager.bind_ability_manager(ability_manager)
	fog_manager.setup(grid_manager, building_manager, economy_manager, combat_manager, ability_manager)
	bot_manager.setup(
		grid_manager,
		pathfinding,
		building_manager,
		economy_manager,
		combat_manager,
		ability_manager,
		fog_manager
	)
	building_manager.action_rejected.connect(_on_building_action_rejected)
	economy_manager.action_rejected.connect(_on_building_action_rejected)
	ability_manager.action_rejected.connect(_on_building_action_rejected)
	economy_manager.harvest_popup.connect(_on_harvest_popup)
	_sync_sanctum_gates_to_match_state()
	units_root.child_entered_tree.connect(_on_unit_entered)
	GameManager.match_state_updated.connect(_on_match_state_updated)
	GameManager.combat_banner.connect(_on_combat_banner)
	GameManager.lobby_updated.connect(_on_lobby_updated)
	if build_menu.has_signal("building_chosen"):
		build_menu.connect("building_chosen", _on_building_chosen)
	if hud_root.has_signal("upgrade_requested"):
		hud_root.connect("upgrade_requested", _on_upgrade_requested)
	if hud_root.has_signal("sell_requested"):
		hud_root.connect("sell_requested", _on_sell_requested)
	if hud_root.has_signal("recruit_slayer_requested"):
		hud_root.connect("recruit_slayer_requested", _on_recruit_slayer_requested)
	if hud_root.has_signal("slayer_upgrade_requested"):
		hud_root.connect("slayer_upgrade_requested", _on_slayer_upgrade_requested)
	if hud_root.has_signal("ability_cast_requested"):
		hud_root.connect("ability_cast_requested", _on_ability_cast_requested)
	if hud_root.has_signal("ability_level_requested"):
		hud_root.connect("ability_level_requested", _on_ability_level_requested)
	if hud_root.has_signal("sun_flare_requested"):
		hud_root.connect("sun_flare_requested", _on_sun_flare_requested)
	if hud_root.has_method("bind_ability_manager"):
		hud_root.call("bind_ability_manager", ability_manager)
	if hud_root.has_signal("minimap_pan_requested"):
		hud_root.connect("minimap_pan_requested", _on_minimap_pan_requested)
	if hud_root.has_signal("minimap_move_requested"):
		hud_root.connect("minimap_move_requested", _on_minimap_move_requested)
	if blood_shop.has_method("bind_economy"):
		blood_shop.call("bind_economy", economy_manager)
	if blood_shop.has_signal("buy_requested"):
		blood_shop.connect("buy_requested", _on_shop_buy_requested)
	if _awaiting_handshake():
		GameManager.rpc_client_world_ready.rpc_id(1)
	else:
		_spawn_test_human()
		building_manager.begin_sandbox()
		economy_manager.begin_sandbox()
		combat_manager.begin_match()
		ability_manager.begin_sandbox()
		fog_manager.begin_sandbox()
		bot_manager.begin_match()
		if day_night_manager != null:
			day_night_manager.begin_match()
		if camera_rig.has_method("set_follow_target"):
			camera_rig.call("set_follow_target", selected_unit)
	_refresh_hud_selection()


func _process(_delta: float) -> void:
	if _ghost_data_id.is_empty():
		return
	_update_ghost_from_mouse()


func _input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event == null or not key_event.pressed or key_event.echo:
		return
	if _inputs_locked():
		return
	if key_event.is_action_pressed("cancel") or key_event.physical_keycode == KEY_ESCAPE:
		if not _ghost_data_id.is_empty() or _build_menu_open() or _blood_shop_open():
			_handle_building_hotkey(key_event)
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	var key_event: InputEventKey = event as InputEventKey
	if key_event != null and key_event.pressed and not key_event.echo:
		if key_event.physical_keycode == KEY_F8:
			GameManager.request_skip_headstart()
			return
		if key_event.physical_keycode == KEY_F7:
			economy_manager.request_debug_resources()
			return
	if _inputs_locked():
		return
	if key_event != null and key_event.pressed and not key_event.echo:
		if _handle_ability_hotkey(key_event):
			get_viewport().set_input_as_handled()
			return
		if _handle_hero_hotkey(key_event):
			get_viewport().set_input_as_handled()
			return
		if _handle_building_hotkey(key_event):
			get_viewport().set_input_as_handled()
			return
	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button == null or not mouse_button.pressed:
		return
	if mouse_button.button_index == MOUSE_BUTTON_LEFT:
		_handle_left_click(mouse_button.position)
	elif mouse_button.button_index == MOUSE_BUTTON_RIGHT:
		_handle_right_click(mouse_button.position)


func _handle_hero_hotkey(key_event: InputEventKey) -> bool:
	if _build_menu_open():
		return false
	if key_event.is_action_pressed("select_hero_1") or key_event.physical_keycode == KEY_1:
		return _select_owned_role("human") or _select_owned_role("elder_vampire") or _select_owned_role("familiar")
	if key_event.is_action_pressed("select_hero_2") or key_event.physical_keycode == KEY_2:
		return _select_owned_role("slayer")
	return false


func _handle_ability_hotkey(key_event: InputEventKey) -> bool:
	if key_event.is_action_pressed("cancel") or key_event.physical_keycode == KEY_ESCAPE:
		if _ability_target_mode:
			_cancel_ability_targeting()
			return true
	var slot: int = -1
	if key_event.is_action_pressed("ability_q") or key_event.physical_keycode == KEY_Q:
		slot = 0
	elif key_event.is_action_pressed("ability_w") or key_event.physical_keycode == KEY_W:
		slot = 1
	elif key_event.is_action_pressed("ability_e") or key_event.physical_keycode == KEY_E:
		slot = 2
	elif key_event.is_action_pressed("ability_r") or key_event.physical_keycode == KEY_R:
		slot = 3
	if slot < 0:
		return false
	if key_event.ctrl_pressed:
		_request_level_ability(slot)
		return true
	if is_instance_valid(selected_building) and selected_building.data_id == "watchtower" and slot == 0:
		ability_manager.request_sun_flare(selected_building.building_id)
		return true
	_request_cast_ability(slot)
	return true


func _handle_building_hotkey(key_event: InputEventKey) -> bool:
	if key_event.is_action_pressed("toggle_build") or key_event.physical_keycode == KEY_B:
		_toggle_build_menu()
		return true
	if key_event.is_action_pressed("toggle_shop") or key_event.physical_keycode == KEY_P:
		_toggle_blood_shop()
		return true
	if key_event.is_action_pressed("cancel") or key_event.physical_keycode == KEY_ESCAPE:
		if not _ghost_data_id.is_empty():
			_cancel_ghost()
			return true
		if _build_menu_open():
			_set_build_menu_open(false)
			return true
		if _blood_shop_open():
			_set_blood_shop_open(false)
			return true
		return false
	if key_event.is_action_pressed("stop_unit") or key_event.physical_keycode == KEY_S:
		_command_selected_stop()
		return true
	if key_event.is_action_pressed("upgrade_building") or key_event.physical_keycode == KEY_U:
		_on_upgrade_requested()
		return true
	if key_event.is_action_pressed("sell_building") or key_event.physical_keycode == KEY_DELETE:
		_on_sell_requested()
		return true
	if _build_menu_open() and _local_player_is_human():
		var hotkey_index: int = STARTER_HOTKEYS.find(key_event.physical_keycode)
		if hotkey_index >= 0:
			if build_menu.has_method("choose_hotkey"):
				build_menu.call("choose_hotkey", hotkey_index)
			return true
	return false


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
	build_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	blood_shop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	blood_shop.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_game_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	end_game_panel.set_anchors_preset(Control.PRESET_FULL_RECT)


func _configure_spawner() -> void:
	unit_spawner.spawn_path = NodePath("../Units")
	unit_spawner.add_spawnable_scene(UNIT_SCENE_PATH)
	unit_spawner.spawn_function = _spawn_unit_from_data


func _spawn_unit_from_data(data: Variant) -> Node:
	var info: Dictionary = data as Dictionary
	var unit_scene: PackedScene = load(UNIT_SCENE_PATH) as PackedScene
	var unit: UnitController = unit_scene.instantiate() as UnitController
	var peer_id: int = int(info.get("owner_peer_id", 1))
	var unit_id: int = int(info.get("unit_id", peer_id))
	unit.name = "Unit_%d" % unit_id
	unit.role_id = str(info.get("role_id", "human"))
	unit.owner_peer_id = peer_id
	unit.unit_id = unit_id
	var spawn_pos: Vector3 = info.get("position", Vector3.ZERO)
	unit.position = spawn_pos
	unit.invuln_left = float(info.get("invuln_sec", 0.0))
	unit.vampire_subclass = VampireSubclasses.normalize(str(info.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
	var snapshot_variant: Variant = info.get("snapshot", {})
	if snapshot_variant is Dictionary:
		unit.spawn_snapshot = (snapshot_variant as Dictionary).duplicate(true)
	return unit


func _on_unit_entered(node: Node) -> void:
	var unit: UnitController = node as UnitController
	if unit == null:
		return
	unit.bind_world(grid_manager, pathfinding)
	if fog_manager != null:
		fog_manager.on_unit_spawned(unit)
	if not unit.tree_exiting.is_connected(_on_unit_exiting):
		unit.tree_exiting.connect(_on_unit_exiting.bind(unit))
	if multiplayer.is_server() or not NetworkManager.has_active_peer():
		ability_manager.sync_unit_abilities(unit)
	if unit.is_locally_owned():
		if selected_unit == null or not is_instance_valid(selected_unit) or not selected_unit.is_alive:
			selected_unit = unit
			if camera_rig.has_method("set_follow_target"):
				camera_rig.call("set_follow_target", unit)
			_refresh_hud_selection()


func _on_unit_exiting(unit: UnitController) -> void:
	if unit != selected_unit:
		return
	selected_unit = null
	_cancel_ability_targeting()
	if camera_rig.has_method("set_follow_target"):
		camera_rig.call("set_follow_target", null)
	_refresh_hud_selection()


func _spawn_test_human() -> void:
	var unit_scene: PackedScene = load(UNIT_SCENE_PATH) as PackedScene
	var unit: UnitController = unit_scene.instantiate() as UnitController
	unit.name = "Unit_1"
	unit.role_id = "human"
	unit.owner_peer_id = 1
	unit.unit_id = GameManager.allocate_unit_id()
	unit.name = "Unit_%d" % unit.unit_id
	var spawn: Vector3 = grid_manager.cell_to_world(HUMAN_SPAWN_CELL)
	unit.position = spawn
	units_root.add_child(unit)
	unit.bind_world(grid_manager, pathfinding)
	selected_unit = unit


func _handle_left_click(screen_pos: Vector2) -> void:
	if _ability_target_mode:
		_confirm_ability_target(screen_pos)
		return
	if not _ghost_data_id.is_empty():
		_update_ghost_from_mouse()
		if _ghost_valid:
			building_manager.request_place(_ghost_data_id, _ghost_cell)
		else:
			if _ghost_reason.is_empty():
				_show_toast("Cannot place there")
			else:
				_show_toast(_ghost_reason)
		return
	if _try_open_shop_from_altar(screen_pos):
		return
	_try_select(screen_pos)


func _handle_right_click(screen_pos: Vector2) -> void:
	if _ability_target_mode:
		_cancel_ability_targeting()
		return
	if not _ghost_data_id.is_empty():
		_cancel_ghost()
		return
	var unit_hit: Dictionary = _raycast(screen_pos, 2 | 4)
	if not unit_hit.is_empty():
		var clicked_unit: UnitController = unit_hit.get("collider") as UnitController
		if clicked_unit != null and _issue_unit_attack(clicked_unit):
			return
	var building_hit: Dictionary = _raycast(screen_pos, 8)
	if not building_hit.is_empty():
		var building: BuildingEntity = _building_from_collider(building_hit.get("collider"))
		if building != null and _issue_building_command(building):
			return
	var tree_cell: Vector2i = _tree_cell_from_screen(screen_pos)
	if tree_cell.x >= 0 and _issue_harvest_command(tree_cell):
		return
	var world_pos: Vector3 = _world_point_from_screen(screen_pos)
	_spawn_click_ring(world_pos, Color(0.15, 1.0, 0.2))
	_command_selected_move(world_pos)


func _issue_unit_attack(target: UnitController) -> bool:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return false
	if target == null or not target.is_alive or target.team == selected_unit.team:
		return false
	_spawn_click_ring(target.global_position, Color(1.0, 0.2, 0.15))
	if NetworkManager.has_active_peer():
		selected_unit.rpc_cmd_attack_unit.rpc_id(1, target.unit_id)
	else:
		selected_unit.command_attack_unit(target.unit_id)
	return true


func _issue_building_command(building: BuildingEntity) -> bool:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return false
	if selected_unit.role_id == "human" and building.team == GameManager.Team.HUMAN and building.is_damaged():
		_spawn_click_ring(building.footprint_center(), Color(0.95, 0.82, 0.25))
		if NetworkManager.has_active_peer():
			selected_unit.rpc_cmd_repair_building.rpc_id(1, building.building_id)
		else:
			selected_unit.command_repair(building.building_id)
		return true
	if building.team != selected_unit.team:
		_spawn_click_ring(building.footprint_center(), Color(1.0, 0.2, 0.15))
		if NetworkManager.has_active_peer():
			selected_unit.rpc_cmd_attack_building.rpc_id(1, building.building_id)
		else:
			selected_unit.command_attack_building(building.building_id)
		return true
	return false


func _try_select(screen_pos: Vector2) -> void:
	var hit: Dictionary = _raycast(screen_pos, 2 | 4 | 8)
	if hit.is_empty():
		return
	var collider: Object = hit.get("collider")
	var unit: UnitController = collider as UnitController
	if unit != null and unit.is_locally_owned():
		selected_unit = unit
		selected_building = null
		_refresh_hud_selection()
		return
	var building: BuildingEntity = _building_from_collider(collider)
	if building != null and building.team == GameManager.local_team:
		selected_building = building
		_refresh_hud_selection()


func _command_selected_move(world_pos: Vector3) -> void:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return
	if NetworkManager.has_active_peer():
		selected_unit.rpc_cmd_move.rpc_id(1, world_pos, false)
	else:
		selected_unit.command_move(world_pos)


func _command_selected_stop() -> void:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return
	if NetworkManager.has_active_peer():
		selected_unit.rpc_cmd_move.rpc_id(1, selected_unit.global_position, false)
	else:
		selected_unit.command_stop()


func _issue_harvest_command(tree_cell: Vector2i) -> bool:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return false
	if selected_unit.role_id != "human":
		return false
	if grid_manager.get_cell(tree_cell) != GridManager.CellType.TREE:
		return false
	_spawn_click_ring(grid_manager.cell_to_world(tree_cell), Color(0.35, 0.9, 0.3))
	if NetworkManager.has_active_peer():
		selected_unit.rpc_cmd_harvest_tree.rpc_id(1, tree_cell)
	else:
		selected_unit.command_harvest(tree_cell)
	return true


func _tree_cell_from_screen(screen_pos: Vector2) -> Vector2i:
	var hit: Dictionary = _raycast(screen_pos, 16)
	if hit.is_empty():
		return Vector2i(-1, -1)
	var collider: Object = hit.get("collider")
	var node: Node = collider as Node
	if node == null:
		return Vector2i(-1, -1)
	var tree_name: String = node.name
	if tree_name.begins_with("Tree_"):
		var parts: PackedStringArray = tree_name.split("_")
		if parts.size() >= 3:
			return Vector2i(int(parts[1]), int(parts[2]))
	return grid_manager.world_to_cell(hit.get("position", Vector3.ZERO))


func _try_open_shop_from_altar(screen_pos: Vector2) -> bool:
	var hit: Dictionary = _raycast(screen_pos, 8)
	if hit.is_empty():
		return false
	var collider: Object = hit.get("collider")
	var node: Node = collider as Node
	if node == null or node.name != "BloodSanctumAltar":
		return false
	if not _local_player_is_vampire():
		return true
	var unit: UnitController = economy_manager.local_vampire_unit()
	if not economy_manager.unit_in_shop_range(unit):
		_show_toast("Move within 14m of the Blood Sanctum to buy")
		return true
	_set_build_menu_open(false)
	_set_blood_shop_open(true)
	return true


func _toggle_build_menu() -> void:
	if not _local_player_is_human():
		return
	_set_blood_shop_open(false)
	_set_build_menu_open(not _build_menu_open())


func _set_build_menu_open(open: bool) -> void:
	if build_menu.has_method("set_menu_open"):
		build_menu.call("set_menu_open", open)
	if not open:
		_cancel_ghost()


func _toggle_blood_shop() -> void:
	if not _local_player_is_vampire():
		return
	_set_build_menu_open(false)
	_set_blood_shop_open(not _blood_shop_open())


func _set_blood_shop_open(open: bool) -> void:
	if blood_shop.has_method("set_menu_open"):
		blood_shop.call("set_menu_open", open)


func _blood_shop_open() -> bool:
	if blood_shop.has_method("is_menu_open"):
		return bool(blood_shop.call("is_menu_open"))
	return false


func _on_shop_buy_requested(upgrade_id: String) -> void:
	economy_manager.request_buy_shop_item(upgrade_id)


func _on_harvest_popup(world_pos: Vector3, amount: int) -> void:
	AudioDirector.play_world(AudioDirector.SFX_WOOD_CHOP, world_pos)
	var label: Label3D = Label3D.new()
	label.text = "+%d" % amount
	label.font_size = 96
	label.pixel_size = 0.012
	label.modulate = Color(0.45, 1.0, 0.28)
	label.outline_size = 16
	label.outline_modulate = Color(0.02, 0.08, 0.02, 1.0)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = Vector3(world_pos.x, 3.1, world_pos.z)
	vfx_root.add_child(label)
	var tween: Tween = create_tween()
	tween.tween_property(label, "position:y", 4.4, 1.0)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(label.queue_free)


func _build_menu_open() -> bool:
	if build_menu.has_method("is_menu_open"):
		return bool(build_menu.call("is_menu_open"))
	return false


func _on_building_chosen(data_id: String) -> void:
	if not _local_player_is_human():
		return
	_start_ghost(data_id)


func _start_ghost(data_id: String) -> void:
	_ghost_data_id = data_id
	_ensure_ghost()
	_update_ghost_from_mouse()


func _cancel_ghost() -> void:
	_ghost_data_id = ""
	_ghost_valid = false
	_ghost_reason = ""
	if _ghost_root != null:
		_ghost_root.visible = false


func _ensure_ghost() -> void:
	if _ghost_root != null:
		return
	_ghost_root = Node3D.new()
	_ghost_root.name = "BuildGhost"
	_ghost_mesh = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(1.9, 2.0, 1.9)
	_ghost_mesh.mesh = box
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(0.2, 0.9, 0.3, 0.45)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mesh.material_override = material
	_ghost_root.add_child(_ghost_mesh)
	vfx_root.add_child(_ghost_root)


func _update_ghost_from_mouse() -> void:
	if _ghost_data_id.is_empty() or _ghost_root == null:
		return
	var mouse: Vector2 = get_viewport().get_mouse_position()
	var world_pos: Vector3 = _world_point_from_screen(mouse)
	_ghost_cell = grid_manager.world_to_cell(world_pos)
	var data: BuildingData = GameDatabase.get_building(_ghost_data_id)
	var footprint: Vector2i = Vector2i(1, 1)
	var height: float = 2.0
	if data != null:
		footprint = data.footprint
		height = data.mesh_height
	var center: Vector3 = grid_manager.footprint_to_world_center(_ghost_cell, footprint)
	_ghost_root.visible = true
	_ghost_root.global_position = Vector3(center.x, 0.0, center.z)
	var box: BoxMesh = _ghost_mesh.mesh as BoxMesh
	box.size = Vector3(float(footprint.x) * 1.9, height, float(footprint.y) * 1.9)
	_ghost_mesh.position = Vector3(0.0, height * 0.5, 0.0)
	var peer_id: int = 1
	if NetworkManager.has_active_peer():
		peer_id = multiplayer.get_unique_id()
	var check: Dictionary = building_manager.evaluate_placement(_ghost_data_id, _ghost_cell, peer_id)
	_ghost_valid = bool(check.get("ok", false))
	_ghost_reason = str(check.get("reason", ""))
	var material: StandardMaterial3D = _ghost_mesh.material_override as StandardMaterial3D
	if _ghost_valid:
		material.albedo_color = Color(0.2, 0.9, 0.3, 0.45)
	else:
		material.albedo_color = Color(0.95, 0.08, 0.08, 0.72)


func _on_upgrade_requested() -> void:
	if selected_building == null or not is_instance_valid(selected_building):
		return
	building_manager.request_upgrade(selected_building.building_id)


func _on_sell_requested() -> void:
	if selected_building == null or not is_instance_valid(selected_building):
		return
	var building_id: int = selected_building.building_id
	building_manager.request_sell(building_id)
	if building_manager.get_building(building_id) == null:
		selected_building = null
		_refresh_hud_selection()


func _on_building_action_rejected(reason: String) -> void:
	_show_toast(reason)


func _show_toast(reason: String) -> void:
	if hud_root.has_method("show_toast"):
		hud_root.call("show_toast", reason)


func _world_point_from_screen(screen_pos: Vector2) -> Vector3:
	var hit: Dictionary = _raycast(screen_pos, 1 | 8 | 16 | 32)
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


func _building_from_collider(collider: Variant) -> BuildingEntity:
	var node: Node = collider as Node
	while node != null:
		var building: BuildingEntity = node as BuildingEntity
		if building != null:
			return building
		node = node.get_parent()
	return null


func _spawn_click_ring(world_pos: Vector3, color: Color) -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.85
	ring.mesh = torus
	ring.position = Vector3(world_pos.x, 0.12, world_pos.z)
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = material
	vfx_root.add_child(ring)
	var tween: Tween = create_tween()
	tween.tween_property(ring, "scale", Vector3(1.8, 1.0, 1.8), 0.9)
	tween.parallel().tween_property(material, "albedo_color:a", 0.0, 0.9)
	tween.tween_callback(ring.queue_free)


func _on_combat_banner(message: String) -> void:
	_show_toast(message)


func _on_lobby_updated() -> void:
	if GameManager.local_team != GameManager.Team.HUMAN:
		_set_build_menu_open(false)
		_cancel_ghost()
	if GameManager.local_team != GameManager.Team.VAMPIRE:
		_set_blood_shop_open(false)


func _on_match_state_updated(state: int, _timer: float, _winner_team: int) -> void:
	if (state == GameManager.MatchState.HEADSTART or state == GameManager.MatchState.HUNT) and not _fog_started:
		if fog_manager != null:
			fog_manager.begin_match()
			_fog_started = true
		if bot_manager != null:
			bot_manager.begin_match()
		if day_night_manager != null:
			day_night_manager.begin_match()
	if state == GameManager.MatchState.HUNT or state == GameManager.MatchState.MATCH_OVER:
		grid_manager.open_sanctum_gates()
	_refresh_hud_selection()


func _sync_sanctum_gates_to_match_state() -> void:
	if GameManager.match_state == GameManager.MatchState.HUNT or GameManager.match_state == GameManager.MatchState.MATCH_OVER:
		grid_manager.open_sanctum_gates()


func _refresh_hud_selection() -> void:
	if not is_instance_valid(selected_unit):
		selected_unit = null
	if not is_instance_valid(selected_building):
		selected_building = null
	if hud_root != null and hud_root.has_method("set_selected_unit"):
		hud_root.call("set_selected_unit", selected_unit)
	if hud_root != null and hud_root.has_method("set_selected_building"):
		hud_root.call("set_selected_building", selected_building)


func _local_player_is_human() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return GameManager.local_team == GameManager.Team.HUMAN


func _local_player_is_vampire() -> bool:
	if not NetworkManager.has_active_peer():
		return false
	return GameManager.local_team == GameManager.Team.VAMPIRE


func _awaiting_handshake() -> bool:
	return NetworkManager.has_active_peer() and GameManager.match_state == GameManager.MatchState.LOADING


func _inputs_locked() -> bool:
	if not NetworkManager.has_active_peer():
		return false
	return (
		GameManager.match_state == GameManager.MatchState.LOADING
		or GameManager.match_state == GameManager.MatchState.MATCH_OVER
	)


func _select_owned_role(role_id: String) -> bool:
	var local_peer: int = 1
	if NetworkManager.has_active_peer():
		local_peer = multiplayer.get_unique_id()
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or not unit.is_alive:
			continue
		if unit.owner_peer_id != local_peer or unit.role_id != role_id:
			continue
		selected_unit = unit
		selected_building = null
		if camera_rig.has_method("set_follow_target"):
			camera_rig.call("set_follow_target", unit)
		_refresh_hud_selection()
		return true
	return false


func _request_cast_ability(slot: int) -> void:
	if selected_unit == null or not selected_unit.is_locally_owned() or not selected_unit.is_alive:
		return
	var ability: AbilityData = _ability_data_for_selected(slot)
	if ability == null:
		return
	match ability.target_type:
		AbilityData.TargetType.INSTANT:
			ability_manager.request_cast_ability(
				selected_unit.unit_id,
				slot,
				selected_unit.global_position,
				-1
			)
		AbilityData.TargetType.POINT, AbilityData.TargetType.DIRECTION:
			# Quick-cast toward mouse cursor.
			var mouse: Vector2 = get_viewport().get_mouse_position()
			var world_pos: Vector3 = _world_point_from_screen(mouse)
			ability_manager.request_cast_ability(selected_unit.unit_id, slot, world_pos, -1)
		AbilityData.TargetType.UNIT_ENEMY, AbilityData.TargetType.BUILDING_ALLY:
			_pending_ability_slot = slot
			_ability_target_mode = true
			_show_toast("Select a target for %s" % ability.display_name)
		_:
			pass


func _request_level_ability(slot: int) -> void:
	if selected_unit == null or not selected_unit.is_locally_owned():
		return
	ability_manager.request_level_ability(selected_unit.unit_id, slot)


func _confirm_ability_target(screen_pos: Vector2) -> void:
	if selected_unit == null or not selected_unit.is_locally_owned():
		_cancel_ability_targeting()
		return
	var ability: AbilityData = _ability_data_for_selected(_pending_ability_slot)
	if ability == null:
		_cancel_ability_targeting()
		return
	var target_id: int = -1
	var target_pos: Vector3 = _world_point_from_screen(screen_pos)
	if ability.target_type == AbilityData.TargetType.UNIT_ENEMY:
		var unit_hit: Dictionary = _raycast(screen_pos, 2 | 4)
		var target_unit: UnitController = unit_hit.get("collider") as UnitController
		if target_unit == null or not target_unit.is_alive or target_unit.team == selected_unit.team:
			_show_toast("Select an enemy unit")
			return
		target_id = target_unit.unit_id
		target_pos = target_unit.global_position
	elif ability.target_type == AbilityData.TargetType.BUILDING_ALLY:
		var building_hit: Dictionary = _raycast(screen_pos, 8)
		var building: BuildingEntity = _building_from_collider(building_hit.get("collider"))
		if building == null or building.team != selected_unit.team:
			_show_toast("Select a friendly building")
			return
		target_id = building.building_id
		target_pos = building.footprint_center()
	ability_manager.request_cast_ability(selected_unit.unit_id, _pending_ability_slot, target_pos, target_id)
	_cancel_ability_targeting()


func _cancel_ability_targeting() -> void:
	_ability_target_mode = false
	_pending_ability_slot = -1


func _ability_data_for_selected(slot: int) -> AbilityData:
	if selected_unit == null:
		return null
	return VampireSubclasses.ability_for_unit_slot(selected_unit, slot)


func _on_recruit_slayer_requested() -> void:
	if not is_instance_valid(selected_building) or selected_building.data_id != "slayer_guild":
		return
	building_manager.request_recruit_slayer(selected_building.building_id)


func _on_slayer_upgrade_requested(upgrade_id: String) -> void:
	economy_manager.request_buy_slayer_upgrade(upgrade_id)


func _on_ability_cast_requested(slot: int) -> void:
	_request_cast_ability(slot)


func _on_ability_level_requested(slot: int) -> void:
	_request_level_ability(slot)


func _on_minimap_pan_requested(world_pos: Vector3) -> void:
	if camera_rig.has_method("pan_to"):
		camera_rig.call("pan_to", world_pos)


func _on_minimap_move_requested(world_pos: Vector3) -> void:
	_spawn_click_ring(world_pos, Color(0.15, 1.0, 0.2))
	_command_selected_move(world_pos)


func _on_sun_flare_requested() -> void:
	if not is_instance_valid(selected_building) or selected_building.data_id != "watchtower":
		return
	ability_manager.request_sun_flare(selected_building.building_id)
