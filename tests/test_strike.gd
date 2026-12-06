extends RefCounted

func two_teams() -> Strike:
	var s := Strike.new()
	s.warmup_time = 1.0
	s.live_time = 10.0
	s.over_time = 1.0
	for id in [1, 2, 3, 4]:
		s.add_player(id)
	s.start_round()
	return s

func run_for(s: Strike, seconds: float) -> Array:
	var events := []
	for i in int(seconds * 60):
		var e := s.tick(1.0 / 60)
		if e != "":
			events.append(e)
	return events

func run(t) -> void:
	var s := two_teams()
	t.check(s.team_count(Strike.BLUE) == 2 and s.team_count(Strike.ORANGE) == 2, "teams are balanced")
	t.check(s.attacker_team() == Strike.ORANGE, "orange attacks first")
	# Warm-up: no damage, then live.
	t.check(not s.damage(1, 2) and s.hp[2] == Strike.HP, "no damage in warm-up")
	t.check(run_for(s, 1.2) == ["live"], "warm-up ends")
	# Damage: friendly fire off, three hits eliminate.
	var blue := 0
	var orange := 0
	for id in s.teams:
		if s.teams[id] == Strike.BLUE and blue == 0:
			blue = id
		elif s.teams[id] == Strike.ORANGE and orange == 0:
			orange = id
	var blue2 := 0
	for id in s.teams:
		if s.teams[id] == Strike.BLUE and id != blue:
			blue2 = id
	t.check(not s.damage(blue, blue2) and s.hp[blue2] == Strike.HP, "no friendly fire")
	t.check(not s.damage(blue, orange) and s.hp[orange] == 66, "first hit")
	t.check(not s.damage(blue, orange) and s.hp[orange] == 32, "second hit")
	t.check(s.damage(blue, orange) and s.hp[orange] == 0 and not s.is_alive(orange), "third hit eliminates")
	t.check(not s.damage(blue, orange), "cannot hit an eliminated player")
	t.check(not s.damage(orange, blue), "eliminated players cannot hit")
	# The other attacker is still alive, round goes on; eliminate them too -> attackers eliminated, defenders win.
	var orange2 := 0
	for id in s.teams:
		if s.teams[id] == Strike.ORANGE and id != orange:
			orange2 = id
	s.damage(blue, orange2)
	s.damage(blue, orange2)
	s.damage(blue, orange2)
	t.check(run_for(s, 0.1) == ["round_over"] and s.wins == [1, 0] and s.message.contains("Attackers eliminated"), "round to the defenders: " + s.message)
	t.check(run_for(s, 1.2) == ["next_round"] and s.round_no == 2 and s.phase == Strike.WARMUP and s.is_alive(orange), "next round, everyone healed")
	# Time runs out with no bomb: defenders win.
	run_for(s, 1.2)
	t.check(run_for(s, 10.2) == ["round_over"] and s.wins == [2, 0] and s.message.contains("Time ran out"), "time out is a defender win")
	# Plant, then the fuse: attackers win.
	s.start_round()
	run_for(s, 1.2)
	s.use(0, false, 1.5)
	t.check(s.bomb == Strike.NO_BOMB and absf(s.progress - 0.5) < 0.01, "halfway planted")
	s.use(-1, false, 0.1)
	t.check(s.progress == 0.0, "leaving the site resets planting")
	s.use(1, false, 3.1)
	t.check(s.bomb == Strike.PLANTED and s.bomb_site == 1, "bomb planted at site 1")
	t.check(run_for(s, Strike.FUSE_TIME + 0.5) == ["round_over"] and s.message.contains("Bomb exploded") and s.wins[s.attacker_team()] == 1, "bomb explodes for the attackers")
	# Plant, then defuse: defenders win.
	s.start_round()
	run_for(s, 1.2)
	s.use(0, false, 3.1)
	s.use(-1, true, 2.0)
	t.check(s.bomb == Strike.PLANTED and absf(s.progress - 0.4) < 0.01, "defusing in progress")
	s.use(-1, true, 3.1)
	t.check(s.bomb == Strike.DEFUSED, "bomb defused")
	t.check(run_for(s, 0.1) == ["round_over"] and s.message.contains("Bomb defused") and s.last_winner == s.defender_team(), "defenders win on defuse")
	# After a plant, eliminating all attackers does not end the round: the bomb still counts.
	s.start_round()
	run_for(s, 1.2)
	s.use(0, false, 3.1)
	for id in s.teams:
		if s.teams[id] == s.attacker_team():
			s.hp[id] = 0
	t.check(run_for(s, 1.0).is_empty() and s.phase == Strike.LIVE, "round continues for the fuse")
	# Defenders all eliminated after the plant: attackers win at once.
	for id in s.teams:
		if s.teams[id] == s.defender_team():
			s.hp[id] = 0
	t.check(run_for(s, 0.1) == ["round_over"] and s.message.contains("Defenders eliminated"), "defenders eliminated")
	# Sides swap after the first half; the match is won at 7 and then resets.
	var m := two_teams()
	m.round_no = Strike.HALF + 1
	t.check(m.attacker_team() == Strike.BLUE, "sides swap after 6 rounds")
	m.round_no = 1
	m.wins = [0, Strike.WINS_NEEDED - 1]
	m.start_round()
	run_for(m, 1.2)
	for id in m.teams:
		if m.teams[id] == m.defender_team():
			m.hp[id] = 0
	t.check(run_for(m, 0.1) == ["round_over"] and m.match_over and m.message.contains("wins the match"), "match won")
	t.check(run_for(m, 1.2) == ["match_reset"] and m.wins == [0, 0] and m.round_no == 1, "match resets")
	# Waiting for players: warm-up does not run with one team empty.
	var w := Strike.new()
	w.warmup_time = 1.0
	w.add_player(1)
	w.start_round()
	t.check(run_for(w, 3.0).is_empty() and w.phase == Strike.WARMUP and w.left == 1.0, "waits for an opponent")
	w.add_player(2)
	t.check(run_for(w, 1.2) == ["live"], "starts once both teams have players")
	# Sync round trip.
	var c := Strike.new()
	c.from_dict(s.to_dict())
	t.check(c.to_dict() == s.to_dict(), "state survives to_dict / from_dict")
	# A player leaving mid-round counts as eliminated for the win check.
	var l := two_teams()
	run_for(l, 1.2)
	for id in l.teams.keys():
		if l.teams[id] == l.defender_team():
			l.remove_player(id)
	t.check(run_for(l, 0.1) == ["round_over"], "round ends when a whole team leaves")

	# Team choice: wanted team if balanced, else the smaller one.
	var c2 := Strike.new()
	c2.add_player(1, Strike.ORANGE)
	t.check(c2.teams[1] == Strike.ORANGE, "first player gets the team they asked for")
	c2.add_player(2, Strike.ORANGE)
	t.check(c2.teams[2] == Strike.BLUE, "unbalanced request goes to the smaller team")
	c2.add_player(3, Strike.ORANGE)
	t.check(c2.teams[3] == Strike.ORANGE, "balanced again, request granted")
	t.check(not c2.switch_team(3, Strike.BLUE) or c2.teams[3] == Strike.BLUE, "switch returns whether it moved")
	var c3 := Strike.new()
	c3.add_player(1, Strike.BLUE)
	c3.add_player(2, Strike.BLUE)
	t.check(c3.teams[2] == Strike.ORANGE, "second player is balanced out")
	t.check(not c3.switch_team(1, Strike.ORANGE) and c3.teams[1] == Strike.BLUE, "switching to the full-or-larger side is refused")
	c3.start_round()
	c3.phase = Strike.LIVE
	t.check(not c3.switch_team(2, Strike.BLUE), "no switching during a round")
	c3.add_player(9, Strike.BLUE)
	t.check(not c3.is_alive(9), "a player who joins mid-round waits for the next one")
	# Spots are never inside a building or close to a wall.
	var data := World.load_data()
	var outlines: Array = []
	for e in data.buildings:
		outlines.append(World.points(e.pts))
	var spot := Strike.free_spot(Vector2(-60, -66), outlines)
	t.check(Strike._clear(spot, outlines, 4.0), "free_spot is clear of buildings")
	t.check(Strike._clear(Strike.free_spot(Vector2(-47, -270), outlines), outlines, 4.0), "free_spot next to the Arts building")
