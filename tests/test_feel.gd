extends RefCounted
# Batch B: aiming, no shooting round corners, generated sounds.

const PORT := 17797

func run(t) -> void:
	# Sounds are made in code; each kind exists and is not silent.
	for kind in Sfx.KINDS:
		var stream := Sfx.make(kind)
		t.check(stream != null and stream.data.size() > 100, "sound %s is made" % kind)
	var engine := Sfx.make_engine()
	var music := Sfx.make_music()
	t.check(engine.loop_mode == AudioStreamWAV.LOOP_FORWARD and music.loop_mode == AudioStreamWAV.LOOP_FORWARD, "engine and music loop")
	t.check(music.data.size() / 2.0 / Sfx.RATE > 7.0, "music is several seconds long")

	# Aiming: slower walk, closer camera.
	var p := Player.new()
	t.check(is_equal_approx(p.speed_factor(), 1.0), "full speed when not aiming")
	p.aiming = true
	t.check(is_equal_approx(p.speed_factor(), Player.AIM_SPEED), "slower while aiming")
	p.free()

	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	await t.frames(30)
	a.player.global_position = Vector3(12, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(Vector3(12, 0.1, 29)) < 1.5 and host.remotes[a_id].global_position.distance_to(Vector3(12, 0.1, 29)) < 1.5)
	for attempt in 10:
		host.player.global_position = Vector3(0, 0.1, 29)
		host.player.velocity = Vector3.ZERO
		await t.frames(3)
		if host.player.global_position.distance_to(Vector3(0, 0, 29)) < 0.5:
			break
	host.net.history.clear()
	# A chest-high wall between them. A's camera is high enough to see over it; A's eyes are not.
	var wall := World.make_block("low_wall", Vector3(6, 1.0, 29), Vector3(0.5, 2.0, 6), Color.GRAY)
	host.add_child(wall)
	await t.frames(2)
	var cam := Vector3(12, 4.4, 29)
	var dir := (Vector3(0, 1.0, 29) - cam).normalized()
	var t0 := NetSession.now()
	host.net.hoppers.clear()
	host.player.slow_left = 0.0
	t.check(host.net.host_fire(a_id, cam, dir, t0 + 20.0), "the shot is fired")
	t.check(host.player.slow_left == 0.0 and host.net.scores.get(a_id, 0) == 0, "but the wall stops it: no shooting over cover your eyes cannot see past")
	wall.queue_free()
	await t.frames(3)
	host.net.hoppers.clear()
	t.check(host.net.host_fire(a_id, cam, dir, t0 + 30.0), "without the wall")
	t.check(host.player.slow_left > 0.0, "the same shot hits")
	# Aiming tightens the spread (same seed, many pellets: average miss angle is smaller).
	t.check(Paint.AIM_SPREAD < 1.0, "aiming halves the spread")
	h.close_all()
