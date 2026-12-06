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
