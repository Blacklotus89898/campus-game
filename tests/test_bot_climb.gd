extends RefCounted

const PORT := 17801

func run(t) -> void:
	# Pure helpers: routes up and down, perches, where am I.
	var g0 := World.new()
	t.root.add_child(g0)
	g0.build()
	var museum: Dictionary = {}
	var index := -1
	for i in g0.interiors.size():
		if g0.interiors[i].id == 20168831:
			museum = g0.interiors[i]
			index = i
	var up := Interior.stair_route(museum, 0, 2)
	var down := Interior.stair_route(museum, 2, 0)
	t.check(up.size() == 8 and down.size() == 8, "two floors up or down: eight stair points each")
	t.check(is_equal_approx(up[up.size() - 1].y, museum.levels[2]) and is_equal_approx(down[down.size() - 1].y, museum.levels[0]), "routes end on the right floor")
	var perches := Interior.perches(museum)
	t.check(perches.size() >= 4, "the museum has window spots upstairs (%d)" % perches.size())
	var spot: Vector3 = perches[0][0]
	t.check(Interior.locate(g0.interiors, spot) == [index, Interior.locate(g0.interiors, spot)[1], false] and Interior.locate(g0.interiors, spot)[1] >= 1, "a window spot is on an upper floor")
	t.check(Interior.locate(g0.interiors, Vector3(0, 0, 900))[0] == -1, "outside is outside")
	g0.queue_free()
	await t.frames(2)

	# A real bot: up to a window on the top floor, and down again for a planted bomb.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.net.bot_fill = 1
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var s := host.net.strike
	var bot_id: int = host.net.bots.keys()[0]
	var bot: Bot = host.net.bots[bot_id]
	s.teams[bot_id] = s.defender_team()
	s.teams[1] = s.attacker_team()
	s.phase = Strike.LIVE
	s.left = 90.0
	s.live_time = 90.0
	s.carrier = 1
	host.player.global_position = Vector3(0, 0.1, 400)
	museum = host.world.interiors[index]
	# The farthest top-floor window it can walk to: round furniture, past the stairwell.
	var top := []
	var exit := Interior.stair_exit(museum)
	var floor_nav := Bot.floor_nav(museum, 2)
	for p in Interior.perches(museum):
		var flat := Vector2(p[0].x, p[0].z)
		if is_equal_approx(p[0].y, museum.levels[2]) and not floor_nav.path(exit, flat).is_empty() and (top.is_empty() or flat.distance_to(exit) > Vector2(top[0].x, top[0].z).distance_to(exit)):
			top = p
	t.check(not top.is_empty() and Vector2(top[0].x, top[0].z).distance_to(exit) > 10.0, "a far top-floor window spot")
	var door: Dictionary = museum.doors[0]
	var start: Vector2 = door.pos + door.out * (12.0 if door.stair.is_empty() else door.stair.length + 6.0)
	bot.teleport(Vector3(start.x, World.height(start.x, start.y) + 0.3, start.y))
	bot.perch = top
	var reached := false
	var lowest_after := INF
	var upper := false
	for i in 60 * 40:
		await t.physics_frame
		s.left = 90.0
		var at := bot.body.global_position
		if at.y > museum.levels[1] - 0.2:
			upper = true
		if upper:
			lowest_after = minf(lowest_after, at.y)
		if at.distance_to(top[0]) < 1.5:
			reached = true
			break
	t.check(reached, "the bot climbs to its window (at %s, want %s)" % [bot.body.global_position, top[0]])
	t.check(lowest_after > museum.levels[1] - 0.6, "once upstairs it never falls back (lowest %.2f)" % lowest_after)
	for i in 60:
		await t.physics_frame
	var look := Vector2(-sin(bot.body.view_yaw), -cos(bot.body.view_yaw))
	t.check(look.dot(top[1]) > 0.9, "it looks out of the window")

	# Bomb planted outside: down the stairs and out.
	s.bomb = Strike.PLANTED
	s.bomb_left = 99.0
	s.bomb_pos = Vector3(start.x, World.height(start.x, start.y), start.y)
	var out := false
	for i in 60 * 40:
		await t.physics_frame
		s.bomb_left = 99.0
		s.left = 90.0
		var at := bot.body.global_position
		if Vector2(at.x, at.z).distance_to(start) < Strike.DEFUSE_RANGE:
			out = true
			break
	t.check(out, "it comes down and out to defuse (at %s)" % bot.body.global_position)
	h.close_all()
