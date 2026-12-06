extends RefCounted

func run(t) -> void:
	var game := Game.new()
	t.root.add_child(game)
	await t.frames(3)
	var plan := game.cover_plan
	t.check(plan.size() >= 20, "plenty of cover, got %d" % plan.size())
	var kinds := {}
	for c in plan:
		kinds[c.kind] = true
	t.check(kinds.size() == Cover.KINDS.size(), "every kind of prop is used")
	var spawns: Array = game.defender_spots.duplicate()
	for i in 12:
		spawns.append(Game.start_spot(i))
	for i in plan.size():
		var c: Dictionary = plan[i]
		t.check(Strike._clear(c.pos, game.building_outlines, Cover.BUILDING_GAP - 0.01), "prop %d is clear of buildings" % i)
		for s in game.sites:
			t.check(c.pos.distance_to(Vector2(s.x, s.z)) >= Cover.SITE_CLEAR, "prop %d leaves the site open" % i)
		for s: Vector3 in spawns:
			t.check(c.pos.distance_to(Vector2(s.x, s.z)) >= Cover.SPAWN_GAP, "prop %d leaves spawns open" % i)
		for s in game.pack_spots:
			t.check(c.pos.distance_to(Vector2(s.x, s.z)) >= Cover.PACK_GAP, "prop %d leaves packs open" % i)
		for j in i:
			t.check(c.pos.distance_to(plan[j].pos) >= Cover.MIN_APART, "props %d and %d do not overlap" % [j, i])
	var again := Cover.plan(game.sites, spawns, game.pack_spots, game.building_outlines)
	t.check(again == plan, "the layout is the same every time")
	# A crate stops bullets and exists as a body.
	var crate: Dictionary = plan.filter(func(c): return c.kind == "crate")[0]
	var height: float = World.height(crate.pos.x, crate.pos.y)
	var from := Vector3(crate.pos.x - 6.0, height + 0.8, crate.pos.y)
	var to := Vector3(crate.pos.x + 6.0, height + 0.8, crate.pos.y)
	await t.frames(3)
	var hit := game.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, to))
	t.check(not hit.is_empty() and str(hit.collider.name).begins_with("Cover"), "a bullet at chest height hits cover")
	game.free()
