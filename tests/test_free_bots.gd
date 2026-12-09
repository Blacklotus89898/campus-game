extends RefCounted

const PORT := 17807

func _run_round(host, seconds: float, done: Callable) -> bool:
	for i in int(60 * seconds):
		await host.get_tree().physics_frame
		host.net.round.left = 120.0
		if done.call():
			return true
	return false

func run(t) -> void:
	# Pure: a runner never heads into "it".
	var from := Vector3(0, 0, 30)
	var chaser := Vector3(-10, 0, 30)
	var spot := Bot.flee_spot(from, chaser, [])
	t.check(spot.x > from.x, "tag: flee away from it (%s)" % str(spot))
	t.check(Bot.duel_range(Weapon.SCATTER) < Bot.duel_range(Weapon.SNIPER), "a scatter gun walks closer than a sniper")
	var push := Paint.hill_push(Vector3(0, 0, 0), Vector3(0, 0, 5))
	t.check(push.z > 5.0 and push.y > 0.0 and absf(push.x) < 0.01, "hill: a hit shoves away from the shooter")

	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.party.mode = Party.PAINT
	host.net.bot_fill = 2
	assert(host.net.host("Host", PORT) == OK)
	t.check(host.net.bots.size() == 2, "paintball fills with bots (%d)" % host.net.bots.size())
	var ids: Array = host.net.bots.keys()
	host.player.global_position = Vector3(0, 0.1, 400) # out of the way
	host.net.round.phase = Round.RUNNING
	host.net.round.left = 120.0
	host.net.bots[ids[0]].teleport(Vector3(-15, 0.2, 30))
	host.net.bots[ids[1]].teleport(Vector3(15, 0.2, 30))
	var scored := await _run_round(host, 25.0, func(): return host.net.scores.get(ids[0], 0) + host.net.scores.get(ids[1], 0) >= 3)
	t.check(scored, "paintball: bots score on each other (%d, %d)" % [host.net.scores.get(ids[0], 0), host.net.scores.get(ids[1], 0)])
	t.check(host.net.free_weapons.has(ids[0]) or host.net.free_weapons.has(ids[1]), "bots pick a gun")

	# King of the hill: they go to the ring.
	host.net.party.mode = Party.HILL
	host.net.broadcast_party()
	var hill: Vector3 = host.hill_spots()[host.net.party.hill_index % host.hill_spots().size()]
	for b in host.net.bots.values():
		b.teleport(hill + Vector3(30, 0.5, 0))
	var near := func() -> bool:
		for b in host.net.bots.values():
			if Vector2(b.body.global_position.x - hill.x, b.body.global_position.z - hill.z).length() < Party.HILL_RADIUS:
				return true
		return false
	t.check(await _run_round(host, 20.0, near), "hill: a bot walks into the ring")
	host.net.host_new_round()
	await t.frames(3)
	var close := true
	for b in host.net.bots.values():
		close = close and Vector2(b.body.global_position.x - hill.x, b.body.global_position.z - hill.z).length() < Game.HILL_START + 8.0
	t.check(close, "hill: a new round starts everyone near the ring")
	host.net.round.phase = Round.RUNNING
	host.net.round.left = 120.0

	# Tag: "it" tags someone; the others run.
	host.net.party.mode = Party.TAG
	host.net.party.it = ids[0]
	host.net.broadcast_party()
	host.net.bots[ids[0]].teleport(Vector3(-12, 0.2, 30))
	host.net.bots[ids[1]].teleport(Vector3(0, 0.2, 30))
	var runner: Bot = host.net.bots[ids[1]]
	await t.frames(60)
	t.check(runner.body.global_position.x > 0.5 or host.net.party.it != ids[0], "tag: the runner moves away from it (x %.1f)" % runner.body.global_position.x)
	t.check(await _run_round(host, 30.0, func(): return host.net.party.it != ids[0]), "tag: it bot tags someone")
	h.close_all()
