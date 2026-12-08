class_name Ramps
extends RefCounted
## Wedge ramps up to the flat roofs of three low buildings, plus one stunt ramp near the spawn.
## Everything is computed from the map data, so every peer builds the same ramps.

const SHIFTS: Array[float] = [0.0, 3.0, -3.0, 6.0, -6.0, 9.0, -9.0, 12.0, -12.0, 15.0, -15.0, 18.0, -18.0, 21.0, -21.0, 24.0, -24.0, 30.0, -30.0]
const SLOPES: Array[float] = [20.0, 27.0, 35.0, 40.0] # gentlest that fits; tall buildings need the steeper ones
const WIDTH := 6.0
const NARROW_WIDTH := 4.5 # last resort between close buildings
# Outward directions to try, in order. The portico is on the south (+Z) side of arts and museum.
const SIDES: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1), Vector2(0, 1)]
const STUNT_BASE := Vector3(34, 0, 19) # on the main street, just past the yellow car
const STUNT_RISE := 3.0
const STUNT_LENGTH := 12.0

# Roof ramps go on the buildings the map data marks (the old map and low campus buildings), not city towers.
static func wanted(entry: Dictionary) -> bool:
	return bool(entry.get("ramp", true))

# Low end at `base` (ground height), rising along `up` (unit XZ) to `top_y` after `length`.
static func wedge(ramp_name: String, base: Vector3, up: Vector2, length: float, width: float, top_y: float) -> StaticBody3D:
	var side := Vector2(-up.y, up.x) * width / 2
	var low := Vector2(base.x, base.z)
	var high := low + up * length
	var floor_y := base.y - 2.0 # buried, so it also sits on sloping ground
	var a := Vector3(low.x + side.x, base.y, low.y + side.y)
	var b := Vector3(low.x - side.x, base.y, low.y - side.y)
	var c := Vector3(high.x - side.x, top_y, high.y - side.y)
	var d := Vector3(high.x + side.x, top_y, high.y + side.y)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_quad(tool, a, b, c, d) # the slope
	_quad(tool, a, d, Vector3(d.x, floor_y, d.z), Vector3(a.x, floor_y, a.z))
	_quad(tool, Vector3(b.x, floor_y, b.z), Vector3(c.x, floor_y, c.z), c, b) # wound the other way: this face looks outward
	_quad(tool, d, c, Vector3(c.x, floor_y, c.z), Vector3(d.x, floor_y, d.z))
	tool.generate_normals()
	return World.make_surface(ramp_name, tool.commit(), Color(1.0, 0.5, 0.1))

static func _quad(tool: SurfaceTool, p: Vector3, q: Vector3, r: Vector3, s: Vector3) -> void:
	for v in [p, q, r, p, r, s]:
		tool.add_vertex(v)

# Ground rectangle of a ramp, low end first.
static func footprint(base: Vector3, up: Vector2, length: float, width: float) -> PackedVector2Array:
	var side := Vector2(-up.y, up.x) * width / 2
	var low := Vector2(base.x, base.z)
	var high := low + up * length
	return PackedVector2Array([low + side, low - side, high - side, high + side])

# Furthest outline point in direction `out`, across the building's middle line.
static func edge_point(outline: PackedVector2Array, out: Vector2, shift := 0.0) -> Vector2:
	var box := Rect2(outline[0], Vector2.ZERO)
	for p in outline:
		box = box.expand(p)
	var mid := box.get_center() + Vector2(-out.y, out.x) * shift
	var best := Vector2.INF
	var best_dot := -INF
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		# Where this edge crosses the middle line across `out`.
		var across := Vector2(-out.y, out.x)
		var da := (a - mid).dot(across)
		var db := (b - mid).dot(across)
		if da == db or (da > 0.0) == (db > 0.0) and da != 0.0 and db != 0.0:
			continue
		var p := a.lerp(b, da / (da - db))
		if (p - mid).dot(out) > best_dot:
			best_dot = (p - mid).dot(out)
			best = p
	return best

static func roof_top(outline: PackedVector2Array, tall: float) -> float:
	var high := -INF
	for p in outline:
		high = maxf(high, World.height(p.x, p.y))
	return high + tall

