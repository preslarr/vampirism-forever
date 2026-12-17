extends Control

const TOP_BAR_HEIGHT: float = 52.0
const BOTTOM_BAR_HEIGHT: float = 132.0
const ABILITY_LABELS: Array[String] = ["Q", "W", "E", "R"]

var selected_unit: UnitController = null

var _phase_label: Label = null
var _alive_label: Label = null
var _resource_label: Label = null
var _debug_label: Label = null
var _portrait: ColorRect = null
var _unit_name_label: Label = null
var _hp_bar: ProgressBar = null
var _hp_label: Label = null
var _xp_row: HBoxContainer = null
var _level_label: Label = null
var _xp_bar: ProgressBar = null
var _xp_label: Label = null
var _ability_slots: Array[PanelContainer] = []
var _building_inspector: PanelContainer = null
var _countdown_label: Label = null
var _top_bar: PanelContainer = null
var _bottom_bar: PanelContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	GameManager.match_state_updated.connect(_on_match_state_updated)
	GameManager.headstart_countdown.connect(_on_headstart_countdown)
	_refresh()


func set_selected_unit(unit: UnitController) -> void:
	selected_unit = unit
	_refresh_unit_panel()


func _process(_delta: float) -> void:
	_refresh()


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

	var ability_row: HBoxContainer = HBoxContainer.new()
	ability_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ability_row.add_theme_constant_override("separation", 8)
	ability_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom_row.add_child(ability_row)

	for slot_name: String in ABILITY_LABELS:
		var slot: PanelContainer = _make_ability_slot(slot_name)
		_ability_slots.append(slot)
		ability_row.add_child(slot)

	var bottom_spacer: Control = Control.new()
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(bottom_spacer)

	_building_inspector = _make_bar_panel()
	_building_inspector.custom_minimum_size = Vector2(220.0, 96.0)
	_building_inspector.visible = false
	bottom_row.add_child(_building_inspector)

	var inspector_column: VBoxContainer = VBoxContainer.new()
	inspector_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_building_inspector.add_child(inspector_column)
	inspector_column.add_child(_make_label("Building Inspector", 15))
	inspector_column.add_child(_make_label("Select a building", 13))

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


func _refresh() -> void:
	_phase_label.text = _phase_text()
	_alive_label.text = "Humans %d    Vampires %d" % [_count_alive(GameManager.Team.HUMAN), _count_alive(GameManager.Team.VAMPIRE)]
	_resource_label.text = "Lumber %d    Gold %d" % [GameManager.local_lumber, GameManager.local_gold]
	if OS.is_debug_build() and GameManager.match_state == GameManager.MatchState.HEADSTART and multiplayer.is_server():
		_debug_label.text = "F8 skip"
		_debug_label.visible = true
	else:
		_debug_label.visible = false
	_refresh_unit_panel()
	_refresh_countdown()


func _refresh_unit_panel() -> void:
	if selected_unit == null or not is_instance_valid(selected_unit):
		selected_unit = null
		_portrait.color = Color(0.2, 0.22, 0.28)
		_unit_name_label.text = "No unit selected"
		_hp_bar.max_value = 1.0
		_hp_bar.value = 0.0
		_hp_label.text = "HP —"
		_xp_row.visible = false
		_building_inspector.visible = false
		return

	var stats: UnitStatsData = GameDatabase.get_unit(selected_unit.role_id)
	var display_name: String = selected_unit.role_id
	var portrait_color: Color = Color.CORNFLOWER_BLUE
	if stats != null:
		display_name = stats.display_name
		portrait_color = stats.mesh_color
	_portrait.color = portrait_color
	_unit_name_label.text = display_name
	_hp_bar.max_value = maxf(selected_unit.max_hp, 1.0)
	_hp_bar.value = clampf(selected_unit.hp, 0.0, selected_unit.max_hp)
	_hp_label.text = "HP %d / %d" % [int(round(selected_unit.hp)), int(round(selected_unit.max_hp))]

	var can_level: bool = stats != null and stats.can_level
	_xp_row.visible = can_level
	if can_level:
		var xp_needed: float = 100.0 * float(selected_unit.level)
		_level_label.text = "Lv %d" % selected_unit.level
		_xp_bar.max_value = maxf(xp_needed, 1.0)
		_xp_bar.value = clampf(selected_unit.xp, 0.0, xp_needed)
		_xp_label.text = "%d / %d" % [int(selected_unit.xp), int(xp_needed)]
	_building_inspector.visible = false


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
	var minutes: int = int(total / 60)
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


func _on_match_state_updated(_state: int, _timer: float, _winner_team: int) -> void:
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


func _make_ability_slot(slot_name: String) -> PanelContainer:
	var slot: PanelContainer = PanelContainer.new()
	slot.custom_minimum_size = Vector2(52.0, 52.0)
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
	var label: Label = Label.new()
	label.text = slot_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(0.9, 0.84, 0.7))
	slot.add_child(label)
	return slot
