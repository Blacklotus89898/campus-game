extends RefCounted

var t
var p: Player

func walk_to(target: Vector2, frames := 600) -> bool:
	for i in frames:
		var here := Vector2(p.global_position.x, p.global_position.z)
		if here.distance_to(target) < 0.3:
			return true
		await t.physics_frame
		p.step((target - here).normalized(), false, 1.0 / 60)
	return false

func settle(frames := 30) -> void:
	for i in frames:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)

func run(tree) -> void:
	t = tree
	var world := World.new()
	t.root.add_child(world)
	world.build()
	t.check(world.interiors.size() == Interior.KINDS.size(), "every landmark can be entered (%d)" % world.interiors.size())
	for plan in world.interiors:
		t.check(plan.levels.size() == 3, "%d: three floors" % plan.id)
		t.check(plan.doors.size() >= 2, "%d: at least two doors" % plan.id)
		var stairs := 0
		for door in plan.doors:
			if not door.stair.is_empty():
				stairs += 1
				t.check(door.stair.length > 0.0 and door.stair.top == plan.ground, "%d: outdoor stairs reach the floor" % plan.id)
		t.check(stairs >= 1, "%d: a door above the ground gets stairs" % plan.id)
	t.check(world.get_node_or_null("Museum") is StaticBody3D, "the museum is still there")
	var museum: Dictionary = {}
	for plan in world.interiors:
		if plan.id == 20168831:
			museum = plan
	t.check(not museum.is_empty(), "museum plan")
	if museum.is_empty():
		return
	await t.frames(2)
	var outline: PackedVector2Array = museum.outline
	p = Player.new()
	p.active = false
	t.root.add_child(p)

	# In through the door with the longest outdoor stairs.
	var door: Dictionary = museum.doors[0]
	for d in museum.doors:
		if not d.stair.is_empty() and (door.stair.is_empty() or d.stair.length > door.stair.length):
			door = d
	var foot: Vector3 = door.stair.base
	var start: Vector2 = Vector2(foot.x, foot.z) + door.out * 2.0
	p.global_position = Vector3(start.x, World.height(start.x, start.y) + 0.3, start.y)
	await settle()
	var inside: Vector2 = door.pos - door.out * 3.0
	t.check(await walk_to(inside), "walks up the stairs and through the door")
	await settle()
	t.check(Geometry2D.is_point_in_polygon(Vector2(p.global_position.x, p.global_position.z), outline) and absf(p.global_position.y - museum.ground) < 0.3,
		"inside on the ground floor (y %.2f, floor %.2f)" % [p.global_position.y, museum.ground])

	# Up the switchback stairs, two floors.
	var core: Dictionary = museum.core
	var s: Vector2 = core.start
	var d: Vector2 = core.along
	var n: Vector2 = core.inward
	var side_a := n * (Interior.WALL + Interior.FLIGHT_WIDTH / 2.0)
	var side_b := n * (Interior.WALL + Interior.FLIGHT_WIDTH * 1.5 + Interior.FLIGHT_GAP)
	p.global_position = Vector3((s - d * 1.5 + side_a).x, museum.ground + 0.1, (s - d * 1.5 + side_a).y)
	await settle()
	for level in [1, 2]:
		var ok: bool = await walk_to(s + d * (Interior.RUN + 0.7) + side_a)
		ok = ok and await walk_to(s + d * (Interior.RUN + 0.7) + side_b)
		ok = ok and await walk_to(s - d * 1.5 + side_b)
		await settle()
		t.check(ok and absf(p.global_position.y - museum.levels[level]) < 0.3, "stairs reach floor %d (y %.2f, want %.2f)" % [level + 1, p.global_position.y, museum.levels[level]])
		ok = await walk_to(s - d * 1.5 + side_a)
		t.check(ok, "walk round to the next flight")

	# Walls and floors hold.
	var space := world.get_world_3d().direct_space_state
	var blocked := 0
	var tried := 0
	for i in outline.size():
		var f := Interior.edge_frame(outline, i)
		var has_door := false
		for dd in museum.doors:
			has_door = has_door or dd.edge == i
		if has_door or f[4] < 2.0:
			continue
		var mid: Vector2 = f[0] + f[2] * (f[4] / 2.0)
		var y: float = museum.ground + 0.5
		var q := PhysicsRayQueryParameters3D.create(Vector3((mid + f[3] * 2.0).x, y, (mid + f[3] * 2.0).y), Vector3((mid - f[3] * 2.0).x, y, (mid - f[3] * 2.0).y))
		q.exclude = [p.get_rid()]
		tried += 1
		if not space.intersect_ray(q).is_empty():
			blocked += 1
	t.check(tried > 0 and blocked == tried, "walls stop you below the windows (%d of %d)" % [blocked, tried])
	var drop: Vector2 = door.pos - door.out * 3.0
	p.global_position = Vector3(drop.x, museum.levels[1] + 1.5, drop.y)
	await settle(60)
	t.check(absf(p.global_position.y - museum.levels[1]) < 0.3, "an upper floor holds you (y %.2f)" % p.global_position.y)

	# Bot paths go through doorways, never through walls.
	var nav := BotNav.new()
	var outlines: Array = []
	for e in World.load_data().buildings:
		outlines.append(World.points(e.pts))
	for dd in museum.doors:
		if not dd.stair.is_empty():
			outlines.append(dd.stair.footprint)
	var box := Rect2(outline[0], Vector2.ZERO)
	for q in outline:
		box = box.expand(q)
	nav.build(box.grow(40.0), outlines, [], 1.0, [museum])
	var from: Vector2 = Vector2(foot.x, foot.z) + door.out * 8.0
	var target: Vector2 = museum.doors[(museum.doors.find(door) + 1) % museum.doors.size()].pos - museum.doors[(museum.doors.find(door) + 1) % museum.doors.size()].out * 4.0
	var path := nav.path(from, target)
	t.check(not path.is_empty() and Geometry2D.is_point_in_polygon(path[path.size() - 1], outline), "a bot path leads inside")
	var bad := 0
	var at: Vector2 = from
	for w in path:
		for i in outline.size():
			var hit: Variant = Geometry2D.segment_intersects_segment(at, w, outline[i], outline[(i + 1) % outline.size()])
			if hit == null:
				continue
			var near_door := false
			for dd in museum.doors:
				near_door = near_door or (hit as Vector2).distance_to(dd.pos) < Interior.DOOR_WIDTH / 2.0
			if not near_door:
				bad += 1
		at = w
	t.check(bad == 0, "the path crosses walls only in doorways (%d bad)" % bad)
	# From outside to outside round the building still works.
	t.check(not nav.path(from, from + Vector2(60, 0)).is_empty(), "outside paths still work")
