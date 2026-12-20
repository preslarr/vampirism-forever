extends Node

enum MatchState {
	MAIN_MENU = 0,
	LOBBY = 1,
	LOADING = 2,
	HEADSTART = 3,
	HUNT = 4,
	MATCH_OVER = 5,
}

enum Team {
	HUMAN = 0,
	VAMPIRE = 1,
}

enum TeamPreference {
	HUMAN = 0,
	VAMPIRE = 1,
	AUTO = 2,
}

signal lobby_updated()
signal match_state_updated(state: int, timer: float, winner_team: int)
signal headstart_countdown(seconds_left: int)
signal combat_banner(message: String)
signal scoreboard_updated()

const LOAD_TIMEOUT_SEC: float = 15.0
const DEFAULT_HEADSTART_SEC: int = 45
const MAP_SEED: int = 1
const MAX_NAME_LENGTH: int = 24
const STATE_SYNC_INTERVAL: float = 1.0
const HUMAN_START_LUMBER: int = 50
const HUMAN_START_GOLD: int = 0
const VAMPIRE_START_LUMBER: int = 0
const VAMPIRE_START_GOLD: int = 0
const FAMILIAR_START_LUMBER: int = 0
const FAMILIAR_START_GOLD: int = 25
const FAMILIAR_SPAWN_INVULN_SEC: float = 2.0
const MAX_ROSTER_SIZE: int = 8
const SANCTUM_CENTER: Vector2i = Vector2i(48, 48)
const HUMAN_SPAWN_PADS: Array[Vector2i] = [
	Vector2i(48, 34),
	Vector2i(48, 62),
	Vector2i(34, 48),
	Vector2i(62, 48),
	Vector2i(38, 38),
	Vector2i(58, 38),
	Vector2i(38, 58),
	Vector2i(58, 58),
]

var match_state: MatchState = MatchState.MAIN_MENU
var players: Dictionary = {}
var headstart_seconds: int = DEFAULT_HEADSTART_SEC
var local_player_name: String = "Player"
var local_team: int = Team.HUMAN
var match_config: Dictionary = {}
var ready_peers: Dictionary = {}
var lobby_locked: bool = false
var disconnect_message: String = ""
var match_timer: float = 0.0
var winner_team: int = -1
var local_lumber: int = 0
var local_gold: int = 0
var scoreboard: Dictionary = {}

var _load_timeout_left: float = 0.0
var _spawned_match_units: bool = false
var _state_sync_left: float = 0.0
var _last_countdown_second: int = -1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _match_elapsed: float = 0.0
var _pending_familiar_respawns: Dictionary = {}
var _blood_pact_shattered: bool = false
var _next_unit_id: int = 1


func _ready() -> void:
	_rng.randomize()
	NetworkManager.peer_connected.connect(_on_peer_connected)
	NetworkManager.peer_disconnected.connect(_on_peer_disconnected)
	NetworkManager.server_disconnected.connect(_on_server_disconnected)


func _process(delta: float) -> void:
	if not NetworkManager.has_active_peer():
		return
	if multiplayer.is_server():
		_server_process(delta)
		return
	_tick_client_clock(delta)


func request_skip_headstart() -> void:
	if not OS.is_debug_build():
		return
	if not NetworkManager.has_active_peer() or not multiplayer.is_server():
		return
	if match_state != MatchState.HEADSTART:
		return
	_begin_hunt()


func prepare_host_lobby() -> void:
	match_state = MatchState.LOBBY
	lobby_locked = false
	disconnect_message = ""
	headstart_seconds = DEFAULT_HEADSTART_SEC
	players.clear()
	ready_peers.clear()
	_spawned_match_units = false
	_add_player(1, local_player_name)
	for peer_id: int in multiplayer.get_peers():
		_add_player(peer_id, "Player")
	lobby_updated.emit()


func enter_lobby_as_client() -> void:
	match_state = MatchState.LOBBY
	lobby_locked = false
	disconnect_message = ""
	players.clear()
	lobby_updated.emit()
	rpc_register_player.rpc_id(1, local_player_name)


func leave_session() -> void:
	NetworkManager.disconnect_session()
	_reset_to_menu("")


func consume_disconnect_message() -> String:
	var message: String = disconnect_message
	disconnect_message = ""
	return message


func is_local_host() -> bool:
	return NetworkManager.is_hosting and multiplayer.is_server()


func is_bot(peer_id: int) -> bool:
	if players.has(peer_id):
		return bool((players[peer_id] as Dictionary).get("is_bot", false))
	return peer_id < 0


func can_rpc_to_peer(peer_id: int) -> bool:
	return peer_id >= 1 and not is_bot(peer_id)


func roster_size() -> int:
	return players.size()


func bot_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in players.keys():
		var peer_id: int = int(key)
		if is_bot(peer_id):
			ids.append(peer_id)
	ids.sort()
	return ids


func start_match() -> void:
	if not multiplayer.is_server():
		return
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if players.is_empty():
		return
	_assign_teams()
	lobby_locked = true
	match_config = {
		"players": players.duplicate(true),
		"headstart_sec": headstart_seconds,
		"map_seed": MAP_SEED,
	}
	rpc_begin_loading.rpc(match_config)


