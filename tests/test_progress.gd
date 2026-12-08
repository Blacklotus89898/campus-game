extends RefCounted

const PORT := 17806

func run(t) -> void:
	t.check(Progress.level_of(0) == 1 and Progress.level_of(399) == 1 and Progress.level_of(400) == 2, "400 xp makes level 2")
	t.check(Progress.level_of(400 + 500) == 3 and Progress.into(450) == [50, 500], "each level needs a little more")
	t.check(Progress.best_hat(1) == 0 and Progress.best_hat(6) == 3 and Progress.hat_unlocked(1, 2) and not Progress.hat_unlocked(5, 11), "hats unlock with levels")
	t.check(Progress.unlocked_between(1, 4) == [1, 2], "going 1 -> 4 opens two hats")

	var saved_xp := Settings.xp
	var saved_hat := Settings.hat
	Settings.xp = 0
	Settings.hat = -1
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return host.net.ready_peers.size() == 1 and a.net.names.size() == 2, 400)
	var a_id := a.multiplayer.get_unique_id()
	# Hats travel: A puts on a cap, the host sees it.
	a.net.hats.request_look(1)
	await h.wait_until(func(): return host.remotes.has(a_id) and host.remotes[a_id].figure.hat == 1, 200)
	t.check(host.remotes[a_id].figure.hat == 1 and host.net.hats.looks.get(a_id, -1) == 1, "a hat shows on other screens")
	t.check(not host.net.hats.host_look(a_id, 99), "no hat that does not exist")

	# A round ends with the host ahead: xp banked once, a win counted, a level reached.
	host.net.round.phase = Round.RUNNING
	host.net.round.left = 0.05
	host.net.scores = {1: 3}
	host.progress.round_xp = 3 * Progress.SCORE
	host.net.broadcast_round(false)
	await h.wait_until(func(): return host.net.round.phase == Round.ENDED, 120)
	host.net.scores = {1: 3}
	await t.frames(3)
	var want := 3 * Progress.SCORE + Progress.PLAYED + Progress.WIN
	# Both peers share Settings in a test (one process): A banks its played round too.
	t.check(Settings.xp == want + Progress.PLAYED, "round xp banked with the win (%d, want %d)" % [Settings.xp, want + Progress.PLAYED])
	t.check(host.progress.xp_summary.begins_with("+%d XP  (win!)" % want) and a.progress.xp_summary.begins_with("+%d XP" % Progress.PLAYED), "the round-over banner shows it")
	await t.frames(3)
	t.check(Settings.xp == want + Progress.PLAYED, "only once per round")
	Settings.xp = 390
	var line := host.progress.bank_xp(0, false, 0)
	t.check(Progress.level_of(Settings.xp) == 2 and line.contains("New hat: Cap") and host.player.figure.hat == 1, "levelling up puts the new hat on")
	await h.wait_until(func(): return a.remotes.has(1) and a.remotes[1].figure.hat == 1, 200)
	t.check(a.remotes[1].figure.hat == 1, "and everyone sees it")
	h.close_all()
	Settings.xp = saved_xp
	Settings.hat = saved_hat
