extends RefCounted
# First-game tips: shown one at a time, then never again.

func run(t) -> void:
	Settings.reset()
	var game := Game.new()
	t.root.add_child(game)
	await t.frames(3)
	t.check(game.tips.size() == Game.TIPS.size(), "a new player gets the tips")
	game._tick_tips(2.0)
	t.check(game.tip.visible and game.tip.text.begins_with(Game.TIPS[0]), "the first tip shows: " + game.tip.text)
	t.check(game.tip.text.contains("more"), "and says how many are left")
	for i in Game.TIPS.size() + 1:
		game._tick_tips(Game.TIP_TIME + 0.1)
	t.check(not game.tip.visible and Settings.tips_done, "after the last one, tips are done")
	t.check(not Settings.strike_tips_done, "Strike tips are separate")
	game.net.strike_mode = true
	game.queue_strike_tips()
	game.queue_strike_tips()
	t.check(game.tips.size() == Game.STRIKE_TIPS.size(), "Strike tips queue once")
	game.queue_free()
	await t.frames(2)
	var again := Game.new()
	t.root.add_child(again)
	await t.frames(3)
	t.check(again.tips.is_empty(), "the next game shows no tips")
	again.queue_free()
	await t.frames(2)
	Settings.reset()
