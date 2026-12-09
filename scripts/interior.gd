class_name Interior
extends RefCounted
## Buildings you can walk into: thick walls with doors and windows, a floor every FLOOR_HEIGHT, switchback stairs
## in a core against one outer wall, outdoor stairs up to doors that sit above the ground, and some furniture.
## plan() is pure (map data in, numbers out) so every peer builds the same thing and tests need no physics.

const KINDS: Array[String] = ["museum", "library_low", "arts"]
const WALL := 0.3 # wall thickness, inward from the outline
const SLAB := 0.25
const DOOR_WIDTH := 1.8 # narrower than a car (Car.SIZE.x = 2.0)
const DOOR_HIGH := 2.6
const WINDOW_WIDTH := 1.4
const WINDOW_GAP := 3.5 # one window every this many metres
const SILL := 0.7 # low enough to shoot down to the street from upstairs
const WINDOW_TOP := 2.3
const FLIGHT_WIDTH := 1.3
const FLIGHT_GAP := 0.2
const RUN := 3.0 # each flight climbs half a floor over this (about 30 degrees)
const LANDING := 1.4
const CORE_LENGTH := RUN + LANDING
const CORE_WIDTH := FLIGHT_WIDTH * 2.0 + FLIGHT_GAP
const STAIR_SLOPE := 30.0 # outdoor stairs, degrees
const STAIR_WIDTH := 2.0
const DIRECTIONS: Array[Vector2] = [Vector2(0, 1), Vector2(0, -1), Vector2(1, 0), Vector2(-1, 0)]

static func enterable(kind: String) -> bool:
	return KINDS.has(kind)

# Everything about one building, or {} if it cannot be made enterable.
# {outline, ground, top, levels, core {start, along, inward, poly}, notched, doors [{pos, out, edge, t, stair {}}], furniture [[pos, level, size, yaw]]}
static func plan(entry: Dictionary, outlines: Array, ramp_footprints: Array, bounds: Array) -> Dictionary:
	var outline := World.points(entry.pts)
	var ground := -INF
	var low := INF
	for p in outline:
		ground = maxf(ground, World.height(p.x, p.y))
		low = minf(low, World.height(p.x, p.y))
	var top: float = ground + entry.h
	var levels: Array[float] = []
	var y := ground
	while y + World.FLOOR_HEIGHT <= top - SLAB + 0.01:
		levels.append(y)
		y += World.FLOOR_HEIGHT
	if levels.size() < 2:
		return {}
	var core := _place_core(outline)
	if core.is_empty():
		return {}
	var others: Array = []
	for o: PackedVector2Array in outlines:
		if o != outline:
			others.append(o)
	var doors := _place_doors(outline, ground, core, others, ramp_footprints, bounds)
	if doors.is_empty():
		return {}
	var out := {"outline": outline, "ground": ground, "base": low - 0.5, "top": top, "levels": levels, "core": core,
		"notched": core.notched, "doors": doors, "id": int(entry.id)}
	out.furniture = _place_furniture(out)
	return out

# Unit direction of edge i and its inward normal (outlines have positive signed area in x, z).
static func edge_frame(outline: PackedVector2Array, i: int) -> Array:
	var a := outline[i]
	var b := outline[(i + 1) % outline.size()]
	var d := (b - a).normalized()
	return [a, b, d, Vector2(-d.y, d.x), a.distance_to(b)]

# The stair core: a rectangle against the longest straight wall that fits it.
static func _place_core(outline: PackedVector2Array) -> Dictionary:
	var order: Array = range(outline.size())
	order.sort_custom(func(i, j): return outline[i].distance_to(outline[(i + 1) % outline.size()]) > outline[j].distance_to(outline[(j + 1) % outline.size()]))
	for i in order:
		var f := edge_frame(outline, i)
		var length: float = f[4]
		if length < CORE_LENGTH + 4.0:
			break
		var d: Vector2 = f[2]
		var n: Vector2 = f[3]
		var start: Vector2 = f[0] + d * ((length - CORE_LENGTH) / 2.0)
		var poly := core_poly(start, d, n, 0.1)
		var inner := core_poly(start, d, n, 0.0)
		var ok := true
		for k in [2, 3]: # the two inner corners, with room round them
			if not Geometry2D.is_point_in_polygon(inner[k] + n * 1.5, outline):
				ok = false
		if not ok:
			continue
		var clipped := Geometry2D.clip_polygons(outline, poly)
		if clipped.size() != 1 or Geometry2D.is_polygon_clockwise(clipped[0]) != Geometry2D.is_polygon_clockwise(outline):
			continue
		return {"edge": i, "start": start, "along": d, "inward": n, "poly": inner, "notched": clipped[0]}
	return {}

