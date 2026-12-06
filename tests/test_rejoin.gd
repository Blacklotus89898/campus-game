extends RefCounted
# A player who drops and comes back gets their score, side, money and weapon back.

const PORT := 17799

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("Robin", PORT)
	a.local_team = Strike.ORANGE
	await h.wait_until(func(): return host.remotes.size() == 1 and a.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	var s := host.net.strike
	var side: int = s.teams[a_id]
	s.money[a_id] = 4321
	s.weapon[a_id] = Weapon.RAPID
	s.stats[a_id] = [3, 1, 1, 0]
	host.net.scores[a_id] = 3
	a.net.leave()
	t.check(await h.wait_until(func(): return not host.net.names.has(a_id), 400), "the host sees the drop")
	t.check(host.net.departed.has("Robin"), "and remembers the player")
	var again := h.add_peer("Robin2")
	again.local_team = 1 - side # asks for the other side: the old one wins
	assert(again.net.join("Robin", "127.0.0.1", PORT) == OK)
	t.check(await h.wait_until(func(): return host.remotes.size() == 1 and again.remotes.size() == 1), "the player rejoins")
	var b_id := again.multiplayer.get_unique_id()
	t.check(s.teams.get(b_id, -1) == side, "back on the same side")
	t.check(s.money.get(b_id, 0) == 4321 and s.weapon.get(b_id, 0) == Weapon.RAPID, "with the same money and weapon")
	t.check(s.stats.get(b_id, [])[0] == 3 and host.net.scores.get(b_id, 0) == 3, "and the same kills and score")
	t.check(await h.wait_until(func(): return again.net.scores.get(b_id, 0) == 3 or again.net.strike.money.get(b_id, 0) == 4321), "the rejoiner sees it too")
	t.check(not host.net.departed.has("Robin"), "the memory is used once")
	# Too late: forgotten.
	host.net.departed["Old"] = {"at": NetSession.now() - NetSession.REJOIN_TIME - 1.0, "score": 9}
	t.check(host.net.take_departed("Old").is_empty(), "after 3 minutes the host forgets")
	h.close_all()
