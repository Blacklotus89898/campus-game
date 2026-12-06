extends RefCounted
# Bots lob throwables where they mean to, and aim worse far away.

func run(t) -> void:
	var ground := World.make_block("g", Vector3(0, -0.5, 0), Vector3(200, 1, 200), Color.GRAY)
	t.root.add_child(ground)
	await t.frames(3)
	var space := ground.get_world_3d().direct_space_state
	for d in [10.0, 15.0, 20.0]:
		var from := Vector3(0, 1.4, 0)
		var to := Vector3(d * 0.6, 0, -d * 0.8)
		var points := Throwable.flight(from, Bot.best_lob(from, to, space), space, [])
		var land: Vector3 = points[points.size() - 1]
		t.check(Vector2(land.x - to.x, land.z - to.z).length() < 4.0, "a lob of %d m lands near the aim point (%.1f m off)" % [d, Vector2(land.x - to.x, land.z - to.z).length()])
	var dir := Bot.lob_dir(Vector3.ZERO, Vector3(0, 0, -15))
	t.check(dir.y > 0.0 and dir.z < 0.0 and is_equal_approx(dir.length(), 1.0), "lobs go up and forward")
	t.check(Bot.AIM_FALLOFF > 0.0, "aim falls off with distance")
	ground.queue_free()
