extends RefCounted

const PORT := 17804

func run(t) -> void:
	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.party.mode = Party.MAGIC
	host.net.bot_fill = 2
	assert(host.net.host("Host", PORT) == OK)
	t.check(host.net.bots.size() == 2 and host.net.names.size() == 3, "magic fills with bots (%d)" % host.net.bots.size())
	var ids: Array = host.net.bots.keys()
	var a: Bot = host.net.bots[ids[0]]
	var b: Bot = host.net.bots[ids[1]]
	host.player.global_position = Vector3(0, 0.1, 400) # out of the way
	host.net.round.phase = Round.RUNNING
	host.net.round.left = 120.0

	# A blast lands on a bot: it gets out of the ring before it goes.
	a.teleport(Vector3(-20, 0.2, 30))
	b.teleport(Vector3(20, 0.2, 30))
	await t.frames(10)
	host.net.magic.spells.append([Magic.BLAST, b.body.global_position, ids[0], NetSession.now() + Magic.DELAY[Magic.BLAST]])
	var c: Vector3 = host.net.magic.spells[0][1]
	var out := false
	for i in int(Magic.DELAY[Magic.BLAST] * 60) - 5:
		await t.physics_frame
		host.net.round.left = 120.0
		if Vector2(b.body.global_position.x - c.x, b.body.global_position.z - c.z).length() > Magic.RADIUS[Magic.BLAST]:
			out = true
			break
	t.check(out, "a bot dashes out of a blast ring")
	host.net.magic.spells.clear()

	# Left to fight, they score on each other.
	var cast := 0
	for i in 60 * 20:
		await t.physics_frame
		host.net.round.left = 120.0
		cast = maxi(cast, host.net.magic.spell_ready.size())
		if host.net.scores.get(ids[0], 0) + host.net.scores.get(ids[1], 0) >= 3:
			break
	var total: int = host.net.scores.get(ids[0], 0) + host.net.scores.get(ids[1], 0)
	t.check(cast > 0, "bots cast spells")
	t.check(total >= 3, "bots score on each other (%d)" % total)

	# A new round puts them back on their start spots.
	host.net.host_new_round()
	await t.frames(3)
	var home := true
	for id in ids:
		var keys: Array = host.net.names.keys()
		keys.sort()
		home = home and host.net.bots[id].body.global_position.distance_to(Game.start_spot(keys.find(id))) < 2.0
	t.check(home, "a new round moves bots to their spots")
	host.net.bot_fill = 0
	host.net.host_fill_bots()
	t.check(host.net.bots.is_empty() and host.net.names.size() == 1, "and they can be taken out")
	h.close_all()
