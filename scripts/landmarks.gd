class_name Landmarks
extends RefCounted

const STONE := Color(0.72, 0.7, 0.65)
const DARK := Color(0.2, 0.22, 0.25)
const COPPER := Color(0.35, 0.58, 0.5)

static func gates(at: Vector2) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Gates"
	var y := World.height(at.x, at.y)
	body.position = Vector3(at.x, y, at.y)
	for side in [-1.0, 1.0]:
		_solid(body, Vector3(side * 5.0, 3.5, 0), Vector3(1.8, 7, 1.8), STONE)
		_solid(body, Vector3(side * 10.0, 2.5, 0), Vector3(1.4, 5, 1.4), STONE)
		_solid(body, Vector3(side * 7.5, 0.5, 0), Vector3(3.6, 1, 0.5), STONE)
		_look(body, Vector3(side * 5.0, 7.4, 0), Vector3(2.4, 0.8, 2.4), STONE)
		_look(body, Vector3(side * 5.0, 8.4, 0), Vector3(0.8, 1.2, 0.8), DARK)
	return body

# Columns, entablature and a triangular pediment against the front (+Z) wall.
static func portico(body: Node3D, front: Vector3, width: float, column_height: float, columns: int) -> void:
	for i in columns:
		var column := CylinderMesh.new()
		column.top_radius = 0.6
		column.bottom_radius = 0.75
		column.height = column_height
		var x := -width / 2 + width * i / (columns - 1)
		_add(body, column, front + Vector3(x, column_height / 2, 3.0), STONE)
	_look(body, front + Vector3(0, column_height + 0.6, 1.7), Vector3(width + 2, 1.2, 3.8), STONE)
	var pediment := PrismMesh.new()
	pediment.size = Vector3(width + 2, 3.5, 3.8)
	_add(body, pediment, front + Vector3(0, column_height + 2.95, 1.7), STONE)
	_look(body, front + Vector3(0, 0.25, 2.5), Vector3(width + 4, 0.5, 6), STONE)

static func cupola(body: Node3D, base: Vector3) -> void:
	var drum := CylinderMesh.new()
	drum.top_radius = 3.0
	drum.bottom_radius = 3.0
	drum.height = 5.0
	_add(body, drum, base + Vector3(0, 2.5, 0), STONE)
	var dome := SphereMesh.new()
	dome.radius = 3.3
	dome.height = 3.3
	dome.is_hemisphere = true
	_add(body, dome, base + Vector3(0, 5, 0), COPPER)
	_look(body, base + Vector3(0, 9.5, 0), Vector3(0.3, 2.5, 0.3), DARK)

static func _look(body: Node3D, pos: Vector3, size: Vector3, color: Color) -> void:
	var mesh := World.make_mesh(size, color)
	mesh.position = pos
	body.add_child(mesh)

static func _solid(body: Node3D, pos: Vector3, size: Vector3, color: Color) -> void:
	_look(body, pos, size, color)
	var collider := World.make_collider(size)
	collider.position = pos
	body.add_child(collider)

static func _add(body: Node3D, mesh: PrimitiveMesh, pos: Vector3, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = pos
	body.add_child(instance)
