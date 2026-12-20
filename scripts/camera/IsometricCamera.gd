extends Node3D

const MIN_HEIGHT: float = 18.0
const MAX_HEIGHT: float = 34.0
const DEFAULT_HEIGHT: float = 26.0
const PITCH_DEGREES: float = -52.0
const YAW_DEGREES: float = 0.0
const FOV_DEGREES: float = 42.0
const PAN_SPEED: float = 28.0
const EDGE_MARGIN_PX: float = 20.0
const ZOOM_STEP: float = 2.0
const ZOOM_LERP: float = 8.0
const PAN_LERP: float = 10.0
const CLAMP_MIN: float = 8.0
const CLAMP_MAX: float = 184.0

@export var edge_pan_enabled: bool = true

var follow_target: Node3D = null
var camera_locked: bool = false

@onready var camera: Camera3D = $Camera3D

var _target: Vector3 = Vector3(97.0, 0.0, 69.0)
var _desired: Vector3 = Vector3(97.0, 0.0, 69.0)
var _height: float = DEFAULT_HEIGHT
var _target_height: float = DEFAULT_HEIGHT
var _space_held: bool = false


func _ready() -> void:
	camera.fov = FOV_DEGREES
	camera.current = true
	_apply_camera_transform()


func set_follow_target(target: Node3D) -> void:
	follow_target = target
	if follow_target != null:
		snap_to_target()


func pan_to(world_pos: Vector3) -> void:
	camera_locked = false
	_desired = _clamped_target(world_pos)
	_target = _desired
	global_position = Vector3(_target.x, 0.0, _target.z)
	_apply_camera_transform()


func look_target() -> Vector3:
	return _target


func ground_frustum_corners() -> PackedVector2Array:
	var corners: PackedVector2Array = PackedVector2Array()
	if camera == null:
		return corners
	var viewport: Viewport = get_viewport()
	if viewport == null:
		return corners
	var size: Vector2 = viewport.get_visible_rect().size
	var screen_corners: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(size.x, 0.0),
		Vector2(size.x, size.y),
		Vector2(0.0, size.y),
	]
	var plane: Plane = Plane(Vector3.UP, 0.0)
	for screen_pos: Vector2 in screen_corners:
		var origin: Vector3 = camera.project_ray_origin(screen_pos)
		var direction: Vector3 = camera.project_ray_normal(screen_pos)
		var hit: Variant = plane.intersects_ray(origin, direction)
		if hit is Vector3:
			var point: Vector3 = hit
			corners.append(Vector2(point.x, point.z))
		else:
			corners.append(Vector2(_target.x, _target.z))
	return corners


func snap_to_target() -> void:
	if follow_target == null:
		return
	_desired = _clamped_target(follow_target.global_position)
	_target = _desired
	global_position = Vector3(_target.x, 0.0, _target.z)
	_apply_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("cam_center"):
		_space_held = true
		snap_to_target()
	elif event.is_action_released("cam_center"):
		_space_held = false
	elif event.is_action_pressed("cam_lock"):
		camera_locked = not camera_locked
		if camera_locked:
			snap_to_target()

	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	if mouse_button != null and mouse_button.pressed:
		if mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_height = clampf(_target_height - ZOOM_STEP, MIN_HEIGHT, MAX_HEIGHT)
		elif mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_height = clampf(_target_height + ZOOM_STEP, MIN_HEIGHT, MAX_HEIGHT)


func _process(delta: float) -> void:
	var following: bool = camera_locked or _space_held
	if following and follow_target != null:
		_desired = _clamped_target(follow_target.global_position)
	else:
		_desired += _pan_vector() * PAN_SPEED * delta
		_desired = _clamped_target(_desired)

	var pan_weight: float = 1.0 - exp(-PAN_LERP * delta)
	_target = _target.lerp(_desired, pan_weight)
	_target = _clamped_target(_target)
	var zoom_weight: float = 1.0 - exp(-ZOOM_LERP * delta)
	_height = lerpf(_height, _target_height, zoom_weight)
	global_position = Vector3(_target.x, 0.0, _target.z)
	_apply_camera_transform()


func _pan_vector() -> Vector3:
	var pan: Vector3 = Vector3.ZERO
	if Input.is_action_pressed("cam_up"):
		pan.z -= 1.0
	if Input.is_action_pressed("cam_down"):
		pan.z += 1.0
	if Input.is_action_pressed("cam_left"):
		pan.x -= 1.0
	if Input.is_action_pressed("cam_right"):
		pan.x += 1.0

	if edge_pan_enabled:
		var viewport: Viewport = get_viewport()
		var mouse: Vector2 = viewport.get_mouse_position()
		var size: Vector2 = viewport.get_visible_rect().size
		if mouse.x >= 0.0 and mouse.y >= 0.0 and mouse.x <= size.x and mouse.y <= size.y:
			if mouse.x <= EDGE_MARGIN_PX:
				pan.x -= 1.0
			elif mouse.x >= size.x - EDGE_MARGIN_PX:
				pan.x += 1.0
			if mouse.y <= EDGE_MARGIN_PX:
				pan.z -= 1.0
			elif mouse.y >= size.y - EDGE_MARGIN_PX:
				pan.z += 1.0

	if pan.length() > 1.0:
		pan = pan.normalized()
	return pan


func _clamped_target(pos: Vector3) -> Vector3:
	return Vector3(clampf(pos.x, CLAMP_MIN, CLAMP_MAX), 0.0, clampf(pos.z, CLAMP_MIN, CLAMP_MAX))


func _apply_camera_transform() -> void:
	var horizontal: float = _height / tan(deg_to_rad(52.0))
	camera.position = Vector3(0.0, _height, horizontal)
	camera.rotation_degrees = Vector3(PITCH_DEGREES, YAW_DEGREES, 0.0)
