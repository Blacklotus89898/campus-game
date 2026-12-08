extends RefCounted

const PORT := 17794

func run(t) -> void:
	# Rules.
	var s := Strike.new()
	s.add_player(1, Strike.BLUE)
	s.add_player(2, Strike.ORANGE)
	t.check(s.buy(1, Strike.BUY_SMOKE) and s.utility[1] == Strike.SMOKE and s.money[1] == Strike.START_MONEY - 300, "buy a smoke")
	t.check(not s.buy(1, Strike.BUY_FLASH), "one throwable at a time")
	t.check(s.take_utility(1) == Strike.NO_UTILITY, "no throwing in warm-up")
	s.phase = Strike.LIVE
	t.check(not s.buy(2, Strike.BUY_FLASH), "no buying when live")
	t.check(s.take_utility(1) == Strike.SMOKE and s.utility[1] == Strike.NO_UTILITY, "throw uses it up")
	t.check(s.take_utility(1) == Strike.NO_UTILITY, "nothing left")
	var copy := Strike.new()
	s.utility[2] = Strike.FLASH
	s.small = true
	copy.from_dict(s.to_dict())
	t.check(copy.utility[2] == Strike.FLASH and copy.small, "throwables and the area are sent to clients")
	t.check(Throwable.blind_time(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, -5), true) > Throwable.blind_time(Vector3.ZERO, Vector3.BACK, Vector3(0, 0, -5), true), "looking at a flash is worse than looking away")
	t.check(Throwable.blind_time(Vector3.ZERO, Vector3.BACK, Vector3(0, 0, -5), true) > 0.0, "looking away still dazzles a bit")
	t.check(Throwable.blind_time(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, -5), false) == 0.0, "behind a wall: nothing")
	t.check(Throwable.blind_time(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, -50), true) == 0.0, "too far: nothing")
	var clouds := [[Vector3(0, 1, -10), 0.0]]
	t.check(Throwable.smoked(Vector3(0, 1, 0), Vector3(0, 1, -20), clouds), "a line through smoke is hidden")
	t.check(not Throwable.smoked(Vector3(20, 1, 0), Vector3(20, 1, -20), clouds), "beside it is not")

	# Flight: lands on the floor and bounces off a wall.
	t.root.add_child(World.make_block("tfloor", Vector3(0, -50.5, 0), Vector3(200, 1, 200), Color.GRAY))
	t.root.add_child(World.make_block("twall", Vector3(0, -45, -8), Vector3(20, 10, 1), Color.GRAY))
	await t.frames(3)
	var space: PhysicsDirectSpaceState3D = t.root.get_world_3d().direct_space_state
	var points := Throwable.flight(Vector3(0, -48, 0), Vector3(0, 0.3, 1).normalized(), space)
	var last: Vector3 = points[points.size() - 1]
	t.check(points.size() == int(Throwable.FUSE / Throwable.STEP) + 1 and last.y > -50.1 and last.y < -49.0, "flies, then lies on the floor (%s)" % str(last))
	t.check(points.all(func(p): return p.y > -50.1), "never through the floor")
	var bounced := Throwable.flight(Vector3(0, -48, -2), Vector3(0, 0, -1), space)
	t.check(bounced.all(func(p): return p.z > -7.6) and bounced[bounced.size() - 1].z > -7.0, "bounces back off a wall")

	# Network: buy, throw, everyone sees the smoke; flash blinds whoever looks at it.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	await h.wait_until(func(): return a.remotes.size() == 1 and host.remotes.size() == 1 and host.net.strike.teams.size() == 2)
	var a_id := a.multiplayer.get_unique_id()
	var hs := host.net.strike
	await t.frames(10)
	a.net.request_buy(Strike.BUY_SMOKE)
	t.check(await h.wait_until(func(): return a.net.strike.utility.get(a_id, 0) == Strike.SMOKE), "client buys a smoke")
	hs.phase = Strike.LIVE
	hs.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	a.player.global_position = Vector3(0, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(0, 0.1, 29)) < 1.5 and host.remotes[a_id].global_position.distance_to(Vector3(0, 0.1, 29)) < 1.5)
	a.net.throws.request_throw(Vector3(0, 1.6, 29), Vector3(1, 0.3, 0).normalized())
	t.check(await h.wait_until(func(): return a.smokes.size() == 1 and host.smokes.size() == 1, 400), "the smoke goes off for everyone")
	t.check(hs.utility[a_id] == Strike.NO_UTILITY and host.net.throws.smokes.size() == 1, "used up; the host knows where the smoke is")
	var cloud: Vector3 = host.smokes[0][0]
	t.check(cloud.x > 3.0 and absf(cloud.z - 29.0) < 1.0, "it landed where it was thrown (%s)" % str(cloud))
	t.check(not host.net.throws.host_throw(a_id, Vector3(0, 1.6, 29), Vector3.RIGHT), "cannot throw again")
	t.check(not host.net.throws.host_throw(424242, Vector3(0, 1.6, 29), Vector3.RIGHT), "strangers cannot throw")
	t.check(not host.net.throws.host_throw(1, Vector3(0, 1.6, 29), Vector3.RIGHT), "nothing bought, nothing thrown")
	# Flash right in front of the host's camera.
	var cam := host.camera
	host.on_flash(cam.global_position - cam.global_transform.basis.z * 6.0)
	t.check(host.blind_left > 1.0, "a flash in front blinds (%f)" % host.blind_left)
	await t.frames(2)
	t.check(host.flash.color.a > 0.5 and host.flash.color.r > 0.9, "the screen goes white")
	# A new round clears smoke and blindness.
	host.on_round(true)
	t.check(host.smokes.is_empty() and host.net.throws.smokes.is_empty() and host.blind_left == 0.0, "new round: smoke and blindness gone")
	h.close_all()
