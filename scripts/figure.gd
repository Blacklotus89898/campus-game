class_name Figure
extends Node3D
## A low-poly person made of boxes, animated in code: legs and arms swing with speed, legs tuck in the air,
## crouching bends the knees, the right arm holds the weapon out and kicks when it fires.
## The origin is at the feet; it faces -Z like the Player.

const SKIN := Color(0.93, 0.76, 0.6)
const PANTS := Color(0.2, 0.22, 0.3)
const DARK := Color(0.1, 0.1, 0.12)
const NONE := -1 # set_item: nothing in hand
const STRIDE := 0.55 # radians of leg swing at a run
const STEP_RATE := 1.6 # swings per metre

var shirt: StandardMaterial3D # shared with the Player: hits and team colours tint it
var hips := Node3D.new()
var torso := Node3D.new()
var head := Node3D.new()
var legs: Array[Node3D] = [] # thigh pivots (hips)
var knees: Array[Node3D] = [] # shin pivots
var arms: Array[Node3D] = []
var hand := Node3D.new() # the held item hangs here, at the end of the right arm
var item := NONE
var crouch := false
var _phase := 0.0
var _swing := 0.0 # 0 standing .. 1 running
var _kick := 0.0
var _air := 0.0
var _last := Vector3.INF

func _init(material: StandardMaterial3D) -> void:
	shirt = material

func _ready() -> void:
	hips.position.y = 0.9
	add_child(hips)
	for side in [-1.0, 1.0]:
		var leg := Node3D.new() # pivot at the hip
		leg.position = Vector3(0.14 * side, 0.0, 0.0)
		hips.add_child(leg)
		_box(leg, Vector3(0.2, 0.45, 0.22), Vector3(0, -0.225, 0), PANTS)
		var knee := Node3D.new()
		knee.position.y = -0.45
		leg.add_child(knee)
		_box(knee, Vector3(0.18, 0.41, 0.2), Vector3(0, -0.205, 0), PANTS)
		_box(knee, Vector3(0.22, 0.1, 0.32), Vector3(0, -0.41, -0.05), DARK) # shoe
		legs.append(leg)
		knees.append(knee)
	torso.position.y = 0.0
	hips.add_child(torso)
	_box(torso, Vector3(0.5, 0.62, 0.28), Vector3(0, 0.33, 0), Color.WHITE, shirt)
	head.position.y = 0.62
	torso.add_child(head)
	_box(head, Vector3(0.3, 0.32, 0.3), Vector3(0, 0.16, 0), SKIN)
	var visor := _box(head, Vector3(0.32, 0.1, 0.06), Vector3(0, 0.2, -0.16), DARK)
	visor.name = "Visor"
	for side in [-1.0, 1.0]:
		var arm := Node3D.new() # pivot at the shoulder
		arm.position = Vector3(0.32 * side, 0.58, 0)
		torso.add_child(arm)
		_box(arm, Vector3(0.14, 0.6, 0.14), Vector3(0, -0.3, 0), Color.WHITE, shirt)
		_box(arm, Vector3(0.12, 0.1, 0.12), Vector3(0, -0.64, 0), SKIN)
		arms.append(arm)
	hand.position = Vector3(0, -0.64, 0)
	arms[1].add_child(hand)

func _box(parent: Node3D, size: Vector3, at: Vector3, color: Color, material: StandardMaterial3D = null) -> MeshInstance3D:
	var mesh := World.make_mesh(size, color)
	if material != null:
		(mesh.mesh as BoxMesh).material = material
	mesh.position = at
	parent.add_child(mesh)
	return mesh

# What is in the right hand: a Weapon id, Weapon.STAFF, or NONE.
func set_item(kind: int) -> void:
	if kind == item:
		return
	item = kind
	for c in hand.get_children():
		c.queue_free()
	if kind == NONE:
		return
	var long := 0.9 if kind == Weapon.STAFF else (0.75 if kind == Weapon.SNIPER else (0.3 if kind == Weapon.PISTOL else 0.55))
	# Items lie along the arm (its -Y), which points forward while held out.
	if kind == Weapon.STAFF:
		_box(hand, Vector3(0.06, long, 0.06), Vector3(0, -long / 2.0 + 0.15, 0), Color(0.45, 0.3, 0.15))
		var orb := _box(hand, Vector3(0.14, 0.14, 0.14), Vector3(0, -long + 0.12, 0), Magic.BOLT_COLOR)
		var glow := StandardMaterial3D.new()
		glow.albedo_color = Magic.BOLT_COLOR
		glow.emission_enabled = true
		glow.emission = Magic.BOLT_COLOR
		(orb.mesh as BoxMesh).material = glow
	else:
		_box(hand, Vector3(0.08, long, 0.12), Vector3(0, -long / 2.0, -0.02), DARK)

var hat := 0
var _hat_node: Node3D

