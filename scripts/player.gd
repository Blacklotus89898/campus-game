class_name Player
extends CharacterBody3D

const WALK := 7.0
const RUN := 13.0
const GRAVITY := 20.0
const HEIGHT := 1.8
const JUMP := 6.8 # about 1.15 m up
const FALL_GRAVITY := 30.0 # coming down is quicker than going up: snappier jumps
const JUMP_CUT := 2.5 # let go of jump early: upward speed drops to this (a short hop)
const COYOTE := 0.12 # s after walking off an edge when a jump still works
const JUMP_BUFFER := 0.12 # s a jump pressed just before landing is kept
const AIR_ACCEL := 22.0 # m/s² of steering in the air (on the ground it is instant)
# Climbing: jump at (or run into, in the air) a ledge up to MANTLE_MAX above your feet to pull up onto it.
const MANTLE_MAX := 2.0 # crates, hedges, low walls: yes. Strike walls (2.5 m) and buildings: no
const MANTLE_MIN := 0.45
const MANTLE_TIME := 0.32
const CROUCH_HEIGHT := 1.1
const CROUCH_SPEED := 0.55 # times walking speed
const DASH_FAR := 7.0 # metres along the ground
const DASH_TIME := 0.3
const DASH_UP := 4.0 # metres up when jump is held (and half as far along)
const DASH_WAIT := 2.0 # seconds before the next one
const NO_DASH := 0
const DASH := 1
const DASH_HIGH := 2
const HEAD_LINE := 0.78 # the top 22 % of the body counts as the head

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
var crouching := false
var figure: Figure # the visible person (boxes, animated); the collider stays a capsule
var height := HEIGHT # current body height (crouching shrinks it)
var slow_left := 0.0
var frozen := false # warm-up: no moving or shooting
var stun_left := 0.0
var knock := Vector3.ZERO # extra planar velocity from a car hit, fades
var own_color := Color(0.85, 0.15, 0.15)
var body_material := StandardMaterial3D.new()
var _coyote := 0.0
var _ground_y := 0.0 # height of the last floor stood on: the climb limit counts from here
var _buffer := 0.0
var mantle_left := 0.0 # > 0 while pulling up onto a ledge
var dash_left := 0.0 # > 0 while dashing
var dash_wait := 0.0 # until the next dash may start
var _dash_vel := Vector2.ZERO
signal dashed
var _mantle_from := Vector3.ZERO
var _mantle_to := Vector3.ZERO
signal mantled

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
	own_color = color
	body_material.albedo_color = color
	figure = Figure.new(body_material)
	figure.name = "Figure"
	add_child(figure)
	if display_name != "":
		var tag := Label3D.new()
		tag.text = display_name
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.pixel_size = 0.006
		tag.name = "Tag"
		tag.position.y = HEIGHT + 0.5
		add_child(tag)
	net_pos = position

var _last_y := 0.0

func _process(delta: float) -> void:
	if figure == null or not is_inside_tree():
		return
	var y := global_position.y
	var grounded := is_on_floor() if not puppet else absf(y - _last_y) < 2.0 * delta # puppets: barely moving up or down
	_last_y = y
	figure.animate(delta, global_position, grounded)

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
			var dash_kind := NO_DASH
			if Input.is_action_just_pressed("dash"):
				dash_kind = DASH_HIGH if Input.is_action_pressed("jump") else DASH
			step(Input.get_vector("left", "right", "forward", "back"), Input.is_action_pressed("run"), delta, Input.is_action_just_pressed("jump"), Input.is_action_pressed("jump"), Input.is_action_pressed("crouch"), dash_kind)

# A position from the network: remembered, and drawn smoothly a moment later.
func push_net(pos: Vector3, yaw: float) -> void:
	net_pos = pos
	net_yaw = yaw
	if smoother.push(NetSession.now(), pos, yaw):
		_snap = true

# Height above the feet where the head starts.
func head_line() -> float:
	return height * HEAD_LINE

# Crouch (or stand up: only if there is room above).
var size := 1.0 # zombies come in sizes: collider and figure scale together
const FIT_SIZE := 1.3 # the biggest that fits a door (Interior.DOOR_HIGH) and an indoor flight (FLIGHT_WIDTH)
var stooped := false # a big one by a door or indoors shrinks to FIT_SIZE (Game._tick_figures)

