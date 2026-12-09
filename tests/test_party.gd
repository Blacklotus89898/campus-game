extends RefCounted
# King of the hill and tag.

const PORT := 17798

func run(t) -> void:
	t.check(Party.parse("hill") == Party.HILL and Party.parse("TAG") == Party.TAG and Party.parse("x") == Party.PAINT, "modes parse")
	var c := Vector3(0, 0, 0)
	t.check(Party.holder(c, {1: Vector3(2, 0, 2)}) == 1, "alone in the ring: holder")
	t.check(Party.holder(c, {1: Vector3(2, 0, 2), 2: Vector3(-3, 0, 0)}) == 0, "two in the ring: contested")
	t.check(Party.holder(c, {1: Vector3(20, 0, 0)}) == 0, "outside: nobody")
	t.check(Party.holder(c, {1: Vector3(1, 20, 0)}) == 0, "on a roof above: nobody")
	t.check(Party.king(c, {1: Vector3(2, 0, 2), 2: Vector3(-5, 0, 0)}) == [1, 2], "contested: the one nearest the middle is king")
	var p := Party.new()
	p.mode = Party.HILL
	var got := []
	for i in 30:
		got.append_array(p.tick(0.1, {1: Vector3(1, 0, 0), 2: Vector3(30, 0, 0)}, c, 2))
	t.check(got == [1, 1, 1] or got == [1, 1], "the king earns a point a second: %s" % str(got))
	p.hill_left = 0.05
	p.tick(0.1, {}, c, 2)
	t.check(p.hill_index == 1 and p.hill_left > 50.0, "the hill moves on")
	# Tag.
	var g := Party.new()
	g.mode = Party.TAG
	g.new_round([5, 3, 9], 1, 2)
	t.check([3, 5, 9].has(g.it), "someone is it")
	var it := g.it
	var other := 3 if it != 3 else 5
	t.check(not g.try_tag(other, it), "only it can tag")
	t.check(g.try_tag(it, other) and g.it == other, "it passes on a hit")
	t.check(not g.try_tag(other, it), "no tag-backs for a moment")
	g.tick(Party.TAG_IMMUNE + 0.1, {}, c, 0)
	t.check(g.try_tag(other, it), "but later, yes")
	var copy := Party.new()
	copy.from_array(g.to_array())
	t.check(copy.mode == Party.TAG and copy.it == g.it, "state syncs")
	var pts := []
	for i in 20:
		pts.append_array(g.tick(0.1, {g.it: Vector3.ZERO, 77: Vector3.ONE}, c, 0))
	t.check(pts.has(77) and not pts.has(g.it), "runners score, it does not")

	# Over the network: tag passes on a hit and everyone sees who is it.
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.party.mode = Party.TAG
	assert(host.net.host("Host", PORT) == OK)
	var a := h.join("A", PORT)
	await h.wait_until(func(): return a.remotes.has(1) and host.remotes.size() == 1)
	var a_id := a.multiplayer.get_unique_id()
	t.check(host.net.party.it == 1, "hosting tag: the host starts as it")
	t.check(await h.wait_until(func(): return a.net.party.mode == Party.TAG and a.net.party.it != 0), "the joiner learns the mode and who is it")
	host.net.party.it = 1
	host.net.party.immune_left = 0.0
	host.net.broadcast_party()
	await t.frames(30)
	a.player.global_position = Vector3(12, 0.1, 29)
	await h.wait_until(func(): return host.net.states.has(a_id) and host.remotes[a_id].global_position.distance_to(Vector3(12, 0.1, 29)) < 1.5)
	host.net.history.clear()
	host.player.global_position = Vector3(0, 0.1, 29)
	await t.frames(3)
	host.net.hoppers.clear()
	host.net.host_fire(1, Vector3(0, 1.2, 29), Vector3(1, 0, 0), NetSession.now() + 50.0)
	t.check(host.net.party.it == a_id, "the host tags A")
	t.check(await h.wait_until(func(): return a.net.party.it == a_id), "A knows it is it")
	t.check(a.hud.party_status_text().begins_with("YOU ARE IT"), "and the HUD says so")
	t.check(host.net.scores.get(1, 0) == 0, "a tag scores nothing by itself")
	# Points tick for the runner.
	var before: int = host.net.scores.get(1, 0)
	await t.frames(150)
	t.check(host.net.scores.get(1, 0) > before, "the runner scores while not it")
	h.close_all()
