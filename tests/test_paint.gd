extends RefCounted

func run(t) -> void:
	var h := Paint.Hopper.new()
	var fired := 0
	var now := 0.0
	while h.try_fire(now) and fired < 100:
		fired += 1
		now += Paint.COOLDOWN
	t.check(fired > Paint.HOPPER_SIZE and fired < 20, "holding fire runs the hopper dry, fired=%d" % fired)
	t.check(not h.try_fire(now), "empty hopper refuses")
	t.check(h.try_fire(now + Paint.REFILL + 0.01), "refill gives a shot back")
	t.check(h.shots(now + 100.0) == Paint.HOPPER_SIZE, "refill is capped")
	var h2 := Paint.Hopper.new()
	t.check(h2.try_fire(0.0), "first shot")
	t.check(not h2.try_fire(0.1), "cooldown refuses")
	t.check(h2.try_fire(0.3), "fires after cooldown")
	var g := Paint.ScoreGate.new()
	t.check(g.try_score(2, 0.0), "first hit scores")
	t.check(not g.try_score(2, 2.9), "same victim within 3 s")
	t.check(g.try_score(2, 3.0), "same victim after 3 s")
	t.check(g.try_score(3, 0.5), "other victim unaffected")
	var g2 := Paint.ScoreGate.new()
	g2.gap = Paint.NUDGE_GAP
	t.check(g2.try_score(1, 0.0) and not g2.try_score(1, 0.3) and g2.try_score(1, 0.6), "custom gap")
	# Car footprint: facing +X (yaw -90 degrees), a 2 x 4 box.
	var yaw := -PI / 2
	t.check(Paint.car_hits(Vector3.ZERO, yaw, Vector3(2.2, 0, 0)), "walker in front is hit")
	t.check(Paint.car_hits(Vector3.ZERO, yaw, Vector3(-2.2, 0, 1.0)), "walker behind is hit")
	t.check(not Paint.car_hits(Vector3.ZERO, yaw, Vector3(3.0, 0, 0)), "walker 3 m ahead is not hit")
	t.check(not Paint.car_hits(Vector3.ZERO, yaw, Vector3(0, 0, 2.0)), "walker 2 m beside is not hit")
	t.check(not Paint.car_hits(Vector3.ZERO, yaw, Vector3(0, 3.0, 0)), "walker on a roof above is not hit")