func set_size(k: float) -> void:
	if is_equal_approx(k, size):
		return
	size = k
	_apply_size()

func set_stoop(on: bool) -> void:
	if on == stooped:
		return
	stooped = on
	_apply_size()

func _apply_size() -> void:
	var k := minf(size, FIT_SIZE) if stooped else size
	height = HEIGHT * k
	var shape := collider.shape as CapsuleShape3D
	shape.radius = 0.4 * k
	shape.height = height
	collider.position.y = height / 2
	if figure != null:
		figure.scale = Vector3.ONE * k
	var tag := get_node_or_null("Tag") as Label3D
	if tag != null:
		tag.position.y = height + 0.5

func set_crouch(on: bool) -> void:
	if on == crouching:
		return
	if not on and not _room_to_stand():
		return
	crouching = on
	height = CROUCH_HEIGHT if on else HEIGHT
	(collider.shape as CapsuleShape3D).height = height
	collider.position.y = height / 2
	figure.crouch = on

func _room_to_stand() -> bool:
	if not is_inside_tree():
		return true
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * (CROUCH_HEIGHT - 0.1), global_position + Vector3.UP * (HEIGHT + 0.05))
	query.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func can_shoot() -> bool:
	return slow_left <= 0.0 and stun_left <= 0.0 and not frozen

var aiming := false # moves slower while aiming

func speed_factor() -> float:
	return (1.0 if slow_left <= 0.0 else Paint.SLOW_FACTOR) * (AIM_SPEED if aiming else 1.0) * (CROUCH_SPEED if crouching else 1.0)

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

# Thrown by a spell: along the ground (fades like a car hit) and up.
# No slow: a thrown player can cast again at once.
func pop(impulse: Vector3, color: Color) -> void:
	body_material.albedo_color = color
	knock = Vector3(impulse.x, 0.0, impulse.z)
	if not puppet:
		velocity.y = maxf(velocity.y, impulse.y)

func tick(delta: float) -> void:
	var was_hit := slow_left > 0.0 or stun_left > 0.0
	slow_left = maxf(slow_left - delta, 0.0)
	stun_left = maxf(stun_left - delta, 0.0)
	knock = knock.move_toward(Vector3.ZERO, 6.0 * delta)
	if was_hit and slow_left == 0.0 and stun_left == 0.0:
		body_material.albedo_color = own_color

# jump: pressed this step. jump_held: still held (let go early for a short hop).
func step(input: Vector2, running: bool, delta: float, jump := false, jump_held := true, crouch := false, dash := NO_DASH) -> void:
	tick(delta)
	if not puppet:
		set_crouch(crouch)
	if mantle_left > 0.0:
		_mantle_step(delta)
		return
	dash_wait = maxf(dash_wait - delta, 0.0)
	if dash != NO_DASH:
		try_dash(input, dash == DASH_HIGH)
	if dash_left > 0.0:
		dash_left -= delta
		velocity.x = _dash_vel.x
		velocity.z = _dash_vel.y
		velocity.y -= (FALL_GRAVITY if velocity.y < 0.0 else GRAVITY) * delta
		move_and_slide()
		return
	if frozen:
		input = Vector2.ZERO
		jump = false
	if crouching:
		running = false
		jump = false
	var planar := planar_velocity(Vector2.ZERO if stun_left > 0.0 else input, running, view_yaw) * speed_factor()
	if planar.length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(-planar.x, -planar.z), 0.3)
	var grounded := is_on_floor()
	_coyote = COYOTE if grounded else maxf(_coyote - delta, 0.0)
	if grounded:
		_ground_y = global_position.y
	_buffer = JUMP_BUFFER if jump else maxf(_buffer - delta, 0.0)
	var want := Vector2(planar.x + knock.x, planar.z + knock.z)
	if grounded:
		velocity.x = want.x
		velocity.z = want.y
	else: # keep your momentum in the air, steer a little
		var now := Vector2(velocity.x, velocity.z).move_toward(want, AIR_ACCEL * delta)
		velocity.x = now.x
		velocity.z = now.y
	if grounded and velocity.y <= 0.0:
		velocity.y = 0.0
	else:
		velocity.y -= (FALL_GRAVITY if velocity.y < 0.0 else GRAVITY) * delta
		if not jump_held and velocity.y > JUMP_CUT:
			velocity.y = JUMP_CUT
	var pushing := input.length() > 0.3 and stun_left <= 0.0 and not frozen
	# A ledge in front: jump (or keep pushing in the air) to climb it.
	if pushing and (_buffer > 0.0 or (not grounded and jump_held)) and try_mantle(Vector2(planar.x, planar.z).normalized()):
		_buffer = 0.0
		return
	if _buffer > 0.0 and _coyote > 0.0 and stun_left <= 0.0 and not frozen:
		velocity.y = JUMP
		_buffer = 0.0
		_coyote = 0.0
		jumped.emit()
	move_and_slide()