static func clear(shape: PackedVector2Array, outlines: Array, bounds: Array) -> bool:
	for p in shape:
		if p.x < bounds[0] or p.x > bounds[1] or p.y < bounds[2] or p.y > bounds[3]:
			return false
	for outline: PackedVector2Array in outlines:
		if not Geometry2D.intersect_polygons(shape, outline).is_empty():
			return false
	return true

# Returns {name, base, up, length, top} for the first side that fits, or {} if none does.
static func plan(entry: Dictionary, outlines: Array, bounds: Array) -> Dictionary:
	var outline := World.points(entry.pts)
	var top := roof_top(outline, entry.h)
	var front_side: bool = entry.kind == "arts" or entry.kind == "museum"
	var ramp_name := "Ramp" + (str(entry.kind).replace("_", "").capitalize() if entry.kind != "" else str(int(entry.id)))
	# Strict first: the whole ramp on open ground. Last resort: only the entrance has to be;
	# then the ramp that cuts least into neighbours wins (a steeper, shorter one usually does).
	for slope in SLOPES:
		for out in SIDES:
			if front_side and out == Vector2(0, 1):
				continue
			for shift in SHIFTS:
				var found := _try(outline, out, shift, top, slope, outlines, bounds, ramp_name, true)
				if not found.is_empty():
					return found
	var best := {}
	var best_overlap := INF
	for width in [WIDTH, NARROW_WIDTH]:
		for slope in SLOPES:
			for out in SIDES:
				if front_side and out == Vector2(0, 1):
					continue
				for shift in SHIFTS:
					var found := _try(outline, out, shift, top, slope, outlines, bounds, ramp_name, false, width)
					if found.is_empty():
						continue
					var overlap := overlap_area(footprint(found.base, found.up, found.length - 0.4, width), outlines, outline)
					if overlap < best_overlap - 0.5:
						best = found
						best_overlap = overlap
		if best_overlap < 0.5:
			break
	return best

# Square metres of `shape` inside buildings other than `own`.
static func overlap_area(shape: PackedVector2Array, outlines: Array, own: PackedVector2Array) -> float:
	var area := 0.0
	for outline: PackedVector2Array in outlines:
		if outline == own:
			continue
		for part in Geometry2D.intersect_polygons(shape, outline):
			area += absf(_area(part))
	return area

static func _area(poly: PackedVector2Array) -> float:
	var sum := 0.0
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		sum += a.x * b.y - b.x * a.y
	return sum * 0.5

static func _try(outline: PackedVector2Array, out: Vector2, shift: float, top: float, slope: float, outlines: Array, bounds: Array, ramp_name: String, strict: bool, width := WIDTH) -> Dictionary:
	if true:
		if true:
			var edge := edge_point(outline, out, shift)
			if not edge.is_finite():
				return {}
			var ground := World.height(edge.x, edge.y)
			var length := (top - ground) / tan(deg_to_rad(slope))
			var base2 := edge + out * length
			var base := Vector3(base2.x, World.height(base2.x, base2.y), base2.y)
			var up := -out
			var shape := footprint(base, up, length - 0.4, width) # stops short of the wall; the top end touches it
			var entrance := footprint(base, up, 8.0, width)
			if clear(shape if strict else entrance, outlines, bounds):
				return {"name": ramp_name, "base": base, "up": up, "length": length, "top": top, "width": width}
	return {}

static func build_all(data: Dictionary) -> Array[StaticBody3D]:
	var outlines: Array = []
	for entry in data.buildings:
		outlines.append(World.points(entry.pts))
	var out: Array[StaticBody3D] = []
	for entry in data.buildings:
		if not wanted(entry):
			continue
		var p := plan(entry, outlines, data.bounds)
		if p.is_empty():
			push_warning("no room for a ramp to building %d" % int(entry.id))
			continue
		var ramp := wedge(p.name, p.base, p.up, p.length, p.width, p.top)
		ramp.set_meta("footprint", footprint(p.base, p.up, p.length, p.width)) # bots walk round it
		out.append(ramp)
	var start := STUNT_BASE
	start.y = World.height(start.x, start.z)
	out.append(wedge("RampStart", start, Vector2(1, 0), STUNT_LENGTH, WIDTH, start.y + STUNT_RISE))
	return out
