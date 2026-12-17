extends Control

signal buy_requested(upgrade_id: String)

const SHOP_IDS: Array[String] = [
	"claws",
	"carapace",
	"boots",
	"siege_fangs",
	"blood_vial",
	"blood_ward",
]

var menu_open: bool = false
var economy_manager: EconomyManager = null

var _panel: PanelContainer = null
var _status_label: Label = null
var _buttons: Dictionary = {}


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = true
	set_menu_open(false)


func bind_economy(economy: EconomyManager) -> void:
	economy_manager = economy
	if economy_manager != null and not economy_manager.shop_state_changed.is_connected(_refresh):
		economy_manager.shop_state_changed.connect(_refresh)
	_refresh()


func set_menu_open(open: bool) -> void:
	menu_open = open
	if _panel != null:
		_panel.visible = open
	if open:
		_refresh()


func is_menu_open() -> bool:
	return menu_open


func _process(_delta: float) -> void:
	if menu_open:
		_refresh()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_panel.offset_left = -400.0
	_panel.offset_right = -16.0
	_panel.offset_top = -230.0
	_panel.offset_bottom = 168.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.09, 0.05, 0.07, 0.95)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 10.0
	style.content_margin_bottom = 10.0
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 8)
	_panel.add_child(column)

	var title: Label = Label.new()
	title.text = "Blood Sanctum Shop  —  P to toggle"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.78))
	column.add_child(title)

	_status_label = Label.new()
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.92, 0.74, 0.55))
	column.add_child(_status_label)

	for upgrade_id: String in SHOP_IDS:
		var button: Button = Button.new()
		button.mouse_filter = Control.MOUSE_FILTER_STOP
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(320.0, 44.0)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_on_buy_pressed.bind(upgrade_id))
		column.add_child(button)
		_buttons[upgrade_id] = button


func _refresh() -> void:
	if _status_label == null:
		return
	var unit: UnitController = null
	var in_range: bool = false
	if economy_manager != null:
		unit = economy_manager.local_vampire_unit()
		in_range = economy_manager.unit_in_shop_range(unit)
	if unit == null:
		_status_label.text = "No Vampire unit"
	elif not in_range:
		_status_label.text = "Move within 14m of the Blood Sanctum to buy"
	else:
		_status_label.text = "Gold %d    In Sanctum range" % GameManager.local_gold

	for upgrade_id: String in SHOP_IDS:
		var button: Button = _buttons.get(upgrade_id) as Button
		if button == null:
			continue
		var data: ShopUpgradeData = GameDatabase.get_shop_upgrade(upgrade_id)
		if data == null:
			button.text = upgrade_id
			button.disabled = true
			continue
		var rank: int = 0
		var cooldown_left: float = 0.0
		if economy_manager != null:
			rank = int(economy_manager.local_shop_ranks.get(upgrade_id, 0))
			cooldown_left = float(economy_manager.local_shop_cooldowns.get(upgrade_id, 0.0))
		var cost: int = _cost_for(data, rank)
		var detail: String = ""
		var can_buy: bool = in_range and GameManager.local_gold >= cost
		if data.is_consumable:
			if cooldown_left > 0.05:
				detail = "CD %.0fs" % ceil(cooldown_left)
				can_buy = false
			else:
				detail = "Ready"
		else:
			detail = "Rank %d / %d" % [rank, data.max_rank]
			if rank >= data.max_rank:
				can_buy = false
				detail = "Max rank"
		button.text = "%s\n%s    %d Gold    %s" % [data.display_name, _effect_text(data), cost, detail]
		button.disabled = not can_buy
		button.modulate = Color(1, 1, 1, 1) if can_buy else Color(0.62, 0.62, 0.62, 1)


func _cost_for(data: ShopUpgradeData, rank: int) -> int:
	if data.costs.is_empty():
		return 0
	if data.is_consumable:
		return int(data.costs[0])
	var index: int = clampi(rank, 0, data.costs.size() - 1)
	return int(data.costs[index])


func _effect_text(data: ShopUpgradeData) -> String:
	match data.stat_key:
		"damage":
			return "+%d Damage" % int(data.bonus_per_rank)
		"hp_armor":
			return "+%d HP  +2 Armor" % int(data.bonus_per_rank)
		"move_speed":
			return "+%.1f Speed" % data.bonus_per_rank
		"siege_mult":
			return "+%d%% Building Damage" % int(round(data.bonus_per_rank * 100.0))
		"heal_vial":
			return "Heal %d%% over 4s" % int(round(data.bonus_per_rank * 100.0))
		"ward":
			return "Place %d HP Ward" % int(data.bonus_per_rank)
		_:
			return data.stat_key


func _on_buy_pressed(upgrade_id: String) -> void:
	buy_requested.emit(upgrade_id)
