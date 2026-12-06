class_name Player
extends CharacterBody3D

const WALK := 7.0
const RUN := 13.0
const GRAVITY := 20.0
const HEIGHT := 1.8
const JUMP := 5.5 # a small hop, about 0.75 m

signal jumped
var active := true
var puppet := false
var net_pos := Vector3.ZERO
var net_yaw := 0.0
var smoother := NetSmoother.new()
var _snap := false # a teleport arrived: jump there on the next physics step (moving the body outside a physics step does not reach the physics server)
var color := Color(0.85, 0.15, 0.15)
var display_name := ""
var view_yaw := 0.0
var collider := CollisionShape3D.new()
var slow_left := 0.0
var frozen := false # warm-up: no moving or shooting
var stun_left := 0.0
var knock := Vector3.ZERO # extra planar velocity from a car hit, fades
var own_color := Color(0.85, 0.15, 0.15)
var body_material := StandardMaterial3D.new()

static func planar_velocity(input: Vector2, running: bool, yaw := 0.0) -> Vector3:
	var dir := input.limit_length(1.0)
	return Vector3(dir.x, 0, dir.y).rotated(Vector3.UP, yaw) * (RUN if running else WALK)

# The node origin is at the feet.
func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = HEIGHT
	collider.shape = shape
	collider.position.y = HEIGHT / 2
	add_child(collider)
	floor_snap_length = 0.5
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.4
	mesh.height = HEIGHT
	own_color = color
	body_material.albedo_color = color
	mesh.material = body_material
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.position.y = HEIGHT / 2
	add_child(body)
	var visor := World.make_mesh(Vector3(0.5, 0.2, 0.3), Color(0.1, 0.1, 0.12))
	visor.position = Vector3(0, HEIGHT * 0.8, -0.4)
	add_child(visor)
	if display_name != "":
		var tag := Label3D.new()
		tag.text = display_name
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.pixel_size = 0.006
		tag.position.y = HEIGHT + 0.5
		add_child(tag)
	net_pos = position

func _physics_process(delta: float) -> void:
	if puppet:
		tick(delta)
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
	elif active:
		if Chat.typing:
			step(Vector2.ZERO, false, delta)
		else:
			step(Input.get_vector("left", "right", "forward", "back"), Input.is_action_pressed("run"), delta, Input.is_action_just_pressed("jump"))

# A position from the network: remembered, and drawn smoothly a moment later.
func push_net(pos: Vector3, yaw: float) -> void:
	net_pos = pos
	net_yaw = yaw
	if smoother.push(NetSession.now(), pos, yaw):
		_snap = true

func can_shoot() -> bool:
	return slow_left <= 0.0 and stun_left <= 0.0 and not frozen

var aiming := false # moves slower while aiming

func speed_factor() -> float:
	return (1.0 if slow_left <= 0.0 else Paint.SLOW_FACTOR) * (AIM_SPEED if aiming else 1.0)

const AIM_SPEED := 0.6

# Hit by a paint marker of this colour.
func hit_by(shooter_color: Color) -> void:
	slow_left = Paint.SLOW_TIME
	body_material.albedo_color = shooter_color

# Hit by a car: knocked along `impulse`; a hard hit also stuns.
func rammed(driver_color: Color, impulse: Vector3, hard: bool) -> void:
	knock = Vector3(impulse.x, 0.0, impulse.z)
	if hard:
		stun_left = Paint.RAM_STUN
		body_material.albedo_color = driver_color

func tick(delta: float) -> void:
	var was_hit := slow_left > 0.0 or stun_left > 0.0
	slow_left = maxf(slow_left - delta, 0.0)
	stun_left = maxf(stun_left - delta, 0.0)
	knock = knock.move_toward(Vector3.ZERO, 6.0 * delta)
	if was_hit and slow_left == 0.0 and stun_left == 0.0:
		body_material.albedo_color = own_color

func step(input: Vector2, running: bool, delta: float, jump := false) -> void:
	tick(delta)
	if frozen:
		input = Vector2.ZERO
		jump = false
	var planar := planar_velocity(Vector2.ZERO if stun_left > 0.0 else input, running, view_yaw) * speed_factor()
	if planar.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-planar.x, -planar.z), 0.3)
	velocity.x = planar.x + knock.x
	velocity.z = planar.z + knock.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	if jump and is_on_floor() and stun_left <= 0.0:
		velocity.y = JUMP
		jumped.emit()
	move_and_slide()
