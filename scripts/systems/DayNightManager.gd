class_name DayNightManager
extends Node

enum CyclePhase {
	PAUSED = 0,
	NORMAL = 1,
	WARNING = 2,
	BLOOD_MOON = 3,
}

signal cycle_updated(phase: int, is_blood_moon: bool, time_remaining: float, hunt_elapsed: float)
signal blood_moon_started()
signal blood_moon_ended()
signal warning_started()

const CYCLE_INTERVAL_SEC: float = 180.0
const WARNING_SEC: float = 15.0
const BLOOD_MOON_SEC: float = 45.0
const SYNC_INTERVAL_SEC: float = 1.0
const VISION_BONUS_M: float = 4.0
const SIEGE_MULT: float = 1.25
const LIGHT_LERP: float = 1.8

const NORMAL_BG: Color = Color(0.45, 0.62, 0.82)
const NORMAL_AMBIENT: Color = Color(0.72, 0.74, 0.78)
const NORMAL_AMBIENT_ENERGY: float = 0.7
const NORMAL_LIGHT: Color = Color(1.0, 0.98, 0.94)
const NORMAL_LIGHT_ENERGY: float = 1.15

const WARNING_BG: Color = Color(0.42, 0.28, 0.34)
const WARNING_AMBIENT: Color = Color(0.78, 0.52, 0.50)
const WARNING_AMBIENT_ENERGY: float = 0.68
const WARNING_LIGHT: Color = Color(1.0, 0.72, 0.62)
const WARNING_LIGHT_ENERGY: float = 1.08

const BLOOD_BG: Color = Color(0.38, 0.10, 0.14)
const BLOOD_AMBIENT: Color = Color(0.86, 0.38, 0.34)
const BLOOD_AMBIENT_ENERGY: float = 0.74
const BLOOD_LIGHT: Color = Color(1.0, 0.42, 0.36)
const BLOOD_LIGHT_ENERGY: float = 1.12

var phase: int = CyclePhase.PAUSED
var is_blood_moon: bool = false
var time_remaining: float = 0.0
var hunt_elapsed: float = 0.0

var _sync_left: float = 0.0
var _match_started: bool = false
var _environment: Environment = null
var _light: DirectionalLight3D = null
var _bg_color: Color = NORMAL_BG
var _ambient_color: Color = NORMAL_AMBIENT
var _ambient_energy: float = NORMAL_AMBIENT_ENERGY
var _light_color: Color = NORMAL_LIGHT
var _light_energy: float = NORMAL_LIGHT_ENERGY


func _ready() -> void:
	GameManager.match_state_updated.connect(_on_match_state_updated)
	_bind_world_lighting()
	_apply_lighting_targets(CyclePhase.PAUSED, 1.0)


func bind_world(world: Node) -> void:
	if world == null:
		return
	var environment_node: WorldEnvironment = world.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if environment_node != null:
		_environment = environment_node.environment
	_light = world.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if _light != null:
		_light.light_color = NORMAL_LIGHT


func begin_match() -> void:
	_match_started = true
	_sync_left = SYNC_INTERVAL_SEC
	_reset_cycle_state()
	_bind_world_lighting()
	if _is_authority():
		_refresh_from_match_state(true)


func send_snapshot_to(peer_id: int) -> void:
	if not _is_authority():
		return
	if not NetworkManager.has_active_peer():
		return
	if not GameManager.can_rpc_to_peer(peer_id):
		return
	rpc_cycle_state_changed.rpc_id(peer_id, phase, is_blood_moon, time_remaining, hunt_elapsed)


func server_debug_set_hunt_elapsed(seconds: float) -> void:
	if not _is_authority():
		return
	if GameManager.match_state != GameManager.MatchState.HUNT:
		return
	GameManager.match_timer = maxf(seconds, 0.0)
	_refresh_from_match_state(true)


