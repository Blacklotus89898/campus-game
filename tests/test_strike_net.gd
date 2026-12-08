extends RefCounted

const PORT := 17786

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
	await t.frames(20)
	var s := host.net.strike
	t.check(s.teams[1] == Strike.BLUE and s.teams[a_id] == Strike.ORANGE and s.teams[b_id] == Strike.BLUE, "teams as requested (blue, orange, blue)")
	t.check(a.net.strike_mode and a.net.strike.teams == s.teams, "clients receive strike mode and teams")
	t.check(host.player.frozen and not host.net.host_fire(1, Vector3(0, 2, 29), Vector3.DOWN, NetSession.now() + 1.0), "frozen and no shooting in warm-up")
	t.check(host.player.body_material.albedo_color == Strike.TEAM_COLORS[Strike.BLUE] and a.player.body_material.albedo_color == Strike.TEAM_COLORS[Strike.ORANGE], "players wear team colours")
	# Spawns: A (attacker, orange) on the street, host and B (defenders) near the sites.
	t.check(await h.wait_until(func(): return a.player.global_position.distance_to(Game.start_spot(0)) < 3.0), "attacker starts on the main street")
	t.check(await h.wait_until(func(): return host.player.global_position.distance_to(host.defender_spots[0]) < 3.0), "defender starts between the sites")
	# Go live.
	s.phase = Strike.LIVE
	s.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return not a.player.frozen and a.net.strike.phase == Strike.LIVE)
	t.check(not host.player.frozen and not a.player.frozen, "unfrozen when live")
	# A shoots at the host player 10 m away: 3 hits eliminate, and no friendly fire at B.
	host.player.global_position = Vector3(0, 0.1, 29)
	a.player.global_position = Vector3(10, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(10, 0.1, 29)) < 1.5)
	var t0 := NetSession.now() + 100.0
	var hits := 0
	for i in 3:
		host.net.hoppers.clear()
		host.net.host_fire(a_id, Vector3(10, 1.2, 29), Vector3(-1, 0, 0), t0 + i)
		hits += 1
	t.check(s.hp[1] == 0 and not s.is_alive(1), "three hits eliminate, hp=%d" % s.hp[1])
	t.check(host.net.scores.get(a_id, 0) == 1, "the kill counts for the shooter")
	t.check(await h.wait_until(func(): return not a.net.strike.is_alive(1) and not a.remotes[1].visible and not b.remotes[1].visible), "eliminated player is hidden on every peer")
	t.check(not host.player.visible and not host.player.active, "eliminated player is out on their own peer")
	t.check(not host.net.host_fire(1, Vector3(0, 2, 29), Vector3.DOWN, t0 + 10.0), "eliminated players cannot shoot")
	# Friendly fire: B is blue, host blue; make A blue-shoot-orange impossible; instead check damage() rules via the host.
	var hp_before: int = s.hp[b_id]
	s.damage(1, b_id)
	t.check(s.hp[b_id] == hp_before, "no friendly fire")
	# Eliminate B as well -> defenders gone -> attackers win the round.
	s.hp[b_id] = 0
	host.net.broadcast_strike(false)
	t.check(await h.wait_until(func(): return a.net.strike.phase == Strike.OVER and a.net.strike.message.contains("Defenders eliminated")), "round over is broadcast")
	t.check(a.net.strike.wins[Strike.ORANGE] == 1 and a.hud.strike_banner_text().contains("Orange wins"), "banner names the winner: " + a.hud.strike_banner_text())
	# Next round: everyone healed, visible and back at spawns.
	s.left = 0.01
	t.check(await h.wait_until(func(): return a.net.strike.phase == Strike.WARMUP and a.net.strike.round_no == 2 and host.player.visible and a.remotes[1].visible), "next round heals and shows everyone")
	t.check(s.attacker_team() == Strike.ORANGE and s.hp[1] == Strike.HP, "same sides in round 2, healed")
	# Plant at site A: attacker stands in the site and holds use for 3 s (host clock passed in).
	s.phase = Strike.LIVE
	s.left = 90.0
	host.net.broadcast_strike(false)
	await h.wait_until(func(): return a.net.strike.phase == Strike.LIVE)
	a.player.global_position = host.sites[0] + Vector3(1, 0.2, 0)
	await h.wait_until(func(): return host.net.states[a_id][1].distance_to(a.player.global_position) < 1.5 and host.net.states[a_id][1].distance_to(host.sites[0]) < 4.0)
	host.net.using[a_id] = true
	s.carrier = 0
	s.bomb_pos = Vector3(500, 0, 500) # lying far away
	host.net.host_strike_use(3.2)
	t.check(s.bomb == Strike.NO_BOMB, "no bomb, no plant")
	s.bomb_pos = a.player.global_position
	host.net.host_track_bomb()
	t.check(s.carrier == a_id, "standing on the dropped bomb picks it up")
	host.net.host_track_bomb()
	t.check(s.bomb_pos.distance_to(host.net.states[a_id][1]) < 0.1, "the bomb follows its carrier")
	host.net.host_strike_use(3.2)
	t.check(s.bomb == Strike.PLANTED and s.bomb_site == 0 and s.bomb_pos.distance_to(host.sites[0]) < 0.1, "bomb planted at the site")
	t.check(await h.wait_until(func(): return b.net.strike.bomb == Strike.PLANTED and b.bomb_mark.visible), "everyone sees the bomb")
	# Defuse: a defender holds use next to it for 5 s.
	host.player.global_position = host.sites[0] + Vector3(-1, 0.2, 0)
	host.net.using[1] = true
	host.net.host_strike_use(5.2)
	t.check(s.bomb == Strike.DEFUSED, "bomb defused")
	# Team switching: only in warm-up, only if balanced.
	s.start_round()
	host.net.broadcast_strike(false)
	t.check(not host.net.host_team(1, Strike.ORANGE) or s.teams[1] == Strike.ORANGE, "switch result matches team")
	h.close_all()