# Core rectangle (x, z), near-wall corners first. `out` pushes the wall side past the outline (for a clean notch).
static func core_poly(start: Vector2, d: Vector2, n: Vector2, out: float) -> PackedVector2Array:
	var w0 := -out
	var w1 := WALL + CORE_WIDTH
	return PackedVector2Array([start + n * w0, start + d * CORE_LENGTH + n * w0, start + d * CORE_LENGTH + n * w1, start + n * w1])

# Up to one door per side of the building, each in the middle of the longest wall facing that way.
static func _place_doors(outline: PackedVector2Array, ground: float, core: Dictionary, others: Array, ramp_footprints: Array, bounds: Array) -> Array:
	var doors: Array = []
	for want in DIRECTIONS:
		var best := {}
		var best_len := 0.0
		for i in outline.size():
			var f := edge_frame(outline, i)
			var n: Vector2 = f[3]
			var length: float = f[4]
			if -n.dot(want) < 0.8 or length < 4.0 or length <= best_len:
				continue
			for k in [0.5, 0.3, 0.7]:
				var door := _try_door(outline, ground, core, others, ramp_footprints, bounds, i, f, length * k)
				if not door.is_empty():
					best = door
					best_len = length
					break
		if not best.is_empty():
			doors.append(best)
	return doors

static func _try_door(outline: PackedVector2Array, ground: float, core: Dictionary, others: Array, ramp_footprints: Array, bounds: Array, i: int, f: Array, t: float) -> Dictionary:
	var d: Vector2 = f[2]
	var n: Vector2 = f[3]
	if t < DOOR_WIDTH or t > f[4] - DOOR_WIDTH:
		return {}
	if i == core.edge:
		var c0: float = (core.start - f[0]).dot(d)
		if t > c0 - DOOR_WIDTH and t < c0 + CORE_LENGTH + DOOR_WIDTH:
			return {}
	var pos: Vector2 = f[0] + d * t
	var out := -n
	if not Geometry2D.is_point_in_polygon(pos + n * 1.5, outline) or Geometry2D.is_point_in_polygon(pos + n * 1.5, core.poly):
		return {}
	var outside := pos + out * 1.5
	var rise := ground - World.height(outside.x, outside.y)
	var stair := {}
	var shape: PackedVector2Array
	if rise > 0.3:
		var length := rise / tan(deg_to_rad(STAIR_SLOPE))
		var foot := pos + out * length
		stair = {"base": Vector3(foot.x, World.height(foot.x, foot.y), foot.y), "up": n, "length": length, "width": STAIR_WIDTH, "top": ground}
		shape = Ramps.footprint(stair.base, n, length, STAIR_WIDTH + 0.4)
		stair.footprint = Ramps.footprint(stair.base, n, length - 0.05, STAIR_WIDTH)
	else:
		shape = Ramps.footprint(Vector3(outside.x, 0, outside.y), n, 1.5, DOOR_WIDTH)
	if not Ramps.clear(shape, others, bounds):
		return {}
	for r: PackedVector2Array in ramp_footprints:
		if not Geometry2D.intersect_polygons(shape, r).is_empty():
			return {}
	return {"pos": pos, "out": out, "edge": i, "t": t, "stair": stair}

