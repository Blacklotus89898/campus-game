extends RefCounted

const PORT := 17783

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	host.local_color = 3
	host.net.colors[1] = 3
	a.local_color = 5
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	await t.frames(30)
	# A stands 12 m east of the host player; A shoots west, through the host player.
	a.player.global_position = Vector3(12, 0.1, 29)
	var placed := await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(12, 0.1, 29)) < 1.5 and host.remotes[a_id].global_position.distance_to(Vector3(12, 0.1, 29)) < 1.5)
	t.check(placed, "client is in place on the host")
	# Place the host player; re-place it until it stays (it may start on top of something and get pushed off).
	for attempt in 10:
		host.player.global_position = Vector3(0, 0.1, 29)
		host.player.velocity = Vector3.ZERO
		await t.frames(3)
		if host.player.global_position.distance_to(Vector3(0, 0, 29)) < 0.5:
			break
	t.check(host.player.global_position.distance_to(Vector3(0, 0, 29)) < 0.5, "host player in place: %s" % str(host.player.global_position))
	host.net.history.clear() # the test teleported it: no rewinding to where it was
	a.net.request_fire(Vector3(12, 1.2, 29), Vector3(-1, 0, 0))
	var hit := await h.wait_until(func(): return host.net.scores.get(a_id, 0) == 1 and a.net.scores.get(a_id, 0) == 1)
	t.check(hit, "hit scores for the shooter on both peers")
	t.check(host.player.slow_left > 0.0 and not host.player.can_shoot(), "victim is slowed on the host")
	t.check(await h.wait_until(func(): return a.remotes[1].slow_left > 0.0), "victim shows slowed on the shooter's peer")
	t.check(host.player.body_material.albedo_color == Paint.HIT_COLOR, "victim is tinted red when hit")

	# The same victim cannot score again within 3 s (host clock passed in).
	var t0 := NetSession.now()
	host.net.hoppers.clear()
	t.check(host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3(-1, 0, 0), t0 + 1.0), "second shot is fired")
	t.check(host.net.scores[a_id] == 1, "but scores nothing within 3 s")
	t.check(host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3(-1, 0, 0), t0 + 4.5), "third shot is fired")
	t.check(host.net.scores[a_id] == 2, "scores again after 3 s")

	# A wall or the ground makes a splat on every peer.
	host.player.slow_left = 0.0 # it was painted earlier
	var before := host.splats.size()
	t.check(host.net.host_fire(1, Vector3(0, 2, 29), Vector3(0, -1, 0), t0 + 10.0), "host fires at the ground")
	await h.wait_until(func(): return a.splats.size() >= 1)
	t.check(host.splats.size() == before + 1 and a.splats.size() >= 1, "splat on both peers")

	# Refusals.
	var scores_before: Dictionary = host.net.scores.duplicate()
	host.remotes[a_id].hit_by(Color.RED)
	t.check(not host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3(-1, 0, 0), t0 + 20.0), "slowed shooter refused")
	host.remotes[a_id].slow_left = 0.0
	t.check(not host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3.ZERO, t0 + 21.0), "zero direction refused")
	t.check(not host.net.host_fire(a_id, Vector3(500, 1.2, 29), Vector3(-1, 0, 0), t0 + 22.0), "far-away origin refused")
	t.check(not host.net.host_fire(a_id, Vector3(NAN, 1.2, 29), Vector3(-1, 0, 0), t0 + 23.0), "NaN origin refused")
	t.check(not host.net.host_fire(999, Vector3(12, 1.2, 29), Vector3(-1, 0, 0), t0 + 24.0), "unknown sender refused")
	t.check(host.net.scores == scores_before, "refused shots score nothing")
	# Empty hopper.
	host.net.hoppers[a_id] = Paint.Hopper.new()
	var fired := 0
	for i in 40:
		if host.net.host_fire(a_id, Vector3(12, 1.2, 29), Vector3(0, 1, 0), t0 + 30.0 + i * Paint.COOLDOWN):
			fired += 1
	t.check(fired < 40 and fired > Paint.HOPPER_SIZE, "hopper runs dry on the host, fired=%d" % fired)
	# Driving shooters cannot fire.
	host.net.hoppers.clear()
	host.player.global_position = host.cars[0].global_position + Vector3(2, 0, 0)
	host.interact()
	await t.frames(3)
	t.check(host.local_car != null and not host.net.host_fire(1, host.car.global_position + Vector3(0, 2, 0), Vector3.FORWARD, t0 + 100.0), "driver cannot shoot")

	# Splats are capped.
	for i in 250:
		host.add_splat(Vector3(i, 0, 0), Vector3.UP, Color.RED)
	await t.frames(1)
	t.check(host.splats.size() == Paint.MAX_SPLATS, "splat cap")
	h.close_all()
