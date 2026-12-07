class_name World
extends Node3D

const DATA_PATH := "res://data/campus.json"
const FLOOR_HEIGHT := 3.5
const WALLS: Array[Color] = [Color(0.62, 0.6, 0.56), Color(0.58, 0.36, 0.28), Color(0.68, 0.62, 0.52), Color(0.52, 0.52, 0.54)]
const LANDMARK_NAMES := {"arts": "ArtsHall", "museum": "Museum", "library_tower": "LibraryTower", "library_low": "LibraryLow"}
const LANDMARK_COLORS := {"arts": Color(0.74, 0.7, 0.62), "museum": Color(0.7, 0.68, 0.64), "library_tower": Color(0.72, 0.64, 0.5), "library_low": Color(0.66, 0.6, 0.5)}

# Approximate: metres climbed against metres walked up from the main street (-Z).
const PROFILE: Array[Vector2] = [Vector2(0, 0), Vector2(30, 0), Vector2(150, 4), Vector2(260, 13), Vector2(400, 24), Vector2(600, 42)]
const CELL := 4.0
var ramp_footprints: Array = [] # flat outlines of the roof ramps (bots path round them)
var interiors: Array = [] # Interior.plan of every building you can walk into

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

static func load_data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))

static func points(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in raw:
		out.append(Vector2(p[0], p[1]))
	return out

# Southernmost (largest z) crossing of the outline at the given x.
static func front_z(outline: PackedVector2Array, x: float) -> float:
	var best := -INF
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		if a.x != b.x and x >= minf(a.x, b.x) and x <= maxf(a.x, b.x):
			best = maxf(best, lerpf(a.y, b.y, (x - a.x) / (b.x - a.x)))
	return best

# Outline points are (x, z) with positive signed area.
static func make_building(body_name: String, outline: PackedVector2Array, tall: float, color: Color) -> StaticBody3D:
	var low := INF
	var high := -INF
	for p in outline:
		low = minf(low, height(p.x, p.y))
		high = maxf(high, height(p.x, p.y))
	var base := low - 0.5
	var top := high + tall
	var roof := Geometry2D.triangulate_polygon(outline)
	if roof.is_empty():
		push_warning(body_name + ": bad outline, using its hull")
		outline = Geometry2D.convex_hull(outline)
		outline.remove_at(outline.size() - 1)
		roof = Geometry2D.triangulate_polygon(outline)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var windows := SurfaceTool.new()
	windows.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var d := (b - a).normalized()
		var out := Vector3(d.y, 0, -d.x)
		_quad(walls, a, b, base, top, out)
		if a.distance_to(b) < 3.0:
			continue
		var shift := Vector2(out.x, out.z) * 0.06
		var y := high + 1.2
		while y + 1.6 < top:
			_quad(windows, a + d + shift, b - d + shift, y, y + 1.6, out)
			y += FLOOR_HEIGHT
	walls.set_normal(Vector3.UP)
	for index in roof:
		walls.add_vertex(Vector3(outline[index].x, top, outline[index].y))
	var body := make_surface(body_name, walls.commit(), color)
	var glass := windows.commit()
	if glass.get_surface_count() > 0:
		var instance := MeshInstance3D.new()
		instance.mesh = glass
		var material := StandardMaterial3D.new()
		material.albedo_color = Landmarks.DARK
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		instance.material_override = material
		body.add_child(instance)
	body.set_meta("top", top)
	body.set_meta("ground", high)
	return body

static func _quad(tool: SurfaceTool, a: Vector2, b: Vector2, y0: float, y1: float, normal: Vector3) -> void:
	tool.set_normal(normal)
	var p := [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]
	for i in [0, 1, 2, 0, 2, 3]:
		tool.add_vertex(p[i])

func build() -> void:
	var data := load_data()
	var b: Array = data.bounds # min x, max x, min z, max z
	add_child(make_terrain(Rect2(b[0] - 20, b[2] - 20, b[1] - b[0] + 40, b[3] - b[2] + 40)))
	_build_boundaries(b[0], b[1], b[2], b[3])
	_build_paths(data.roads)
	_build_field(points(data.field))
	var ramps := Ramps.build_all(data)
	for r in ramps:
		if r.has_meta("footprint"):
			ramp_footprints.append(r.get_meta("footprint"))
	var outlines: Array = []
	for entry in data.buildings:
		outlines.append(points(entry.pts))
	for entry in data.buildings:
		_build_building(entry, outlines, data.bounds)
	for r in ramps:
		add_child(r)
	add_child(Landmarks.gates(Vector2(data.gates[0], data.gates[1])))

func _build_building(entry: Dictionary, outlines: Array, bounds: Array) -> void:
	var kind: String = entry.kind
	var outline := points(entry.pts)
	var id := int(entry.id)
	var body_name: String = LANDMARK_NAMES.get(kind, "Building%d" % id)
	var color: Color = LANDMARK_COLORS.get(kind, WALLS[id % WALLS.size()])
	var plan := Interior.plan(entry, outlines, ramp_footprints, bounds) if Interior.enterable(kind) else {}
	var body: StaticBody3D
	if plan.is_empty():
		if Interior.enterable(kind):
			push_warning(body_name + ": could not be made enterable")
		body = make_building(body_name, outline, entry.h, color)
	else:
		interiors.append(plan)
		body = Interior.build(body_name, plan, color)
	add_child(body)
	if kind == "arts" or kind == "museum":
		var box := Rect2(outline[0], Vector2.ZERO)
		for p in outline:
			box = box.expand(p)
		var x := box.get_center().x
		var front := Vector3(x, body.get_meta("ground"), front_z(outline, x))
		var arts := kind == "arts"
		Landmarks.portico(body, front, 18.0 if arts else 12.0, 8.0, 6 if arts else 4)
		if arts:
			Landmarks.cupola(body, Vector3(x, body.get_meta("top"), front.z - 6.0))

func _build_boundaries(x0: float, x1: float, z0: float, z1: float) -> void:
	var sides := {"BoundaryNorth": [Vector2(x0, z0), Vector2(x1, z0)], "BoundarySouth": [Vector2(x0, z1), Vector2(x1, z1)],
		"BoundaryWest": [Vector2(x0, z0), Vector2(x0, z1)], "BoundaryEast": [Vector2(x1, z0), Vector2(x1, z1)]}
	for side in sides:
		var body := StaticBody3D.new()
		body.name = side
		var a: Vector2 = sides[side][0]
		var c: Vector2 = sides[side][1]
		var count := ceili(a.distance_to(c) / 8.0)
		var step := (c - a) / count
		var size := Vector3(absf(step.x) + 1.0, 4.0, absf(step.y) + 1.0)
		for i in count:
			var mid := a + step * (i + 0.5)
			var pos := Vector3(mid.x, height(mid.x, mid.y) + 1.0, mid.y)
			var collider := make_collider(size)
			collider.position = pos
			body.add_child(collider)
			var mesh := make_mesh(size, Color(0.45, 0.45, 0.43))
			mesh.position = pos
			body.add_child(mesh)
		add_child(body)

# Flat strips draped over the terrain. Visual only.
func _build_paths(roads: Array) -> void:
	var street := SurfaceTool.new()
	street.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walk := SurfaceTool.new()
	walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	for road in roads:
		var wide: float = road.w
		var tool := street if wide >= 5.0 else walk
		var lift := 0.12 if wide >= 5.0 else 0.09
		var pts := points(road.pts)
		for i in pts.size() - 1:
			var a := pts[i]
			var length := a.distance_to(pts[i + 1])
			var dir := (pts[i + 1] - a).normalized()
			var side := Vector2(-dir.y, dir.x) * wide / 2
			var pieces := ceili(length / CELL)
			for j in pieces:
				# Slight overlap closes the gaps at bends.
				var p := a + dir * (length * j / pieces - 0.3)
				var q := a + dir * (length * (j + 1) / pieces + 0.3)
				var corners := [p - side, p + side, q + side, q - side]
				tool.set_normal(Vector3.UP)
				for k in [0, 1, 2, 0, 2, 3]:
					var c: Vector2 = corners[k]
					tool.add_vertex(Vector3(c.x, height(c.x, c.y) + lift, c.y))
	_add_flat(street.commit(), Color(0.36, 0.36, 0.39))
	_add_flat(walk.commit(), Color(0.62, 0.58, 0.5))

func _build_field(outline: PackedVector2Array) -> void:
	var box := Rect2(outline[0], Vector2.ZERO)
	for p in outline:
		box = box.expand(p)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_normal(Vector3.UP)
	var x := box.position.x
	while x < box.end.x:
		var z := box.position.y
		while z < box.end.y:
			if Geometry2D.is_point_in_polygon(Vector2(x + 1, z + 1), outline):
				for c: Vector2 in [Vector2(0, 0), Vector2(2, 0), Vector2(2, 2), Vector2(0, 0), Vector2(2, 2), Vector2(0, 2)]:
					tool.add_vertex(Vector3(x + c.x, height(x + c.x, z + c.y) + 0.06, z + c.y))
			z += 2.0
		x += 2.0
	_add_flat(tool.commit(), Color(0.42, 0.65, 0.3))

func _add_flat(mesh: ArrayMesh, color: Color) -> void:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	instance.material_override = material
	add_child(instance)
