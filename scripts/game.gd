class_name Game
extends Node3D

const ENTER_RANGE := 3.0
const MAX_EXIT_SPEED := 1.0

var world := World.new()
var player := Player.new()
var car := Car.new()
var camera := FollowCamera.new()
var prompt := Label.new()

func _ready() -> void:
	add_child(world)
	world.build()
	player.position = Vector3(0, 0.1, 29)
	add_child(player)
	car.position = Vector3(6, 0.1, 19)
	car.rotation.y = -PI / 2
	add_child(car)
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
	label.text = "WASD move / drive    Shift run    E enter / exit car (stop first)    Space brake    Mouse look    Wheel zoom    Esc free mouse"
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
	add_child(hud)

func _physics_process(_delta: float) -> void:
	player.view_yaw = camera.yaw
	prompt.visible = _can_enter()
	if Input.is_action_just_pressed("interact"):
		interact()

func interact() -> void:
	if car.driven:
		_exit_car()
	elif _can_enter():
		_set_driving(true)

func _can_enter() -> bool:
	return not car.driven and player.global_position.distance_to(car.global_position) <= ENTER_RANGE

func _set_driving(driving: bool) -> void:
	car.driven = driving
	player.active = not driving
	player.visible = not driving
	player.collider.disabled = driving
	player.velocity = Vector3.ZERO
	camera.target = car if driving else player

func _exit_car() -> void:
	if absf(car.speed) > MAX_EXIT_SPEED:
		return
	var basis := car.global_transform.basis
	for offset: Vector3 in [-basis.x * 2.0, basis.x * 2.0, basis.z * 3.2, -basis.z * 3.2]:
		var spot := car.global_position + offset
		if _is_free(spot):
			player.global_position = spot
			_set_driving(false)
			return

func _is_free(spot: Vector3) -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = player.collider.shape
	# Lifted slightly so the ground does not count as a hit.
	query.transform = Transform3D(Basis(), spot + Vector3.UP * (Player.HEIGHT / 2 + 0.1))
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