# A few desks and shelves on every floor, away from walls, doors and the stairs.
static func _place_furniture(p: Dictionary) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.id
	var outline: PackedVector2Array = p.outline
	var box := Rect2(outline[0], Vector2.ZERO)
	for q in outline:
		box = box.expand(q)
	var out: Array = []
	for level in p.levels.size():
		var placed: Array[Vector2] = []
		var x := box.position.x + 3.0
		while x < box.end.x - 3.0:
			var z := box.position.y + 3.0
			while z < box.end.y - 3.0:
				var at := Vector2(x + rng.randf_range(-1.0, 1.0), z + rng.randf_range(-1.0, 1.0))
				var roll := rng.randf()
				z += 6.0
				if roll > 0.4 or not _room_at(p, at, level, 2.0):
					continue
				var shelf := rng.randf() < 0.4
				var size := Vector3(3.0, 2.0, 0.5) if shelf else Vector3(1.8, 1.0, 0.9)
				var yaw := 0.0 if rng.randf() < 0.5 else PI / 2.0
				out.append([at, level, size, yaw])
				placed.append(at)
			x += 6.0
	return out

# True if `at` on this level is well inside the floor: off the walls, the stairs and the doorways.
static func _room_at(p: Dictionary, at: Vector2, level: int, margin: float) -> bool:
	var outline: PackedVector2Array = p.outline
	if not Geometry2D.is_point_in_polygon(at, outline):
		return false
	for i in outline.size():
		if _dist_to_segment(at, outline[i], outline[(i + 1) % outline.size()]) < margin + WALL:
			return false
	var core: PackedVector2Array = p.core.poly
	var mid := (core[0] + core[2]) / 2.0
	if at.distance_to(mid) < CORE_LENGTH / 2.0 + margin + 1.5:
		return false
	if level == 0:
		for door in p.doors:
			if at.distance_to(door.pos) < margin + 3.0:
				return false
	return true

static func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))

# --- building --------------------------------------------------------------------

static func build(body_name: String, p: Dictionary, color: Color) -> StaticBody3D:
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var floors := SurfaceTool.new()
	floors.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := SurfaceTool.new()
	stone.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := SurfaceTool.new() # drawn, not solid: you walk on the smooth slope under them
	steps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ghost := SurfaceTool.new() # solid, not drawn
	ghost.begin(Mesh.PRIMITIVE_TRIANGLES)
	var outline: PackedVector2Array = p.outline
	var levels: Array = p.levels
	var top: float = p.top
	# Plinth up to the ground floor, a slab for every upper floor (notched for the stairs), the roof.
	_prism(floors, outline, p.base, p.ground)
	for k in range(1, levels.size()):
		_prism(floors, p.notched, levels[k] - SLAB, levels[k])
	_prism(walls, outline, top - 0.3, top)
	# Walls, floor by floor, with doors and windows cut out.
	for i in outline.size():
		var f := edge_frame(outline, i)
		for k in levels.size():
			var y0: float = levels[k]
			var y1: float = levels[k + 1] if k + 1 < levels.size() else top
			for piece in wall_pieces(p, i, k, f[4]):
				_wall_box(walls, f, piece[0], piece[1], y0 + piece[2], minf(y0 + piece[3], y1) if piece[3] < 90.0 else y1)
	# Stairs.
	var core: Dictionary = p.core
	for k in range(levels.size() - 1):
		_stairs(stone, steps, core, levels[k])
	for door in p.doors:
		if not door.stair.is_empty():
			_outdoor_stairs(steps, ghost, door)
	for item in p.furniture:
		var at: Vector2 = item[0]
		var size: Vector3 = item[2]
		var y: float = levels[item[1]]
		var basis := Basis(Vector3.UP, item[3])
		_box(wood, Vector3(at.x, y + size.y / 2.0, at.y), basis.x * size.x / 2.0, Vector3.UP * size.y / 2.0, basis.z * size.z / 2.0)
	var body := StaticBody3D.new()
	body.name = body_name
	var all := ArrayMesh.new()
	for pair in [[walls, color], [floors, Color(0.55, 0.52, 0.48)], [stone, Color(0.72, 0.7, 0.66)], [wood, Color(0.45, 0.3, 0.18)], [steps, Color(0.72, 0.7, 0.66)], [ghost, Color.WHITE]]:
		var tool: SurfaceTool = pair[0]
		var mesh := tool.commit()
		if mesh.get_surface_count() == 0:
			continue
		if tool != steps:
			all.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
		if tool == ghost:
			continue
		var material := StandardMaterial3D.new()
		material.albedo_color = pair[1]
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		var instance := MeshInstance3D.new()
		instance.mesh = mesh
		instance.material_override = material
		body.add_child(instance)
	var shape := all.create_trimesh_shape()
	shape.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	# Lights so the inside is not dark: one per floor.
	for k in levels.size():
		var lamp := OmniLight3D.new()
		var box := Rect2(outline[0], Vector2.ZERO)
		for q in outline:
			box = box.expand(q)
		lamp.position = Vector3(box.get_center().x, levels[k] + 3.0, box.get_center().y)
		lamp.omni_range = maxf(box.size.x, box.size.y) * 0.7
		lamp.light_energy = 0.8
		lamp.shadow_enabled = false
		body.add_child(lamp)
	body.set_meta("top", top)
	body.set_meta("ground", p.ground)
	return body

