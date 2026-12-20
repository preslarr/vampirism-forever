extends Control

signal upgrade_requested()
signal sell_requested()
signal recruit_slayer_requested()
signal slayer_upgrade_requested(upgrade_id: String)
signal ability_cast_requested(slot: int)
signal ability_level_requested(slot: int)
signal sun_flare_requested()
signal minimap_pan_requested(world_pos: Vector3)
signal minimap_move_requested(world_pos: Vector3)

const TOP_BAR_HEIGHT: float = 52.0
const BOTTOM_BAR_HEIGHT: float = 176.0
const ABILITY_LABELS: Array[String] = ["Q", "W", "E", "R"]
const SLAYER_UPGRADE_IDS: Array[String] = ["slayer_bolts", "slayer_plate", "slayer_boots"]

var selected_unit: UnitController = null
var selected_building: BuildingEntity = null
var ability_manager: AbilityManager = null

var _phase_label: Label = null
var _alive_label: Label = null
var _resource_label: Label = null
var _debug_label: Label = null
var _portrait: ColorRect = null
var _unit_name_label: Label = null
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _stat_label: Label = null
var _xp_row: HBoxContainer = null
var _level_label: Label = null
var _xp_bar: ProgressBar = null
var _xp_label: Label = null
var _ability_slots: Array[Dictionary] = []
var _hero_switch_row: HBoxContainer = null
var _hero_1_button: Button = null
var _hero_2_button: Button = null
var _building_inspector: PanelContainer = null
var _building_name_label: Label = null
var _building_hp_label: Label = null
var _building_status_label: Label = null
var _upgrade_button: Button = null
var _sell_button: Button = null
var _recruit_button: Button = null
var _sun_flare_button: Button = null
var _armory_row: VBoxContainer = null
var _armory_buttons: Dictionary = {}
var _toast_label: Label = null
var _toast_left: float = 0.0
var _countdown_label: Label = null
var _cycle_label: Label = null
var _cycle_banner: Label = null
var _cycle_banner_left: float = 0.0
var _top_bar: PanelContainer = null
var _bottom_bar: PanelContainer = null
var _day_night: DayNightManager = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	GameManager.match_state_updated.connect(_on_match_state_updated)
	GameManager.headstart_countdown.connect(_on_headstart_countdown)
	_bind_day_night()
	_refresh()


func bind_ability_manager(manager: AbilityManager) -> void:
	ability_manager = manager
	if ability_manager != null and not ability_manager.ability_state_changed.is_connected(_on_ability_state_changed):
		ability_manager.ability_state_changed.connect(_on_ability_state_changed)


func set_selected_unit(unit: UnitController) -> void:
	selected_unit = unit
	_refresh_unit_panel()
	_refresh_ability_bar()


func set_selected_building(building: BuildingEntity) -> void:
	selected_building = building
	_refresh_building_inspector()


