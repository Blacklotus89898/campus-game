extends RefCounted

const PORT := 17787

func run(t) -> void:
	# Jump and aim up.
	t.root.add_child(World.make_block("g", Vector3(0, -0.5, 0), Vector3(50, 1, 50), Color.GRAY))
	var p := Player.new()
	p.active = false
	t.root.add_child(p)
	await t.frames(30)
	for i in 30:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	var max_y := 0.0
	for i in 40:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60, i == 0)
		max_y = maxf(max_y, p.position.y)
	t.check(max_y > 0.9 and max_y < 1.3, "a jump of about 1.1 m, peak %f m" % max_y)
	p.frozen = true
	await t.frames(20)
	var base := p.position.y
	max_y = 0.0
	for i in 20:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60, true)
		max_y = maxf(max_y, p.position.y - base)
	t.check(max_y < 0.05, "frozen players cannot jump")
	var cam := FollowCamera.new()
	cam.look(Vector2(0, -100000))
	t.check(cam.pitch == FollowCamera.MIN_PITCH and FollowCamera.MIN_PITCH < 0.0, "the camera can look up")
	cam.free()

	# Bomb sites and defender spots are on open ground.
	var game := Game.new()
	t.root.add_child(game)
	var outlines: Array = []
	for e in World.load_data().buildings:
		outlines.append(World.points(e.pts))
	t.check(game.sites.size() == 2 and game.defender_spots.size() == 8, "two sites, eight defender spots")
	var all_spots: Array = game.sites + game.defender_spots
	for s: Vector3 in all_spots:
		t.check(Strike._clear(Vector2(s.x, s.z), outlines, 2.0), "spot %s is on open ground" % str(s))
	t.check(game.sites[0].distance_to(game.sites[1]) > 30.0, "sites are apart")
	game.free()

	# Walls over the network.
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(12, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(12, 0.1, 29)) < 1.5)
	var spot := Vector3(6, 1.25, 29)
	t.check(host.net.walling.host_wall(a_id, spot, PI / 2), "wall placed")
	t.check(await h.wait_until(func(): return host.wall_nodes.size() == 1 and a.wall_nodes.size() == 1), "wall exists on every peer")
	t.check(host.net.walling.host_wall(a_id, spot + Vector3(0, 0, 3), 0.0) and host.net.walling.host_wall(a_id, spot + Vector3(0, 0, -3), 0.0), "three walls allowed")
	t.check(not host.net.walling.host_wall(a_id, spot + Vector3(0, 0, 6), 0.0), "fourth wall refused")
	t.check(not host.net.walling.host_wall(1, Vector3(100, 1, 100), 0.0), "far away wall refused")
	t.check(not host.net.walling.host_wall(1, Vector3(NAN, 1, 0), 0.0), "NaN wall refused")
	# Walls stop bullets.
	host.player.slow_left = 0.0
	var before: int = host.net.scores.get(a_id, 0)
	host.net.hoppers.clear()
	t.check(host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3(-1, 0, 0), NetSession.now() + 50.0), "shot fired at the host through the wall line")
	t.check(host.net.scores.get(a_id, 0) == before and host.player.slow_left == 0.0, "the wall took the bullet")
	# A late joiner gets the walls; a new round clears them.
	var b := h.join("B", PORT)
	t.check(await h.wait_until(func(): return b.wall_nodes.size() == 3), "late joiner sees the walls")
	host.net.host_new_round()
	t.check(await h.wait_until(func(): return host.wall_nodes.is_empty() and a.wall_nodes.is_empty() and b.wall_nodes.is_empty()), "walls cleared on a new round")
	t.check(host.net.walling.host_wall(a_id, spot, 0.0), "wall count resets each round")
	h.close_all()
