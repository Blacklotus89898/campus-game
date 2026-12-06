extends RefCounted

func run(t) -> void:
	var sites: Array = [Vector3(-60, 0, -40), Vector3(50, 0, -30)]
	var defenders: Array = [Vector3(0, 0, -35)]
	var area := Game.small_area_of(sites, defenders)
	var centre: Vector2 = area[0]
	var radius: float = area[1]
	var inside := true
	for p: Vector3 in sites + defenders:
		inside = inside and centre.distance_to(Vector2(p.x, p.z)) < radius - 20.0
	for i in 8:
		var sp := Game.start_spot(i)
		inside = inside and centre.distance_to(Vector2(sp.x, sp.z)) < radius - 20.0
	t.check(inside, "sites and both spawns are well inside the area (r %d)" % radius)
	t.check(Game.clamp_to_area(Vector3(1, 2, 3), [Vector2.ZERO, 0.0]) == Vector3(1, 2, 3), "no limit: nothing moves")
	var kept := Game.clamp_to_area(Vector3(200, 5, 0), [Vector2.ZERO, 50.0])
	t.check(kept.y == 5.0 and Vector2(kept.x, kept.z).length() < 50.0 and kept.x > 49.0, "outside is pulled back to the edge")
	t.check(Game.clamp_to_area(Vector3(10, 0, 10), [Vector2.ZERO, 50.0]) == Vector3(10, 0, 10), "inside stays")

	# In a game: only in Strike with the small area chosen.
	var g := Game.new()
	t.root.add_child(g)
	await t.frames(3)
	t.check(g.play_area()[1] == 0.0, "free-for-all: whole campus")
	g.net.strike_mode = true
	g.net.strike.small = true
	var area2 := g.play_area()
	t.check(area2[1] > 50.0, "Strike small: an area")
	g.player.global_position = Vector3(area2[0].x + area2[1] + 30.0, 5.0, area2[0].y)
	g._keep_in_area()
	t.check(Vector2(g.player.global_position.x, g.player.global_position.z).distance_to(area2[0]) <= area2[1], "a player outside is put back")
	t.check(g.area_ring != null and g.area_ring.visible, "the red ring shows")
	g.net.strike.small = false
	g._keep_in_area()
	t.check(not g.area_ring.visible, "and hides again")
	g.queue_free()
	await t.frames(2)
