extends Node

const SFX_WOOD_CHOP: String = "wood_chop"
const SFX_BUILDING_PLACE: String = "building_place"
const SFX_BUILDING_UPGRADE: String = "building_upgrade"
const SFX_BUILDING_DESTROY: String = "building_destroy"
const SFX_TOWER_SHOT: String = "tower_shot"
const SFX_MELEE_HIT: String = "melee_hit"
const SFX_ABILITY_CAST: String = "ability_cast"
const SFX_HEADSTART_HORN: String = "headstart_horn"
const SFX_CONVERSION_SCREAM: String = "conversion_scream"
const SFX_BLOOD_PACT: String = "blood_pact_shatter"
const SFX_VICTORY: String = "victory_fanfare"
const SFX_BLOOD_MOON_RISE: String = "blood_moon_rise"
const SFX_BLOOD_MOON_FADE: String = "blood_moon_fade"

const STREAM_PATHS: Dictionary = {
	SFX_WOOD_CHOP: "res://assets/audio/wood_chop.wav",
	SFX_BUILDING_PLACE: "res://assets/audio/building_place.wav",
	SFX_BUILDING_UPGRADE: "res://assets/audio/building_upgrade.wav",
	SFX_BUILDING_DESTROY: "res://assets/audio/building_destroy.wav",
	SFX_TOWER_SHOT: "res://assets/audio/tower_shot.wav",
	SFX_MELEE_HIT: "res://assets/audio/melee_hit.wav",
	SFX_ABILITY_CAST: "res://assets/audio/ability_cast.wav",
	SFX_HEADSTART_HORN: "res://assets/audio/headstart_horn.wav",
	SFX_CONVERSION_SCREAM: "res://assets/audio/conversion_scream.wav",
	SFX_BLOOD_PACT: "res://assets/audio/blood_pact_shatter.wav",
	SFX_VICTORY: "res://assets/audio/victory_fanfare.wav",
	SFX_BLOOD_MOON_RISE: "res://assets/audio/blood_moon_rise.wav",
	SFX_BLOOD_MOON_FADE: "res://assets/audio/blood_moon_fade.wav",
}

var _streams: Dictionary = {}
var _ui_player: AudioStreamPlayer = null
var _world_pool: Array[AudioStreamPlayer3D] = []
var _world_index: int = 0


func _ready() -> void:
	_ui_player = AudioStreamPlayer.new()
	_ui_player.name = "UiSfx"
	_ui_player.bus = "Master"
	add_child(_ui_player)
	for _i: int in range(8):
		var player: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		player.max_distance = 48.0
		player.unit_size = 8.0
		add_child(player)
		_world_pool.append(player)
	_load_streams()
	GameManager.match_state_updated.connect(_on_match_state_updated)
	GameManager.combat_banner.connect(_on_combat_banner)
	_bind_day_night()


func has_stream(sfx_id: String) -> bool:
	return _streams.has(sfx_id) and _streams[sfx_id] != null


func loaded_sfx_ids() -> Array[String]:
	var ids: Array[String] = []
	for key_variant: Variant in STREAM_PATHS.keys():
		ids.append(str(key_variant))
	return ids


func play_ui(sfx_id: String) -> void:
	var stream: AudioStream = _streams.get(sfx_id) as AudioStream
	if stream == null or _ui_player == null:
		return
	_ui_player.stream = stream
	_ui_player.play()


func play_world(sfx_id: String, world_pos: Vector3) -> void:
	play_world_pitched(sfx_id, world_pos, 1.0)


func play_world_pitched(sfx_id: String, world_pos: Vector3, pitch: float) -> void:
	if not _locally_audible(world_pos):
		return
	var stream: AudioStream = _streams.get(sfx_id) as AudioStream
	if stream == null or _world_pool.is_empty():
		return
	var player: AudioStreamPlayer3D = _world_pool[_world_index]
	_world_index = (_world_index + 1) % _world_pool.size()
	player.stream = stream
	player.pitch_scale = clampf(pitch, 0.5, 1.6)
	player.global_position = world_pos
	player.play()


func broadcast_world(sfx_id: String, world_pos: Vector3) -> void:
	if not NetworkManager.has_active_peer():
		play_world(sfx_id, world_pos)
		return
	if not multiplayer.is_server():
		return
	var fog: FogOfWarManager = _fog_manager()
	if fog == null:
		rpc_play_world.rpc(sfx_id, world_pos)
		return
	fog.send_rpc_to_seeing_peers(world_pos, func(peer_id: int) -> void:
		rpc_play_world.rpc_id(peer_id, sfx_id, world_pos)
	)


@rpc("authority", "call_local", "unreliable_ordered")
func rpc_play_world(sfx_id: String, world_pos: Vector3) -> void:
	play_world(sfx_id, world_pos)


func _load_streams() -> void:
	_streams.clear()
	for key_variant: Variant in STREAM_PATHS.keys():
		var sfx_id: String = str(key_variant)
		var path: String = str(STREAM_PATHS[sfx_id])
		if not ResourceLoader.exists(path):
			push_error("Missing SFX resource: %s" % path)
			continue
		var stream: AudioStream = load(path) as AudioStream
		_streams[sfx_id] = stream


func _locally_audible(world_pos: Vector3) -> bool:
	var fog: FogOfWarManager = _fog_manager()
	if fog == null:
		return true
	return fog.is_locally_visible(world_pos)


func _fog_manager() -> FogOfWarManager:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return null
	return tree.current_scene.get_node_or_null("Systems/FogOfWarManager") as FogOfWarManager


func _on_match_state_updated(state: int, _timer: float, _winner_team: int) -> void:
	_bind_day_night()
	if state == GameManager.MatchState.HUNT:
		play_ui(SFX_HEADSTART_HORN)
	elif state == GameManager.MatchState.MATCH_OVER:
		play_ui(SFX_VICTORY)


func _bind_day_night() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var day_night: DayNightManager = tree.current_scene.get_node_or_null("Systems/DayNightManager") as DayNightManager
	if day_night == null:
		return
	if not day_night.blood_moon_started.is_connected(_on_blood_moon_started):
		day_night.blood_moon_started.connect(_on_blood_moon_started)
	if not day_night.blood_moon_ended.is_connected(_on_blood_moon_ended):
		day_night.blood_moon_ended.connect(_on_blood_moon_ended)


func _on_blood_moon_started() -> void:
	play_ui(SFX_BLOOD_MOON_RISE)


func _on_blood_moon_ended() -> void:
	play_ui(SFX_BLOOD_MOON_FADE)


func _on_combat_banner(message: String) -> void:
	if message.contains("converted into a Familiar"):
		play_ui(SFX_CONVERSION_SCREAM)
	elif message.contains("Blood Pact Shattered"):
		play_ui(SFX_BLOOD_PACT)
