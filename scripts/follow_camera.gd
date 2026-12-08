class_name FollowCamera
extends Camera3D

const SENSITIVITY := 0.004
const MIN_PITCH := -0.5 # below the player: the crosshair can aim up
const MAX_PITCH := 1.3
const MIN_DIST := 4.0
const MAX_DIST := 40.0
const RECENTER_DELAY := 1.5
const PAD_LOOK := 900.0 # right stick fully over = this many "mouse pixels" a second

var target: Node3D
var yaw := 0.0
var pitch := 0.45
var distance := 12.0
var idle := RECENTER_DELAY
var aiming := false # right mouse on foot: over the shoulder, closer, narrower view
var aim := 0.0 # 0..1, eases in and out
const AIM_DISTANCE := 2.8
const AIM_SHOULDER := 0.9
const AIM_ZOOM := 18.0 # degrees less field of view
var aim_zoom := AIM_ZOOM # the weapon sets it (the sniper zooms far more)
var kick := 0.0 # degrees of wider view that fade (a dash)

func kick_fov(degrees: float) -> void:
	kick = degrees

var trauma := 0.0 # 0..1: camera shake, fades; the shake grows with its square

func shake(amount: float) -> void:
	trauma = clampf(trauma + amount, 0.0, 1.0)

static func offset(at_yaw: float, at_pitch: float, dist: float) -> Vector3:
	return Vector3(0, sin(at_pitch), cos(at_pitch)).rotated(Vector3.UP, at_yaw) * dist

func look(mouse: Vector2) -> void:
	var k := SENSITIVITY * Settings.sensitivity * clampf(fov / Settings.fov, 0.15, 1.0) # zoomed in: slower, so aiming stays precise
	yaw = wrapf(yaw - mouse.x * k, -PI, PI)
	pitch = clampf(pitch + mouse.y * k * (-1.0 if Settings.invert_y else 1.0), MIN_PITCH, MAX_PITCH)
	idle = 0.0

func pad_look(stick: Vector2, delta: float) -> void:
	if stick.length() > 0.0:
		look(stick * PAD_LOOK * delta)

func zoom(steps: float) -> void:
	distance = clampf(distance + steps * 1.5, MIN_DIST, MAX_DIST)

func _ready() -> void:
	process_physics_priority = 10 # move after the target has moved
	far = 2000.0
	fov = Settings.fov

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look(event.relative)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(-1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1.0)
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED # Esc (the pause menu) is in Game

func _physics_process(delta: float) -> void:
	if target == null:
		return
	idle += delta
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not Chat.typing:
		pad_look(Input.get_vector("look_left", "look_right", "look_up", "look_down"), delta)
	aim = move_toward(aim, 1.0 if aiming else 0.0, delta * 6.0)
	kick = move_toward(kick, 0.0, delta * 25.0)
	trauma = move_toward(trauma, 0.0, delta * 1.6)
	fov = Settings.fov - aim_zoom * aim + kick
	# Swing back behind a moving car once the mouse has been still.
	if target is Car and idle >= RECENTER_DELAY and absf(target.speed) > 0.5:
		yaw = lerp_angle(yaw, target.rotation.y, 1.0 - exp(-3.0 * delta))
	snap()

func snap() -> void:
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var focus := target.global_position + Vector3.UP * 1.5 + right * AIM_SHOULDER * aim
	var wanted := focus + offset(yaw, pitch, lerpf(distance, AIM_DISTANCE, aim))
	# Pull in when a building is between the target and the camera.
	var query := PhysicsRayQueryParameters3D.create(focus, wanted)
	if target is CollisionObject3D:
		query.exclude = [target.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit:
		wanted = hit.position.move_toward(focus, 0.5)
	if wanted.distance_to(focus) < 0.2: # a wall right behind: stay just off the focus
		wanted = focus + (wanted - focus).normalized() * 0.2 if not wanted.is_equal_approx(focus) else focus + offset(yaw, pitch, 0.2)
	global_position = wanted
	look_at(focus)
	if trauma > 0.0 and Settings.shake:
		var k := trauma * trauma
		var t := Time.get_ticks_msec() / 1000.0
		rotate_object_local(Vector3.RIGHT, sin(t * 47.0) * 0.035 * k)
		rotate_object_local(Vector3.UP, sin(t * 39.0 + 1.3) * 0.035 * k)
		rotate_object_local(Vector3.FORWARD, sin(t * 31.0 + 2.1) * 0.025 * k)