func show_toast(message: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = message
	_toast_label.visible = true
	_toast_left = 2.5


func _process(delta: float) -> void:
	_refresh()
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast_left <= 0.0 and _toast_label != null:
			_toast_label.visible = false
	if _cycle_banner_left > 0.0:
		_cycle_banner_left -= delta
		if _cycle_banner_left <= 0.0 and _cycle_banner != null:
			_cycle_banner.visible = false


func _build_ui() -> void:
	_top_bar = _make_bar_panel()
	_top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_bar.offset_bottom = TOP_BAR_HEIGHT
	add_child(_top_bar)

	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 18)
	_top_bar.add_child(top_row)

	_phase_label = _make_label("LOADING", 18)
	top_row.add_child(_phase_label)

	_cycle_label = _make_label("", 15)
	_cycle_label.modulate = Color(0.82, 0.78, 0.72)
	top_row.add_child(_cycle_label)

	_alive_label = _make_label("Humans 0    Vampires 0", 16)
	top_row.add_child(_alive_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	_resource_label = _make_label("Lumber 0    Gold 0", 16)
	top_row.add_child(_resource_label)

	_debug_label = _make_label("", 13)
	_debug_label.modulate = Color(0.85, 0.78, 0.55)
	top_row.add_child(_debug_label)

	_bottom_bar = _make_bar_panel()
	_bottom_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bottom_bar.offset_top = -BOTTOM_BAR_HEIGHT
	add_child(_bottom_bar)

	var bottom_row: HBoxContainer = HBoxContainer.new()
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_theme_constant_override("separation", 14)
	_bottom_bar.add_child(bottom_row)

	_portrait = ColorRect.new()
	_portrait.custom_minimum_size = Vector2(72.0, 72.0)
	_portrait.color = Color(0.2, 0.22, 0.28)
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(_portrait)

	var unit_column: VBoxContainer = VBoxContainer.new()
	unit_column.custom_minimum_size = Vector2(220.0, 0.0)
	unit_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit_column.add_theme_constant_override("separation", 4)
	bottom_row.add_child(unit_column)

	_unit_name_label = _make_label("No unit selected", 16)
	unit_column.add_child(_unit_name_label)

	_hp_bar = _make_progress_bar(Color(0.22, 0.72, 0.32))
	unit_column.add_child(_hp_bar)
	_hp_label = _make_label("HP —", 13)
	unit_column.add_child(_hp_label)
	_stat_label = _make_label("Dmg —    Spd —", 13)
	unit_column.add_child(_stat_label)

	_xp_row = HBoxContainer.new()
	_xp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_xp_row.add_theme_constant_override("separation", 8)
	unit_column.add_child(_xp_row)

	_level_label = _make_label("Lv 1", 13)
	_xp_row.add_child(_level_label)
	_xp_bar = _make_progress_bar(Color(0.55, 0.38, 0.86))
	_xp_bar.custom_minimum_size = Vector2(140.0, 12.0)
	_xp_row.add_child(_xp_bar)
	_xp_label = _make_label("0 / 100", 13)
	_xp_row.add_child(_xp_label)

	_hero_switch_row = HBoxContainer.new()
	_hero_switch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_switch_row.add_theme_constant_override("separation", 6)
	unit_column.add_child(_hero_switch_row)
	_hero_1_button = _make_small_button("1 Hero")
	_hero_1_button.pressed.connect(func() -> void: ability_cast_requested.emit(-1))
	_hero_switch_row.add_child(_hero_1_button)
	_hero_2_button = _make_small_button("2 Slayer")
	_hero_2_button.pressed.connect(func() -> void: ability_cast_requested.emit(-2))
	_hero_switch_row.add_child(_hero_2_button)
	# Hero buttons are informational; actual switching is via hotkeys in GameWorld.
	_hero_1_button.disabled = true
	_hero_2_button.disabled = true

	var ability_row: HBoxContainer = HBoxContainer.new()
	ability_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ability_row.add_theme_constant_override("separation", 8)
	ability_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom_row.add_child(ability_row)

	for slot_index: int in range(ABILITY_LABELS.size()):
		var slot_data: Dictionary = _make_ability_slot(slot_index, ABILITY_LABELS[slot_index])
		_ability_slots.append(slot_data)
		ability_row.add_child(slot_data["root"])

	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(bottom_spacer)

	_building_inspector = _make_bar_panel()
	_building_inspector.custom_minimum_size = Vector2(260.0, 120.0)
	_building_inspector.visible = false
	bottom_row.add_child(_building_inspector)

	var inspector_column: VBoxContainer = VBoxContainer.new()
	inspector_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inspector_column.add_theme_constant_override("separation", 4)
	_building_inspector.add_child(inspector_column)
	_building_name_label = _make_label("Building", 15)
	inspector_column.add_child(_building_name_label)
	_building_hp_label = _make_label("HP —", 13)
	inspector_column.add_child(_building_hp_label)
	_building_status_label = _make_label("", 12)
	inspector_column.add_child(_building_status_label)
	var inspector_buttons: HBoxContainer = HBoxContainer.new()
	inspector_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inspector_buttons.add_theme_constant_override("separation", 6)
	inspector_column.add_child(inspector_buttons)
	_upgrade_button = Button.new()
	_upgrade_button.text = "Upgrade (U)"
	_upgrade_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_upgrade_button.focus_mode = Control.FOCUS_NONE
	_upgrade_button.pressed.connect(_on_upgrade_pressed)
	inspector_buttons.add_child(_upgrade_button)
	_sell_button = Button.new()
	_sell_button.text = "Sell (Del)"
	_sell_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_sell_button.focus_mode = Control.FOCUS_NONE
	_sell_button.pressed.connect(_on_sell_pressed)
	inspector_buttons.add_child(_sell_button)
	_recruit_button = Button.new()
	_recruit_button.text = "Recruit Slayer"
	_recruit_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_recruit_button.focus_mode = Control.FOCUS_NONE
	_recruit_button.pressed.connect(_on_recruit_pressed)
	inspector_buttons.add_child(_recruit_button)
	_sun_flare_button = Button.new()
	_sun_flare_button.text = "Sun Flare (Q)"
	_sun_flare_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_sun_flare_button.focus_mode = Control.FOCUS_NONE
	_sun_flare_button.pressed.connect(_on_sun_flare_pressed)
	inspector_buttons.add_child(_sun_flare_button)

	_armory_row = VBoxContainer.new()
	_armory_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_armory_row.add_theme_constant_override("separation", 2)
	inspector_column.add_child(_armory_row)
	for upgrade_id: String in SLAYER_UPGRADE_IDS:
		var button: Button = Button.new()
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_on_armory_pressed.bind(upgrade_id))
		_armory_row.add_child(button)
		_armory_buttons[upgrade_id] = button

	_toast_label = Label.new()
	_toast_label.visible = false
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.offset_left = -220.0
	_toast_label.offset_right = 220.0
	_toast_label.offset_top = 64.0
	_toast_label.offset_bottom = 96.0
	_toast_label.add_theme_font_size_override("font_size", 16)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45))
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	_countdown_label = Label.new()
	_countdown_label.visible = false
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.set_anchors_preset(Control.PRESET_CENTER)
	_countdown_label.offset_left = -80.0
	_countdown_label.offset_right = 80.0
	_countdown_label.offset_top = -48.0
	_countdown_label.offset_bottom = 48.0
	_countdown_label.add_theme_font_size_override("font_size", 64)
	_countdown_label.add_theme_color_override("font_color", Color(0.95, 0.82, 0.35))
	_countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_countdown_label)

	_cycle_banner = Label.new()
	_cycle_banner.visible = false
	_cycle_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cycle_banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_cycle_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_cycle_banner.offset_left = -280.0
	_cycle_banner.offset_right = 280.0
	_cycle_banner.offset_top = 72.0
	_cycle_banner.offset_bottom = 124.0
	_cycle_banner.add_theme_font_size_override("font_size", 28)
	_cycle_banner.add_theme_color_override("font_color", Color(1.0, 0.38, 0.34))
	_cycle_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cycle_banner)

	var minimap_scene: PackedScene = load("res://scenes/ui/Minimap.tscn") as PackedScene
	if minimap_scene != null:
		var minimap: Control = minimap_scene.instantiate() as Control
		minimap.name = "Minimap"
		add_child(minimap)
		if minimap.has_signal("pan_requested"):
			minimap.connect("pan_requested", _on_minimap_pan_requested)
		if minimap.has_signal("move_requested"):
			minimap.connect("move_requested", _on_minimap_move_requested)


