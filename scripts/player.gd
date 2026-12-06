class_name Player
extends CharacterBody3D

const WALK := 5.0
const RUN := 9.0
const GRAVITY := 20.0
const HEIGHT := 1.8

var active := true
var view_yaw := 0.0
var collider := CollisionShape3D.new()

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
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.85, 0.15, 0.15)
	mesh.material = material
	var body := MeshInstance3D.new()
	body.mesh = mesh
	body.position.y = HEIGHT / 2
	add_child(body)

func _physics_process(delta: float) -> void:
	if active:
		step(Input.get_vector("left", "right", "forward", "back"), Input.is_action_pressed("run"), delta)

func step(input: Vector2, running: bool, delta: float) -> void:
	var planar := planar_velocity(input, running, view_yaw)
	velocity.x = planar.x
	velocity.z = planar.z
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()