func vision_bonus_for(unit: UnitController) -> float:
	if unit == null or not is_blood_moon:
		return 0.0
	if unit.role_id != "elder_vampire" and unit.role_id != "familiar":
		return 0.0
	return VISION_BONUS_M


func siege_multiplier_for(attacker: UnitController) -> float:
	if attacker == null or not is_blood_moon:
		return 1.0
	if attacker.team != GameManager.Team.VAMPIRE:
		return 1.0
	if attacker.role_id != "elder_vampire" and attacker.role_id != "familiar":
		return 1.0
	return SIEGE_MULT


func is_cycle_running() -> bool:
	return _match_started and GameManager.match_state == GameManager.MatchState.HUNT


func _process(delta: float) -> void:
	if not _match_started:
		_tick_visuals(delta)
		return
	if GameManager.match_state != GameManager.MatchState.HUNT:
		if phase != CyclePhase.PAUSED or is_blood_moon:
			_reset_cycle_state()
			cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)
		_tick_visuals(delta)
		return
	if _is_authority():
		_server_tick(delta)
	else:
		_client_tick(delta)
	_tick_visuals(delta)


@rpc("authority", "call_local", "reliable")
func rpc_cycle_state_changed(
	new_phase: int,
	blood_moon: bool,
	remaining: float,
	elapsed: float
) -> void:
	var previous_phase: int = phase
	var previous_moon: bool = is_blood_moon
	phase = new_phase
	is_blood_moon = blood_moon
	time_remaining = maxf(remaining, 0.0)
	hunt_elapsed = maxf(elapsed, 0.0)
	cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)
	if previous_phase != CyclePhase.WARNING and phase == CyclePhase.WARNING:
		warning_started.emit()
	if not previous_moon and is_blood_moon:
		blood_moon_started.emit()
	elif previous_moon and not is_blood_moon:
		blood_moon_ended.emit()


func _server_tick(delta: float) -> void:
	hunt_elapsed = maxf(GameManager.match_timer, 0.0)
	var previous_phase: int = phase
	var previous_moon: bool = is_blood_moon
	_apply_phase_from_elapsed(hunt_elapsed)
	_emit_transition_signals(previous_phase, previous_moon)
	_sync_left -= delta
	if phase != previous_phase or _sync_left <= 0.0:
		_broadcast_cycle_state()
	else:
		cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)


func _client_tick(delta: float) -> void:
	if phase == CyclePhase.PAUSED:
		return
	time_remaining = maxf(time_remaining - delta, 0.0)
	hunt_elapsed += delta
	cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)


func _refresh_from_match_state(force_broadcast: bool) -> void:
	if GameManager.match_state != GameManager.MatchState.HUNT:
		_reset_cycle_state()
		if force_broadcast and _is_authority() and NetworkManager.has_active_peer():
			_broadcast_cycle_state()
		else:
			cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)
		return
	var previous_phase: int = phase
	var previous_moon: bool = is_blood_moon
	hunt_elapsed = maxf(GameManager.match_timer, 0.0)
	_apply_phase_from_elapsed(hunt_elapsed)
	_emit_transition_signals(previous_phase, previous_moon)
	if force_broadcast and _is_authority() and NetworkManager.has_active_peer():
		_broadcast_cycle_state()
	else:
		cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)


func _apply_phase_from_elapsed(elapsed: float) -> void:
	var next_moon_start: float = _next_blood_moon_start(elapsed)
	if elapsed >= next_moon_start and elapsed < next_moon_start + BLOOD_MOON_SEC:
		phase = CyclePhase.BLOOD_MOON
		is_blood_moon = true
		time_remaining = (next_moon_start + BLOOD_MOON_SEC) - elapsed
		return
	if elapsed >= next_moon_start - WARNING_SEC and elapsed < next_moon_start:
		phase = CyclePhase.WARNING
		is_blood_moon = false
		time_remaining = next_moon_start - elapsed
		return
	phase = CyclePhase.NORMAL
	is_blood_moon = false
	time_remaining = maxf((next_moon_start - WARNING_SEC) - elapsed, 0.0)


