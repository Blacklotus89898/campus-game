extends RefCounted

const PORT := 17795

func run(t) -> void:
	# Paths go round buildings.
	var nav := BotNav.new()
	var block := PackedVector2Array([Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10), Vector2(-10, 10)])
	nav.build(Rect2(-50, -50, 100, 100), [block], [[Vector2(30, 30), 2.0]])
	t.check(nav.is_blocked(Vector2(0, 0)) and nav.is_blocked(Vector2(30, 30)) and not nav.is_blocked(Vector2(-30, 0)), "buildings and props are blocked")
	var route := nav.path(Vector2(-30, 0), Vector2(30, 0))
	t.check(not route.is_empty() and route[route.size() - 1].is_equal_approx(Vector2(30, 0)), "a path reaches the goal")
	var ok := true
	var at := Vector2(-30, 0)
	for p in route:
		ok = ok and nav.clear_line(at, p)
		at = p
	t.check(ok, "every leg of the path is clear of the building (%d legs)" % route.size())
	t.check(route.size() <= 6, "paths are smoothed (%d points)" % route.size())
	var walled := BotNav.new()
	walled.build(Rect2(-30, -30, 60, 60), [PackedVector2Array([Vector2(-5, -40), Vector2(5, -40), Vector2(5, 40), Vector2(-5, 40)])])
	t.check(walled.path(Vector2(-20, 0), Vector2(20, 0)).is_empty(), "no way through: empty path")
	var start := Time.get_ticks_msec()
	var big := BotNav.new()
	var g0 := Game.new()
	t.root.add_child(g0)
	await t.frames(2)
	var area := Game.small_area_of(g0.sites, g0.defender_spots)
	var reach: float = area[1] + 40.0
	big.build(Rect2(area[0] - Vector2(reach, reach), Vector2(reach, reach) * 2.0), g0.building_outlines)
	var long_route := big.path(Vector2(g0.start_spot(0).x, g0.start_spot(0).z), Vector2(g0.sites[0].x, g0.sites[0].z))
	t.check(not long_route.is_empty(), "the real map: spawn to site A has a path")
	t.check(Time.get_ticks_msec() - start < 4000, "building the real grid and a path is quick (%d ms)" % (Time.get_ticks_msec() - start))
	g0.queue_free()
	await t.frames(2)

	# Bots fill the teams, and clients see them.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.net.bot_fill = 2
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var s := host.net.strike
	t.check(host.net.bots.size() == 3 and s.team_count(Strike.BLUE) == 2 and s.team_count(Strike.ORANGE) == 2, "host alone + fill 2: three bots, 2 v 2")
	t.check(s.can_start(), "so a round can start with nobody else")
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	await h.wait_until(func(): return a.remotes.size() == 3 and host.net.bots.size() == 2, 400)
	t.check(host.net.bots.size() == 2 and s.team_count(Strike.ORANGE) == 2, "a person joining replaces a bot")
	t.check(a.remotes.size() == 3 and a.net.names.values().filter(func(n): return str(n).begins_with("BOT ")).size() == 2, "the client sees the bots by name")
	var bot_ids: Array = host.net.bots.keys()
	var some_bot: int = bot_ids[0]
	var same := func(): return a.remotes.has(some_bot) and a.remotes[some_bot].global_position.distance_to(host.remotes[some_bot].global_position) < 2.0
	t.check(await h.wait_until(same, 200), "bots move on clients too")
	var a_id := a.multiplayer.get_unique_id()
	a.net.leave()
	await h.wait_until(func(): return not host.net.names.has(a_id) and host.net.bots.size() == 3, 400)
	t.check(host.net.bots.size() == 3, "a bot takes the leaver's place")

	# Live: bots walk to their goal, and shoot an enemy they can see.
	var attackers: Array = host.net.bots.keys().filter(func(id): return s.teams[id] == s.attacker_team())
	var defenders: Array = host.net.bots.keys().filter(func(id): return s.teams[id] == s.defender_team())
	t.check(not attackers.is_empty() and not defenders.is_empty(), "bots on both sides")
	# Roof ramps are walls to bots (their sides are): the grid blocks them.
	var ramp_nav := host.net.bot_nav()
	var ramp_cells := 0
	var ramp_blocked := 0
	var nav_rect := Rect2(ramp_nav.origin, Vector2(ramp_nav.cols, ramp_nav.rows) * BotNav.CELL)
	for fp: PackedVector2Array in host.world.ramp_footprints:
		var mid := Vector2.ZERO
		for q in fp:
			mid += q / fp.size()
		if nav_rect.grow(-5.0).has_point(mid):
			ramp_cells += 1
			if ramp_nav.is_blocked(mid):
				ramp_blocked += 1
	t.check(not host.world.ramp_footprints.is_empty(), "the world knows where the ramps are")
	t.check(ramp_cells > 0 and ramp_blocked == ramp_cells, "ramps in the bot area are blocked for bots (%d of %d)" % [ramp_blocked, ramp_cells])
	s.phase = Strike.LIVE
	s.left = 90.0
	s.live_time = 90.0
	s.carrier = attackers[0] # the walker carries the bomb
	host.net.broadcast_strike(false)
	# Keep the host out of the way: far off and hidden.
	host.player.global_position = Vector3(0, 0.1, 400)
	var walker: Bot = host.net.bots[attackers[0]]
	var site: Vector3 = host.sites[walker.plan_site % host.sites.size()]
	var flat_site := Vector2(site.x, site.z)
	var before := Vector2(walker.body.global_position.x, walker.body.global_position.z).distance_to(flat_site)
	await _wait(t, 3.0)
	var after := Vector2(walker.body.global_position.x, walker.body.global_position.z).distance_to(flat_site)
	t.check(after < before - 10.0, "an attacking bot heads for its site (%d m -> %d m)" % [before, after])
	# Put an attacker on the site with nobody near: it plants.
	for id in defenders:
		host.net.bots[id].teleport(Vector3(0, 0.1, 380) + Vector3(randf() * 4.0, 0, 0))
	walker.teleport(site + Vector3.UP * 0.2)
	await _wait(t, Strike.PLANT_TIME + 1.5)
	t.check(s.bomb == Strike.PLANTED, "a bot on the site plants the bomb")
	# A defender bot facing an enemy shoots it.
	s.bomb = Strike.NO_BOMB
	s.progress = 0.0
	s.left = 90.0
	var shooter_id: int = defenders[0]
	var shooter: Bot = host.net.bots[shooter_id]
	var victim_id: int = attackers[0]
	# On the site: open, flat ground (z 29 is off the map, and bots fell there).
	shooter.teleport(site + Vector3(-6, 0.2, 0))
	walker.teleport(site + Vector3(6, 0.2, 0))
	s.hp[victim_id] = Strike.HP
	await _wait(t, 3.0)
	t.check(s.hp.get(victim_id, Strike.HP) < Strike.HP or not s.is_alive(victim_id), "a bot shoots an enemy it sees (hp %d)" % s.hp.get(victim_id, -1))
	# A dropped bomb: an attacking bot goes and picks it up.
	for id in defenders:
		host.net.bots[id].teleport(Vector3(0, 0.1, 380) + Vector3(randf() * 4.0, 0, 0))
	s.hp[victim_id] = Strike.HP
	host.net.broadcast_strike(false) # back in: its collider comes back too (it may have been shot out above)
	await t.physics_frame
	await t.physics_frame
	walker.teleport(site + Vector3(6, 0.2, 0))
	s.carrier = 0
	s.bomb_pos = site + Vector3(-2, 0.1, 0)
	await _wait(t, 3.0)
	t.check(attackers.has(s.carrier), "an attacking bot picks up the dropped bomb (carrier %d)" % s.carrier)
	h.close_all()

# Game time, not wall time: a busy machine (the full test run) runs fewer physics steps a second.
func _wait(t, seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await t.physics_frame
