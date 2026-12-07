class_name BotNav
extends RefCounted
## Grid paths for bots on the flat (x, z) ground: buildings and props are walls.

const CELL := 3.0

var cell := CELL # metres per grid cell (upper floors use finer ones)
var origin := Vector2.ZERO
var cols := 0
var rows := 0
var blocked := PackedByteArray()
var links: Dictionary = {} # cell index -> [[cell index, exact waypoints (x, z) to walk]]: doorways and outdoor stairs
var approaches: Dictionary = {} # Interior plan id -> open cell centre inside, from where the stair foot is a straight walk

# rect: the ground to cover. outlines: building polygons. props: [centre (x, z), radius].
# hollow: Interior plans: their outline is walls (rasterized) with doorways linked through, not a solid block.
func build(rect: Rect2, outlines: Array, props: Array = [], clearance := 1.0, hollow: Array = []) -> void:
	origin = rect.position
	cols = maxi(1, ceili(rect.size.x / cell))
	rows = maxi(1, ceili(rect.size.y / cell))
	blocked = PackedByteArray()
	blocked.resize(cols * rows)
	links = {}
	approaches = {}
	var hollow_outlines: Array = []
	for p in hollow:
		hollow_outlines.append(p.outline)
	for outline: PackedVector2Array in outlines:
		if hollow_outlines.has(outline):
			continue
		var box := Rect2(outline[0], Vector2.ZERO)
		for p in outline:
			box = box.expand(p)
		box = box.grow(clearance + cell)
		var c0 := _clampi_col(floori((box.position.x - origin.x) / cell))
		var c1 := _clampi_col(ceili((box.end.x - origin.x) / cell))
		var r0 := _clampi_row(floori((box.position.y - origin.y) / cell))
		var r1 := _clampi_row(ceili((box.end.y - origin.y) / cell))
		for r in range(r0, r1 + 1):
			for c in range(c0, c1 + 1):
				if blocked[r * cols + c] == 0 and not Strike._clear(center_of(c, r), [outline], clearance):
					blocked[r * cols + c] = 1
	for prop in props:
		var at: Vector2 = prop[0]
		var reach: float = prop[1] + clearance
		for r in rows:
			for c in cols:
				if center_of(c, r).distance_to(at) < reach:
					blocked[r * cols + c] = 1
	for p in hollow:
		_add_hollow(p, clearance)
	for p in hollow:
		_add_approach(p)

# One upper floor of a walk-in building: open inside the walls, closed at the stairwell and furniture.
func build_floor(p: Dictionary, level: int, size := 1.0) -> void:
	cell = size
	var outline: PackedVector2Array = p.outline
	var box := Rect2(outline[0], Vector2.ZERO)
	for q in outline:
		box = box.expand(q)
	origin = box.position
	cols = maxi(1, ceili(box.size.x / cell))
	rows = maxi(1, ceili(box.size.y / cell))
	blocked = PackedByteArray()
	blocked.resize(cols * rows)
	links = {}
	approaches = {}
	var core: PackedVector2Array = p.core.poly
	for idx in blocked.size():
		var at := center_of(idx % cols, idx / cols)
		var shut := not Geometry2D.is_point_in_polygon(at, outline) or _near_poly(at, outline, Interior.WALL + 0.4)
		shut = shut or Geometry2D.is_point_in_polygon(at, core) or _near_poly(at, core, 0.7)
		if not shut:
			for item in p.furniture:
				if item[1] == level and at.distance_to(item[0]) < maxf(item[2].x, item[2].z) / 2.0 + 0.5:
					shut = true
					break
		blocked[idx] = 1 if shut else 0

func _add_approach(p: Dictionary) -> void:
	var foot := Interior.stair_foot(p)
	var core: PackedVector2Array = p.core.poly
	var best := Vector2.INF
	for idx in blocked.size():
		if blocked[idx] == 1:
			continue
		var at := center_of(idx % cols, idx / cols)
		if at.distance_to(foot) >= best.distance_to(foot) or not Geometry2D.is_point_in_polygon(at, p.outline):
			continue
		var ok := true
		for k in 10:
			var q := at.lerp(foot, (k + 1) / 10.0)
			if Geometry2D.is_point_in_polygon(q, core) or _near_poly(q, core, 0.3):
				ok = false
				break
		if ok:
			best = at
	if best != Vector2.INF:
		approaches[p.id] = best

