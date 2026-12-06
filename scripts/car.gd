class_name Car
extends CharacterBody3D

const MAX_SPEED := 18.0
const MAX_REVERSE := 6.0
const ACCEL := 9.0
const BRAKE := 25.0
const DRAG := 4.0
const TURN := 2.2
const GRAVITY := 20.0
const SIZE := Vector3(2.0, 1.2, 4.0)

var speed := 0.0
var driven := false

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
	var body := World.make_mesh(Vector3(2.0, 0.7, 4.0), Color(0.15, 0.3, 0.8))
	body.position.y = 0.55
	add_child(body)
	var cabin := World.make_mesh(Vector3(1.8, 0.6, 1.8), Color(0.7, 0.85, 0.95))
	cabin.position = Vector3(0, 1.2, 0.3)
	add_child(cabin)

func _physics_process(delta: float) -> void:
	if driven:
		step(Input.get_axis("back", "forward"), Input.get_axis("right", "left"), Input.is_action_pressed("brake"), delta)
	else:
		step(0.0, 0.0, true, delta)

# steer: +1 turns left. Steering scales with speed and flips in reverse.
func step(throttle: float, steer: float, braking: bool, delta: float) -> void:
	speed = next_speed(speed, throttle, braking, delta)
	rotate_y(steer * TURN * clampf(speed / 6.0, -1.0, 1.0) * delta)
	var forward := -global_transform.basis.z
	velocity.x = forward.x * speed
	velocity.z = forward.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
	if is_on_wall():
		speed = get_real_velocity().dot(forward)
