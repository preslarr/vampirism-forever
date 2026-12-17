extends Control

const DEFAULT_PORT: int = 7777

var _name_edit: LineEdit = null
var _ip_edit: LineEdit = null
var _status_label: Label = null
var _host_button: Button = null
var _join_button: Button = null
var _joining: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	var message: String = GameManager.consume_disconnect_message()
	if not message.is_empty():
		_status_label.text = message
	NetworkManager.connected_to_server.connect(_on_connected_to_server)
	NetworkManager.connection_failed.connect(_on_connection_failed)


func _build_ui() -> void:
	var background: ColorRect = ColorRect.new()
	background.color = Color(0.08, 0.07, 0.09, 1.0)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel: VBoxContainer = VBoxContainer.new()
	panel.custom_minimum_size = Vector2(360.0, 0.0)
	panel.add_theme_constant_override("separation", 10)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var title: Label = Label.new()
	title.text = "Vampirism Forever"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(title)

	var name_label: Label = Label.new()
	name_label.text = "Player Name"
	panel.add_child(name_label)

	_name_edit = LineEdit.new()
	_name_edit.text = "Player"
	_name_edit.max_length = GameManager.MAX_NAME_LENGTH
	_name_edit.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_name_edit)

	_host_button = Button.new()
	_host_button.text = "Host Game"
	_host_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_host_button.pressed.connect(_on_host_pressed)
	panel.add_child(_host_button)

	var ip_label: Label = Label.new()
	ip_label.text = "IP Address"
	panel.add_child(ip_label)

	_ip_edit = LineEdit.new()
	_ip_edit.text = "127.0.0.1"
	_ip_edit.placeholder_text = "127.0.0.1:7777"
	_ip_edit.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_ip_edit)

	_join_button = Button.new()
	_join_button.text = "Join Game"
	_join_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_join_button.pressed.connect(_on_join_pressed)
	panel.add_child(_join_button)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(_status_label)


func _on_host_pressed() -> void:
	_store_player_name()
	GameManager.prepare_host_lobby()
	var err: Error = NetworkManager.host_enet(DEFAULT_PORT, NetworkManager.DEFAULT_MAX_PLAYERS)
	if err != OK:
		GameManager.leave_session()
		_status_label.text = "Could not host on port %d" % DEFAULT_PORT
		return
	get_tree().change_scene_to_file.call_deferred("res://scenes/main/Lobby.tscn")


func _on_join_pressed() -> void:
	_store_player_name()
	var endpoint: Dictionary = _parse_endpoint(_ip_edit.text)
	_joining = true
	_set_busy(true)
	_status_label.text = "Connecting to %s:%d..." % [str(endpoint["ip"]), int(endpoint["port"])]
	var err: Error = NetworkManager.join_enet(str(endpoint["ip"]), int(endpoint["port"]))
	if err != OK:
		_joining = false
		_set_busy(false)
		_status_label.text = "Could not start join to %s:%d" % [str(endpoint["ip"]), int(endpoint["port"])]


func _on_connected_to_server() -> void:
	if not _joining:
		return
	_joining = false
	GameManager.enter_lobby_as_client()
	get_tree().change_scene_to_file.call_deferred("res://scenes/main/Lobby.tscn")


func _on_connection_failed() -> void:
	if not _joining:
		return
	_joining = false
	_set_busy(false)
	_status_label.text = "Connection failed"


func _store_player_name() -> void:
	GameManager.local_player_name = _name_edit.text


func _set_busy(busy: bool) -> void:
	_host_button.disabled = busy
	_join_button.disabled = busy


func _parse_endpoint(text: String) -> Dictionary:
	var trimmed: String = text.strip_edges()
	var ip: String = trimmed
	var port: int = DEFAULT_PORT
	var colon: int = trimmed.rfind(":")
	if colon > 0:
		var port_text: String = trimmed.substr(colon + 1)
		if port_text.is_valid_int():
			ip = trimmed.substr(0, colon)
			port = int(port_text)
	if ip.is_empty():
		ip = "127.0.0.1"
	return {"ip": ip, "port": port}