# Walls: every cell a wall passes through or comes near is blocked; each door links the cell outside
# (at the foot of its stairs, if any) with the cell inside, walked through the middle of the doorway.
func _add_hollow(p: Dictionary, clearance: float) -> void:
	var outline: PackedVector2Array = p.outline
	for i in outline.size():
		var f := Interior.edge_frame(outline, i)
		var a: Vector2 = f[0]
		var d: Vector2 = f[2]
		var n: Vector2 = f[3]
		var length: float = f[4]
		var t := 0.0
		while t <= length:
			for k in [0.0, Interior.WALL]:
				_block_at(a + d * t + n * k)
			t += 0.5
	for idx in blocked.size():
		if blocked[idx] == 1:
			continue
		var at := center_of(idx % cols, idx / cols)
		for i in outline.size():
			if at.distance_to(Geometry2D.get_closest_point_to_segment(at, outline[i], outline[(i + 1) % outline.size()])) < clearance:
				blocked[idx] = 1
				break
	var core: PackedVector2Array = p.core.poly
	for idx in blocked.size():
		var at := center_of(idx % cols, idx / cols)
		if Geometry2D.is_point_in_polygon(at, core) or _near_poly(at, core, 0.8):
			blocked[idx] = 1
	for item in p.furniture:
		if item[1] != 0:
			continue
		var size: Vector3 = item[2]
		var reach: float = maxf(size.x, size.z) / 2.0 + 0.6
		for idx in blocked.size():
			if center_of(idx % cols, idx / cols).distance_to(item[0]) < reach:
				blocked[idx] = 1
	for door in p.doors:
		var pos: Vector2 = door.pos
		var out: Vector2 = door.out
		var inside := pos - out * 1.8
		var points: Array[Vector2] = []
		var outside := pos + out * 1.8
		if not door.stair.is_empty():
			var length: float = door.stair.length
			outside = pos + out * (length + 1.8)
			points.append(pos + out * (length + 0.6))
		points.append(pos + out * 0.3)
		points.append(pos - out * 0.6)
		var c_in := cell_of(inside)
		var c_out := cell_of(outside)
		var i_in := c_in.y * cols + c_in.x
		var i_out := c_out.y * cols + c_out.x
		blocked[i_in] = 0
		blocked[i_out] = 0
		var forward := points.duplicate()
		forward.append(inside)
		var back: Array[Vector2] = []
		for k in range(points.size() - 1, -1, -1):
			back.append(points[k])
		back.append(outside)
		_link(i_out, i_in, forward)
		_link(i_in, i_out, back)

func _link(from: int, to: int, points: Array) -> void:
	if not links.has(from):
		links[from] = []
	links[from].append([to, points])

func _block_at(p: Vector2) -> void:
	var c := (p - origin) / cell
	if c.x < 0 or c.y < 0 or c.x >= cols or c.y >= rows:
		return
	blocked[int(c.y) * cols + int(c.x)] = 1

static func _near_poly(p: Vector2, poly: PackedVector2Array, reach: float) -> bool:
	for i in poly.size():
		if p.distance_to(Geometry2D.get_closest_point_to_segment(p, poly[i], poly[(i + 1) % poly.size()])) < reach:
			return true
	return false

func _clampi_col(c: int) -> int:
	return clampi(c, 0, cols - 1)

func _clampi_row(r: int) -> int:
	return clampi(r, 0, rows - 1)

func center_of(c: int, r: int) -> Vector2:
	return origin + Vector2((c + 0.5) * cell, (r + 0.5) * cell)

func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(_clampi_col(floori((p.x - origin.x) / cell)), _clampi_row(floori((p.y - origin.y) / cell)))

func is_blocked(p: Vector2) -> bool:
	var c := cell_of(p)
	return blocked[c.y * cols + c.x] == 1

# Nearest open cell to p (bots that start inside a blocked cell can still leave).
func _open_near(at_cell: Vector2i) -> Vector2i:
	if blocked[at_cell.y * cols + at_cell.x] == 0:
		return at_cell
	for ring in range(1, 12):
		for dr in range(-ring, ring + 1):
			for dc in range(-ring, ring + 1):
				var c := at_cell + Vector2i(dc, dr)
				if c.x >= 0 and c.y >= 0 and c.x < cols and c.y < rows and blocked[c.y * cols + c.x] == 0:
					return c
	return at_cell