func note_gold_earned(peer_id: int, gold: int) -> void:
	if gold <= 0:
		return
	_ensure_score_row(peer_id)
	var row: Dictionary = scoreboard[peer_id]
	row["gold_earned"] = int(row.get("gold_earned", 0)) + gold
	scoreboard[peer_id] = row


func note_building_destroyed(peer_id: int) -> void:
	_ensure_score_row(peer_id)
	var row: Dictionary = scoreboard[peer_id]
	row["buildings_destroyed"] = int(row.get("buildings_destroyed", 0)) + 1
	scoreboard[peer_id] = row


func scoreboard_rows() -> Array:
	var rows: Array = []
	var ids: Array[int] = []
	for key: Variant in scoreboard.keys():
		ids.append(int(key))
	ids.sort()
	for peer_id: int in ids:
		var row: Dictionary = (scoreboard[peer_id] as Dictionary).duplicate(true)
		row["peer_id"] = peer_id
		rows.append(row)
	return rows


func request_return_to_lobby() -> void:
	if not NetworkManager.has_active_peer():
		return
	if not is_local_host():
		return
	rpc_request_return_to_lobby.rpc_id(1)


func on_unit_killed(victim: UnitController, killer_peer_id: int) -> void:
	if not multiplayer.is_server() and NetworkManager.has_active_peer():
		return
	if victim == null or not victim.is_alive:
		return
	victim.is_alive = false
	victim.command_stop()
	_freeze_survival(victim.owner_peer_id)
	_ensure_score_row(killer_peer_id)
	if killer_peer_id != 0:
		var killer_row: Dictionary = scoreboard[killer_peer_id]
		killer_row["kills"] = int(killer_row.get("kills", 0)) + 1
		scoreboard[killer_peer_id] = killer_row

	var combat: CombatManager = _combat_manager()
	var killer_unit: UnitController = null
	if combat != null and victim.last_attacker_unit_id > 0:
		killer_unit = combat.find_unit(victim.last_attacker_unit_id)

	if victim.role_id == "human":
		if combat != null:
			combat.award_vampire_kill_rewards(victim, killer_unit, killer_peer_id)
		if killer_peer_id != 0:
			var conversion_row: Dictionary = scoreboard[killer_peer_id]
			conversion_row["conversions"] = int(conversion_row.get("conversions", 0)) + 1
			scoreboard[killer_peer_id] = conversion_row
		_convert_human_to_familiar(victim)
		_evaluate_win_conditions()
		return

	if victim.role_id == "slayer" and combat != null:
		combat.award_vampire_kill_rewards(victim, killer_unit, killer_peer_id)
	elif victim.team == Team.VAMPIRE and combat != null:
		combat.award_human_kill_bounty(victim, killer_peer_id)

	if victim.role_id == "familiar":
		_handle_familiar_death(victim)
		_evaluate_win_conditions()
		return

	if victim.role_id == "elder_vampire":
		_despawn_unit_node(victim)
		if _alive_elder_count() == 0:
			_shatter_blood_pact()
		_evaluate_win_conditions()
		return

	if victim.role_id == "slayer":
		var buildings: BuildingManager = _building_manager()
		if buildings != null:
			buildings.note_slayer_death(victim.owner_peer_id)

	_despawn_unit_node(victim)
	_evaluate_win_conditions()