# A quick burst along the stick (or straight ahead), upward if `high`. Once every DASH_WAIT, in the air too.
func try_dash(input: Vector2, high: bool) -> bool:
	if dash_wait > 0.0 or crouching or frozen or stun_left > 0.0 or mantle_left > 0.0:
		return false
	var dir := Vector2(input.x, input.y).limit_length(1.0)
	if dir.length() < 0.2:
		dir = Vector2(0, -1)
	var world := Vector3(dir.x, 0, dir.y).rotated(Vector3.UP, view_yaw)
	var flat := Vector2(world.x, world.z).normalized()
	var far := DASH_FAR * (0.5 if high else 1.0)
	_dash_vel = flat * far / DASH_TIME
	dash_left = DASH_TIME
	dash_wait = DASH_WAIT
	velocity.y = sqrt(2.0 * GRAVITY * DASH_UP) if high else maxf(velocity.y, 0.0)
	_buffer = 0.0
	dashed.emit()
	return true

# Is there a ledge we can pull up onto, straight ahead? If so, start climbing.
func try_mantle(dir: Vector2) -> bool:
	if dir.length() < 0.5 or not is_inside_tree():
		return false
	var space := get_world_3d().direct_space_state
	var feet := global_position
	var ahead := Vector3(dir.x, 0.0, dir.y)
	var me: Array[RID] = [get_rid()]
	# Something blocks us at knee height...
	var front := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * (MANTLE_MIN + 0.05), feet + Vector3.UP * (MANTLE_MIN + 0.05) + ahead * 0.9)
	front.exclude = me
	var wall := space.intersect_ray(front)
	if wall.is_empty() or absf(wall.normal.y) > 0.5:
		return false
	# ...and it has a flat top within reach.
	var over := Vector3(wall.position.x, feet.y, wall.position.z) + ahead * 0.2 # inside even a thin wall
	var down := PhysicsRayQueryParameters3D.create(over + Vector3.UP * (MANTLE_MAX + 0.4), over + Vector3.UP * (MANTLE_MIN - 0.1))
	down.exclude = me
	var top := space.intersect_ray(down)
	if top.is_empty() or top.normal.y < 0.7:
		return false
	var rise: float = top.position.y - minf(_ground_y, feet.y)
	if top.position.y - feet.y < 0.1 or rise > MANTLE_MAX:
		return false
	# Room to stand up there?
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = HEIGHT - 0.1
	var fit := PhysicsShapeQueryParameters3D.new()
	fit.shape = shape
	fit.transform = Transform3D(Basis(), top.position + Vector3.UP * (HEIGHT / 2.0 + 0.08))
	fit.exclude = me
	if not space.intersect_shape(fit, 1).is_empty():
		return false
	_mantle_from = feet
	_mantle_to = top.position + Vector3.UP * 0.05
	mantle_left = MANTLE_TIME
	velocity = Vector3.ZERO
	mantled.emit()
	return true

# Up first, then forward onto the ledge.
func _mantle_step(delta: float) -> void:
	mantle_left = maxf(mantle_left - delta, 0.0)
	var k := 1.0 - mantle_left / MANTLE_TIME
	var up := minf(k / 0.6, 1.0)
	var fwd := clampf((k - 0.5) / 0.5, 0.0, 1.0)
	var pos := _mantle_from
	pos.y = lerpf(_mantle_from.y, _mantle_to.y, up)
	pos.x = lerpf(_mantle_from.x, _mantle_to.x, fwd)
	pos.z = lerpf(_mantle_from.z, _mantle_to.z, fwd)
	global_position = pos
	if mantle_left == 0.0:
		velocity = Vector3.ZERO
