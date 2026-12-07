extends RefCounted

const PORT := 17802

func run(t) -> void:
	# Pure rules.
	var s := Strike.new()
	s.zombies = true
	s.add_player(1, Strike.ORANGE)
	t.check(s.teams[1] == Strike.SURVIVORS, "people are always survivors")
	t.check(not s.switch_team(1, Strike.ZOMBIES), "no switching to the zombies")
	s.add_player(50)
	s.teams[50] = Strike.ZOMBIES
	s.add_player(51)
	s.teams[51] = Strike.ZOMBIES
	s.start_round()
	t.check(s.hp[50] == Strike.zombie_hp(1) and s.hp[1] == Strike.HP, "zombies have their own health")
	t.check(Strike.wave_size(1) == 3 and Strike.wave_size(2) == 5 and Strike.wave_size(50) == Strike.WAVE_MAX, "waves grow, up to a cap")
	t.check(Strike.zombie_hp(3) > Strike.zombie_hp(1) and Strike.zombie_hp(99) == Strike.ZOMBIE_HP_MAX, "zombies get tougher")
	t.check(s.attacker_team() == Strike.ZOMBIES, "zombies attack")
	s.left = 0.0
	s.tick(0.1)
	t.check(s.phase == Strike.LIVE and s.carrier == 0, "live: nobody carries a bomb")
	t.check(not s.try_pick_up(50, s.bomb_pos), "zombies never pick up a bomb")
	t.check(not s.heal(50, 10), "zombies do not heal")
	s.damage(1, 50, 999)
	s.damage(1, 51, 999)
	t.check(s.tick(0.1) == "round_over" and s.last_winner == Strike.SURVIVORS and not s.match_over and s.message.contains("cleared"), "wave cleared")
	s.left = 0.0
	t.check(s.tick(0.1) == "next_round" and s.round_no == 2, "the next wave")
	for i in 7: # many waves cleared: still no "match won"
		s.round_no += 1
		s.phase = Strike.LIVE
		s._end_round(Strike.SURVIVORS, "x")
		t.check(not s.match_over, "clearing waves never ends the run (%d)" % i) if i == 6 else null
	s.round_no = 4
	s.phase = Strike.LIVE
	s.hp[50] = 100
	s.hp[1] = 1
	s.damage(50, 1, 40)
	t.check(s.tick(0.1) == "round_over" and s.match_over and s.message.contains("wave 4"), "everyone down: the run ends (%s)" % s.message)
	s.left = 0.0
	t.check(s.tick(0.1) == "match_reset" and s.round_no == 1, "and starts again at wave 1")
	t.check(s.round_no == 1 and s.team_name(Strike.ZOMBIES) == "Zombies", "names")
	var d := Strike.new()
	d.from_dict(s.to_dict())
	t.check(d.zombies, "clients learn it is zombie waves")

	# A real game: a zombie wave, a bite on the ground, and a bite upstairs.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.net.zombie_mode = true
	host.net.bot_fill = 0
	assert(host.net.host("Host", PORT) == OK)
	var st := host.net.strike
	var zombies: Array = host.net.bots.keys()
	t.check(zombies.size() == Strike.wave_size(1) and zombies.all(func(z): return st.teams[z] == Strike.ZOMBIES), "wave 1: %d zombies" % zombies.size())
	t.check(st.teams[1] == Strike.SURVIVORS and st.hp[zombies[0]] == Strike.zombie_hp(1), "the host survives; zombies have zombie health")
	var spot: Vector3 = host.team_spawn(st, zombies[0])
	t.check(Vector2(spot.x, spot.z).distance_to(Vector2(host.defender_spots[0].x, host.defender_spots[0].z)) > 25.0, "zombies come from a way off")
	st.phase = Strike.LIVE
	st.left = 90.0
	host.net.broadcast_strike(false)
	# Only one zombie hunts: the rest far away and down.
	var hunter: Bot = host.net.bots[zombies[0]]
	for z in zombies.slice(1):
		st.hp[z] = 1
		host.net.bots[z].teleport(Vector3(0, 0.1, 900) + Vector3(z % 7, 0, 0))
	var me: Vector3 = host.defender_spots[0]
	host.player.global_position = me + Vector3.UP * 0.2
	hunter.teleport(me + Vector3(15, 0.5, 0))
	var bitten := false
	for i in 60 * 15:
		await t.physics_frame
		st.left = 90.0
		host.player.global_position = me + Vector3.UP * 0.2
		if st.hp[1] < Strike.HP:
			bitten = true
			break
	t.check(bitten, "a zombie runs up and bites (%d hp)" % st.hp[1])
	t.check(Strike.HP - st.hp[1] == NetSession.MELEE_DAMAGE, "one bite: knife damage")

	# Upstairs at a museum window: it takes the stairs.
	var museum: Dictionary = {}
	for p in host.world.interiors:
		if p.id == 20168831:
			museum = p
	var perch: Vector3 = Interior.perches(museum)[0][0]
	st.hp[1] = Strike.HP
	var door: Dictionary = museum.doors[0]
	var outside: Vector2 = door.pos + door.out * (10.0 if door.stair.is_empty() else door.stair.length + 5.0)
	hunter.teleport(Vector3(outside.x, World.height(outside.x, outside.y) + 0.5, outside.y))
	bitten = false
	for i in 60 * 40:
		await t.physics_frame
		st.left = 90.0
		host.player.global_position = perch + Vector3.UP * 0.1
		host.player.velocity = Vector3.ZERO
		if st.hp[1] < Strike.HP:
			bitten = true
			break
	t.check(bitten, "a zombie climbs the stairs to bite you upstairs (zombie at %s, you at %s)" % [hunter.body.global_position, perch])

	# Clear the wave: the next one is bigger.
	for z in zombies:
		st.hp[z] = 0
	for i in 60 * 6:
		await t.physics_frame
		if st.round_no == 2 and st.phase == Strike.WARMUP:
			break
	await t.frames(3)
	t.check(st.round_no == 2 and host.net.bots.size() == Strike.wave_size(2), "wave 2: %d zombies" % host.net.bots.size())
	h.close_all()
