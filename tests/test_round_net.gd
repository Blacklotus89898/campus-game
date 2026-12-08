extends RefCounted

const PORT := 17785

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	t.check(await h.wait_until(func(): return a.net.round.number == 1 and a.net.round.left > 200.0), "client gets the round clock on joining")
	host.net.round.end_time = 0.5
	host.net.scores = {1: 2, a_id: 4}
	host.net.round.left = 0.02
	t.check(await h.wait_until(func(): return a.net.round.phase == Round.ENDED and host.net.round.phase == Round.ENDED), "round ends on both peers")
	t.check(a.net.scores.get(a_id, 0) == 4, "scores survive the end of the round")
	t.check(a.hud.banner_text().contains("Winner: A (4)") and a.hud.banner_text().contains("ROUND OVER"), "winner banner: " + a.hud.banner_text())
	# No shooting or ramming between rounds.
	host.player.slow_left = 0.0
	t.check(not host.net.host_fire(1, Vector3(0, 2, 29), Vector3(0, -1, 0), NetSession.now() + 500.0), "no shooting between rounds")
	# New round: scores and splats reset, A is moved to a start spot.
	host.add_splat(Vector3(0, 0, 0), Vector3.UP, Color.RED)
	a.add_splat(Vector3(1, 0, 0), Vector3.UP, Color.RED)
	a.player.global_position = Vector3(100, 0.1, 100)
	host.net.round.round_time = 120.0
	t.check(await h.wait_until(func(): return host.net.round.phase == Round.RUNNING and a.net.round.phase == Round.RUNNING and a.net.round.number == 2), "second round starts on both peers")
	await h.wait_until(func(): return a.splats.is_empty() and host.splats.is_empty())
	t.check(host.net.scores.is_empty() and a.net.scores.is_empty(), "scores reset")
	t.check(host.splats.is_empty() and a.splats.is_empty(), "splats cleared")
	var spots := [Game.start_spot(0), Game.start_spot(1)]
	t.check(await h.wait_until(func(): return host.player.global_position.distance_to(spots[0]) < 3.0 or host.player.global_position.distance_to(spots[1]) < 3.0), "host moved to a start spot")
	t.check(await h.wait_until(func(): return a.player.global_position.distance_to(spots[0]) < 3.0 or a.player.global_position.distance_to(spots[1]) < 3.0), "client moved to a start spot")
	t.check(host.player.global_position.distance_to(a.player.global_position) > 5.0, "players start apart")
	t.check(host.net.host_fire(1, host.player.global_position + Vector3(0, 2, 0), Vector3(0, -1, 0), NetSession.now() + 600.0), "shooting works again")
	h.close_all()
