extends RefCounted

const PORT := 17781

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.host("Host", PORT)
	host.local_color = 3
	host.net.colors[1] = 3
	var a := h.join("A", PORT)
	a.local_color = 5
	var a_id := 0
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	a_id = a.multiplayer.get_unique_id()
	t.check(host.remotes[a_id].body_material.albedo_color == Palette.COLORS[5], "host sees client colour")
	t.check(a.remotes[1].body_material.albedo_color == Palette.COLORS[3], "client sees host colour")
	# Client drives car 0: everyone sees the driver's colour, parking restores it.
	a.player.global_position = a.cars[0].global_position + Vector3(2, 0, 0)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.net.states[a_id][1].distance_to(a.cars[0].global_position) < 3.0)
	a.interact()
	await h.wait_until(func(): return host.cars[0].driver == a_id and a.local_car == a.cars[0])
	await t.frames(5)
	t.check(host.cars[0].body_material.albedo_color == Palette.COLORS[5], "host sees car in driver colour")
	t.check(a.cars[0].body_material.albedo_color == Palette.COLORS[5], "driver sees own car colour")
	host.net.set_driver(0, 0)
	await t.frames(5)
	t.check(host.cars[0].body_material.albedo_color == Palette.COLORS[0], "parked car back to base")
	t.check(a.cars[0].body_material.albedo_color == Palette.COLORS[0], "client car back to base")
	# Out-of-range colour from a client is clamped by the host.
	var c := h.join("C", PORT)
	c.local_color = 99
	await h.wait_until(func(): return host.net.colors.has(c.multiplayer.get_unique_id()))
	t.check(host.net.colors[c.multiplayer.get_unique_id()] == 0, "bad colour clamped")
	h.close_all()
