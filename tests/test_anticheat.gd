extends RefCounted

const PORT := 17796

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.version = "9.9.9"
	assert(host.net.host("Host", PORT) == OK)

	# Wrong version: refused with a clear message.
	var old := h.add_peer("Old")
	old.net.version = "9.9.8"
	var reasons: Array[String] = []
	old.net.connection_lost.connect(func(r: String): reasons.append(r))
	assert(old.net.join("Old", "127.0.0.1", PORT) == OK)
	t.check(await h.wait_until(func(): return not reasons.is_empty(), 400), "an old version is turned away")
	t.check(not reasons.is_empty() and reasons[0].contains("9.9.9") and reasons[0].contains("9.9.8"), "and told both versions: " + (reasons[0] if not reasons.is_empty() else ""))
	t.check(host.net.names.size() == 1, "and never joins the roster")

	# Same version: in.
	var a := h.add_peer("A")
	a.net.version = "9.9.9"
	assert(a.net.join("A", "127.0.0.1", PORT) == OK)
	t.check(await h.wait_until(func(): return host.remotes.size() == 1 and a.remotes.size() == 1), "the same version joins")
	var a_id := a.multiplayer.get_unique_id()
	t.check(not host.net.verified.has(424242), "nobody else is verified")
	host.net.host_hello(555, "Sneaky", 0)
	t.check(not host.net.names.has(555), "a hello without the version check is ignored")

	# Moves: walking is fine, teleporting is put back.
	host.net.check_moves = true
	await t.frames(20)
	var start := a.player.global_position
	for i in 30:
		a.player.global_position += Vector3(0.2, 0, 0) # 12 m/s at 60 fps
		await t.physics_frame
	await t.frames(6)
	t.check(host.net.corrections.get(a_id, 0) == 0, "running speed is accepted")
	t.check(host.net.states[a_id][1].distance_to(a.player.global_position) < 2.0, "and the host follows")
	var good: Vector3 = host.net.states[a_id][1]
	a.player.global_position += Vector3(80, 0, 0)
	t.check(await h.wait_until(func(): return host.net.corrections.get(a_id, 0) > 0), "a teleport is refused")
	t.check(await h.wait_until(func(): return a.player.global_position.distance_to(good) < 4.0), "and the cheater is put back")
	t.check(host.remotes[a_id].global_position.distance_to(good) < 4.0, "others never see the teleport")
	# Unit checks of the rule.
	var n := host.net
	n.last_ok[777] = [10.0, Vector3.ZERO]
	t.check(n.move_ok(777, Vector3(10, 0, 0), false, 11.0), "10 m in 1 s on foot: ok")
	t.check(not n.move_ok(777, Vector3(40, 0, 0), false, 11.1), "30 m in 0.1 s: no")
	n.last_ok[777] = [10.0, Vector3.ZERO]
	t.check(n.move_ok(777, Vector3(35, 0, 0), true, 11.0), "35 m in 1 s by car: ok")
	t.check(not n.move_ok(777, Vector3(35, 40, 0), true, 11.1), "flying up: no")
	t.check(not n.move_ok(777, Vector3(INF, 0, 0), false, 12.0), "broken numbers: no")
	n.strike_mode = true
	n.strike.phase = Strike.WARMUP
	n.last_ok[777] = [10.0, Vector3.ZERO]
	t.check(not n.move_ok(777, Vector3(8, 0, 0), false, 11.0), "frozen in warm-up: walking away is refused")
	t.check(n.move_ok(777, Vector3(1, 0, 0), false, 11.0), "but small shifts are fine")
	n.strike_mode = false
	n.host_send_spawn(a_id, Vector3(-30, 0.1, 30))
	t.check(n.move_ok(a_id, Vector3(-30, 0.1, 30), false, NetSession.now()), "after a host teleport, the new spot is expected")
	h.close_all()
