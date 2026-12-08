extends RefCounted

const PORT := 17793

func run(t) -> void:
	# Damage stats (pure).
	var s := Strike.new()
	s.teams = {1: Strike.BLUE, 2: Strike.ORANGE}
	s.hp = {1: 100, 2: 100}
	s.phase = Strike.LIVE
	t.check(not s.damage(1, 2, 60) and s.stats[1][4] == 60, "damage is counted")
	t.check(s.damage(1, 2, 60, true) and s.stats[1][4] == 100 and s.stats[1][0] == 1 and s.stats[1][5] == 1, "overkill counts only the health left; a head kill is counted")
	t.check(s.top_damage() == [1, 100], "top damage")
	s.stats[2] = [1, 0, 0, 0] # an old four-entry record still works
	s._stat(2, 4, 5)
	t.check(s.stats[2].size() == 6 and s.stats[2][4] == 5, "old records grow")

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
	var ss := host.net.strike
	await t.frames(10)
	ss.phase = Strike.LIVE
	ss.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(1.5, 0.1, 29)
	await h.wait_until(func(): return host.remotes[a_id].global_position.distance_to(Vector3(1.5, 0.1, 29)) < 0.5)
	var at := NetSession.now() + 500.0
	t.check(host.net.melee.host_melee(1, Vector3(1, 0, 0), at), "knife swings")
	t.check(ss.hp[a_id] == Strike.HP - NetMelee.MELEE_DAMAGE, "and hurts an enemy in reach")
	t.check(not host.net.melee.host_melee(1, Vector3(1, 0, 0), at + 0.1), "no swinging again at once")
	t.check(host.net.melee.host_melee(1, Vector3(-1, 0, 0), at + 1.0) and ss.hp[a_id] == Strike.HP - NetMelee.MELEE_DAMAGE, "a swing the wrong way misses")
	host.remotes[a_id].global_position = Vector3(10, 0.1, 29)
	host.net.melee.host_melee(1, Vector3(1, 0, 0), at + 2.0)
	t.check(ss.hp[a_id] == Strike.HP - NetMelee.MELEE_DAMAGE, "and out of reach")
	host.remotes[a_id].global_position = Vector3(1.5, 0.1, 29)
	host.net.melee.host_melee(1, Vector3(1, 0, 0), at + 3.0)
	host.net.melee.host_melee(1, Vector3(1, 0, 0), at + 4.0)
	t.check(not ss.is_alive(a_id), "three stabs eliminate (hp 100, 40 each)")
	t.check(await h.wait_until(func(): return a.killer_id == 1 and a.kill_cam_left > 0.0), "the victim gets a kill cam on the killer")

	# Pings: team only, rate limited, in reach.
	ss.start_round()
	ss.phase = Strike.LIVE
	ss.left = 90.0
	host.net.broadcast_strike(true)
	await h.wait_until(func(): return a.net.strike.is_alive(a_id))
	var when := NetSession.now() + 900.0
	t.check(host.net.melee.host_mark(1, Vector3(20, 1, 29), when), "a ping")
	t.check(host.pings.size() == 1, "the sender sees it")
	t.check(not host.net.melee.host_mark(1, Vector3(20, 1, 29), when + 0.2), "rate limited")
	t.check(not host.net.melee.host_mark(1, Vector3(900, 1, 29), when + 2.0), "too far")
	t.check(not host.net.melee.host_mark(1, Vector3(INF, 0, 0), when + 4.0), "not finite")
	await t.frames(20)
	t.check(a.pings.is_empty(), "the other team does not see it")
	ss.teams[a_id] = Strike.BLUE
	a.net.strike.teams[a_id] = Strike.BLUE
	host.net.melee.host_mark(1, Vector3(21, 1, 29), when + 6.0)
	t.check(await h.wait_until(func(): return a.pings.size() == 1), "a teammate does")
	h.close_all()
