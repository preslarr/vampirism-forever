extends Control

var _player_list: ItemList = null
var _human_button: Button = null
var _vampire_button: Button = null
var _auto_button: Button = null
var _subclass_row: HBoxContainer = null
var _subclass_desc: Label = null
var _subclass_buttons: Dictionary = {}
var _headstart_option: OptionButton = null
var _start_button: Button = null
var _status_label: Label = null
var _bot_row: HBoxContainer = null
var _add_human_bot_button: Button = null
var _add_vampire_bot_button: Button = null
var _remove_bot_button: Button = null
var _roster_ids: Array[int] = []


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

	_bot_row = HBoxContainer.new()
	_bot_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bot_row.add_theme_constant_override("separation", 8)
	root.add_child(_bot_row)

	_add_human_bot_button = _make_action_button("+ Human Bot", _on_add_human_bot_pressed)
	_add_vampire_bot_button = _make_action_button("+ Vampire Bot", _on_add_vampire_bot_pressed)
	_remove_bot_button = _make_action_button("Remove Bot", _on_remove_bot_pressed)
	_bot_row.add_child(_add_human_bot_button)
	_bot_row.add_child(_add_vampire_bot_button)
	_bot_row.add_child(_remove_bot_button)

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

	var subclass_label: Label = Label.new()
	subclass_label.text = "Vampire Sub-Class"
	root.add_child(subclass_label)

	_subclass_row = HBoxContainer.new()
	_subclass_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subclass_row.add_theme_constant_override("separation", 8)
	root.add_child(_subclass_row)
	for subclass_id: String in VampireSubclasses.IDS:
		var button: Button = _make_subclass_button(subclass_id)
		_subclass_buttons[subclass_id] = button
		_subclass_row.add_child(button)

	_subclass_desc = Label.new()
	_subclass_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_subclass_desc)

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


func _make_subclass_button(subclass_id: String) -> Button:
	var button: Button = Button.new()
	button.text = VampireSubclasses.display_name(subclass_id)
	button.toggle_mode = true
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.tooltip_text = VampireSubclasses.tooltip(subclass_id)
	button.pressed.connect(_on_subclass_pressed.bind(subclass_id))
	return button


func _make_action_button(label: String, handler: Callable) -> Button:
	var button: Button = Button.new()
	button.text = label
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.pressed.connect(handler)
	return button


