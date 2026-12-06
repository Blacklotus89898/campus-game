extends RefCounted

func run(t) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var ok := 0
	for i in 300:
		var ip := "%d.%d.%d.%d" % [rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255), rng.randi_range(0, 255)]
		var port := rng.randi_range(1024, 65535)
		var code := RoomCode.encode(ip, port)
		var back := RoomCode.decode(code)
		if code.length() == 11 and code[5] == "-" and back.get("ip", "") == ip and back.get("port", 0) == port:
			ok += 1
	t.check(ok == 300, "300 random codes round trip (%d)" % ok)
	var code := RoomCode.encode("192.168.1.100", 7777)
	t.check(code != "" and RoomCode.decode(code) == {"ip": "192.168.1.100", "port": 7777}, "known address round trips: " + code)
	t.check(RoomCode.decode(code.to_lower()).ip == "192.168.1.100", "lower case works")
	t.check(RoomCode.decode(code.replace("-", " ")).ip == "192.168.1.100" and RoomCode.decode("  " + code + "  ").ip == "192.168.1.100", "spaces instead of the dash work")
	t.check(RoomCode.decode(code.replace("0", "O").replace("1", "I")).get("ip", "") == "192.168.1.100", "O and I read as 0 and 1")
	t.check(RoomCode.decode(code.replace("-", "")).get("port", 0) == 7777, "no dash works")
	# Typos are caught (a single changed character is detected most of the time; here: each position, count).
	var caught := 0
	var tried := 0
	for pos in 11:
		if code[pos] == "-":
			continue
		for letter in ["0", "5", "Z"]:
			if code[pos] == letter:
				continue
			tried += 1
			var bad: String = code.substr(0, pos) + letter + code.substr(pos + 1)
			if RoomCode.decode(bad).get("ip", "") != "192.168.1.100" or RoomCode.decode(bad).get("port", 0) != 7777:
				caught += 1
	t.check(caught == tried, "a changed character never gives the same address (%d/%d)" % [caught, tried])
	t.check(RoomCode.decode("").is_empty() and RoomCode.decode("ABC").is_empty() and RoomCode.decode("UUUUU-UUUUU").is_empty() and RoomCode.decode(code + "A").is_empty(), "bad input gives nothing")
	t.check(RoomCode.encode("1.2.3", 7777) == "" and RoomCode.encode("1.2.3.999", 7777) == "" and RoomCode.encode("a.b.c.d", 7777) == "" and RoomCode.encode("1.2.3.4", 0) == "" and RoomCode.encode("1.2.3.4", 70000) == "", "bad addresses are not encoded")
	# The join box takes a code or an address.
	t.check(Main.resolve_target(code, 1234) == ["192.168.1.100", 7777], "join box: code")
	t.check(Main.resolve_target("10.0.0.5", 8080) == ["10.0.0.5", 8080], "join box: address")
	t.check(Main.resolve_target("10.0.0.5:9000", 8080) == ["10.0.0.5", 9000], "join box: address with port")
	t.check(Main.resolve_target("localhost", 8080) == ["localhost", 8080], "join box: host name")
	t.check(Main.room_codes(7777).size() == Main.lan_addresses().size(), "a code per local address")

	# Smoother
	var s := NetSmoother.new()
	t.check(s.sample(5.0)[0] == Vector3.ZERO, "empty smoother is harmless")
	s.push(10.0, Vector3(0, 0, 0), 0.0)
	s.push(10.1, Vector3(2, 0, 0), 1.0)
	t.check((s.sample(10.05)[0] as Vector3).is_equal_approx(Vector3(1, 0, 0)) and is_equal_approx(s.sample(10.05)[1], 0.5), "interpolates between samples")
	t.check(s.sample(99.0)[0] == Vector3(2, 0, 0) and s.sample(1.0)[0] == Vector3.ZERO, "never extrapolates, clamps at both ends")
	t.check(not s.push(10.2, Vector3(4, 0, 0), 0.0), "walking is not a snap")
	t.check(s.push(10.3, Vector3(400, 0, 0), 0.0) and s.size() == 1, "a teleport drops old samples")
	var w := NetSmoother.new()
	w.push(0.0, Vector3.ZERO, 3.0)
	w.push(1.0, Vector3.ZERO, -3.0)
	t.check(absf(absf(w.sample(0.5)[1]) - PI) < 0.01, "yaw turns the short way round")
	for i in 40:
		s.push(11.0 + i * 0.1, Vector3(i, 0, 0), 0.0)
	t.check(s.size() == NetSmoother.MAX_SAMPLES, "buffer is capped")

	# A puppet follows its samples smoothly and snaps on a teleport.
	t.root.add_child(World.make_block("g", Vector3(0, -0.5, 0), Vector3(200, 1, 200), Color.GRAY))
	var p := Player.new()
	p.puppet = true
	t.root.add_child(p)
	await t.frames(3)
	var now := NetSession.now()
	p.smoother.clear()
	p.smoother.push(now - 0.3, Vector3(0, 0, 0), 0.0)
	p.smoother.push(now - 0.2, Vector3(1, 0, 0), 0.0)
	p.smoother.push(now + 5.0, Vector3(1, 0, 0), 0.0)
	await t.frames(5)
	t.check(p.global_position.x > 0.99 and p.global_position.x < 1.01, "puppet draws the interpolated spot (%f)" % p.global_position.x)
	p.push_net(Vector3(60, 0, 0), 0.0)
	await t.frames(2)
	t.check(p.global_position.is_equal_approx(Vector3(60, 0, 0)), "a teleport snaps the puppet")
	var body_at: Vector3 = PhysicsServer3D.body_get_state(p.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM).origin
	t.check(body_at.distance_to(Vector3(60, 0, 0)) < 0.5, "and its physics body moves with it (bullets can hit it): %s" % str(body_at))
	p.free()

	# Ping
	var h := NetHarness.new(t)
	var host := h.host("Host", 17790)
	var a := h.join("A", 17790)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	t.check(await h.wait_until(func(): return a.net.ping_ms >= 0.0), "the client measures a ping")
	t.check(a.net.ping_ms < 1000.0 and a.net.status().contains("ping"), "ping is sensible and shown: " + a.net.status())
	a.net.ping_ms = -1.0
	a.net.record_ping(0.05)
	a.net.record_ping(0.15)
	t.check(a.net.ping_ms > 50.0 and a.net.ping_ms < 150.0, "ping is smoothed")
	t.check(host.net.ping_ms == -1.0 and not host.net.status().contains("ping"), "the host shows no ping")
	h.close_all()