func _refresh() -> void:
	_phase_label.text = _phase_text()
	_refresh_cycle_indicator()
	_alive_label.text = "Humans %d    Vampires %d" % [_count_alive(GameManager.Team.HUMAN), _count_alive(GameManager.Team.VAMPIRE)]
	_resource_label.text = "Lumber %d    Gold %d" % [GameManager.local_lumber, GameManager.local_gold]
	if OS.is_debug_build() and (not NetworkManager.has_active_peer() or multiplayer.is_server()):
		var debug_bits: Array[String] = ["F7 +500"]
		if GameManager.match_state == GameManager.MatchState.HEADSTART:
			debug_bits.append("F8 skip")
		_debug_label.text = "  ".join(debug_bits)
		_debug_label.visible = true
	else:
		_debug_label.visible = false
	_refresh_unit_panel()
	_refresh_ability_bar()
	_refresh_building_inspector()
	_refresh_countdown()
	_refresh_hero_switcher()


func _refresh_unit_panel() -> void:
	if selected_unit == null or not is_instance_valid(selected_unit):
		selected_unit = null
		_portrait.color = Color(0.2, 0.22, 0.28)
		_unit_name_label.text = "No unit selected"
		_hp_bar.max_value = 1.0
		_hp_bar.value = 0.0
		_hp_label.text = "HP —"
		_stat_label.text = "Dmg —    Spd —"
		_xp_row.visible = false
		return

	var stats: UnitStatsData = GameDatabase.get_unit(selected_unit.role_id)
	var display_name: String = selected_unit.role_id
	var portrait_color: Color = Color.CORNFLOWER_BLUE
	if stats != null:
		display_name = stats.display_name
		portrait_color = stats.mesh_color
	if selected_unit.role_id == "elder_vampire":
		display_name = "%s — %s" % [display_name, VampireSubclasses.display_name(selected_unit.vampire_subclass)]
		portrait_color = VampireSubclasses.tint_for(selected_unit.vampire_subclass)
	_portrait.color = portrait_color
	_unit_name_label.text = display_name
	_hp_bar.max_value = maxf(selected_unit.max_hp, 1.0)
	_hp_bar.value = clampf(selected_unit.hp, 0.0, selected_unit.max_hp)
	_hp_label.text = "HP %d / %d" % [int(round(selected_unit.hp)), int(round(selected_unit.max_hp))]
	_stat_label.text = "Dmg %d    Spd %.1f    Arm %d" % [
		int(round(selected_unit.attack_damage)),
		selected_unit.move_speed,
		int(round(selected_unit.armor)),
	]

	var can_level: bool = stats != null and stats.can_level
	_xp_row.visible = can_level
	if can_level:
		var xp_needed: float = 100.0 * float(selected_unit.level)
		_level_label.text = "Lv %d" % selected_unit.level
		_xp_bar.max_value = maxf(xp_needed, 1.0)
		_xp_bar.value = clampf(selected_unit.xp, 0.0, xp_needed)
		_xp_label.text = "%d / %d    SP %d" % [int(selected_unit.xp), int(xp_needed), selected_unit.skill_points]


