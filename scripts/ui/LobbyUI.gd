extends Control

var _player_list: ItemList = null
var _human_button: Button = null
var _vampire_button: Button = null
var _auto_button: Button = null
var _headstart_option: OptionButton = null
var _start_button: Button = null
var _status_label: Label = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	GameManager.lobby_updated.connect(_refresh)
	_refresh()


func _build_ui() -> void:
	var background: ColorRect = ColorRect.new()
	background.color = Color(0.08, 0.07, 0.09, 1.0)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var root: VBoxContainer = VBoxContainer.new()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var title: Label = Label.new()
	title.text = "Lobby"
	root.add_child(title)

	_player_list = ItemList.new()
	_player_list.custom_minimum_size = Vector2(0.0, 220.0)
	_player_list.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_player_list)

	var team_label: Label = Label.new()
	team_label.text = "Team"
	root.add_child(team_label)

	var team_row: HBoxContainer = HBoxContainer.new()
	team_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	team_row.add_theme_constant_override("separation", 8)
	root.add_child(team_row)

	_human_button = _make_team_button("Human", GameManager.TeamPreference.HUMAN)
	_vampire_button = _make_team_button("Vampire", GameManager.TeamPreference.VAMPIRE)
	_auto_button = _make_team_button("Auto", GameManager.TeamPreference.AUTO)
	team_row.add_child(_human_button)
	team_row.add_child(_vampire_button)
	team_row.add_child(_auto_button)

	var headstart_label: Label = Label.new()
	headstart_label.text = "Headstart"
	root.add_child(headstart_label)

	_headstart_option = OptionButton.new()
	_headstart_option.mouse_filter = Control.MOUSE_FILTER_STOP
	_headstart_option.add_item("30s", 30)
	_headstart_option.add_item("45s", 45)
	_headstart_option.add_item("60s", 60)
	_headstart_option.item_selected.connect(_on_headstart_selected)
	root.add_child(_headstart_option)

	_start_button = Button.new()
	_start_button.text = "Start Match"
	_start_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_start_button.pressed.connect(_on_start_pressed)
	root.add_child(_start_button)

	var leave_button: Button = Button.new()
	leave_button.text = "Leave"
	leave_button.mouse_filter = Control.MOUSE_FILTER_STOP
	leave_button.pressed.connect(_on_leave_pressed)
	root.add_child(leave_button)

	_status_label = Label.new()
	root.add_child(_status_label)


func _make_team_button(label: String, preference: int) -> Button:
	var button: Button = Button.new()
	button.text = label
	button.toggle_mode = true
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.pressed.connect(_on_team_pressed.bind(preference))
	return button


func _refresh() -> void:
	_player_list.clear()
	var ids: Array[int] = []
	for key: Variant in GameManager.players.keys():
		ids.append(int(key))
	ids.sort()
	for peer_id: int in ids:
		var entry: Dictionary = GameManager.players[peer_id]
		var host_mark: String = " (Host)" if peer_id == 1 else ""
		var line: String = "%s%s — %s" % [str(entry.get("name", "Player")), host_mark, _preference_label(int(entry.get("preference", GameManager.TeamPreference.AUTO)))]
		_player_list.add_item(line)

	var local_id: int = multiplayer.get_unique_id()
	var local_preference: int = GameManager.TeamPreference.AUTO
	if GameManager.players.has(local_id):
		var local_entry: Dictionary = GameManager.players[local_id]
		local_preference = int(local_entry.get("preference", GameManager.TeamPreference.AUTO))
	_human_button.button_pressed = local_preference == GameManager.TeamPreference.HUMAN
	_vampire_button.button_pressed = local_preference == GameManager.TeamPreference.VAMPIRE
	_auto_button.button_pressed = local_preference == GameManager.TeamPreference.AUTO

	var host: bool = GameManager.is_local_host()
	_start_button.visible = host
	_start_button.disabled = GameManager.lobby_locked or GameManager.players.is_empty()
	_headstart_option.disabled = not host or GameManager.lobby_locked
	_select_headstart(GameManager.headstart_seconds)
	_status_label.text = "Players: %d" % ids.size()


func _select_headstart(seconds: int) -> void:
	for index: int in range(_headstart_option.item_count):
		if _headstart_option.get_item_id(index) == seconds:
			_headstart_option.select(index)
			return


func _preference_label(preference: int) -> String:
	if preference == GameManager.TeamPreference.HUMAN:
		return "Human"
	if preference == GameManager.TeamPreference.VAMPIRE:
		return "Vampire"
	return "Auto"


func _on_team_pressed(preference: int) -> void:
	_request_team(preference)


func _request_team(preference: int) -> void:
	GameManager.rpc_request_team_change.rpc_id(1, preference)


func _on_headstart_selected(index: int) -> void:
	if not GameManager.is_local_host():
		return
	var seconds: int = _headstart_option.get_item_id(index)
	GameManager.rpc_request_headstart_change.rpc_id(1, seconds)


func _on_start_pressed() -> void:
	if not GameManager.is_local_host():
		return
	GameManager.start_match()


func _on_leave_pressed() -> void:
	GameManager.leave_session()
	get_tree().change_scene_to_file.call_deferred("res://scenes/main/MainMenu.tscn")
