class_name Car
extends CharacterBody3D

const MAX_SPEED := 28.0
const MAX_REVERSE := 9.0
const ACCEL := 14.0
const BRAKE := 35.0
const DRAG := 1.0
const TURN := 2.2
const GRAVITY := 20.0
const GRIP := 12.0
const SNAP_ANGLE := 0.14 # rad; below this the car just follows its heading
const DRIFT_GRIP := 3.0
const DRIFT_TURN := 1.2
const DRIFT_MIN_SPEED := 6.0
const SIZE := Vector3(2.0, 1.2, 4.0)

var speed := 0.0
var travel := Vector3.ZERO # planar velocity; lags the heading while drifting
var driven := false
var model := Node3D.new()
var base_color := Color(0.15, 0.3, 0.8)
var body_material := StandardMaterial3D.new()
var driver := 0 # peer id of the driver, 0 when parked
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var net_speed := 0.0
var smoother := NetSmoother.new()
var _snap := false # a teleport arrived: jump there on the next physics step (moving the body outside a physics step does not reach the physics server)

# A position from the network: remembered, and drawn smoothly a moment later.
func push_net(pos: Vector3, yaw: float) -> void:
	net_pos = pos
	net_yaw = yaw
	if smoother.push(NetSession.now(), pos, yaw):
		_snap = true

static func next_speed(current: float, throttle: float, braking: bool, delta: float) -> float:
	if braking:
		return move_toward(current, 0.0, BRAKE * delta)
	if is_zero_approx(throttle):
		return move_toward(current, 0.0, DRAG * delta)
	return clampf(current + throttle * ACCEL * delta, -MAX_REVERSE, MAX_SPEED)

# The node origin is on the ground; the front is -Z.
func _ready() -> void:
	var collider := World.make_collider(SIZE)
	collider.position.y = SIZE.y / 2 + 0.05
	add_child(collider)
	floor_stop_on_slope = false
	floor_snap_length = 0.5
	add_child(model)
	net_pos = position
	net_yaw = rotation.y
	var body := World.make_mesh(Vector3(2.0, 0.7, 4.0), base_color)
	body_material = body.mesh.material
	body.position.y = 0.55
	model.add_child(body)
	var cabin := World.make_mesh(Vector3(1.8, 0.6, 1.8), Color(0.7, 0.85, 0.95))
	cabin.position = Vector3(0, 1.2, 0.3)
	model.add_child(cabin)

func set_color(c: Color) -> void:
	body_material.albedo_color = c

func reset_color() -> void:
	set_color(base_color)

func _physics_process(delta: float) -> void:
	if puppet:
		if _snap:
			_snap = false
			global_position = net_pos
			rotation.y = net_yaw
		elif smoother.size() >= 2:
			var s := smoother.sample(NetSession.now() - NetSmoother.DELAY)
			global_position = s[0]
			rotation.y = s[1]
		else:
			global_position = global_position.lerp(net_pos, 0.35)
			rotation.y = lerp_angle(rotation.y, net_yaw, 0.35)
		speed = net_speed
	elif driven and Chat.typing:
		step(0.0, 0.0, false, delta)
	elif driven:
		step(Input.get_axis("back", "forward"), Input.get_axis("right", "left"), Input.is_action_pressed("brake"), delta, Input.is_action_pressed("run"))
	else:
		step(0.0, 0.0, true, delta)

# steer: +1 turns left. Steering scales with speed and flips in reverse.
func step(throttle: float, steer: float, braking: bool, delta: float, drifting := false) -> void:
	speed = next_speed(speed, throttle, braking, delta)
	drifting = drifting and not braking and speed >= DRIFT_MIN_SPEED # forward only
	rotate_y(steer * TURN * (DRIFT_TURN if drifting else 1.0) * clampf(speed / 6.0, -1.0, 1.0) * delta)
	var normal := get_floor_normal() if is_on_floor() else Vector3.UP
	var forward := (-global_transform.basis.z).slide(normal).normalized()
	if is_on_floor() and not braking:
		speed = clampf(speed - GRAVITY * forward.y * delta, -MAX_SPEED, MAX_SPEED)
	if braking and is_zero_approx(speed) and is_on_floor():
		velocity = Vector3.ZERO # parked
		travel = Vector3.ZERO
		return
	var grip := DRIFT_GRIP if drifting else GRIP
	var wanted := forward * speed
	var flat := Vector3(travel.x, 0.0, travel.z)
	var flat_wanted := Vector3(wanted.x, 0.0, wanted.z)
	if braking or (not drifting and (flat.length() < 0.5 or flat.angle_to(flat_wanted) < SNAP_ANGLE)):
		travel = wanted # not sliding: no lag
	else:
		flat = flat.lerp(flat_wanted, 1.0 - exp(-grip * delta))
		travel = Vector3(flat.x, wanted.y, flat.z) # climbing follows the floor at once
	if is_on_floor():
		velocity = travel
	else:
		velocity = Vector3(travel.x, velocity.y - GRAVITY * delta, travel.z) # a slide carries on in the air
	move_and_slide()
	if is_on_wall():
		speed = get_real_velocity().dot(forward)
		travel = forward * speed
	_tilt(normal)

func _tilt(normal: Vector3) -> void:
	var local := global_transform.basis.inverse() * normal
	model.quaternion = Quaternion(Vector3.UP, local.normalized())