@rpc("any_peer", "call_local", "reliable")
func rpc_register_player(player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if not players.has(sender_id):
		_add_player(sender_id, player_name)
	else:
		var entry: Dictionary = players[sender_id]
		entry["name"] = _sanitize_name(player_name)
		players[sender_id] = entry
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_team_change(team: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if team != TeamPreference.HUMAN and team != TeamPreference.VAMPIRE and team != TeamPreference.AUTO:
		return
	if not players.has(sender_id):
		return
	var entry: Dictionary = players[sender_id]
	entry["preference"] = team
	players[sender_id] = entry
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_vampire_subclass(subclass_id: String) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if not VampireSubclasses.is_valid(subclass_id):
		return
	if not players.has(sender_id):
		return
	var entry: Dictionary = players[sender_id]
	entry["vampire_subclass"] = VampireSubclasses.normalize(subclass_id)
	players[sender_id] = entry
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_add_bot(preference: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != 1:
		return
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if preference != TeamPreference.HUMAN and preference != TeamPreference.VAMPIRE:
		return
	if players.size() >= MAX_ROSTER_SIZE:
		return
	_add_bot(preference)
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_remove_bot(bot_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != 1:
		return
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if not is_bot(bot_id) or not players.has(bot_id):
		return
	players.erase(bot_id)
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_headstart_change(seconds: int) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != 1:
		return
	if match_state != MatchState.LOBBY or lobby_locked:
		return
	if seconds != 30 and seconds != 45 and seconds != 60:
		return
	headstart_seconds = seconds
	_broadcast_lobby()


@rpc("any_peer", "call_local", "reliable")
func rpc_request_return_to_lobby() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if sender_id != 1:
		return
	if match_state != MatchState.MATCH_OVER:
		return
	_server_return_to_lobby()


@rpc("authority", "call_local", "reliable")
func rpc_begin_loading(config: Dictionary) -> void:
	match_config = config.duplicate(true)
	players = _normalize_players(match_config.get("players", {}))
	match_config["players"] = players
	headstart_seconds = int(match_config.get("headstart_sec", DEFAULT_HEADSTART_SEC))
	var local_id: int = multiplayer.get_unique_id()
	if players.has(local_id):
		var local_entry: Dictionary = players[local_id]
		local_team = int(local_entry.get("team", Team.HUMAN))
	match_state = MatchState.LOADING
	ready_peers.clear()
	_spawned_match_units = false
	_load_timeout_left = LOAD_TIMEOUT_SEC
	_state_sync_left = STATE_SYNC_INTERVAL
	_last_countdown_second = -1
	match_timer = float(headstart_seconds)
	winner_team = -1
	scoreboard.clear()
	_pending_familiar_respawns.clear()
	_blood_pact_shattered = false
	_match_elapsed = 0.0
	_apply_starting_resources()
	lobby_updated.emit()
	get_tree().change_scene_to_file("res://scenes/main/GameWorld.tscn")


@rpc("any_peer", "call_local", "reliable")
func rpc_client_world_ready() -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id == 0:
		sender_id = 1
	if match_state != MatchState.LOADING:
		return
	ready_peers[sender_id] = true
	_send_building_snapshot(sender_id)
	_send_economy_snapshot(sender_id)
	_send_cycle_snapshot(sender_id)
	_try_begin_headstart(false)


@rpc("authority", "call_local", "reliable")
func rpc_match_state_changed(state: int, timer: float, winner: int) -> void:
	var previous_state: MatchState = match_state
	match_state = state as MatchState
	match_timer = timer
	winner_team = winner
	if match_state == MatchState.HEADSTART:
		if previous_state != MatchState.HEADSTART:
			_apply_starting_resources()
			_last_countdown_second = -1
		_maybe_emit_countdown()
	if match_state == MatchState.HUNT or match_state == MatchState.MATCH_OVER:
		_open_world_sanctum_gates()
	match_state_updated.emit(state, timer, winner)


@rpc("authority", "call_local", "reliable")
func rpc_lobby_state_changed(lobby_players: Dictionary, headstart_sec: int, locked: bool) -> void:
	players = _normalize_players(lobby_players)
	headstart_seconds = headstart_sec
	lobby_locked = locked
	lobby_updated.emit()


@rpc("authority", "call_local", "reliable")
func rpc_player_converted(peer_id: int) -> void:
	if players.has(peer_id):
		var entry: Dictionary = players[peer_id]
		entry["team"] = Team.VAMPIRE
		players[peer_id] = entry
	if multiplayer.get_unique_id() == peer_id:
		local_team = Team.VAMPIRE
	var player_name: String = "Player"
	if players.has(peer_id):
		player_name = str((players[peer_id] as Dictionary).get("name", "Player"))
	combat_banner.emit("%s was converted into a Familiar" % player_name)
	lobby_updated.emit()


@rpc("authority", "call_local", "reliable")
func rpc_blood_pact_shattered() -> void:
	_blood_pact_shattered = true
	combat_banner.emit("Blood Pact Shattered")


@rpc("authority", "call_local", "reliable")
func rpc_scoreboard_updated(rows: Dictionary) -> void:
	scoreboard = rows.duplicate(true)
	scoreboard_updated.emit()


@rpc("authority", "call_local", "reliable")
func rpc_return_to_lobby() -> void:
	match_state = MatchState.LOBBY
	lobby_locked = false
	winner_team = -1
	ready_peers.clear()
	_spawned_match_units = false
	_pending_familiar_respawns.clear()
	_blood_pact_shattered = false
	match_timer = 0.0
	_match_elapsed = 0.0
	scoreboard.clear()
	for key: Variant in players.keys():
		var peer_id: int = int(key)
		var entry: Dictionary = players[peer_id]
		entry["team"] = -1
		players[peer_id] = entry
	lobby_updated.emit()
	get_tree().change_scene_to_file("res://scenes/main/Lobby.tscn")


func _broadcast_lobby() -> void:
	rpc_lobby_state_changed.rpc(players, headstart_seconds, lobby_locked)


func _add_player(peer_id: int, player_name: String) -> void:
	players[peer_id] = {
		"peer_id": peer_id,
		"name": _sanitize_name(player_name),
		"preference": TeamPreference.AUTO,
		"team": -1,
		"is_bot": false,
		"vampire_subclass": VampireSubclasses.DEFAULT_ID,
	}


func _add_bot(preference: int) -> void:
	var bot_id: int = _allocate_bot_id()
	var bot_index: int = absi(bot_id)
	var bot_name: String = "Human Bot %d" % bot_index
	if preference == TeamPreference.VAMPIRE:
		bot_name = "Vampire Bot %d" % bot_index
	var subclass_id: String = VampireSubclasses.DEFAULT_ID
	if preference == TeamPreference.VAMPIRE:
		subclass_id = VampireSubclasses.cycle_id(_vampire_bot_count())
	players[bot_id] = {
		"peer_id": bot_id,
		"name": _sanitize_name(bot_name),
		"preference": preference,
		"team": -1,
		"is_bot": true,
		"vampire_subclass": subclass_id,
	}


func vampire_subclass_of(peer_id: int) -> String:
	if players.has(peer_id):
		return VampireSubclasses.normalize(
			str((players[peer_id] as Dictionary).get("vampire_subclass", VampireSubclasses.DEFAULT_ID))
		)
	return VampireSubclasses.DEFAULT_ID


func _vampire_bot_count() -> int:
	var count: int = 0
	for key: Variant in players.keys():
		var entry: Dictionary = players[key]
		if bool(entry.get("is_bot", false)) and int(entry.get("preference", TeamPreference.AUTO)) == TeamPreference.VAMPIRE:
			count += 1
	return count


func _allocate_bot_id() -> int:
	var candidate: int = -1
	while players.has(candidate):
		candidate -= 1
	return candidate


func _sanitize_name(player_name: String) -> String:
	var cleaned: String = player_name.strip_edges()
	if cleaned.is_empty():
		cleaned = "Player"
	if cleaned.length() > MAX_NAME_LENGTH:
		cleaned = cleaned.substr(0, MAX_NAME_LENGTH)
	return cleaned


func _normalize_players(raw: Variant) -> Dictionary:
	var normalized: Dictionary = {}
	if not (raw is Dictionary):
		return normalized
	var source: Dictionary = raw
	for key: Variant in source.keys():
		var peer_id: int = int(key)
		var entry_variant: Variant = source[key]
		if not (entry_variant is Dictionary):
			continue
		var entry: Dictionary = (entry_variant as Dictionary).duplicate(true)
		entry["peer_id"] = peer_id
		entry["name"] = _sanitize_name(str(entry.get("name", "Player")))
		entry["preference"] = int(entry.get("preference", TeamPreference.AUTO))
		entry["team"] = int(entry.get("team", -1))
		entry["is_bot"] = bool(entry.get("is_bot", peer_id < 0))
		entry["vampire_subclass"] = VampireSubclasses.normalize(str(entry.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
		normalized[peer_id] = entry
	return normalized


func _assign_teams() -> void:
	var ids: Array[int] = _sorted_peer_ids()
	if ids.size() == 1:
		var solo_id: int = ids[0]
		var solo_entry: Dictionary = players[solo_id]
		var preference: int = int(solo_entry.get("preference", TeamPreference.AUTO))
		var solo_team: int = Team.HUMAN
		if preference == TeamPreference.VAMPIRE:
			solo_team = Team.VAMPIRE
		solo_entry["team"] = solo_team
		players[solo_id] = solo_entry
		return

	var target_vampires: int = 1
	if ids.size() >= 6:
		target_vampires = 2

	var vampire_ids: Array[int] = []
	var auto_ids: Array[int] = []
	var human_ids: Array[int] = []
	for peer_id: int in ids:
		var entry: Dictionary = players[peer_id]
		var preference: int = int(entry.get("preference", TeamPreference.AUTO))
		if bool(entry.get("is_bot", false)):
			if preference == TeamPreference.VAMPIRE:
				vampire_ids.append(peer_id)
			else:
				human_ids.append(peer_id)
			continue
		if preference == TeamPreference.VAMPIRE:
			vampire_ids.append(peer_id)
		elif preference == TeamPreference.HUMAN:
			human_ids.append(peer_id)
		else:
			auto_ids.append(peer_id)

	_shuffle_ids(auto_ids)
	_shuffle_ids(human_ids)
	while vampire_ids.size() < target_vampires and (not auto_ids.is_empty() or not human_ids.is_empty()):
		if not auto_ids.is_empty():
			vampire_ids.append(auto_ids.pop_back())
		else:
			var promoted: int = human_ids.pop_back()
			if is_bot(promoted):
				human_ids.insert(0, promoted)
				break
			vampire_ids.append(promoted)

	for peer_id: int in ids:
		var entry: Dictionary = players[peer_id]
		if vampire_ids.has(peer_id):
			entry["team"] = Team.VAMPIRE
		else:
			entry["team"] = Team.HUMAN
		players[peer_id] = entry


func _shuffle_ids(ids: Array[int]) -> void:
	for i: int in range(ids.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var swap: int = ids[i]
		ids[i] = ids[j]
		ids[j] = swap


func _sorted_peer_ids() -> Array[int]:
	var ids: Array[int] = []
	for key: Variant in players.keys():
		ids.append(int(key))
	ids.sort()
	return ids


func _try_begin_headstart(from_timeout: bool) -> void:
	if not multiplayer.is_server():
		return
	if match_state != MatchState.LOADING or _spawned_match_units:
		return
	if not from_timeout and not _all_connected_peers_ready():
		return
	_next_unit_id = 1
	_begin_building_match()
	_begin_economy_match()
	_begin_combat_match()
	_begin_ability_match()
	_begin_fog_match()
	_begin_bot_match()
	_begin_day_night_match()
	if not _spawn_match_units():
		return
	_spawned_match_units = true
	_state_sync_left = STATE_SYNC_INTERVAL
	_last_countdown_second = -1
	_match_elapsed = 0.0
	_init_scoreboard()
	rpc_match_state_changed.rpc(MatchState.HEADSTART, float(headstart_seconds), -1)


func _all_connected_peers_ready() -> bool:
	var ids: Array[int] = _connected_peer_ids()
	if ids.is_empty():
		return false
	for peer_id: int in ids:
		if not ready_peers.has(peer_id):
			return false
	return true


func _connected_peer_ids() -> Array[int]:
	var ids: Array[int] = [1]
	for peer_id: int in multiplayer.get_peers():
		if not ids.has(peer_id):
			ids.append(peer_id)
	ids.sort()
	return ids


func _spawn_match_units() -> bool:
	var world: Node = get_tree().current_scene
	if world == null or not world.has_node("UnitSpawner") or not world.has_node("Systems/GridManager"):
		return false
	var spawner: MultiplayerSpawner = world.get_node("UnitSpawner") as MultiplayerSpawner
	var grid: GridManager = world.get_node("Systems/GridManager") as GridManager
	if spawner == null or grid == null:
		return false

	var human_ids: Array[int] = []
	var vampire_ids: Array[int] = []
	for peer_id: int in _sorted_peer_ids():
		var entry: Dictionary = players[peer_id]
		if int(entry.get("team", Team.HUMAN)) == Team.VAMPIRE:
			vampire_ids.append(peer_id)
		else:
			human_ids.append(peer_id)

	for index: int in range(human_ids.size()):
		var pad: Vector2i = HUMAN_SPAWN_PADS[index % HUMAN_SPAWN_PADS.size()]
		_spawn_unit(spawner, human_ids[index], "human", grid.cell_to_world(pad), 0.0, {})

	var sanctum_cells: Array[Vector2i] = _sanctum_spawn_cells(grid)
	for index: int in range(vampire_ids.size()):
		var cell: Vector2i = sanctum_cells[index % sanctum_cells.size()]
		_spawn_unit(spawner, vampire_ids[index], "elder_vampire", grid.cell_to_world(cell), 0.0, {})
	return true


func spawn_player_unit(
	peer_id: int,
	role_id: String,
	spawn_pos: Vector3,
	invuln_sec: float = 0.0,
	snapshot: Dictionary = {}
) -> bool:
	if not multiplayer.is_server() and NetworkManager.has_active_peer():
		return false
	var world: Node = get_tree().current_scene
	if world == null or not world.has_node("UnitSpawner"):
		return false
	var spawner: MultiplayerSpawner = world.get_node("UnitSpawner") as MultiplayerSpawner
	if spawner == null:
		return false
	_spawn_unit(spawner, peer_id, role_id, spawn_pos, invuln_sec, snapshot)
	return true


func allocate_unit_id() -> int:
	var unit_id: int = _next_unit_id
	_next_unit_id += 1
	return unit_id


func _spawn_unit(
	spawner: MultiplayerSpawner,
	peer_id: int,
	role_id: String,
	spawn_pos: Vector3,
	invuln_sec: float,
	snapshot: Dictionary
) -> void:
	var subclass_id: String = VampireSubclasses.DEFAULT_ID
	if players.has(peer_id):
		subclass_id = VampireSubclasses.normalize(
			str((players[peer_id] as Dictionary).get("vampire_subclass", VampireSubclasses.DEFAULT_ID))
		)
	var data: Dictionary = {
		"owner_peer_id": peer_id,
		"unit_id": allocate_unit_id(),
		"role_id": role_id,
		"position": spawn_pos,
		"invuln_sec": invuln_sec,
		"snapshot": snapshot,
		"vampire_subclass": subclass_id,
	}
	spawner.spawn(data)


func _sanctum_spawn_cells(grid: GridManager) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for y: int in range(GridManager.GRID_HEIGHT):
		for x: int in range(GridManager.GRID_WIDTH):
			var cell: Vector2i = Vector2i(x, y)
			if grid.get_cell(cell) == GridManager.CellType.SANCTUM_FLOOR:
				cells.append(cell)
	cells.sort_custom(_compare_sanctum_cells)
	if cells.is_empty():
		cells.append(SANCTUM_CENTER)
	return cells


func _compare_sanctum_cells(a: Vector2i, b: Vector2i) -> bool:
	var da: int = (a.x - SANCTUM_CENTER.x) * (a.x - SANCTUM_CENTER.x) + (a.y - SANCTUM_CENTER.y) * (a.y - SANCTUM_CENTER.y)
	var db: int = (b.x - SANCTUM_CENTER.x) * (b.x - SANCTUM_CENTER.x) + (b.y - SANCTUM_CENTER.y) * (b.y - SANCTUM_CENTER.y)
	if da == db:
		if a.y == b.y:
			return a.x < b.x
		return a.y < b.y
	return da < db


func _on_peer_connected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if match_state != MatchState.LOBBY or lobby_locked:
		NetworkManager.disconnect_peer(peer_id)
		return
	if not players.has(peer_id):
		_add_player(peer_id, "Player")
	_broadcast_lobby()


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if players.has(peer_id):
		players.erase(peer_id)
	if ready_peers.has(peer_id):
		ready_peers.erase(peer_id)
	if match_state == MatchState.LOBBY:
		_broadcast_lobby()
		return
	_despawn_player_units(peer_id)
	_pending_familiar_respawns.erase(peer_id)
	_freeze_survival(peer_id)
	if match_state == MatchState.LOADING:
		_try_begin_headstart(false)
		return
	if match_state == MatchState.HEADSTART or match_state == MatchState.HUNT:
		if _alive_elder_count() == 0:
			_shatter_blood_pact()
		_evaluate_win_conditions()


func _despawn_player_unit(peer_id: int) -> void:
	_despawn_player_units(peer_id)


func _despawn_player_units(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.owner_peer_id == peer_id:
			_despawn_unit_node(unit)


func _despawn_unit_node(unit: UnitController) -> void:
	if unit == null:
		return
	unit.is_alive = false
	unit.name = "Dead_%d_%d" % [unit.unit_id, Time.get_ticks_msec()]
	unit.queue_free()


func _on_server_disconnected() -> void:
	_reset_to_menu("Host disconnected from the match")
	get_tree().change_scene_to_file("res://scenes/main/MainMenu.tscn")


func _server_process(delta: float) -> void:
	if match_state == MatchState.LOADING and not _spawned_match_units:
		_load_timeout_left -= delta
		if _load_timeout_left <= 0.0:
			_try_begin_headstart(true)
		return
	if match_state == MatchState.HEADSTART or match_state == MatchState.HUNT:
		_match_elapsed += delta
		_tick_survival(delta)
		_tick_familiar_respawns(delta)
	if match_state == MatchState.HEADSTART:
		match_timer = maxf(match_timer - delta, 0.0)
		_maybe_emit_countdown()
		_state_sync_left -= delta
		if match_timer <= 0.0:
			_begin_hunt()
		elif _state_sync_left <= 0.0:
			_broadcast_match_state()
		return
	if match_state == MatchState.HUNT:
		match_timer += delta
		_state_sync_left -= delta
		if _state_sync_left <= 0.0:
			_broadcast_match_state()


func _tick_client_clock(delta: float) -> void:
	if match_state == MatchState.HEADSTART:
		match_timer = maxf(match_timer - delta, 0.0)
		_maybe_emit_countdown()
	elif match_state == MatchState.HUNT:
		match_timer += delta


func _begin_hunt() -> void:
	if not multiplayer.is_server():
		return
	if match_state != MatchState.HEADSTART:
		return
	_open_world_sanctum_gates()
	match_timer = 0.0
	_state_sync_left = STATE_SYNC_INTERVAL
	rpc_match_state_changed.rpc(MatchState.HUNT, 0.0, -1)


func _broadcast_match_state() -> void:
	_state_sync_left = STATE_SYNC_INTERVAL
	rpc_match_state_changed.rpc(match_state, match_timer, winner_team)


func _maybe_emit_countdown() -> void:
	if match_state != MatchState.HEADSTART:
		return
	var seconds_left: int = int(ceil(match_timer))
	if seconds_left < 1 or seconds_left > 5:
		return
	if seconds_left == _last_countdown_second:
		return
	_last_countdown_second = seconds_left
	headstart_countdown.emit(seconds_left)


func _apply_starting_resources() -> void:
	if local_team == Team.VAMPIRE:
		local_lumber = VAMPIRE_START_LUMBER
		local_gold = VAMPIRE_START_GOLD
	else:
		local_lumber = HUMAN_START_LUMBER
		local_gold = HUMAN_START_GOLD


func _begin_building_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var building_manager: BuildingManager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
	if building_manager != null:
		building_manager.begin_match()


func _begin_economy_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var economy_manager: EconomyManager = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
	if economy_manager != null:
		economy_manager.begin_match()


func _begin_combat_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var combat_manager: CombatManager = world.get_node_or_null("Systems/CombatManager") as CombatManager
	if combat_manager != null:
		combat_manager.begin_match()


func _begin_ability_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var ability_manager: AbilityManager = world.get_node_or_null("Systems/AbilityManager") as AbilityManager
	if ability_manager != null:
		ability_manager.begin_match()


func _begin_fog_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var fog_manager: FogOfWarManager = world.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager
	if fog_manager != null:
		fog_manager.begin_match()


func _begin_bot_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var bot_manager: BotManager = world.get_node_or_null("Systems/BotManager") as BotManager
	if bot_manager != null:
		bot_manager.begin_match()


func _begin_day_night_match() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var day_night: DayNightManager = world.get_node_or_null("Systems/DayNightManager") as DayNightManager
	if day_night != null:
		day_night.begin_match()


func _send_cycle_snapshot(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var day_night: DayNightManager = world.get_node_or_null("Systems/DayNightManager") as DayNightManager
	if day_night != null:
		day_night.send_snapshot_to(peer_id)


func _send_building_snapshot(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var building_manager: BuildingManager = world.get_node_or_null("Systems/BuildingManager") as BuildingManager
	if building_manager != null:
		building_manager.send_snapshot_to(peer_id)


func _send_economy_snapshot(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var economy_manager: EconomyManager = world.get_node_or_null("Systems/EconomyManager") as EconomyManager
	if economy_manager != null:
		economy_manager.send_snapshot_to(peer_id)


func _open_world_sanctum_gates() -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var grid: GridManager = world.get_node_or_null("Systems/GridManager") as GridManager
	if grid == null:
		return
	grid.open_sanctum_gates()


func _convert_human_to_familiar(victim: UnitController) -> void:
	var peer_id: int = victim.owner_peer_id
	_despawn_owned_slayers(peer_id)
	var building_manager: BuildingManager = _building_manager()
	if building_manager != null:
		building_manager.collapse_owned_buildings(peer_id)
	if players.has(peer_id):
		var entry: Dictionary = players[peer_id]
		entry["team"] = Team.VAMPIRE
		players[peer_id] = entry
	var economy_manager: EconomyManager = _economy_manager()
	if economy_manager != null:
		economy_manager.reset_converted_familiar(peer_id)
	_despawn_unit_node(victim)
	_spawn_familiar(peer_id, {}, FAMILIAR_SPAWN_INVULN_SEC)
	_ensure_score_row(peer_id)
	var row: Dictionary = scoreboard[peer_id]
	row["team"] = Team.VAMPIRE
	row["survival_frozen"] = true
	scoreboard[peer_id] = row
	rpc_player_converted.rpc(peer_id)
	rpc_scoreboard_updated.rpc(scoreboard)


func _despawn_owned_slayers(peer_id: int) -> void:
	var world: Node = get_tree().current_scene
	if world == null:
		return
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return
	var had_slayer: bool = false
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit != null and unit.owner_peer_id == peer_id and unit.role_id == "slayer":
			had_slayer = true
			_despawn_unit_node(unit)
	if had_slayer:
		var buildings: BuildingManager = _building_manager()
		if buildings != null:
			buildings.note_slayer_death(peer_id)


func _handle_familiar_death(victim: UnitController) -> void:
	var snapshot: Dictionary = victim.progress_snapshot()
	var peer_id: int = victim.owner_peer_id
	_despawn_unit_node(victim)
	if _blood_pact_shattered or _alive_elder_count() <= 0:
		return
	var respawn_sec: float = 15.0 + 3.0 * float(snapshot.get("level", 1))
	_pending_familiar_respawns[peer_id] = {
		"left": respawn_sec,
		"snapshot": snapshot,
	}


func _tick_familiar_respawns(delta: float) -> void:
	if _pending_familiar_respawns.is_empty():
		return
	if _blood_pact_shattered or _alive_elder_count() <= 0:
		_pending_familiar_respawns.clear()
		return
	var ids: Array = _pending_familiar_respawns.keys()
	for peer_id_variant: Variant in ids:
		var peer_id: int = int(peer_id_variant)
		if not _pending_familiar_respawns.has(peer_id):
			continue
		var pending: Dictionary = _pending_familiar_respawns[peer_id]
		pending["left"] = float(pending["left"]) - delta
		_pending_familiar_respawns[peer_id] = pending
		if float(pending["left"]) > 0.0:
			continue
		_pending_familiar_respawns.erase(peer_id)
		_spawn_familiar(peer_id, pending.get("snapshot", {}), FAMILIAR_SPAWN_INVULN_SEC)
		_ensure_score_row(peer_id)
		var row: Dictionary = scoreboard[peer_id]
		row["survival_frozen"] = false
		scoreboard[peer_id] = row


func _spawn_familiar(peer_id: int, snapshot: Dictionary, invuln_sec: float) -> void:
	var world: Node = get_tree().current_scene
	if world == null or not world.has_node("UnitSpawner") or not world.has_node("Systems/GridManager"):
		return
	var spawner: MultiplayerSpawner = world.get_node("UnitSpawner") as MultiplayerSpawner
	var grid: GridManager = world.get_node("Systems/GridManager") as GridManager
	if spawner == null or grid == null:
		return
	var cells: Array[Vector2i] = _sanctum_spawn_cells(grid)
	var cell: Vector2i = cells[absi(peer_id) % cells.size()]
	_spawn_unit(spawner, peer_id, "familiar", grid.cell_to_world(cell), invuln_sec, snapshot)


func _shatter_blood_pact() -> void:
	if _blood_pact_shattered:
		return
	_blood_pact_shattered = true
	_pending_familiar_respawns.clear()
	rpc_blood_pact_shattered.rpc()


func _evaluate_win_conditions() -> void:
	if match_state != MatchState.HEADSTART and match_state != MatchState.HUNT:
		return
	if _alive_human_count() == 0:
		_end_match(Team.VAMPIRE)
		return
	if _alive_elder_count() == 0 and _alive_familiar_count() == 0 and _pending_familiar_respawns.is_empty():
		_end_match(Team.HUMAN)


func _end_match(winning_team: int) -> void:
	if match_state == MatchState.MATCH_OVER:
		return
	winner_team = winning_team
	match_state = MatchState.MATCH_OVER
	_refresh_scoreboard_teams()
	for key: Variant in scoreboard.keys():
		_freeze_survival(int(key))
	rpc_scoreboard_updated.rpc(scoreboard)
	rpc_match_state_changed.rpc(MatchState.MATCH_OVER, match_timer, winner_team)


func _server_return_to_lobby() -> void:
	lobby_locked = false
	rpc_return_to_lobby.rpc()
	_broadcast_lobby()


func _alive_human_count() -> int:
	return _count_alive_role("human")


func _alive_elder_count() -> int:
	return _count_alive_role("elder_vampire")


func _alive_familiar_count() -> int:
	return _count_alive_role("familiar")


func _count_alive_role(role_id: String) -> int:
	var world: Node = get_tree().current_scene
	if world == null:
		return 0
	var units_root: Node = world.get_node_or_null("Units")
	if units_root == null:
		return 0
	var count: int = 0
	for child: Node in units_root.get_children():
		var unit: UnitController = child as UnitController
		if unit == null or not unit.is_alive or unit.is_queued_for_deletion():
			continue
		if unit.role_id == role_id:
			count += 1
	return count


func _init_scoreboard() -> void:
	scoreboard.clear()
	for peer_id: int in _sorted_peer_ids():
		_ensure_score_row(peer_id)
	_refresh_scoreboard_teams()
	rpc_scoreboard_updated.rpc(scoreboard)


func _refresh_scoreboard_teams() -> void:
	for key: Variant in scoreboard.keys():
		var peer_id: int = int(key)
		if not players.has(peer_id):
			continue
		var row: Dictionary = scoreboard[peer_id]
		row["team"] = int((players[peer_id] as Dictionary).get("team", Team.HUMAN))
		row["vampire_subclass"] = VampireSubclasses.normalize(
			str((players[peer_id] as Dictionary).get("vampire_subclass", VampireSubclasses.DEFAULT_ID))
		)
		scoreboard[peer_id] = row


func _ensure_score_row(peer_id: int) -> void:
	if peer_id == 0:
		return
	if scoreboard.has(peer_id):
		return
	var player_name: String = "Player"
	var team: int = Team.HUMAN
	var subclass_id: String = VampireSubclasses.DEFAULT_ID
	if players.has(peer_id):
		var entry: Dictionary = players[peer_id]
		player_name = str(entry.get("name", "Player"))
		var assigned_team: int = int(entry.get("team", Team.HUMAN))
		if assigned_team == Team.HUMAN or assigned_team == Team.VAMPIRE:
			team = assigned_team
		subclass_id = VampireSubclasses.normalize(str(entry.get("vampire_subclass", VampireSubclasses.DEFAULT_ID)))
	scoreboard[peer_id] = {
		"name": player_name,
		"team": team,
		"vampire_subclass": subclass_id,
		"kills": 0,
		"conversions": 0,
		"buildings_destroyed": 0,
		"gold_earned": 0,
		"survival_time": 0.0,
		"survival_frozen": false,
	}


func _tick_survival(delta: float) -> void:
	for key: Variant in scoreboard.keys():
		var peer_id: int = int(key)
		var row: Dictionary = scoreboard[peer_id]
		if bool(row.get("survival_frozen", false)):
			continue
		row["survival_time"] = float(row.get("survival_time", 0.0)) + delta
		scoreboard[peer_id] = row


func _freeze_survival(peer_id: int) -> void:
	if not scoreboard.has(peer_id):
		return
	var row: Dictionary = scoreboard[peer_id]
	row["survival_frozen"] = true
	scoreboard[peer_id] = row


func _combat_manager() -> CombatManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/CombatManager") as CombatManager


func _building_manager() -> BuildingManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/BuildingManager") as BuildingManager


func _economy_manager() -> EconomyManager:
	var world: Node = get_tree().current_scene
	if world == null:
		return null
	return world.get_node_or_null("Systems/EconomyManager") as EconomyManager


func _reset_to_menu(message: String) -> void:
	match_state = MatchState.MAIN_MENU
	players.clear()
	ready_peers.clear()
	lobby_locked = false
	_spawned_match_units = false
	_state_sync_left = 0.0
	_last_countdown_second = -1
	match_timer = 0.0
	winner_team = -1
	local_lumber = 0
	local_gold = 0
	match_config.clear()
	scoreboard.clear()
	_pending_familiar_respawns.clear()
	_blood_pact_shattered = false
	_match_elapsed = 0.0
	disconnect_message = message
	lobby_updated.emit()