# A Progress.HATS index, on the head.
func set_hat(index: int) -> void:
	index = clampi(index, 0, Progress.HATS.size() - 1)
	if index == hat and (_hat_node != null or index == 0):
		return
	hat = index
	if _hat_node != null:
		_hat_node.queue_free()
		_hat_node = null
	if index == 0:
		return
	_hat_node = Node3D.new()
	_hat_node.position.y = 0.32
	head.add_child(_hat_node)
	match String(Progress.HATS[index].name):
		"Cap":
			_box(_hat_node, Vector3(0.32, 0.1, 0.32), Vector3(0, 0.05, 0), Color(0.15, 0.35, 0.8))
			_box(_hat_node, Vector3(0.3, 0.03, 0.18), Vector3(0, 0.01, -0.22), Color(0.15, 0.35, 0.8))
		"Beanie":
			_box(_hat_node, Vector3(0.33, 0.16, 0.33), Vector3(0, 0.06, 0), Color(0.75, 0.15, 0.2))
			_box(_hat_node, Vector3(0.1, 0.08, 0.1), Vector3(0, 0.18, 0), Color.WHITE)
		"Grad cap":
			_box(_hat_node, Vector3(0.3, 0.1, 0.3), Vector3(0, 0.04, 0), Color(0.08, 0.08, 0.1))
			_box(_hat_node, Vector3(0.5, 0.03, 0.5), Vector3(0, 0.1, 0), Color(0.08, 0.08, 0.1))
			_box(_hat_node, Vector3(0.03, 0.18, 0.03), Vector3(0.22, 0.02, 0.22), Color(0.95, 0.8, 0.2)) # tassel
		"Top hat":
			_box(_hat_node, Vector3(0.44, 0.03, 0.44), Vector3(0, 0.01, 0), Color(0.06, 0.06, 0.06))
			_box(_hat_node, Vector3(0.28, 0.32, 0.28), Vector3(0, 0.17, 0), Color(0.06, 0.06, 0.06))
		"Crown":
			_box(_hat_node, Vector3(0.32, 0.1, 0.32), Vector3(0, 0.05, 0), Color(0.95, 0.78, 0.15))
			for c in [Vector3(0.12, 0.13, 0.12), Vector3(-0.12, 0.13, 0.12), Vector3(0.12, 0.13, -0.12), Vector3(-0.12, 0.13, -0.12)]:
				_box(_hat_node, Vector3(0.07, 0.08, 0.07), c, Color(0.95, 0.78, 0.15))
		"Halo":
			for i in 8:
				var a := TAU * i / 8.0
				_box(_hat_node, Vector3(0.09, 0.03, 0.09), Vector3(cos(a) * 0.2, 0.2, sin(a) * 0.2), Color(1.0, 0.95, 0.55))

# The weapon fired: a short kick back.
func kick() -> void:
	_kick = 1.0

# Call every frame with the body's position; works the same for puppets (speed from how far it moved).
func animate(delta: float, at: Vector3, on_floor: bool) -> void:
	if delta <= 0.0:
		return
	var moved := Vector2.ZERO if _last == Vector3.INF else Vector2(at.x - _last.x, at.z - _last.z)
	_last = at
	var speed := minf(moved.length() / delta, 12.0)
	_swing = lerpf(_swing, clampf(speed / 7.0, 0.0, 1.0), 1.0 - exp(-10.0 * delta))
	_phase = fmod(_phase + moved.length() * STEP_RATE * TAU / 2.0, TAU)
	_air = lerpf(_air, 0.0 if on_floor else 1.0, 1.0 - exp(-12.0 * delta))
	_kick = maxf(_kick - delta * 6.0, 0.0)
	var swing := sin(_phase) * STRIDE * _swing
	var bend := 1.2 if crouch else 0.0 # thighs forward, shins back down: a squat
	hips.position.y = (0.6 if crouch else 0.9) + absf(cos(_phase)) * 0.05 * _swing
	legs[0].rotation.x = swing * (1.0 - _air) + (0.9 * _air) + bend
	legs[1].rotation.x = -swing * (1.0 - _air) + (0.4 * _air) + bend
	# A knee bends on the back swing (and in the air, and squatting).
	knees[0].rotation.x = -maxf(-swing, 0.0) * 1.2 - 1.2 * _air - bend
	knees[1].rotation.x = -maxf(swing, 0.0) * 1.2 - 0.6 * _air - bend
	torso.rotation.x = -0.15 * _swing - (0.3 if crouch else 0.0)
	arms[0].rotation.x = -swing * 0.8 + 0.4 * _air
	if item == NONE:
		arms[1].rotation.x = swing * 0.8 + 0.4 * _air
	else:
		arms[1].rotation.x = PI / 2.0 + (0.3 if crouch else 0.0) + 0.25 * _kick # held out in front
