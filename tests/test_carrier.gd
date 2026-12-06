extends RefCounted
# The bomb has a carrier: only they plant; it drops when they fall; an attacker picks it up.

func run(t) -> void:
	var s := Strike.new()
	s.add_player(10, Strike.BLUE)
	s.add_player(11, Strike.BLUE)
	s.add_player(20, Strike.ORANGE)
	var att := s.attacker_team()
	var attackers: Array = s.teams.keys().filter(func(id): return s.teams[id] == att)
	var defenders: Array = s.teams.keys().filter(func(id): return s.teams[id] != att)
	s.start_round()
	t.check(s.carrier == 0, "nobody carries in the warm-up")
	s.tick(Strike.WARMUP_TIME + 0.1)
	t.check(s.phase == Strike.LIVE and attackers.has(s.carrier), "an attacker gets the bomb when the round goes live")
	var d := s.to_dict()
	var copy := Strike.new()
	copy.from_dict(d)
	t.check(copy.carrier == s.carrier, "the carrier is synced")
	var holder := s.carrier
	s.bomb_pos = Vector3(5, 0, 5)
	t.check(not s.try_pick_up(defenders[0], Vector3(5, 0, 5)), "no taking it from the carrier")
	# The carrier falls: the bomb drops where they were.
	s.hp[holder] = 0
	s.tick(0.1)
	t.check(s.carrier == 0, "it drops when the carrier is out")
	t.check(not s.try_pick_up(defenders[0], Vector3(5, 0, 5)), "defenders cannot pick it up")
	t.check(not s.try_pick_up(holder, Vector3(5, 0, 5)), "the fallen carrier cannot either")
	if attackers.size() > 1:
		var other: int = attackers[0] if attackers[0] != holder else attackers[1]
		t.check(not s.try_pick_up(other, Vector3(9, 0, 5)), "too far away to pick up")
		t.check(s.try_pick_up(other, Vector3(5.5, 0, 5.5)), "a teammate walking over it picks it up")
		t.check(s.carrier == other, "and carries it")
	# Leaving with the bomb drops it too.
	var c2 := s.carrier
	if c2 != 0:
		s.remove_player(c2)
		t.check(s.carrier == 0, "the carrier leaving drops it")
	# The carrier changes between rounds.
	var s2 := Strike.new()
	s2.add_player(1, Strike.BLUE)
	s2.add_player(2, Strike.BLUE)
	s2.add_player(3, Strike.ORANGE)
	s2.add_player(4, Strike.ORANGE)
	s2.start_round()
	var first := s2.pick_carrier()
	s2.round_no = 2
	t.check(s2.pick_carrier() != first, "the next round someone else carries")
	s2.start_round()
	t.check(s2.carrier == 0, "a new round clears the carrier")

	# Match stats and the MVP.
	var m := Strike.new()
	m.add_player(1, Strike.BLUE)
	m.add_player(2, Strike.ORANGE)
	m.add_player(3, Strike.BLUE)
	m.start_round()
	m.tick(Strike.WARMUP_TIME + 0.1)
	var a_team := m.attacker_team()
	var shooter: int = m.teams.keys().filter(func(id): return m.teams[id] == a_team)[0]
	var target: int = m.teams.keys().filter(func(id): return m.teams[id] != a_team)[0]
	for i in 3:
		m.damage(shooter, target)
	t.check(m.stats[shooter][0] == 1 and m.stats[target][1] == 1, "a kill and a death are counted")
	m.carrier = shooter
	m.use(0, false, Strike.PLANT_TIME + 0.1)
	t.check(m.bomb == Strike.PLANTED and m.stats[shooter][2] == 1, "the carrier's plant is counted")
	t.check(m.mvp() == shooter, "the MVP is the one who did the most")
	var copy2 := Strike.new()
	copy2.from_dict(m.to_dict())
	t.check(copy2.stats[shooter][0] == 1, "stats are synced")
	t.check(Strike.new().mvp() == 0, "no MVP when nobody did anything")
	m.remove_player(shooter)
	t.check(not m.stats.has(shooter), "a leaver's stats go")
