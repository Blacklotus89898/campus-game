extends RefCounted

const PORT := 17805

func run(t) -> void:
	var s := Strike.new()
	s.teams = {1: Strike.BLUE}
	s.hp = {1: 100}
	s.money = {1: 1000}
	t.check(s.buy(1, Strike.BUY_DECOY) and s.utility[1] == Strike.DECOY and s.money[1] == 800, "buy a decoy ($200)")
	t.check(not s.buy(1, Strike.BUY_SMOKE), "one throwable at a time")

	var h := NetHarness.new(t)
	var host := h.add_peer("Host")
	host.net.bind_ip = "127.0.0.1"
	host.net.strike_mode = true
	host.net.bot_fill = 1
	host.local_team = Strike.BLUE
	assert(host.net.host("Host", PORT) == OK)
	var ss := host.net.strike
	var bot_id: int = host.net.bots.keys()[0]
	var bot: Bot = host.net.bots[bot_id]
	ss.teams[bot_id] = Strike.ORANGE
	ss.teams[1] = Strike.BLUE
	ss.phase = Strike.LIVE
	ss.left = 90.0
	ss.live_time = 90.0
	ss.carrier = 0
	ss.bomb = Strike.PLANTED # a defender bot with a planted bomb far away would walk; hold it still instead
	ss.bomb_pos = Vector3(0, 0, 900)
	ss.bomb_left = 99.0
	host.player.global_position = Vector3(0, 0.1, 400)
	var spot := Vector3(0, 0.2, 30)
	bot.teleport(spot)
	await t.frames(3)
	var hp_before: int = ss.hp[bot_id]
	# A teammate's decoy: ignored.
	ss.teams[77] = Strike.ORANGE
	host.net.throws.detonate(Strike.DECOY, spot + Vector3(15, 0, 0), 77)
	t.check(bot.lure_left == 0.0, "a bot ignores its own side's decoy")
	# An enemy decoy off to the side: it turns to look.
	host.net.throws.detonate(Strike.DECOY, spot + Vector3(15, 0, 0), 1)
	t.check(bot.lure_left > 0.0, "an enemy decoy nearby lures a bot")
	var faced := false
	for i in 30:
		await t.physics_frame
		ss.left = 90.0
		var look := Vector2(-sin(bot.body.view_yaw), -cos(bot.body.view_yaw))
		if look.dot(Vector2(1, 0)) > 0.95:
			faced = true
			break
	t.check(faced, "it turns to look at it")
	t.check(host.decoys.size() == 2, "both decoys make noise on the host's screen")
	t.check(ss.hp[bot_id] == hp_before, "a decoy hurts nobody")
	bot.teleport(spot + Vector3(0, 0, Throwable.DECOY_HEAR + 5.0))
	bot.hear(spot, 1)
	t.check(bot.lure_left == 0.0 and ss.is_alive(bot_id), "bots too far away do not hear it")
	bot.hear(spot + Vector3(0, 0, Throwable.DECOY_HEAR), 1)
	t.check(bot.lure_left > 0.0, "(but do when close)")
	h.close_all()
