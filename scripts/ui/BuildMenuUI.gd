extends Control

signal building_chosen(data_id: String)

const STARTER_IDS: Array[String] = [
	"wall_t1",
	"tower_t1",
	"tower_frost",
	"watchtower",
	"lumber_t1",
	"econ_t1",
	"slayer_guild",
]

var menu_open: bool = false

var _panel: PanelContainer = null
var _buttons: Array[Button] = []


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = true
	set_menu_open(false)


func set_menu_open(open: bool) -> void:
	menu_open = open
	if _panel != null:
		_panel.visible = open


func is_menu_open() -> bool:
	return menu_open


func choose_hotkey(index: int) -> void:
	if not menu_open:
		return
	if index < 0 or index >= STARTER_IDS.size():
		return
	building_chosen.emit(STARTER_IDS[index])


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.offset_left = -420.0
	_panel.offset_right = 420.0
	_panel.offset_top = -274.0
	_panel.offset_bottom = -168.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.07, 0.09, 0.94)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 6)
	_panel.add_child(column)

	var title: Label = Label.new()
	title.text = "Build  —  1-7 select, click to place, Esc or right-click to cancel"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.93, 0.9, 0.84))
	column.add_child(title)

	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	column.add_child(row)

	for index: int in range(STARTER_IDS.size()):
		var data_id: String = STARTER_IDS[index]
		var data: BuildingData = GameDatabase.get_building(data_id)
		var button: Button = Button.new()
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(110.0, 64.0)
		var label: String = data_id
		if data != null:
			label = "%s  %s\n%d L  %d G" % [data.hotkey, data.display_name, data.lumber_cost, data.gold_cost]
		button.text = label
		button.pressed.connect(_on_building_pressed.bind(data_id))
		row.add_child(button)
		_buttons.append(button)


func _on_building_pressed(data_id: String) -> void:
	building_chosen.emit(data_id)