func _refresh_ability_bar() -> void:
	for slot_index: int in range(_ability_slots.size()):
		var slot_data: Dictionary = _ability_slots[slot_index]
		var name_label: Label = slot_data["name"]
		var cd_label: Label = slot_data["cooldown"]
		var rank_label: Label = slot_data["rank"]
		var plus_button: Button = slot_data["plus"]
		var tip_label: Label = slot_data["tooltip"]
		var overlay: ColorRect = slot_data["overlay"]
		if selected_unit == null or not is_instance_valid(selected_unit):
			name_label.text = ABILITY_LABELS[slot_index]
			cd_label.text = ""
			rank_label.text = ""
			plus_button.visible = false
			tip_label.text = ""
			overlay.modulate.a = 0.0
			var empty_root: Control = slot_data["root"]
			empty_root.tooltip_text = ""
			continue
		var stats: UnitStatsData = GameDatabase.get_unit(selected_unit.role_id)
		if stats == null or slot_index >= stats.ability_ids.size():
			name_label.text = ABILITY_LABELS[slot_index]
			cd_label.text = ""
			rank_label.text = ""
			plus_button.visible = false
			tip_label.text = ""
			overlay.modulate.a = 0.0
			continue
		var ability: AbilityData = VampireSubclasses.ability_for_unit_slot(selected_unit, slot_index)
		if ability == null:
			continue
		var rank: int = 0
		if slot_index < selected_unit.ability_ranks.size():
			rank = int(selected_unit.ability_ranks[slot_index])
		name_label.text = "%s\n%s" % [ABILITY_LABELS[slot_index], ability.display_name.substr(0, 10)]
		rank_label.text = "R%d/%d" % [rank, ability.max_rank]
		tip_label.text = ability.description
		var tip_text: String = "%s\n%s" % [ability.display_name, ability.description]
		var slot_root: Control = slot_data["root"]
		slot_root.tooltip_text = tip_text
		var click_button: Button = slot_data["click"]
		click_button.tooltip_text = tip_text
		var cd_left: float = 0.0
		if ability_manager != null:
			cd_left = ability_manager.cooldown_left(selected_unit, slot_index)
		if cd_left > 0.0:
			cd_label.text = "%.0f" % ceil(cd_left)
			overlay.modulate.a = clampf(cd_left / 10.0, 0.25, 0.7)
		else:
			cd_label.text = ""
			overlay.modulate.a = 0.0 if rank > 0 else 0.45
		var can_level: bool = stats.can_level and selected_unit.skill_points > 0 and rank < ability.max_rank
		if can_level and ability.unlock_level <= selected_unit.level and (slot_index != 3 or selected_unit.level >= 4):
			plus_button.visible = true
		else:
			plus_button.visible = false


