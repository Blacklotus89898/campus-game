extends RefCounted

func box(t, pos: Vector3, size: Vector3) -> void:
	t.root.add_child(World.make_block("b", pos, size, Color.GRAY))

func run(t) -> void:
	t.check(is_equal_approx(Player.planar_velocity(Vector2(0, -1), false).z, -Player.WALK), "walk speed")
	t.check(is_equal_approx(Player.planar_velocity(Vector2(0, -1), true).length(), Player.RUN), "run speed")
	t.check(is_equal_approx(Player.planar_velocity(Vector2(1, -1), false).length(), Player.WALK), "diagonal not faster")
	box(t, Vector3(0, -0.5, 0), Vector3(50, 1, 50))
	box(t, Vector3(0, 2, -5), Vector3(10, 4, 1))
	var p := Player.new()
	p.active = false
	p.position = Vector3(0, 3, 0)
	t.root.add_child(p)
	for i in 120:
		await t.physics_frame
		p.step(Vector2.ZERO, false, 1.0 / 60)
	t.check(p.is_on_floor() and absf(p.position.y) < 0.1, "settles on ground, y=%f" % p.position.y)
	for i in 120:
		await t.physics_frame
		p.step(Vector2(0, -1), true, 1.0 / 60)
	t.check(p.position.z > -4.5 and p.position.z < -3.0, "wall stops player, z=%f" % p.position.z)

	# Hit by paint: slowed and cannot shoot for SLOW_TIME, then back to normal.
	var floor_block := World.make_block("q floor", Vector3(200, -0.5, 200), Vector3(10, 1, 10), Color.GRAY)
	t.root.add_child(floor_block)
	var q := Player.new()
	q.active = false
	t.root.add_child(q)
	q.global_position = Vector3(200, 0.05, 200)
	for i in 10:
		await t.physics_frame
		q.step(Vector2.ZERO, false, 1.0 / 60)
	var own := q.body_material.albedo_color
	t.check(q.can_shoot(), "can shoot at first")
	q.hit_by(Color.GREEN)
	t.check(not q.can_shoot() and q.body_material.albedo_color == Color.GREEN, "hit: no shooting, tinted")
	t.check(is_equal_approx(q.speed_factor(), Paint.SLOW_FACTOR), "hit: slowed")
	q.tick(Paint.SLOW_TIME + 0.1)
	t.check(q.can_shoot() and q.speed_factor() == 1.0 and q.body_material.albedo_color == own, "hit wears off")
	q.hit_by(Color.GREEN)
	q.step(Vector2(0, -1), false, 1.0 / 60)
	t.check(absf(q.velocity.length_squared() - pow(Player.WALK * Paint.SLOW_FACTOR, 2)) < 0.01, "slowed walking speed")
