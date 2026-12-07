extends RefCounted

const PORT := 17795

func run(t) -> void:
	t.check(Party.parse("gun game") == Party.GUNS and Party.parse("guns") == Party.GUNS, "gun game parses")
	t.check(Party.GUN_WIN == Party.LADDER.size() * Party.HITS_PER_GUN, "win score matches the ladder")
	t.check(Party.gun_for(0) == Party.LADDER[0] and Party.gun_for(Party.HITS_PER_GUN) == Party.LADDER[1], "two hits per gun")
	t.check(Party.gun_for(999) == Party.LADDER[Party.LADDER.size() - 1], "the last gun stays")
	var copy := Party.new()
	copy.from_array([Party.GUNS, 0, 0.0, 0])
	t.check(copy.mode == Party.GUNS, "the mode syncs")

	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.party.mode = Party.GUNS
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.size() == 1 and host.remotes.size() == 1 and a.net.party.mode == Party.GUNS)
	var a_id := a.multiplayer.get_unique_id()
	t.check(host.net.weapon_of(1) == Party.LADDER[0] and a.net.weapon_of(1) == Party.LADDER[0], "everyone starts on the first gun")
	t.check(not host.net.host_buy(1, Weapon.SNIPER), "no picking guns in gun game")
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(5, 0.1, 29)
	await h.wait_until(func(): return host.remotes[a_id].global_position.distance_to(Vector3(5, 0.1, 29)) < 0.5)
	var clock := [NetSession.now() + 700.0] # lambdas copy locals: keep the time in an array
	var hit := func() -> void:
		clock[0] += 5.0
		host.net.history.clear()
		host.net.hoppers.clear()
		host.net.rng.seed = 1
		host.player.slow_left = 0.0
		host.net.host_fire(1, Vector3(0, 1.0, 29), Vector3(1, 0, 0), clock[0])
	await hit.call()
	await hit.call()
	t.check(host.net.scores.get(1, 0) == 2 and host.net.weapon_of(1) == Party.LADDER[1], "two hits: the next gun (%d)" % host.net.scores.get(1, 0))
	t.check(await h.wait_until(func(): return a.net.weapon_of(1) == Party.LADDER[1]), "others see it")
	for i in Party.GUN_WIN - 2:
		await hit.call()
	t.check(host.net.scores.get(1, 0) == Party.GUN_WIN, "reach the end (%d)" % host.net.scores.get(1, 0))
	await t.frames(3)
	t.check(host.net.round.phase == Round.ENDED, "the last gun's hit ends the round")
	h.close_all()