func _refresh_hero_switcher() -> void:
	var has_human: bool = _owned_role_alive("human")
	var has_slayer: bool = _owned_role_alive("slayer")
	var has_vampire: bool = _owned_role_alive("elder_vampire") or _owned_role_alive("familiar")
	_hero_switch_row.visible = has_human or has_slayer or has_vampire
	if has_vampire:
		_hero_1_button.text = "1 Vampire"
		_hero_2_button.visible = false
	else:
		_hero_1_button.text = "1 Builder"
		_hero_2_button.visible = true
		_hero_2_button.text = "2 Slayer" if has_slayer else "2 Slayer (none)"


func _refresh_building_inspector() -> void:
	if _building_inspector == null:
		return
	if selected_building == null or not is_instance_valid(selected_building):
		selected_building = null
		_building_inspector.visible = false
		return
	_building_inspector.visible = true
	var data: BuildingData = GameDatabase.get_building(selected_building.data_id)
	var display_name: String = selected_building.data_id
	if data != null:
		display_name = data.display_name
	_building_name_label.text = display_name
	_building_hp_label.text = "HP %d / %d" % [int(round(selected_building.hp)), int(round(selected_building.max_hp))]
	var status: String = ""
	if selected_building.constructing:
		status = "Constructing"
	elif selected_building.upgrading:
		status = "Upgrading"
	_building_status_label.text = status
	var local_peer: int = 1
	if NetworkManager.has_active_peer():
		local_peer = multiplayer.get_unique_id()
	var owns: bool = selected_building.owner_peer_id == local_peer
	var can_upgrade: bool = owns and data != null and not data.upgrade_to_id.is_empty() and not selected_building.constructing and not selected_building.upgrading
	_upgrade_button.visible = can_upgrade
	_upgrade_button.disabled = not can_upgrade
	if can_upgrade and data != null:
		var next_data: BuildingData = GameDatabase.get_building(data.upgrade_to_id)
		if next_data != null:
			_upgrade_button.text = "Upgrade (U) %dL %dG" % [next_data.lumber_cost, next_data.gold_cost]
	_sell_button.visible = owns and not selected_building.upgrading
	_sell_button.disabled = not _sell_button.visible
	var is_guild: bool = owns and selected_building.data_id == "slayer_guild" and not selected_building.constructing
	_recruit_button.visible = is_guild
	_recruit_button.disabled = not is_guild
	if is_guild:
		_recruit_button.text = "Recruit 100L/75G"
	var is_watchtower: bool = owns and selected_building.data_id == "watchtower" and not selected_building.constructing
	_sun_flare_button.visible = is_watchtower
	_sun_flare_button.disabled = not is_watchtower
	if is_watchtower and ability_manager != null:
		var cd: float = ability_manager.sun_flare_cooldown(selected_building.building_id)
		if cd > 0.0:
			_sun_flare_button.text = "Sun Flare %.0fs" % ceil(cd)
			_sun_flare_button.disabled = true
		else:
			_sun_flare_button.text = "Sun Flare (Q)"
	_armory_row.visible = is_guild
	if is_guild:
		_refresh_armory_buttons(local_peer)


