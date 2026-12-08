extends RefCounted

const PORT := 17789

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	await h.wait_until(func(): return a.remotes.size() == 2 and host.remotes.size() == 2)
	var a_id := a.multiplayer.get_unique_id()
	var s := host.net.strike
	await t.frames(10)

	# Buying in warm-up.
	t.check(host.net.host_buy(a_id, Weapon.RAPID), "buy rapid in warm-up")
	t.check(s.weapon[a_id] == Weapon.RAPID and s.money[a_id] == Strike.START_MONEY - 1500, "host books it")
	t.check(await h.wait_until(func(): return a.net.strike.weapon.get(a_id, -1) == Weapon.RAPID and a.hopper.weapon == Weapon.RAPID), "client sees the weapon and gets the matching hopper")
	t.check(not host.net.host_buy(a_id, Weapon.SCATTER), "too poor for scatter")
	t.check(not host.net.host_buy(123456, Weapon.RAPID), "strangers cannot buy")
	a.net.request_buy(Weapon.PISTOL)
	t.check(await h.wait_until(func(): return s.weapon[a_id] == Weapon.PISTOL), "a client can buy through the network")
	a.net.request_buy(Weapon.RAPID) # money is now 100: refused
	await t.frames(15)
	t.check(s.weapon[a_id] == Weapon.PISTOL, "and is refused when poor")

	# Live: no buying; scatter does multi-pellet damage; the kill pays.
	s.phase = Strike.LIVE
	s.left = 90.0
	s.weapon[1] = Weapon.SCATTER
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	t.check(not host.net.host_buy(1, Weapon.RAPID), "no buying while live")
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(6, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(6, 0.1, 29)) < 1.5)
	await h.wait_until(func(): return host.remotes[a_id].global_position.distance_to(Vector3(6, 0.1, 29)) < 0.5)
	host.net.history.clear()
	host.net.hoppers.clear()
	host.net.rng.seed = 3
	var money_before: int = s.money[1]
	t.check(host.net.host_fire(1, Vector3(0, 1.3, 29), Vector3(1, 0, 0), NetSession.now() + 300.0), "scatter fires")
	var lost: int = Strike.HP - s.hp[a_id]
	t.check(lost >= 36 and (lost % 18 == 0 or lost == Strike.HP), "several pellets hit at 6 m (head pellets count double) (lost %d)" % lost)
	host.net.hoppers.clear()
	for i in 4:
		host.net.hoppers.clear()
		host.net.host_fire(1, Vector3(0, 1.3, 29), Vector3(1, 0, 0), NetSession.now() + 301.0 + i)
	t.check(not s.is_alive(a_id), "scatter eliminates at close range")
	t.check(s.money[1] == money_before + Strike.KILL_BONUS, "the kill pays %d" % Strike.KILL_BONUS)

	# Health packs. (The kill ended the round: start a live one again.)
	s.start_round()
	s.phase = Strike.LIVE
	s.left = 90.0
	host.net.broadcast_strike(false)
	t.check(host.pack_spots.size() == 4 and host.pack_nodes.size() == 4, "four health pack spots")
	var outlines := host.building_outlines
	for p in host.pack_spots:
		t.check(Strike._clear(Vector2(p.x, p.z), outlines, 1.0), "pack %s is on open ground" % str(p))
	s.hp[1] = 40
	host.net.packs.host_reset_packs()
	t.check(await h.wait_until(func(): return a.pack_nodes[0].visible and a.pack_nodes[3].visible), "packs show on clients")
	host.player.global_position = host.pack_spots[2] - Vector3(0, 0.6, 0)
	host.net.packs.host_check_packs(0.05)
	t.check(s.hp[1] == 90 and not host.net.packs.pack_on[2], "walking over a pack heals 50")
	t.check(await h.wait_until(func(): return not a.pack_nodes[2].visible and a.net.strike.hp[1] == 90), "everyone sees it taken")
	host.net.packs.host_check_packs(0.05)
	t.check(s.hp[1] == 90, "a taken pack does nothing")
	host.net.packs.host_check_packs(Host_respawn())
	t.check(host.net.packs.pack_on[2], "pack returns after its timer")
	# A full-health player does not waste a pack.
	s.hp[1] = Strike.HP
	host.net.packs.host_check_packs(0.05)
	t.check(host.net.packs.pack_on[2], "packs stay for those who are hurt")
	# Late joiner sees the packs.
	s.hp[1] = 50
	host.net.packs.host_check_packs(0.05)
	var b := h.join("B", PORT)
	t.check(await h.wait_until(func(): return b.pack_nodes.size() == 4 and not b.pack_nodes[2].visible and b.pack_nodes[0].visible), "late joiner gets the pack state")
	h.close_all()

func Host_respawn() -> float:
	return NetPacks.PACK_RESPAWN + 1.0
