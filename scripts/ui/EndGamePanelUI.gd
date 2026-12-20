extends Control

signal return_to_lobby_requested()

var _winner_label: Label = null
var _table: VBoxContainer = null
var _return_button: Button = null
var _panel: PanelContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = false
	GameManager.match_state_updated.connect(_on_match_state_updated)
	GameManager.scoreboard_updated.connect(_refresh)
	_refresh()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_anchors_preset(Control.PRESET_CENTER)
	_panel.offset_left = -360.0
	_panel.offset_right = 360.0
	_panel.offset_top = -220.0
	_panel.offset_bottom = 220.0
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.08, 0.94)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 16.0
	style.content_margin_bottom = 16.0
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var column: VBoxContainer = VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	_panel.add_child(column)

	_winner_label = Label.new()
	_winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_winner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_winner_label.add_theme_font_size_override("font_size", 26)
	_winner_label.add_theme_color_override("font_color", Color(0.95, 0.84, 0.42))
	column.add_child(_winner_label)

	_table = VBoxContainer.new()
	_table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table.add_theme_constant_override("separation", 4)
	column.add_child(_table)

	_return_button = Button.new()
	_return_button.text = "Return to Lobby"
	_return_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_return_button.focus_mode = Control.FOCUS_NONE
	_return_button.pressed.connect(_on_return_pressed)
	column.add_child(_return_button)


func _refresh() -> void:
	var show_panel: bool = GameManager.match_state == GameManager.MatchState.MATCH_OVER
	visible = show_panel
	if not show_panel:
		return
	if GameManager.winner_team == GameManager.Team.VAMPIRE:
		_winner_label.text = "Vampire Victory"
	elif GameManager.winner_team == GameManager.Team.HUMAN:
		_winner_label.text = "Human Victory"
	else:
		_winner_label.text = "Match Over"
	_rebuild_table()
	_return_button.visible = GameManager.is_local_host()
	_return_button.disabled = not _return_button.visible


func _rebuild_table() -> void:
	for child: Node in _table.get_children():
		child.queue_free()
	_table.add_child(_make_row("Player", "Team", "Class", "Kills", "Conv", "Bldgs", "Gold", "Survival", true))
	var rows: Array = GameManager.scoreboard_rows()
	for row_variant: Variant in rows:
		var row: Dictionary = row_variant
		var team_name: String = "Human"
		var class_name_label: String = "—"
		if int(row.get("team", GameManager.Team.HUMAN)) == GameManager.Team.VAMPIRE:
			team_name = "Vampire"
			class_name_label = VampireSubclasses.display_name(str(row.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
		_table.add_child(_make_row(
			str(row.get("name", "Player")),
			team_name,
			class_name_label,
			str(int(row.get("kills", 0))),
			str(int(row.get("conversions", 0))),
			str(int(row.get("buildings_destroyed", 0))),
			str(int(row.get("gold_earned", 0))),
			_format_survival(float(row.get("survival_time", 0.0))),
			false
		))


func _make_row(
	player_name: String,
	team_name: String,
	class_name_label: String,
	kills: String,
	conversions: String,
	buildings: String,
	gold: String,
	survival: String,
	header: bool
) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	var values: Array[String] = [player_name, team_name, class_name_label, kills, conversions, buildings, gold, survival]
	var widths: Array[float] = [130.0, 70.0, 110.0, 50.0, 50.0, 54.0, 60.0, 74.0]
	for index: int in range(values.size()):
		var label: Label = Label.new()
		label.text = values[index]
		label.custom_minimum_size = Vector2(widths[index], 0.0)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 14)
		if header:
			label.add_theme_color_override("font_color", Color(0.78, 0.72, 0.58))
		else:
			label.add_theme_color_override("font_color", Color(0.93, 0.9, 0.84))
		row.add_child(label)
	return row


func _format_survival(seconds: float) -> String:
	var total: int = maxi(int(floor(seconds)), 0)
	var minutes: int = floori(total / 60.0)
	var remainder: int = total % 60
	return "%d:%02d" % [minutes, remainder]


func _on_match_state_updated(_state: int, _timer: float, _winner_team: int) -> void:
	_refresh()


func _on_return_pressed() -> void:
	return_to_lobby_requested.emit()
	GameManager.request_return_to_lobby()
