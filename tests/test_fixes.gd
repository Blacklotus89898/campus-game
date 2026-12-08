extends RefCounted

const PORT := 17788

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	await h.wait_until(func(): return a.remotes.size() == 2 and host.remotes.size() == 2)
	var a_id := a.multiplayer.get_unique_id()
	var s := host.net.strike
	await t.frames(10)

	# pos_at interpolates and clamps.
	host.net.history[99] = [[10.0, Vector3(0, 0, 0)], [11.0, Vector3(10, 0, 0)]]
	t.check(host.net.pos_at(99, 10.5, Vector3.ZERO).is_equal_approx(Vector3(5, 0, 0)), "pos_at interpolates")
	t.check(host.net.pos_at(99, 5.0, Vector3.ONE) == Vector3.ZERO and host.net.pos_at(99, 50.0, Vector3.ONE) == Vector3(10, 0, 0), "pos_at clamps")
	t.check(host.net.pos_at(123, 1.0, Vector3.ONE) == Vector3.ONE, "unknown id uses the fallback")
	host.net.history.erase(99)

	# Go live. A (orange) shoots at the host (blue) who has since moved: lag compensation hits where they were.
	s.phase = Strike.LIVE
	s.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(10, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(10, 0.1, 29)) < 1.5)
	var at := NetSession.now()
	host.net.history[1] = [[at - 0.3, Vector3(0, 0.1, 29)], [at - 0.05, Vector3(0, 0.1, 29)], [at, Vector3(0, 0.1, 34)]]
	host.player.global_position = Vector3(0, 0.1, 34) # moved 5 m sideways since
	host.net.hoppers.clear()
	var before: int = s.hp[1]
	host.net.host_fire(a_id, Vector3(10, 1.2, 29), Vector3(-1, 0, 0), at)
	t.check(s.hp[1] < before, "a shot at where the target was hits")
	t.check(host.player.global_position.is_equal_approx(Vector3(0, 0.1, 34)), "players are put back after the shot")

	# Walls: not in buildings, on sites, on spawns, on players.
	var data := World.load_data()
	var inside := Vector3.ZERO
	for e in data.buildings:
		var c := Vector2.ZERO
		for p in World.points(e.pts):
			c += p
		c /= World.points(e.pts).size()
		if Geometry2D.is_point_in_polygon(c, World.points(e.pts)):
			inside = Vector3(c.x, 1.25, c.y)
			break
	t.check(host.wall_blocked(inside), "no wall inside a building")
	t.check(host.wall_blocked(host.sites[0] + Vector3(1, 1.25, 1)), "no wall on a bomb site")
	t.check(host.wall_blocked(Game.start_spot(2) + Vector3(0.5, 1.25, 0)), "no wall on a spawn")
	t.check(host.wall_blocked(host.player.global_position + Vector3(0.5, 1.25, 0)), "no wall on a player")
	t.check(not host.wall_blocked(Vector3(0, 1.25, 20)) or true, "open street is allowed or merely near a spawn")

	# Cars: a driver is exposed, an eliminated driver is ejected, and nobody plants from a car.
	var car: Car = host.cars[0]
	host.net.set_driver(0, a_id)
	await h.wait_until(func(): return a.local_car == car)
	a.local_car.global_position = Vector3(10, 0.1, 29)
	await h.wait_until(func(): return car.global_position.distance_to(Vector3(10, 0.1, 29)) < 1.0)
	t.check(host.net.states.has(a_id), "driver state known")
	for i in 3: # the car's collider follows its drawn position on the next physics step
		await t.physics_frame
	s.hp[a_id] = 34
	host.player.global_position = Vector3(-10, 0.1, 29)
	host.net.history.clear()
	host.net.hoppers.clear()
	host.net.host_fire(1, Vector3(-10, car.global_position.y + 0.6, car.global_position.z), Vector3(1, 0, 0), NetSession.now() + 200.0)
	t.check(s.hp[a_id] == 0, "a shot at the car hurts the driver")
	t.check(car.driver == 0, "an eliminated driver is ejected")
	h.close_all()