# Wall pieces of edge i on level k: [t0, t1, y0, y1] above the floor (y1 >= 99: up to the next floor).
static func wall_pieces(p: Dictionary, i: int, k: int, length: float) -> Array:
	var holes: Array = [] # [t0, t1, y0, y1]
	if k == 0:
		for door in p.doors:
			if door.edge == i:
				holes.append([door.t - DOOR_WIDTH / 2.0, door.t + DOOR_WIDTH / 2.0, 0.0, DOOR_HIGH])
	var count := floori((length - 1.6) / WINDOW_GAP)
	if count >= 1:
		var first := (length - (count - 1) * WINDOW_GAP) / 2.0
		for w in count:
			var c := first + w * WINDOW_GAP
			var clash := false
			for h in holes:
				if c + WINDOW_WIDTH / 2.0 > h[0] - 0.4 and c - WINDOW_WIDTH / 2.0 < h[1] + 0.4:
					clash = true
			if not clash:
				holes.append([c - WINDOW_WIDTH / 2.0, c + WINDOW_WIDTH / 2.0, SILL, WINDOW_TOP])
	holes.sort_custom(func(a, b): return a[0] < b[0])
	var out: Array = []
	var at := -WALL # overlap the neighbours at the corners
	for h in holes:
		out.append([at, h[0], 0.0, 99.0])
		if h[2] > 0.0:
			out.append([h[0], h[1], 0.0, h[2]])
		out.append([h[0], h[1], h[3], 99.0])
		at = h[1]
	out.append([at, length + WALL, 0.0, 99.0])
	return out

static func _wall_box(tool: SurfaceTool, f: Array, t0: float, t1: float, y0: float, y1: float) -> void:
	if t1 - t0 < 0.01 or y1 - y0 < 0.01:
		return
	var a: Vector2 = f[0]
	var d: Vector2 = f[2]
	var n: Vector2 = f[3]
	var mid := a + d * ((t0 + t1) / 2.0) + n * (WALL / 2.0)
	_box(tool, Vector3(mid.x, (y0 + y1) / 2.0, mid.y), Vector3(d.x, 0, d.y) * (t1 - t0) / 2.0, Vector3.UP * (y1 - y0) / 2.0, Vector3(n.x, 0, n.y) * WALL / 2.0)

# Two flights and a half landing from level y to the next floor.
static func _stairs(tool: SurfaceTool, steps: SurfaceTool, core: Dictionary, y: float) -> void:
	var s: Vector2 = core.start
	var d: Vector2 = core.along
	var n: Vector2 = core.inward
	var half := World.FLOOR_HEIGHT / 2.0
	var a_mid := s + n * (WALL + FLIGHT_WIDTH / 2.0) # by the wall: up
	var b_mid := s + n * (WALL + FLIGHT_WIDTH * 1.5 + FLIGHT_GAP) # inner: up again, back towards the start
	var w_a := Vector3(n.x, 0, n.y) * FLIGHT_WIDTH / 2.0
	_flight(tool, steps, Vector3(a_mid.x, y, a_mid.y), Vector3(a_mid.x + d.x * RUN, y + half, a_mid.y + d.y * RUN), w_a)
	_flight(tool, steps, Vector3(b_mid.x + d.x * RUN, y + half, b_mid.y + d.y * RUN), Vector3(b_mid.x, y + half * 2.0, b_mid.y), w_a)
	var land := s + d * (RUN + LANDING / 2.0) + n * (WALL + CORE_WIDTH / 2.0)
	_box(tool, Vector3(land.x, y + half - 0.1, land.y), Vector3(d.x, 0, d.y) * LANDING / 2.0, Vector3.UP * 0.1, Vector3(n.x, 0, n.y) * CORE_WIDTH / 2.0)
	# A low wall between the flights.
	var gap := s + d * (RUN / 2.0) + n * (WALL + FLIGHT_WIDTH + FLIGHT_GAP / 2.0)
	_box(tool, Vector3(gap.x, y + half + 0.5, gap.y), Vector3(d.x, 0, d.y) * RUN / 2.0, Vector3.UP * (half + 0.5), Vector3(n.x, 0, n.y) * FLIGHT_GAP / 2.0)

