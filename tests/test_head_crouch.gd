extends RefCounted

const PORT := 17791

func run(t) -> void:
	# Weapon cone and the scope circle (pure).
	t.check(Weapon.spread_of(Weapon.PISTOL, false, false, true) < Weapon.spread_of(Weapon.PISTOL, false, false), "crouching tightens the cone")
	t.check(is_equal_approx(Weapon.spread_of(Weapon.SNIPER, false, true, true), Weapon.spread_of(Weapon.SNIPER, false, true) * Paint.CROUCH_SPREAD), "crouch and scope stack")
	t.check(ScopeOverlay.radius_for(Vector2(1600, 900)) == 900 * ScopeOverlay.RADIUS, "scope circle fits the short side")

	# Crouching shrinks the body and the head moves down.
	var floor_block := World.make_block("hc floor", Vector3(0, -0.5, 0), Vector3(30, 1, 30), Color.GRAY)
	t.root.add_child(floor_block)
	var p := Player.new()
	p.active = false
	t.root.add_child(p)
	for i in 10:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	var stand_head := p.head_line()
	for i in 10:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60, false, true, true)
	t.check(p.crouching and p.height == Player.CROUCH_HEIGHT and p.head_line() < stand_head, "crouch lowers the head")
	var q := p.speed_factor()
	t.check(is_equal_approx(q, Player.CROUCH_SPEED), "crouch is slower")
	p.step(Vector2(0, -1), true, 1.0 / 60, true, true, true)
	t.check(p.velocity.y <= 0.0, "no jumping while crouched")
	for i in 10:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	t.check(not p.crouching and p.height == Player.HEIGHT, "let go: stands up")
	# A low ceiling keeps you crouched.
	t.root.add_child(World.make_block("hc roof", Vector3(0, 1.6, 0), Vector3(4, 0.2, 4), Color.GRAY))
	p.set_crouch(true)
	await t.physics_frame
	p.set_crouch(false)
	t.check(p.crouching, "cannot stand under a low roof")

	# Headshots over the network (Strike).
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
	s.phase = Strike.LIVE
	s.left = 90.0
	s.weapon[1] = Weapon.PISTOL
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(6, 0.1, 29)
	await h.wait_until(func(): return host.remotes[a_id].global_position.distance_to(Vector3(6, 0.1, 29)) < 0.5)
	var at := NetSession.now() + 300.0
	var shoot := func(y: float) -> int:
		s.hp[a_id] = Strike.HP
		host.net.history.clear()
		host.net.hoppers.clear()
		at += 5.0
		host.net.rng.seed = 3
		host.net.host_fire(1, Vector3(0, y, 29), Vector3(1, 0, 0), at)
		return Strike.HP - s.hp[a_id]
	var body: int = await shoot.call(1.0)
	var head: int = await shoot.call(1.75)
	t.check(body > 0, "body shot hurts (%d)" % body)
	t.check(head == int(body * Paint.HEAD_MULT), "head does %d x (%d vs %d)" % [Paint.HEAD_MULT, head, body])
	# Crouched target: the same height that was a body shot is now over the head's line, and a low shot is a head shot.
	host.remotes[a_id].set_crouch(true)
	await t.physics_frame
	var low_head: int = await shoot.call(0.9)
	t.check(low_head == head, "a crouched player is hit in the head lower down (%d)" % low_head)
	var over: int = await shoot.call(1.6)
	t.check(over == 0, "a crouched player is smaller: a shot over them misses")
	# The crouch flag travels on the state.
	a.player.set_crouch(true)
	t.check(await h.wait_until(func(): return host.remotes[a_id].crouching), "others see you crouch")
	h.close_all()