func _refresh_armory_buttons(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	var economy: EconomyManager = null
	if world != null:
		economy = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
	for upgrade_id: String in SLAYER_UPGRADE_IDS:
		var button: Button = _armory_buttons.get(upgrade_id) as Button
		if button == null:
			continue
		var data: ShopUpgradeData = GameDatabase.get_shop_upgrade(upgrade_id)
		if data == null:
			continue
		var rank: int = 0
		if economy != null:
			rank = economy.slayer_rank_of(peer_id, upgrade_id)
		var cost: int = 0
		if rank < data.costs.size():
			cost = int(data.costs[rank])
		elif not data.costs.is_empty():
			cost = int(data.costs[data.costs.size() - 1])
		if rank >= data.max_rank:
			button.text = "%s MAX" % data.display_name
			button.disabled = true
		else:
			button.text = "%s R%d %dG" % [data.display_name, rank + 1, cost]
			button.disabled = false


func _on_upgrade_pressed() -> void:
	upgrade_requested.emit()


func _on_sell_pressed() -> void:
	sell_requested.emit()


func _on_recruit_pressed() -> void:
	recruit_slayer_requested.emit()


func _on_sun_flare_pressed() -> void:
	sun_flare_requested.emit()


func _on_minimap_pan_requested(world_pos: Vector3) -> void:
	minimap_pan_requested.emit(world_pos)


func _on_minimap_move_requested(world_pos: Vector3) -> void:
	minimap_move_requested.emit(world_pos)


func _on_armory_pressed(upgrade_id: String) -> void:
	slayer_upgrade_requested.emit(upgrade_id)


func _on_ability_pressed(slot: int) -> void:
	ability_cast_requested.emit(slot)


func _on_ability_level_pressed(slot: int) -> void:
	ability_level_requested.emit(slot)


func _on_ability_state_changed() -> void:
	_refresh_ability_bar()


func _refresh_countdown() -> void:
	if GameManager.match_state != GameManager.MatchState.HEADSTART:
		_countdown_label.visible = false
		return
	var seconds_left: int = int(ceil(GameManager.match_timer))
	if seconds_left >= 1 and seconds_left <= 5:
		_countdown_label.text = str(seconds_left)
		_countdown_label.visible = true
	else:
		_countdown_label.visible = false


func _phase_text() -> String:
	match GameManager.match_state:
		GameManager.MatchState.LOADING:
			return "LOADING"
		GameManager.MatchState.HEADSTART:
			return "HEADSTART: %s" % _format_clock(GameManager.match_timer, true)
		GameManager.MatchState.HUNT:
			return "THE HUNT: %s" % _format_clock(GameManager.match_timer, false)
		GameManager.MatchState.MATCH_OVER:
			return "MATCH OVER"
		_:
			return "SANDBOX"


func _format_clock(seconds: float, round_up: bool) -> String:
	var total: int = int(ceil(seconds)) if round_up else int(floor(seconds))
	total = maxi(total, 0)
	var minutes: int = floori(total / 60.0)
	var remainder: int = total % 60
	return "%d:%02d" % [minutes, remainder]


func _count_alive(team: int) -> int:
	var world: Node = get_tree().current_scene
	if world == null:
		return 0
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return 0
	var count: int = 0
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or not unit.is_alive:
			continue
		if unit.team == team:
			count += 1
	return count


func _owned_role_alive(role_id: String) -> bool:
	var world: Node = get_tree().current_scene
	if world == null:
		return false
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return false
	var local_peer: int = 1
	if NetworkManager.has_active_peer():
		local_peer = multiplayer.get_unique_id()
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or not unit.is_alive:
			continue
		if unit.owner_peer_id == local_peer and unit.role_id == role_id:
			return true
	return false


func _bind_day_night() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	_day_night = world.get_node_or_null("Systems/DayNightManager") as DayNightManager
	if _day_night == null:
		return
	if not _day_night.cycle_updated.is_connected(_on_cycle_updated):
		_day_night.cycle_updated.connect(_on_cycle_updated)
	if not _day_night.blood_moon_started.is_connected(_on_blood_moon_started):
		_day_night.blood_moon_started.connect(_on_blood_moon_started)
	if not _day_night.blood_moon_ended.is_connected(_on_blood_moon_ended):
		_day_night.blood_moon_ended.connect(_on_blood_moon_ended)
	if not _day_night.warning_started.is_connected(_on_warning_started):
		_day_night.warning_started.connect(_on_warning_started)


func _refresh_cycle_indicator() -> void:
	if _cycle_label == null:
		return
	if _day_night == null:
		_bind_day_night()
	if _day_night == null or not _day_night.is_cycle_running():
		_cycle_label.text = ""
		_cycle_label.visible = false
		return
	_cycle_label.visible = true
	if _day_night.is_blood_moon:
		_cycle_label.text = "BLOOD MOON: %s" % _format_clock(_day_night.time_remaining, true)
		_cycle_label.modulate = Color(1.0, 0.38, 0.34)
	elif _day_night.phase == DayNightManager.CyclePhase.WARNING:
		_cycle_label.text = "BLOOD MOON IN %s" % _format_clock(_day_night.time_remaining, true)
		_cycle_label.modulate = Color(1.0, 0.62, 0.42)
	else:
		_cycle_label.text = "NIGHT  ·  MOON IN %s" % _format_clock(_day_night.time_remaining + DayNightManager.WARNING_SEC, true)
		_cycle_label.modulate = Color(0.82, 0.78, 0.72)


func _show_cycle_banner(message: String) -> void:
	if _cycle_banner == null:
		return
	_cycle_banner.text = message
	_cycle_banner.visible = true
	_cycle_banner_left = 3.2


func _on_cycle_updated(_phase: int, _is_blood_moon: bool, _time_remaining: float, _hunt_elapsed: float) -> void:
	_refresh_cycle_indicator()


func _on_blood_moon_started() -> void:
	_show_cycle_banner("BLOOD MOON RISES")


func _on_blood_moon_ended() -> void:
	_show_cycle_banner("THE BLOOD MOON SUBSIDES")


func _on_warning_started() -> void:
	_show_cycle_banner("THE BLOOD MOON APPROACHES")


func _on_match_state_updated(_state: int, _timer: float, _winner_team: int) -> void:
	_bind_day_night()
	_refresh()


func _on_headstart_countdown(seconds_left: int) -> void:
	if seconds_left >= 1 and seconds_left <= 5:
		_countdown_label.text = str(seconds_left)
		_countdown_label.visible = true


func _make_bar_panel() -> PanelContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.08, 0.88)
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_label(text: String, font_size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(0.93, 0.9, 0.84))
	return label