# A thin sloped slab (smooth to walk on) with steps drawn on top.
static func _flight(tool: SurfaceTool, steps_tool: SurfaceTool, from: Vector3, to: Vector3, side: Vector3) -> void:
	var along := to - from
	var down := along.cross(side).normalized()
	if down.y > 0.0:
		down = -down
	var thick := 0.2
	var mid := (from + to) / 2.0 + down * thick / 2.0
	_box(tool, mid, along / 2.0, -down * thick / 2.0, side)
	var steps := 10
	var rise := along.y / steps
	var flat := Vector3(along.x, 0, along.z) / steps
	for i in steps:
		var c := from + flat * (i + 0.5) + Vector3.UP * (rise * i + rise / 2.0)
		_box(steps_tool, c, flat / 2.0, Vector3.UP * absf(rise) / 2.0, side * 0.98)

static func _outdoor_stairs(tool: SurfaceTool, solid: SurfaceTool, door: Dictionary) -> void:
	var st: Dictionary = door.stair
	var base: Vector3 = st.base
	var up: Vector2 = st.up
	var length: float = st.length
	var steps := maxi(2, ceili((st.top - base.y) / 0.18))
	var flat := Vector3(up.x, 0, up.y) * length / steps
	var rise: float = (st.top - base.y) / steps
	var side: Vector3 = Vector3(-up.y, 0, up.x) * float(st.width) / 2.0
	for i in steps:
		var y1: float = base.y + rise * (i + 1)
		var c := base + flat * (i + 0.5)
		var bottom := minf(base.y, World.height(c.x, c.z)) - 0.5
		_box(tool, Vector3(c.x, (y1 + bottom) / 2.0, c.z), flat / 2.0, Vector3.UP * (y1 - bottom) / 2.0, side)
	# The solid part: a smooth slope from the ground to the door, buried at the low end.
	var top: Vector3 = base + flat * steps + Vector3.UP * (float(st.top) - base.y)
	var start := base - flat * 0.5 + Vector3.DOWN * 0.05
	var along: Vector3 = top - start
	var down: Vector3 = along.cross(side).normalized()
	if down.y > 0.0:
		down = -down
	var deep := 3.0
	_box(solid, (start + top) / 2.0 + down * deep / 2.0, along / 2.0, -down * deep / 2.0, side)

# A box from its centre and three half-axis vectors.
static func _box(tool: SurfaceTool, c: Vector3, ax: Vector3, ay: Vector3, az: Vector3) -> void:
	for axes in [[ax, ay, az], [ay, az, ax], [az, ax, ay]]:
		for sign_ in [1.0, -1.0]:
			var nrm: Vector3 = axes[0] * sign_
			var u: Vector3 = axes[1]
			var v: Vector3 = axes[2]
			var fc := c + nrm
			tool.set_normal(nrm.normalized())
			var q := [fc - u - v, fc + u - v, fc + u + v, fc - u + v]
			for j in [0, 1, 2, 0, 2, 3]:
				tool.add_vertex(q[j])

# A flat polygon extruded from y0 to y1.
static func _prism(tool: SurfaceTool, poly: PackedVector2Array, y0: float, y1: float) -> void:
	var tris := Geometry2D.triangulate_polygon(poly)
	tool.set_normal(Vector3.UP)
	for idx in tris:
		tool.add_vertex(Vector3(poly[idx].x, y1, poly[idx].y))
	tool.set_normal(Vector3.DOWN)
	for idx in tris:
		tool.add_vertex(Vector3(poly[idx].x, y0, poly[idx].y))
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		var d := (b - a).normalized()
		tool.set_normal(Vector3(d.y, 0, -d.x))
		var q := [Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)]
		for j in [0, 1, 2, 0, 2, 3]:
			tool.add_vertex(q[j])

