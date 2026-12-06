extends RefCounted

func run(t) -> void:
	# Table
	for i in Weapon.TABLE.size():
		var d := Weapon.get_def(i)
		t.check(d.cooldown > 0.0 and d.mag >= 1 and d.damage > 0 and d.pellets >= 1, "weapon %d is sane" % i)
	t.check(Weapon.get_def(99).name == "Pistol" and Weapon.get_def(-1).name == "Pistol" and not Weapon.valid(Weapon.TABLE.size()), "bad ids fall back to the pistol")
	t.check(Weapon.get_def(Weapon.PISTOL).price == 0 and Weapon.get_def(Weapon.PISTOL).damage == Strike.DAMAGE, "pistol is free and does the base damage")

	# Spread stays inside its cone and zero spread is exact.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var worst := 0.0
	for i in 400:
		var v := Weapon.bend(Vector3(0, 0, -1), 0.1, rng)
		worst = maxf(worst, Vector2(v.x, v.y).length() / absf(v.z))
		t.check(is_equal_approx(v.length(), 1.0), "bent direction is a unit vector") if i < 3 else null
	t.check(worst <= 0.1001 and worst > 0.05, "pellets fill the cone (%f)" % worst)
	t.check(Weapon.bend(Vector3(0, 0, -2), 0.0, rng).is_equal_approx(Vector3(0, 0, -1)), "zero spread is exact")
	t.check(Weapon.bend(Vector3.UP, 0.1, rng).length() > 0.99, "straight up works")

	# Hoppers follow their weapon.
	var rapid := Paint.Hopper.new(Weapon.RAPID)
	t.check(rapid.try_fire(100.0) and not rapid.try_fire(100.05) and rapid.try_fire(100.1), "rapid fires every 0.09 s")
	var fired := 0
	var clock := 200.0
	var burst := Paint.Hopper.new(Weapon.RAPID)
	for i in 40:
		clock += 0.1
		if burst.try_fire(clock):
			fired += 1
	t.check(fired >= 20 and fired < 40, "rapid mag runs dry (%d)" % fired)
	var scatter := Paint.Hopper.new(Weapon.SCATTER)
	t.check(scatter.try_fire(1.0) and not scatter.try_fire(1.5) and scatter.try_fire(1.8), "scatter is slow")
	t.check(Paint.Hopper.new().shots(0.0) == Paint.HOPPER_SIZE, "default hopper is the old one")
	# Burst: three quick shots, then a pause.
	var b3 := Paint.Hopper.new(Weapon.BURST)
	var times: Array[float] = []
	var now3 := 50.0
	while now3 < 51.2:
		if b3.try_fire(now3):
			times.append(now3)
		now3 += 0.01
	t.check(times.size() >= 6 and times[2] - times[0] < 0.2 and times[3] - times[2] >= 0.39, "burst fires 3, then waits (%s)" % str(times.slice(0, 4)))
	# Sniper: wild from the hip, exact when scoped; zooms far.
	t.check(Weapon.spread_of(Weapon.SNIPER, false, false) > 0.04 and Weapon.spread_of(Weapon.SNIPER, false, true) < 0.002, "sniper needs the scope")
	t.check(Weapon.aim_zoom(Weapon.SNIPER) > Weapon.aim_zoom(Weapon.PISTOL) * 2.0, "sniper zooms further")
	t.check(is_equal_approx(Weapon.spread_of(Weapon.PISTOL, false, true), Weapon.get_def(Weapon.PISTOL).spread * Paint.AIM_SPREAD), "others halve their spread when aiming")
	t.check(Weapon.get_def(Weapon.SNIPER).damage < Strike.HP, "a sniper hit does not quite eliminate from full health")

	# Money rules.
	var s := Strike.new()
	s.add_player(1, Strike.BLUE)
	s.add_player(2, Strike.ORANGE)
	t.check(s.money[1] == Strike.START_MONEY and s.weapon[1] == Weapon.PISTOL, "start with money and a pistol")
	t.check(s.buy(1, Weapon.RAPID) and s.weapon[1] == Weapon.RAPID and s.money[1] == Strike.START_MONEY - 1500, "buy rapid")
	t.check(not s.buy(1, Weapon.RAPID), "no buying what you hold")
	t.check(not s.buy(1, Weapon.SCATTER), "cannot afford scatter")
	t.check(s.buy(1, Weapon.PISTOL) and s.weapon[1] == Weapon.PISTOL and s.money[1] == Strike.START_MONEY - 1500, "pistol is a free switch")
	t.check(not s.buy(1, 7) and not s.buy(9, Weapon.RAPID), "bad weapon or player refused")
	s.add_money(1, 99999)
	t.check(s.money[1] == Strike.MAX_MONEY, "money is capped")
	s.add_money(77, 5)
	t.check(not s.money.has(77), "no money for strangers")
	s.start_round()
	s.phase = Strike.LIVE
	t.check(not s.buy(1, Weapon.SCATTER), "no buying once live")

	# Round rewards.
	s.money[1] = 0
	s.money[2] = 0
	s.hp[1] = 0
	s.tick(0.1) # blue (the defender in round 1) has no one alive: orange wins
	t.check(s.phase == Strike.OVER and s.money[2] == Strike.WIN_BONUS and s.money[1] == Strike.LOSS_BONUS, "win and loss bonus (%d / %d)" % [s.money[2], s.money[1]])

	# Healing.
	var h := Strike.new()
	h.add_player(1, Strike.BLUE)
	h.add_player(2, Strike.ORANGE)
	t.check(not h.heal(1), "no healing in warm-up")
	h.start_round()
	h.phase = Strike.LIVE
	t.check(not h.heal(1), "no healing at full health")
	h.hp[1] = 40
	t.check(h.heal(1) and h.hp[1] == 90, "heal adds 50")
	h.hp[1] = 80
	t.check(h.heal(1) and h.hp[1] == Strike.HP, "heal stops at max")
	h.hp[1] = 0
	t.check(not h.heal(1), "the eliminated stay out")

	# Sync.
	var c := Strike.new()
	c.from_dict(s.to_dict())
	t.check(c.money == s.money and c.weapon == s.weapon, "money and weapons sync")

	# Match reset gives everyone a fresh start.
	s.match_over = true
	s.weapon[1] = Weapon.RAPID
	s.phase = Strike.OVER
	s.left = 0.01
	s.tick(0.1)
	t.check(s.money[1] == Strike.START_MONEY and s.weapon[1] == Weapon.PISTOL, "new match resets money and weapons")
