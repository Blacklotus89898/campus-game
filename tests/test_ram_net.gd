extends RefCounted

const PORT := 17784

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	# Host drives car 0 east at 12 m/s; A stands 2.2 m in front of it.
	host.net.set_driver(0, 1)
	var car := host.cars[0]
	car.set_physics_process(false)
	car.global_position = Vector3(0, 0.1, 50)
	car.rotation.y = -PI / 2
	car.speed = 12.0
	a.player.global_position = Vector3(2.2, 0.1, 50)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(2.2, 0.1, 50)) < 0.5)
	var t0 := NetSession.now() + 1000.0
	host.net.host_check_rams(t0)
	t.check(host.net.scores.get(1, 0) == 1, "ram scores for the driver")
	t.check(await h.wait_until(func(): return a.net.scores.get(1, 0) == 1 and a.player.stun_left > 0.0), "victim is stunned on its own peer")
	t.check(a.player.knock.x > 1.0, "victim is knocked forward, knock=%s" % a.player.knock)
	t.check(not a.player.can_shoot(), "stunned victim cannot shoot")
	t.check(host.remotes[a_id].stun_left > 0.0, "host sees the victim stunned")
	host.net.host_check_rams(t0 + 1.0)
	t.check(host.net.scores[1] == 1, "no second point within 3 s")
	host.net.host_check_rams(t0 + 3.5)
	t.check(host.net.scores[1] == 2, "scores again after 3 s")
	await h.wait_until(func(): return a.net.scores.get(1, 0) == 2) # the second hit has arrived
	# Slow car: a nudge, no point, no stun.
	a.player.stun_left = 0.0
	a.player.knock = Vector3.ZERO
	car.speed = 3.0
	host.net.host_check_rams(t0 + 20.0)
	t.check(host.net.scores[1] == 2, "nudge scores nothing")
	t.check(await h.wait_until(func(): return a.player.knock.length() > 0.5), "nudge pushes a little")
	t.check(a.player.stun_left == 0.0, "nudge does not stun")
	# Crawling car does nothing.
	a.player.knock = Vector3.ZERO
	car.speed = 0.5
	host.net.host_check_rams(t0 + 30.0)
	await t.frames(5)
	t.check(a.player.knock == Vector3.ZERO and host.net.scores[1] == 2, "crawling car does nothing")
	# A walker standing beside the car is safe.
	car.speed = 12.0
	a.player.global_position = Vector3(0, 0.1, 55)
	await h.wait_until(func(): return host.net.states[a_id][1].distance_to(Vector3(0, 0.1, 55)) < 0.5)
	host.net.host_check_rams(t0 + 40.0)
	t.check(host.net.scores[1] == 2, "beside the car is safe")
	# Scoreboard: sorted, best first.
	host.net.scores[a_id] = 5
	var text := host.hud.scoreboard_text()
	t.check(text.begins_with("1. A  5") and text.contains("2. Host  2"), "scoreboard sorted: " + text)
	h.close_all()
