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

# Approximate: metres climbed against metres walked up from the main street (-Z).
const PROFILE: Array[Vector2] = [Vector2(0, 0), Vector2(30, 0), Vector2(150, 4), Vector2(260, 13), Vector2(400, 24), Vector2(600, 42)]
const CELL := 4.0

static func height(_x: float, z: float) -> float:
	var u := -z
	if u <= PROFILE[0].x:
		return PROFILE[0].y
	for i in range(1, PROFILE.size()):
		if u <= PROFILE[i].x:
			var a := PROFILE[i - 1]
			var b := PROFILE[i]
			return lerpf(a.y, b.y, (u - a.x) / (b.x - a.x))
	return PROFILE[-1].y

# area is in the XZ plane.
static func make_terrain(area: Rect2) -> StaticBody3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := ceili(area.size.x / CELL)
	var rows := ceili(area.size.y / CELL)
	for i in cols:
		for j in rows:
			var x0 := area.position.x + i * CELL
			var z0 := area.position.y + j * CELL
			for c: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(0, 1)]:
				var x := x0 + c.x * CELL
				var z := z0 + c.y * CELL
				var grade := (height(x, z - 1.0) - height(x, z + 1.0)) / 2.0
				tool.set_normal(Vector3(0, 1, grade).normalized())
				tool.add_vertex(Vector3(x, height(x, z), z))
	return make_surface("Terrain", tool.commit(), Color(0.35, 0.55, 0.3))

static func make_surface(body_name: String, mesh: ArrayMesh, color: Color) -> StaticBody3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	var shape := mesh.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var body := StaticBody3D.new()
	body.name = body_name
	body.add_child(instance)
	body.add_child(collider)
	return body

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
