class_name World
extends Node3D

const BRICK := Color(0.6, 0.35, 0.28)
const STONE := Color(0.62, 0.62, 0.6)

# 120 x 120 m block. The field is in the middle, the road loops around it.
const BLOCKS: Array = [
	{"name": "Ground", "pos": Vector3(0, -0.5, 0), "size": Vector3(120, 1, 120), "color": Color(0.35, 0.55, 0.3)},
	{"name": "GateLeft", "pos": Vector3(-5, 2, 24), "size": Vector3(2, 4, 2), "color": STONE},
	{"name": "GateRight", "pos": Vector3(5, 2, 24), "size": Vector3(2, 4, 2), "color": STONE},
	{"name": "ArtsHall", "pos": Vector3(0, 5, -25), "size": Vector3(28, 10, 10), "color": STONE},
	{"name": "WestHall", "pos": Vector3(-25, 4, -5), "size": Vector3(10, 8, 18), "color": BRICK},
	{"name": "EastHall", "pos": Vector3(25, 4, -5), "size": Vector3(10, 8, 18), "color": BRICK},
	{"name": "Library", "pos": Vector3(52, 6, 0), "size": Vector3(8, 12, 30), "color": BRICK},
	{"name": "BoundaryNorth", "pos": Vector3(0, 1, -60), "size": Vector3(120, 2, 1), "color": STONE},
	{"name": "BoundarySouth", "pos": Vector3(0, 1, 60), "size": Vector3(120, 2, 1), "color": STONE},
	{"name": "BoundaryWest", "pos": Vector3(-60, 1, 0), "size": Vector3(1, 2, 120), "color": STONE},
	{"name": "BoundaryEast", "pos": Vector3(60, 1, 0), "size": Vector3(1, 2, 120), "color": STONE},
]

# Road centre lines are 40 m from the middle, 8 m wide. Visual only.
const ROADS: Array = [
	[Vector3(0, 0.01, -40), Vector3(88, 0.02, 8)],
	[Vector3(0, 0.01, 40), Vector3(88, 0.02, 8)],
	[Vector3(-40, 0.01, 0), Vector3(8, 0.02, 72)],
	[Vector3(40, 0.01, 0), Vector3(8, 0.02, 72)],
]

static func make_mesh(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance

static func make_collider(size: Vector3) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	return collider

static func make_block(block_name: String, pos: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = block_name
	body.position = pos
	body.add_child(make_collider(size))
	body.add_child(make_mesh(size, color))
	return body

func build() -> void:
	for b in BLOCKS:
		add_child(make_block(b.name, b.pos, b.size, b.color))
	for r in ROADS:
		var road := make_mesh(r[1], Color(0.18, 0.18, 0.2))
		road.position = r[0]
		add_child(road)
