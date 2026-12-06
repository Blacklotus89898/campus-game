class_name BotNav
extends RefCounted
## Grid paths for bots on the flat (x, z) ground: buildings and props are walls.

const CELL := 3.0

var origin := Vector2.ZERO
var cols := 0
var rows := 0
var blocked := PackedByteArray()

# rect: the ground to cover. outlines: building polygons. props: [centre (x, z), radius].
func build(rect: Rect2, outlines: Array, props: Array = [], clearance := 1.0) -> void:
	origin = rect.position
	cols = maxi(1, ceili(rect.size.x / CELL))
	rows = maxi(1, ceili(rect.size.y / CELL))
	blocked = PackedByteArray()
	blocked.resize(cols * rows)
	for outline: PackedVector2Array in outlines:
		var box := Rect2(outline[0], Vector2.ZERO)
		for p in outline:
			box = box.expand(p)
		box = box.grow(clearance + CELL)
		var c0 := _clampi_col(floori((box.position.x - origin.x) / CELL))
		var c1 := _clampi_col(ceili((box.end.x - origin.x) / CELL))
		var r0 := _clampi_row(floori((box.position.y - origin.y) / CELL))
		var r1 := _clampi_row(ceili((box.end.y - origin.y) / CELL))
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

func _clampi_col(c: int) -> int:
	return clampi(c, 0, cols - 1)

func _clampi_row(r: int) -> int:
	return clampi(r, 0, rows - 1)

func center_of(c: int, r: int) -> Vector2:
	return origin + Vector2((c + 0.5) * CELL, (r + 0.5) * CELL)

func cell_of(p: Vector2) -> Vector2i:
	return Vector2i(_clampi_col(floori((p.x - origin.x) / CELL)), _clampi_row(floori((p.y - origin.y) / CELL)))

func is_blocked(p: Vector2) -> bool:
	var c := cell_of(p)
	return blocked[c.y * cols + c.x] == 1

# Nearest open cell to p (bots that start inside a blocked cell can still leave).
func _open_near(cell: Vector2i) -> Vector2i:
	if blocked[cell.y * cols + cell.x] == 0:
		return cell
	for ring in range(1, 12):
		for dr in range(-ring, ring + 1):
			for dc in range(-ring, ring + 1):
				var c := cell + Vector2i(dc, dr)
				if c.x >= 0 and c.y >= 0 and c.x < cols and c.y < rows and blocked[c.y * cols + c.x] == 0:
					return c
	return cell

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
	if not found:
		return out
	var cells: Array[int] = []
	var at := goal_i
	while at != s and at != -1:
		cells.push_front(at)
		at = came[at]
	for i in cells:
		out.append(center_of(i % cols, i / cols))
	out[out.size() - 1] = to if not is_blocked(to) else out[out.size() - 1]
	return _smooth(from, out)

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
	var steps := ceili(a.distance_to(b) / (CELL * 0.4))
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