# --- for bots ------------------------------------------------------------------

# Where you stand to go up (by the wall, behind the first flight) and where you come out upstairs.
static func stair_foot(p: Dictionary) -> Vector2:
	var core: Dictionary = p.core
	return core.start - core.along * 1.5 + core.inward * (WALL + FLIGHT_WIDTH / 2.0)

static func stair_exit(p: Dictionary) -> Vector2:
	var core: Dictionary = p.core
	return core.start - core.along * 1.5 + core.inward * (WALL + FLIGHT_WIDTH * 1.5 + FLIGHT_GAP)

static func _landing(p: Dictionary, lane_b: bool) -> Vector2:
	var core: Dictionary = p.core
	var lane := WALL + (FLIGHT_WIDTH * 1.5 + FLIGHT_GAP if lane_b else FLIGHT_WIDTH / 2.0)
	return core.start + core.along * (RUN + 0.7) + core.inward * lane

# Points to walk through, in order, to get from level `from_level` to `to_level` (on the floor at each end).
# Going up you start at the foot and end at the exit; going down the other way round.
static func stair_route(p: Dictionary, from_level: int, to_level: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var levels: Array = p.levels
	var half := World.FLOOR_HEIGHT / 2.0
	var foot := stair_foot(p)
	var exit := stair_exit(p)
	var la := _landing(p, false)
	var lb := _landing(p, true)
	if to_level > from_level:
		for k in range(from_level, to_level):
			out.append(Vector3(foot.x, levels[k], foot.y))
			out.append(Vector3(la.x, levels[k] + half, la.y))
			out.append(Vector3(lb.x, levels[k] + half, lb.y))
			out.append(Vector3(exit.x, levels[k + 1], exit.y))
	elif to_level < from_level:
		for k in range(from_level, to_level, -1):
			out.append(Vector3(exit.x, levels[k], exit.y))
			out.append(Vector3(lb.x, levels[k - 1] + half, lb.y))
			out.append(Vector3(la.x, levels[k - 1] + half, la.y))
			out.append(Vector3(foot.x, levels[k - 1], foot.y))
	return out

# Which building (index in `plans`) and floor a point is on: [index, level, on the stairs]; index -1 outside.
static func locate(plans: Array, at: Vector3) -> Array:
	var flat := Vector2(at.x, at.z)
	for i in plans.size():
		var p: Dictionary = plans[i]
		if not Geometry2D.is_point_in_polygon(flat, p.outline):
			continue
		var level := 0
		var levels: Array = p.levels
		for k in levels.size():
			if at.y >= levels[k] - 0.6:
				level = k
		var core: Dictionary = p.core
		var rel: Vector2 = flat - core.start
		var along: float = rel.dot(core.along)
		var across: float = rel.dot(core.inward)
		var on_stairs := along > -0.3 and along < CORE_LENGTH + 0.3 and across < WALL + CORE_WIDTH + 0.3 and absf(at.y - levels[level]) > 0.4
		return [i, level, on_stairs]
	return [-1, 0, false]

# True if `at` is inside a building or within `reach` m (flat) of one of its doors.
static func near_door(plans: Array, at: Vector3, reach: float) -> bool:
	if locate(plans, at)[0] != -1:
		return true
	var flat := Vector2(at.x, at.z)
	for p in plans:
		for door in p.doors:
			if flat.distance_to(door.pos) < reach:
				return true
	return false

# Spots by the upper-floor windows: [position, outward direction (x, z)].
static func perches(p: Dictionary) -> Array:
	var out: Array = []
	var outline: PackedVector2Array = p.outline
	for k in range(1, p.levels.size()):
		for i in outline.size():
			var f := edge_frame(outline, i)
			for piece in wall_pieces(p, i, k, f[4]):
				if piece[3] != SILL: # the part under a window
					continue
				var c: float = (piece[0] + piece[1]) / 2.0
				var at: Vector2 = f[0] + f[2] * c + f[3] * (WALL + 0.45)
				out.append([Vector3(at.x, p.levels[k], at.y), -f[3] as Vector2])
	return out
