extends RefCounted

func run(t) -> void:
	for kind in Sfx.KINDS:
		var s := Sfx.make(kind)
		t.check(s.data.size() > 1000 and s.data.size() % 2 == 0, "%s has samples" % kind)
		var peak := 0
		for i in range(0, s.data.size(), 2):
			peak = maxi(peak, absi(s.data.decode_s16(i)))
		t.check(peak > 3000 and peak < 32768, "%s is audible, not clipped (%d)" % [kind, peak])
	t.check(Sfx.volume_for(0.0) == 0.0 and Sfx.volume_for(60.0) < Sfx.volume_for(6.0) and Sfx.volume_for(9999.0) == -30.0, "far sounds are quieter, with a floor")
	t.check(Sfx.make("boom").data.size() > Sfx.make("shot").data.size(), "the bomb is a long sound")
	var game := Game.new()
	t.root.add_child(game)
	await t.frames(3)
	t.check(game.sfx.players.size() == Sfx.KINDS.size(), "a player per sound")
	game.sfx.toggle_mute()
	t.check(game.sfx.muted, "mute toggles")
	var me := game.multiplayer.get_unique_id()
	game.on_shot_heard(me, 5)
	t.check(game.marker_left > 0.0, "hit marker on a hit")
	game.marker_left = 0.0
	game.on_shot_heard(me, 0)
	t.check(game.marker_left == 0.0, "no marker on a miss")
	game.add_feed("A > B", true)
	game.add_feed("C > D", false)
	t.check(game.feed.text == "A > B\nC > D" and game.marker_left > 0.0, "kill feed and kill marker")
	for i in 8:
		game.add_feed("x%d" % i, false)
	t.check(game.feed_lines.size() == 5, "feed keeps 5 lines")
	game.free()
