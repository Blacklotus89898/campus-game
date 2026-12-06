extends RefCounted
# Jumps: coyote time, buffered presses, short hops; climbing onto crates but not over tall walls.

func _player(t, at: Vector3) -> Player:
	var p := Player.new()
	p.active = false
	t.root.add_child(p)
	p.global_position = at
	for i in 20:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	return p

# Walk forward (-z) for `frames`, pressing jump on frame `press` and holding it for `hold` frames.
func _run(t, p: Player, frames: int, press: int, hold: int) -> float:
	var top := p.global_position.y
	for i in frames:
		await t.physics_frame
		p.step(Vector2(0, -1), false, 1.0 / 60, i == press, i >= press and i < press + hold)
		top = maxf(top, p.global_position.y)
	return top

func run(t) -> void:
	var ground := World.make_block("g", Vector3(0, -0.5, 0), Vector3(80, 1, 80), Color.GRAY)
	t.root.add_child(ground)
	# Short hop vs full jump.
	var p: Player = await _player(t, Vector3(-30, 0.1, 30))
	var full := 0.0
	var short := 0.0
	for i in 50:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60, i == 0, true)
		full = maxf(full, p.global_position.y)
	for i in 40:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	for i in 50:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60, i == 0, i < 3)
		short = maxf(short, p.global_position.y)
	t.check(full > 0.95 and short < full * 0.7, "tap for a short hop (%.2f m), hold for a full jump (%.2f m)" % [short, full])
	p.queue_free()

	# Crate 1.6 m: jump at it and climb on top.
	var crate := World.make_block("crate", Vector3(0, 0.8, -4), Vector3(2, 1.6, 2), Color.BROWN)
	t.root.add_child(crate)
	p = await _player(t, Vector3(0, 0.1, 0))
	var climbed := [false]
	p.mantled.connect(func(): climbed[0] = true)
	await _run(t, p, 40, 12, 40)
	t.check(climbed[0] and p.global_position.y > 1.5, "climbed onto a crate (feet at %.2f)" % p.global_position.y)
	p.queue_free()

	# Strike wall 2.5 m: no.
	var wall := World.make_block("wall", Vector3(20, 1.25, -4), Paint.WALL_SIZE, Color.WHITE)
	t.root.add_child(wall)
	p = await _player(t, Vector3(20, 0.1, 0))
	await _run(t, p, 60, 12, 60)
	t.check(p.global_position.y < 0.5 and p.global_position.z > -3.6, "a 2.5 m wall is too tall to climb (at %s)" % p.global_position)
	p.queue_free()

	# Coyote time: jump a moment after walking off a ledge still works.
	var ledge := World.make_block("ledge", Vector3(-20, 1.5, 0), Vector3(4, 3, 4), Color.GRAY)
	t.root.add_child(ledge)
	p = await _player(t, Vector3(-20, 3.1, 1.2))
	var left_at := -1
	var jumped := [false]
	p.jumped.connect(func(): jumped[0] = true)
	for i in 40:
		await t.physics_frame
		var press := left_at >= 0 and i == left_at + 4
		p.step(Vector2(0, 1), false, 1.0 / 60, press, true)
		if left_at < 0 and not p.is_on_floor():
			left_at = i
	t.check(left_at > 0 and jumped[0], "a jump just after walking off an edge still works")
	# Too late: no jump.
	p.global_position = Vector3(-20, 3.1, 1.2)
	p.velocity = Vector3.ZERO
	for i in 20:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	jumped[0] = false
	left_at = -1
	for i in 40:
		await t.physics_frame
		p.step(Vector2(0, 1), false, 1.0 / 60, left_at >= 0 and i == left_at + 20, false)
		if left_at < 0 and not p.is_on_floor():
			left_at = i
	t.check(not jumped[0], "no jumping long after leaving the ground")
	p.queue_free()

	# Buffered: pressed just before landing, it jumps on landing.
	p = await _player(t, Vector3(30, 0.1, 30))
	p.global_position.y = 1.0
	jumped[0] = false
	p.jumped.connect(func(): jumped[0] = true)
	var pressed := false
	for i in 60:
		await t.physics_frame
		var press := not pressed and p.global_position.y < 0.35 and p.velocity.y < 0.0
		pressed = pressed or press
		p.step(Vector2.ZERO, false, 1.0 / 60, press, true)
	t.check(pressed and jumped[0], "a jump pressed just before landing happens on landing")
	p.queue_free()
	for n in [ground, crate, wall, ledge]:
		n.queue_free()
