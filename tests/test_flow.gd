extends RefCounted

const PORT := 17791

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	a.local_team = Strike.ORANGE
	var b := h.join("B", PORT)
	b.local_team = Strike.BLUE
	await h.wait_until(func(): return a.remotes.size() == 2 and b.remotes.size() == 2 and host.remotes.size() == 2)
	var a_id := a.multiplayer.get_unique_id()
	var b_id := b.multiplayer.get_unique_id()
	var s := host.net.strike
	await t.frames(10)

	# Warm-up counts down by itself and goes live.
	s.left = 0.3
	t.check(await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE), "warm-up ends and the round goes live")

	# The bomb goes off: plant, then let the fuse run out. Clients hear and see it.
	a.player.global_position = host.sites[1] + Vector3(1, 0.2, 0)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(host.sites[1]) < 4.0)
	host.net.using[a_id] = true
	host.net.host_strike_use(3.2)
	host.net.using[a_id] = false
	t.check(s.bomb == Strike.PLANTED and s.bomb_site == 1, "planted at site B")
	s.bomb_left = 0.2
	t.check(await h.wait_until(func(): return b.net.strike.phase == Strike.OVER and b.net.strike.bomb == Strike.EXPLODED), "explosion ends the round on every peer")
	t.check(b.net.strike.message.contains("Bomb exploded") and b.net.strike.wins[Strike.ORANGE] == 1, "attackers win the round: " + b.net.strike.message)
	await t.frames(3)
	t.check(b._last_bomb == Strike.EXPLODED, "clients noticed the explosion")

	# Next round starts after the pause; the bomb is gone.
	s.left = 0.2
	t.check(await h.wait_until(func(): return b.net.strike.phase == Strike.WARMUP and b.net.strike.bomb == Strike.NO_BOMB and b.net.strike.round_no == 2), "next round: bomb cleared")
	t.check(await h.wait_until(func(): return not b.bomb_mark.visible), "bomb marker hidden")

	# A player leaves in the middle of a live round: nothing breaks, the roster is consistent.
	s.phase = Strike.LIVE
	s.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	b.net.leave()
	t.check(await h.wait_until(func(): return not s.teams.has(b_id) and not host.remotes.has(b_id) and not a.remotes.has(b_id)), "leaver is removed everywhere")
	t.check(not host.net.names.has(b_id) and not a.net.names.has(b_id) and not a.net.colors.has(b_id) and not a.net.scores.has(b_id), "leaver's name, colour and score are forgotten")
	await t.frames(10)
	t.check(s.team_count(Strike.BLUE) == 1 and a.net.strike.phase == Strike.LIVE, "the round goes on with the host still defending")
	s.hp[1] = 0
	t.check(await h.wait_until(func(): return a.net.strike.phase == Strike.OVER), "with the last defender out the round ends")

	# Eliminated players can switch who they watch.
	s.phase = Strike.LIVE
	s.start_round()
	s.phase = Strike.LIVE
	s.hp[a_id] = 0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return not a.net.strike.is_alive(a_id))
	t.check(a.camera.target != a.player, "a dead player's camera leaves their body")
	a.cycle_spectate()
	t.check(a.spectate_index == 1, "clicking cycles the spectated player")
	t.check(a.hud.strike_status_text().contains("out until next round"), "dead players are told")
	h.close_all()
