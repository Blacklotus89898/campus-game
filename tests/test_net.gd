extends RefCounted

const PORT := 17777

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	t.check(host.net.names.size() == 2 and host.net.names[a_id] == "A", "host roster has both")
	t.check(a.remotes.has(1) and a.net.names[1] == "Host", "client sees the host")
	t.check(host.remotes.has(a_id), "host sees the client")
	await t.frames(2)
	t.check(host.toast.visible and host.toast.text == "A joined", "host is told who joined")
	t.check(a.toast.visible, "client is told too")

	# Movement is mirrored both ways.
	a.player.global_position = Vector3(30, 0.1, 29)
	host.player.global_position = Vector3(-30, 0.1, 29)
	var moved := await h.wait_until(func():
		return host.remotes[a_id].net_pos.x > 25.0 and a.remotes[1].net_pos.x < -25.0)
	t.check(moved, "positions are mirrored")

	# Car claiming: in range gets it, the same car cannot be taken twice.
	var car_spot := a.cars[0].global_position
	a.player.global_position = car_spot + Vector3(2, 0, 0)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(car_spot) < 3.0)
	a.interact()
	var got := await h.wait_until(func(): return a.local_car == a.cars[0] and host.cars[0].driver == a_id)
	t.check(got, "client drives car 0")
	t.check(await h.wait_until(func(): return host.cars[0].puppet), "host treats it as a puppet")
	host.player.global_position = host.cars[0].global_position + Vector3(2, 0, 0)
	await t.frames(2)
	host.interact()
	await t.frames(30)
	t.check(host.prompt.visible == false, "no prompt for a taken car")
	t.check(host.local_car == null and host.cars[0].driver == a_id, "host cannot take it")
	t.check(not host.net.host_enter(1, 0), "second claim refused")
	var far := host.cars[1]
	host.player.global_position = far.global_position + Vector3(40, 0, 0)
	t.check(not host.net.host_enter(1, 1), "too far away refused")
	t.check(not host.net.host_enter(1, 99), "bad index refused")
	# A client cannot move a car it does not drive.
	var before := host.cars[1].net_pos
	host.net.handle_state(a_id, Vector3(500, 0, 0), 0.0, 1, 5.0)
	t.check(host.cars[1].net_pos == before, "state for a foreign car ignored")

	# The driven car shows up on the host, and the driver is hidden there.
	a.cars[0].global_position += Vector3(0, 0, -6)
	var seen := await h.wait_until(func(): return host.cars[0].net_pos.distance_to(a.cars[0].global_position) < 1.0 and not host.remotes[a_id].visible)
	t.check(seen, "driven car mirrored, driver hidden")

	# A late joiner sees the existing player and who drives.
	var b := h.join("B", PORT)
	var b_ok := await h.wait_until(func(): return b.remotes.has(a_id) and b.cars[0].driver == a_id)
	t.check(b_ok, "late joiner sees player and driver")
	t.check(a.remotes.has(b.multiplayer.get_unique_id()), "existing player sees the late joiner")

	# Leaving frees the car and removes the player everywhere.
	a.net.leave()
	var gone := await h.wait_until(func(): return host.cars[0].driver == 0 and not host.remotes.has(a_id) and not b.remotes.has(a_id) and b.cars[0].driver == 0)
	t.check(gone, "disconnect frees car and removes player")
	t.check(not host.cars[0].puppet, "host simulates the freed car")

	# The host quitting sends everyone back.
	var messages: Array[String] = []
	b.net.connection_lost.connect(func(reason: String): messages.append(reason))
	host.net.leave()
	await h.wait_until(func(): return not messages.is_empty(), 600)
	t.check(not messages.is_empty() and messages[0].contains("Host"), "client is told the host left")
	t.check(b.remotes.is_empty() and b.multiplayer.multiplayer_peer is OfflineMultiplayerPeer, "client reset")
	h.close_all()

	# A host that is not there: say so, do not sit in an empty world.
	var lost := h.join("Lonely", 17799)
	lost.net.connect_timeout = 1.0
	var reasons: Array[String] = []
	lost.net.connection_lost.connect(func(reason: String): reasons.append(reason))
	t.check(lost.net.status().begins_with("Connecting"), "shows that it is connecting")
	await h.wait_until(func(): return not reasons.is_empty(), 300)
	t.check(not reasons.is_empty() and reasons[0].contains("Could not connect"), "timeout reported")
	t.check(lost.net.status().begins_with("Solo"), "back to solo after failing")
	h.close_all()

	# Connected, but the host never answers (for example another version).
	var silent := h.silent_server("Silent", 17798)
	var shy := h.join("Shy", 17798)
	shy.net.connect_timeout = 2.0
	var shy_reasons: Array[String] = []
	shy.net.connection_lost.connect(func(reason: String): shy_reasons.append(reason))
	await h.wait_until(func(): return not shy_reasons.is_empty(), 400)
	t.check(not shy_reasons.is_empty() and shy_reasons[0].contains("same version"), "unanswered join reported")
	silent.close()
	h.close_all()
