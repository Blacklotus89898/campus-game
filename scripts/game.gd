class_name Game
extends Node3D

const ENTER_RANGE := 3.0
const MAX_EXIT_SPEED := 1.0
const SPAWN := Vector3(0, 0.1, 29)
# x, z on the main street; cars face +X.
const CAR_SPOTS: Array[Vector2] = [Vector2(6, 19), Vector2(-14, 19), Vector2(26, 19)]

var world := World.new()
var player := Player.new()
var cars: Array[Car] = []
var car: Car # the first car
var local_car: Car
var camera := FollowCamera.new()
var prompt := Label.new()
var roster := Label.new()
var toast := Label.new()
var toast_left := 0.0
var net := NetSession.new()
var local_color := 0 # palette index
var remotes: Dictionary = {} # peer id -> Player

func _ready() -> void:
	add_child(world)
	world.build()
	player.color = Palette.COLORS[Palette.clamp_index(local_color)]
	player.position = SPAWN
	add_child(player)
	for i in CAR_SPOTS.size():
		var spot := CAR_SPOTS[i]
		var c := Car.new()
		c.base_color = Palette.COLORS[i]
		c.position = Vector3(spot.x, 0.1, spot.y)
		c.rotation.y = -PI / 2
		add_child(c)
		cars.append(c)
	car = cars[0]
	net.name = "Net"
	net.game = self
	add_child(net)
	camera.target = player
	add_child(camera)
	camera.yaw = 0.0
	camera.snap()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_add_light_and_hud()

func _add_light_and_hud() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.6, 0.75, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.45, 0.5)
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var hud := CanvasLayer.new()
	var label := Label.new()
	label.text = "WASD move / drive    Shift run / drift    E enter / exit car (stop first)    Space brake    Mouse look    Wheel zoom    Esc free mouse    F10 leave"
	label.position = Vector2(12, 8)
	hud.add_child(label)
	var credit := Label.new()
	credit.text = "Map data (c) OpenStreetMap contributors"
	credit.position = Vector2(12, 30)
	hud.add_child(credit)
	prompt.text = "Press E to drive"
	prompt.add_theme_font_size_override("font_size", 28)
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 80)
	prompt.visible = false
	hud.add_child(prompt)
	toast.add_theme_font_size_override("font_size", 26)
	toast.add_theme_color_override("font_color", Color(1, 0.9, 0.4))
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 60)
	hud.add_child(toast)
	roster.position = Vector2(12, 52)
	hud.add_child(roster)
	add_child(hud)

func notify(text: String) -> void:
	toast.text = text
	toast_left = 5.0

func _physics_process(delta: float) -> void:
	toast_left = maxf(toast_left - delta, 0.0)
	toast.visible = toast_left > 0.0
	player.view_yaw = camera.yaw
	prompt.visible = _nearest_free_car() >= 0 and local_car == null
	roster.text = net.status() + ("
" + ", ".join(net.names.values()) if not net.names.is_empty() else "")
	if Input.is_action_just_pressed("interact"):
		interact()

func interact() -> void:
	if local_car != null:
		_exit_car()
		return
	var idx := _nearest_free_car()
	if idx >= 0:
		net.request_enter(idx)

func _nearest_free_car() -> int:
	var best := -1
	var best_distance := ENTER_RANGE
	for i in cars.size():
		var distance := player.global_position.distance_to(cars[i].global_position)
		if cars[i].driver == 0 and distance <= best_distance:
			best = i
			best_distance = distance
	return best

# Called when the host has given this player a car.
func begin_driving(c: Car) -> void:
	if local_car != null:
		return
	local_car = c
	c.driven = true
	c.puppet = false
	player.active = false
	player.visible = false
	player.collider.disabled = true
	player.velocity = Vector3.ZERO
	camera.target = c

func _end_driving() -> void:
	var c := local_car
	c.driven = false
	local_car = null
	player.active = true
	player.visible = true
	player.collider.disabled = false
	player.velocity = Vector3.ZERO
	camera.target = player
	net.request_exit(cars.find(c))

func _exit_car() -> void:
	if absf(local_car.speed) > MAX_EXIT_SPEED:
		return
	var basis := local_car.global_transform.basis
	for offset: Vector3 in [-basis.x * 2.0, basis.x * 2.0, basis.z * 3.2, -basis.z * 3.2]:
		var spot := local_car.global_position + offset
		if _is_free(spot):
			player.global_position = spot
			_end_driving()
			return

func _is_free(spot: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = player.collider.shape
	# Lifted slightly so the ground does not count as a hit.
	query.transform = Transform3D(Basis(), spot + Vector3.UP * (Player.HEIGHT / 2 + 0.1))
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()

# [position, yaw, car index or -1, car speed] of this peer.
func local_state() -> Array:
	if local_car != null:
		return [local_car.global_position, local_car.rotation.y, cars.find(local_car), local_car.speed]
	return [player.global_position, player.rotation.y, -1, 0.0]

func add_remote(id: int, display_name: String, color_index := -1) -> void:
	if id == multiplayer.get_unique_id() or remotes.has(id):
		return
	var p := Player.new()
	p.color = Palette.COLORS[color_index] if color_index >= 0 else Color.from_hsv(fposmod(id * 0.618, 1.0), 0.7, 0.9)
	p.display_name = display_name
	p.puppet = true
	p.active = false
	p.position = SPAWN
	add_child(p)
	remotes[id] = p
	notify("%s joined" % display_name)

func remove_remote(id: int) -> void:
	if remotes.has(id):
		notify("%s left" % remotes[id].display_name)
		remotes[id].queue_free()
		remotes.erase(id)

func apply_state(id: int, pos: Vector3, yaw: float, car_idx: int, speed: float) -> void:
	var r: Player = remotes.get(id)
	if r == null:
		return
	if car_idx >= 0 and car_idx < cars.size():
		var c := cars[car_idx]
		c.net_pos = pos
		c.net_yaw = yaw
		c.net_speed = speed
		r.visible = false
		r.collider.set_deferred("disabled", true)
		r.net_pos = pos
	else:
		r.visible = true
		r.collider.set_deferred("disabled", false)
		r.net_pos = pos
		r.net_yaw = yaw
