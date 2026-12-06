extends RefCounted

func box(t, pos: Vector3, size: Vector3) -> void:
	t.root.add_child(World.make_block("b", pos, size, Color.GRAY))

func run(t) -> void:
	t.check(is_equal_approx(Player.planar_velocity(Vector2(0, -1), false).z, -5.0), "walk speed")
	t.check(is_equal_approx(Player.planar_velocity(Vector2(0, -1), true).length(), 9.0), "run speed")
	t.check(is_equal_approx(Player.planar_velocity(Vector2(1, -1), false).length(), 5.0), "diagonal not faster")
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
