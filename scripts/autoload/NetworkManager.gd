extends Node

signal peer_connected(peer_id: int)
signal peer_disconnected(peer_id: int)
signal connected_to_server()
signal connection_failed()
signal server_disconnected()

const DEFAULT_PORT: int = 7777
const DEFAULT_MAX_PLAYERS: int = 8

var is_hosting: bool = false
var last_error: Error = OK


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func host_enet(port: int = 7777, max_players: int = 8) -> Error:
	disconnect_session()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, max_players)
	last_error = err
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = true
	return OK


func join_enet(ip: String, port: int = 7777) -> Error:
	disconnect_session()
	var peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(ip, port)
	last_error = err
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_hosting = false
	return OK


func disconnect_session() -> void:
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	is_hosting = false


func has_active_peer() -> bool:
	if multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


func disconnect_peer(peer_id: int) -> void:
	var peer: ENetMultiplayerPeer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null:
		return
	peer.disconnect_peer(peer_id)


func _on_peer_connected(peer_id: int) -> void:
	peer_connected.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	peer_disconnected.emit(peer_id)


func _on_connected_to_server() -> void:
	connected_to_server.emit()


func _on_connection_failed() -> void:
	disconnect_session()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	disconnect_session()
	server_disconnected.emit()
