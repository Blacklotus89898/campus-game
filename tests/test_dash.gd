extends RefCounted

func run(t) -> void:
	var floor_body := World.make_block("DashFloor", Vector3(0, -0.5, 500), Vector3(80, 1, 80), Color.GRAY)
	t.root.add_child(floor_body)
	var p := Player.new()
	p.active = false
	t.root.add_child(p)
	p.global_position = Vector3(0, 0.05, 500)
	for i in 20:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	var start := p.global_position
	await t.physics_frame
	p.step(Vector2.ZERO, false, 1.0 / 60, false, false, false, Player.DASH)
	for i in 40:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	var moved := Vector2(p.global_position.x - start.x, p.global_position.z - start.z)
	t.check(moved.length() > Player.DASH_FAR - 1.0 and moved.length() < Player.DASH_FAR + 1.0, "a dash goes about %d m (%.1f)" % [Player.DASH_FAR, moved.length()])
	t.check(moved.normalized().dot(Vector2(0, -1)) > 0.95, "straight ahead with no stick")
	var before := p.global_position
	p.step(Vector2.ZERO, false, 1.0 / 60, false, false, false, Player.DASH)
	for i in 20:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	t.check(p.global_position.distance_to(before) < 0.5, "not again straight away")
	for i in int(Player.DASH_WAIT * 60):
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	var low := p.global_position
	var top := low.y
	p.step(Vector2(1, 0), false, 1.0 / 60, false, true, false, Player.DASH_HIGH)
	for i in 60:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
		top = maxf(top, p.global_position.y)
	t.check(top - low.y > Player.DASH_UP - 1.0, "with jump held it goes up (%.1f m)" % (top - low.y))
	t.check(p.global_position.x - low.x > 2.0, "and along the stick (%.1f m)" % (p.global_position.x - low.x))
	p.frozen = true
	p.dash_wait = 0.0
	t.check(not p.try_dash(Vector2.ZERO, false), "no dashing in the warm-up")
	p.frozen = false
	p.set_crouch(true)
	t.check(not p.try_dash(Vector2.ZERO, false), "or crouched")
	t.check(NetSession.MAX_FOOT_SPEED * 1.0 + NetSession.MOVE_SLACK > Player.DASH_FAR + Player.RUN * (1.0 - Player.DASH_TIME), "the host's speed check allows a dash")
	p.queue_free()
	floor_body.queue_free()