func _next_blood_moon_start(elapsed: float) -> float:
	var start: float = CYCLE_INTERVAL_SEC
	while elapsed >= start + BLOOD_MOON_SEC:
		start += CYCLE_INTERVAL_SEC
	return start


func _emit_transition_signals(previous_phase: int, previous_moon: bool) -> void:
	if previous_phase != CyclePhase.WARNING and phase == CyclePhase.WARNING:
		warning_started.emit()
	if not previous_moon and is_blood_moon:
		blood_moon_started.emit()
	elif previous_moon and not is_blood_moon and phase != CyclePhase.PAUSED:
		blood_moon_ended.emit()


func _broadcast_cycle_state() -> void:
	_sync_left = SYNC_INTERVAL_SEC
	cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)
	if not NetworkManager.has_active_peer():
		return
	for peer_id: int in multiplayer.get_peers():
		if GameManager.can_rpc_to_peer(peer_id):
			rpc_cycle_state_changed.rpc_id(peer_id, phase, is_blood_moon, time_remaining, hunt_elapsed)


func _reset_cycle_state() -> void:
	phase = CyclePhase.PAUSED
	is_blood_moon = false
	time_remaining = 0.0
	hunt_elapsed = 0.0


func _on_match_state_updated(state: int, _timer: float, _winner_team: int) -> void:
	if not _match_started:
		return
	if state == GameManager.MatchState.HUNT:
		_refresh_from_match_state(_is_authority())
		return
	_reset_cycle_state()
	cycle_updated.emit(phase, is_blood_moon, time_remaining, hunt_elapsed)
	if _is_authority() and NetworkManager.has_active_peer():
		_broadcast_cycle_state()


func _bind_world_lighting() -> void:
	var world: Node = get_parent().get_parent() if get_parent() != null else null
	if world == null:
		world = get_tree().current_scene
	bind_world(world)


func _tick_visuals(delta: float) -> void:
	var target_phase: int = phase
	if not is_cycle_running():
		target_phase = CyclePhase.PAUSED
	var weight: float = clampf(delta * LIGHT_LERP, 0.0, 1.0)
	_apply_lighting_targets(target_phase, weight)


func _apply_lighting_targets(target_phase: int, weight: float) -> void:
	var bg: Color = NORMAL_BG
	var ambient: Color = NORMAL_AMBIENT
	var ambient_energy: float = NORMAL_AMBIENT_ENERGY
	var light_color: Color = NORMAL_LIGHT
	var light_energy: float = NORMAL_LIGHT_ENERGY
	if target_phase == CyclePhase.WARNING:
		bg = WARNING_BG
		ambient = WARNING_AMBIENT
		ambient_energy = WARNING_AMBIENT_ENERGY
		light_color = WARNING_LIGHT
		light_energy = WARNING_LIGHT_ENERGY
	elif target_phase == CyclePhase.BLOOD_MOON:
		bg = BLOOD_BG
		ambient = BLOOD_AMBIENT
		ambient_energy = BLOOD_AMBIENT_ENERGY
		light_color = BLOOD_LIGHT
		light_energy = BLOOD_LIGHT_ENERGY
	_bg_color = _bg_color.lerp(bg, weight)
	_ambient_color = _ambient_color.lerp(ambient, weight)
	_ambient_energy = lerpf(_ambient_energy, ambient_energy, weight)
	_light_color = _light_color.lerp(light_color, weight)
	_light_energy = lerpf(_light_energy, light_energy, weight)
	if _environment != null:
		_environment.background_color = _bg_color
		_environment.ambient_light_color = _ambient_color
		_environment.ambient_light_energy = _ambient_energy
	if _light != null:
		_light.light_color = _light_color
		_light.light_energy = _light_energy


func _is_authority() -> bool:
	if not NetworkManager.has_active_peer():
		return true
	return multiplayer.is_server()