# A* over the grid, 8 ways. Returns waypoints (x, z) from just after `from` to `to`; empty if there is no way.
func path(from: Vector2, to: Vector2) -> Array[Vector2]:
	var start := _open_near(cell_of(from))
	var goal := _open_near(cell_of(to))
	var out: Array[Vector2] = []
	if start == goal:
		out.append(to)
		return out
	var n := cols * rows
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(INF)
	var came := PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(n)
	var heap: Array = [] # [f, index]
	var s := start.y * cols + start.x
	var goal_i := goal.y * cols + goal.x
	g[s] = 0.0
	_push(heap, [0.0, s])
	var found := false
	while not heap.is_empty():
		var cur: int = _pop(heap)[1]
		if closed[cur] == 1:
			continue
		closed[cur] = 1
		if cur == goal_i:
			found = true
			break
		var cc := cur % cols
		var cr := cur / cols
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
			var nc: int = cc + d.x
			var nr: int = cr + d.y
			if nc < 0 or nr < 0 or nc >= cols or nr >= rows:
				continue
			var ni := nr * cols + nc
			if blocked[ni] == 1 or closed[ni] == 1:
				continue
			if d.x != 0 and d.y != 0 and (blocked[cr * cols + nc] == 1 or blocked[nr * cols + cc] == 1):
				continue # no cutting corners
			var step := 1.414 if d.x != 0 and d.y != 0 else 1.0
			if g[cur] + step < g[ni]:
				g[ni] = g[cur] + step
				came[ni] = cur
				_push(heap, [g[ni] + Vector2(nc - goal.x, nr - goal.y).length(), ni])
		for link in links.get(cur, []):
			var li: int = link[0]
			if closed[li] == 1:
				continue
			var pts: Array = link[1]
			var cost := center_of(cc, cr).distance_to(pts[pts.size() - 1]) / cell + 0.5
			if g[cur] + cost < g[li]:
				g[li] = g[cur] + cost
				came[li] = cur
				_push(heap, [g[li] + Vector2(li % cols - goal.x, li / cols - goal.y).length(), li])
	if not found:
		return out
	var cells: Array[int] = []
	var at := goal_i
	while at != s and at != -1:
		cells.push_front(at)
		at = came[at]
	# Cell centres, except through a link: its exact waypoints (never smoothed away: they are kept as anchors).
	var anchors := {} # index in out -> true
	var prev := s
	for i in cells:
		var link := _link_between(prev, i)
		if link.is_empty():
			out.append(center_of(i % cols, i / cols))
		else:
			for q: Vector2 in link:
				anchors[out.size()] = true
				out.append(q)
		prev = i
	if not anchors.has(out.size() - 1):
		out[out.size() - 1] = to if not is_blocked(to) else out[out.size() - 1]
	if anchors.is_empty():
		return _smooth(from, out)
	# Smooth each stretch between anchors on its own.
	var result: Array[Vector2] = []
	var here := from
	var stretch: Array[Vector2] = []
	for k in out.size():
		if anchors.has(k):
			result.append_array(_smooth(here, stretch))
			stretch = []
			result.append(out[k])
			here = out[k]
		else:
			stretch.append(out[k])
	result.append_array(_smooth(here, stretch))
	return result

func _link_between(a: int, b: int) -> Array:
	for link in links.get(a, []):
		if link[0] == b:
			return link[1]
	return []

# Drop waypoints that can be skipped in a straight line.
func _smooth(from: Vector2, points: Array[Vector2]) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var at := from
	var i := 0
	while i < points.size():
		var far := i
		for j in range(i + 1, mini(points.size(), i + 12)):
			if clear_line(at, points[j]):
				far = j
		out.append(points[far])
		at = points[far]
		i = far + 1
	return out

func clear_line(a: Vector2, b: Vector2) -> bool:
	var steps := ceili(a.distance_to(b) / (cell * 0.4))
	for k in range(1, steps + 1):
		if is_blocked(a.lerp(b, float(k) / steps)):
			return false
	return true

static func _push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) / 2
		if heap[parent][0] <= heap[i][0]:
			break
		var tmp: Array = heap[parent]
		heap[parent] = heap[i]
		heap[i] = tmp
		i = parent

static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var small := i
		if l < heap.size() and heap[l][0] < heap[small][0]:
			small = l
		if r < heap.size() and heap[r][0] < heap[small][0]:
			small = r
		if small == i:
			break
		var tmp: Array = heap[small]
		heap[small] = heap[i]
		heap[i] = tmp
		i = small
	return top
