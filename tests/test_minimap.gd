extends RefCounted

const PORT := 17793

func run(t) -> void:
	# Turned map: what the camera looks at is up.
	t.check(Minimap.to_map(Vector2.ZERO, 0.0, Vector2(0, -10), 1.0).is_equal_approx(Vector2(0, -10)), "ahead (north, yaw 0) is up")
	t.check(Minimap.to_map(Vector2.ZERO, 0.0, Vector2(10, 0), 1.0).is_equal_approx(Vector2(10, 0)), "right is right")
	t.check(Minimap.to_map(Vector2.ZERO, PI / 2, Vector2(-10, 0), 2.0).is_equal_approx(Vector2(0, -5)), "turned left: west is up, scaled")
	t.check(Minimap.to_map(Vector2(5, 5), PI, Vector2(5, 15), 1.0).is_equal_approx(Vector2(0, -10)), "turned around, off centre")

	# What is on it: teammates and sites, never the other team.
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
	await h.wait_until(func(): return a.remotes.size() == 2 and b.remotes.size() == 2 and host.remotes.size() == 2 and host.net.strike.teams.size() == 3)
	await t.frames(10)
	var b_id := b.multiplayer.get_unique_id()
	var s := host.net.strike
	var blips := host.minimap_blips()
	var dots := blips.filter(func(x): return x.get("kind", "dot") == "dot")
	t.check(dots.size() == 1 and dots[0].color == Strike.TEAM_COLORS[s.teams[b_id]], "only the teammate is a dot (%d dots)" % dots.size())
	t.check(blips.filter(func(x): return x.get("kind", "") == "text").size() == host.sites.size(), "sites A and B are on the map")
	t.check(blips.filter(func(x): return x.get("kind", "") == "me").size() == 1, "and me")
	s.phase = Strike.LIVE
	s.bomb = Strike.PLANTED
	s.bomb_pos = host.sites[0]
	s.bomb_left = 20.0
	s.left = 90.0
	host.net.broadcast_strike(false)
	t.check(await h.wait_until(func(): return b.minimap_blips().any(func(x): return x.get("color", Color.WHITE) == Color(1, 0.1, 0.1))), "a planted bomb shows up")
	host.update_minimap(true)
	t.check(host.minimap.big and host.minimap.big_scale > 0.0, "N shows the big map")
	h.close_all()