func _refresh() -> void:
	_player_list.clear()
	_roster_ids.clear()
	var ids: Array[int] = []
	for key: Variant in GameManager.players.keys():
		ids.append(int(key))
	ids.sort()
	var human_count: int = 0
	var bot_count: int = 0
	for peer_id: int in ids:
		var entry: Dictionary = GameManager.players[peer_id]
		var is_bot: bool = bool(entry.get("is_bot", false))
		if is_bot:
			bot_count += 1
		else:
			human_count += 1
		var host_mark: String = " (Host)" if peer_id == 1 else ""
		var bot_mark: String = " [BOT]" if is_bot else ""
		var team_badge: String = _team_badge(entry)
		var line: String = "%s%s%s — %s — %s" % [
			str(entry.get("name", "Player")),
			host_mark,
			bot_mark,
			team_badge,
			_preference_label(int(entry.get("preference", GameManager.TeamPreference.AUTO))),
		]
		if _shows_subclass(entry):
			line += " — %s" % VampireSubclasses.display_name(str(entry.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
		_player_list.add_item(line)
		_roster_ids.append(peer_id)

	var local_id: int = multiplayer.get_unique_id()
	var local_preference: int = GameManager.TeamPreference.AUTO
	var local_subclass: String = VampireSubclasses.DEFAULT_ID
	if GameManager.players.has(local_id):
		var local_entry: Dictionary = GameManager.players[local_id]
		local_preference = int(local_entry.get("preference", GameManager.TeamPreference.AUTO))
		local_subclass = VampireSubclasses.normalize(str(local_entry.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
	_human_button.button_pressed = local_preference == GameManager.TeamPreference.HUMAN
	_vampire_button.button_pressed = local_preference == GameManager.TeamPreference.VAMPIRE
	_auto_button.button_pressed = local_preference == GameManager.TeamPreference.AUTO
	_refresh_subclass_selector(local_subclass, GameManager.lobby_locked)

	var host: bool = GameManager.is_local_host()
	var roster_full: bool = ids.size() >= GameManager.MAX_ROSTER_SIZE
	_start_button.visible = host
	_start_button.disabled = GameManager.lobby_locked or GameManager.players.is_empty()
	_headstart_option.disabled = not host or GameManager.lobby_locked
	_bot_row.visible = host
	_add_human_bot_button.disabled = not host or GameManager.lobby_locked or roster_full
	_add_vampire_bot_button.disabled = not host or GameManager.lobby_locked or roster_full
	_remove_bot_button.disabled = not host or GameManager.lobby_locked or bot_count <= 0
	_select_headstart(GameManager.headstart_seconds)
	_status_label.text = "Players: %d  Bots: %d  Roster: %d/%d" % [
		human_count,
		bot_count,
		ids.size(),
		GameManager.MAX_ROSTER_SIZE,
	]


func _select_headstart(seconds: int) -> void:
	for index: int in range(_headstart_option.item_count):
		if _headstart_option.get_item_id(index) == seconds:
			_headstart_option.select(index)
			return


func _refresh_subclass_selector(subclass_id: String, locked: bool) -> void:
	for key: Variant in _subclass_buttons.keys():
		var id: String = str(key)
		var button: Button = _subclass_buttons[id] as Button
		if button == null:
			continue
		button.button_pressed = id == subclass_id
		button.disabled = locked
	if _subclass_desc != null:
		_subclass_desc.text = VampireSubclasses.tooltip(subclass_id)


func _shows_subclass(entry: Dictionary) -> bool:
	var team: int = int(entry.get("team", -1))
	if team == GameManager.Team.VAMPIRE:
		return true
	var preference: int = int(entry.get("preference", GameManager.TeamPreference.AUTO))
	return preference == GameManager.TeamPreference.VAMPIRE or preference == GameManager.TeamPreference.AUTO


func _preference_label(preference: int) -> String:
	if preference == GameManager.TeamPreference.HUMAN:
		return "Human"
	if preference == GameManager.TeamPreference.VAMPIRE:
		return "Vampire"
	return "Auto"


func _team_badge(entry: Dictionary) -> String:
	var team: int = int(entry.get("team", -1))
	if team == GameManager.Team.HUMAN:
		return "[Human]"
	if team == GameManager.Team.VAMPIRE:
		return "[Vampire]"
	var preference: int = int(entry.get("preference", GameManager.TeamPreference.AUTO))
	if preference == GameManager.TeamPreference.HUMAN:
		return "[Human]"
	if preference == GameManager.TeamPreference.VAMPIRE:
		return "[Vampire]"
	return "[Auto]"


func _on_team_pressed(preference: int) -> void:
	_request_team(preference)


func _on_subclass_pressed(subclass_id: String) -> void:
	GameManager.rpc_request_vampire_subclass.rpc_id(1, subclass_id)


func _request_team(preference: int) -> void:
	GameManager.rpc_request_team_change.rpc_id(1, preference)


func _on_headstart_selected(index: int) -> void:
	if not GameManager.is_local_host():
		return
	var seconds: int = _headstart_option.get_item_id(index)
	GameManager.rpc_request_headstart_change.rpc_id(1, seconds)


func _on_add_human_bot_pressed() -> void:
	if not GameManager.is_local_host():
		return
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.HUMAN)


func _on_add_vampire_bot_pressed() -> void:
	if not GameManager.is_local_host():
		return
	GameManager.rpc_request_add_bot.rpc_id(1, GameManager.TeamPreference.VAMPIRE)


func _on_remove_bot_pressed() -> void:
	if not GameManager.is_local_host():
		return
	var bot_id: int = _selected_bot_id()
	if bot_id == 0:
		bot_id = _last_bot_id()
	if bot_id == 0:
		return
	GameManager.rpc_request_remove_bot.rpc_id(1, bot_id)


func _selected_bot_id() -> int:
	var selected: PackedInt32Array = _player_list.get_selected_items()
	if selected.is_empty():
		return 0
	var index: int = int(selected[0])
	if index < 0 or index >= _roster_ids.size():
		return 0
	var peer_id: int = _roster_ids[index]
	if GameManager.is_bot(peer_id):
		return peer_id
	return 0


func _last_bot_id() -> int:
	var ids: Array[int] = GameManager.bot_ids()
	if ids.is_empty():
		return 0
	return ids[0]


func _on_start_pressed() -> void:
	if not GameManager.is_local_host():
		return
	GameManager.start_match()


func _on_leave_pressed() -> void:
	GameManager.leave_session()
	get_tree().change_scene_to_file.call_deferred("res://scenes/main/MainMenu.tscn")
