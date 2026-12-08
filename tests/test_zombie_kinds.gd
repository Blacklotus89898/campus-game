extends RefCounted

func run(t) -> void:
	var kinds_1 := []
	var kinds_2 := []
	var kinds_5 := []
	for i in 8:
		kinds_1.append(Strike.zombie_kind(i, 1))
		kinds_2.append(Strike.zombie_kind(i, 2))
		kinds_5.append(Strike.zombie_kind(i, 5))
	t.check(not kinds_1.has(Strike.RUNNER) and not kinds_1.has(Strike.BRUTE), "wave 1: walkers only")
	t.check(kinds_2.has(Strike.RUNNER) and not kinds_2.has(Strike.BRUTE), "wave 2: runners join")
	t.check(kinds_5[0] == Strike.BOSS and kinds_5.has(Strike.BRUTE) and kinds_5.count(Strike.BOSS) == 1, "wave 5: one boss, brutes too")

	var s := Strike.new()
	s.zombies = true
	s.round_no = 5
	s.teams = {1: Strike.SURVIVORS, 1900000000: Strike.ZOMBIES, 1900000001: Strike.ZOMBIES, 1900000003: Strike.ZOMBIES}
	t.check(s.kind_of(1) == -1 and s.kind_of(1900000000) == Strike.BOSS and s.kind_of(1900000001) == Strike.RUNNER, "every peer works out the same kinds from the teams")
	t.check(s.start_hp(1900000000) == int(Strike.zombie_hp(5) * 8.0) and s.start_hp(1900000001) < Strike.zombie_hp(5) and s.start_hp(1) == Strike.HP, "kinds have their own health")

	var p := Player.new()
	t.root.add_child(p)
	await t.frames(1)
	p.set_size(1.9)
	t.check(is_equal_approx(p.height, Player.HEIGHT * 1.9) and is_equal_approx(p.figure.scale.x, 1.9) and is_equal_approx((p.collider.shape as CapsuleShape3D).radius, 0.4 * 1.9), "a boss is big, hit box too")
	p.queue_free()