func _make_small_button(text: String) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(84.0, 24.0)
	return button


func _make_progress_bar(fill: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(180.0, 14.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background: StyleBoxFlat = StyleBoxFlat.new()
	background.bg_color = Color(0.16, 0.15, 0.18)
	var foreground: StyleBoxFlat = StyleBoxFlat.new()
	foreground.bg_color = fill
	bar.add_theme_stylebox_override("background", background)
	bar.add_theme_stylebox_override("fill", foreground)
	return bar


func _make_ability_slot(slot_index: int, slot_name: String) -> Dictionary:
	var slot: PanelContainer = PanelContainer.new()
	slot.custom_minimum_size = Vector2(78.0, 78.0)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.14, 0.12, 0.16, 0.95)
	style.border_color = Color(0.45, 0.38, 0.28)
	style.set_border_width_all(1)
	style.content_margin_left = 4.0
	style.content_margin_right = 4.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	slot.add_theme_stylebox_override("panel", style)

	var root: Control = Control.new()
	root.custom_minimum_size = Vector2(70.0, 70.0)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(root)

	var overlay: ColorRect = ColorRect.new()
	overlay.color = Color(0.05, 0.05, 0.08, 0.0)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)

	var name_label: Label = Label.new()
	name_label.text = slot_name
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	name_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	name_label.offset_bottom = 36.0
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color", Color(0.9, 0.84, 0.7))
	root.add_child(name_label)

	var cd_label: Label = Label.new()
	cd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cd_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	cd_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cd_label.add_theme_font_size_override("font_size", 18)
	cd_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
	root.add_child(cd_label)

	var rank_label: Label = Label.new()
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rank_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	rank_label.offset_top = -16.0
	rank_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rank_label.add_theme_font_size_override("font_size", 11)
	rank_label.add_theme_color_override("font_color", Color(0.75, 0.8, 0.95))
	root.add_child(rank_label)

	var plus_button: Button = Button.new()
	plus_button.text = "+"
	plus_button.visible = false
	plus_button.focus_mode = Control.FOCUS_NONE
	plus_button.mouse_filter = Control.MOUSE_FILTER_STOP
	plus_button.custom_minimum_size = Vector2(18.0, 18.0)
	plus_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	plus_button.offset_left = -20.0
	plus_button.offset_bottom = 18.0
	plus_button.pressed.connect(_on_ability_level_pressed.bind(slot_index))
	root.add_child(plus_button)

	var tip_label: Label = Label.new()
	tip_label.visible = false
	tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_label.custom_minimum_size = Vector2(180.0, 0.0)
	tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_label.add_theme_font_size_override("font_size", 11)
	# Tooltip via hover would need more UI; keep description available for future hover.
	root.add_child(tip_label)

	var click_button: Button = Button.new()
	click_button.flat = true
	click_button.focus_mode = Control.FOCUS_NONE
	click_button.mouse_filter = Control.MOUSE_FILTER_STOP
	click_button.set_anchors_preset(Control.PRESET_FULL_RECT)
	click_button.pressed.connect(_on_ability_pressed.bind(slot_index))
	root.add_child(click_button)

	return {
		"root": slot,
		"name": name_label,
		"cooldown": cd_label,
		"rank": rank_label,
		"plus": plus_button,
		"tooltip": tip_label,
		"overlay": overlay,
		"click": click_button,
	}
