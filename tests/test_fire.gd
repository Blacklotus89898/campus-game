extends RefCounted

func run(t) -> void:
	# Rules (pure).
	var s := Strike.new()
	s.teams = {1: Strike.BLUE, 2: Strike.ORANGE, 3: Strike.ORANGE}
	s.hp = {1: 100, 2: 100, 3: 100}
	s.money = {1: 1000, 2: 1000, 3: 1000}
	t.check(s.buy(1, Strike.BUY_FIRE) and s.utility[1] == Strike.FIRE and s.money[1] == 600, "buy a fire")
	s.phase = Strike.LIVE
	s.hp[1] = 0 # the thrower died: the fire still burns enemies
	t.check(not s.damage(1, 2, 10) and s.hp[2] == 100, "a dead shooter cannot shoot")
	t.check(not s.burn(1, 2, 10) and s.hp[2] == 90, "but their fire burns")
	t.check(not s.burn(2, 3, 10) and s.hp[3] == 100, "no friendly fire")
	var fires := [[Vector3(0, 0, 0), 99.0, 1]]
	t.check(not Throwable.fire_at(Vector3(2, 0.5, 1), fires).is_empty(), "inside the fire")
	t.check(Throwable.fire_at(Vector3(4, 0, 0), fires).is_empty(), "outside it")
	t.check(Throwable.fire_at(Vector3(0, 5, 0), fires).is_empty(), "on a roof above it")
	t.check(Throwable.doused(Vector3(0, 0, 0), Vector3(6, 0, 0)), "a smoke next to it puts it out")
	t.check(not Throwable.doused(Vector3(0, 0, 0), Vector3(12, 0, 0)), "a smoke far off does not")

	# Host burning (a single peer; the Game is not online).
	var floor_block := World.make_block("fire floor", Vector3(0, -0.5, 29), Vector3(40, 1, 40), Color.GRAY)
	t.root.add_child(floor_block)
	var game := Game.new()
	game.name = "Game"
	game.net.strike_mode = true
	t.root.add_child(game)
	await t.frames(2)
	var ss := game.net.strike
	ss.add_player(1, Strike.BLUE)
	ss.add_player(77, Strike.ORANGE)
	ss.phase = Strike.LIVE
	ss.left = 90.0
	game.player.global_position = Vector3(0, 0.1, 29)
	game.net.throws.detonate(Strike.FIRE, Vector3(0, 0.1, 29), 77)
	t.check(game.net.throws.fires.size() == 1 and game.fire_nodes.size() == 1, "a fire starts")
	game.net.throws.host_burn(0.6)
	t.check(ss.hp[1] == Strike.HP - Throwable.FIRE_DAMAGE, "and burns an enemy standing in it (%d)" % ss.hp[1])
	game.net.throws.host_burn(0.1)
	t.check(ss.hp[1] == Strike.HP - Throwable.FIRE_DAMAGE, "once per tick")
	game.net.throws.detonate(Strike.SMOKE, Vector3(3, 0.1, 29))
	t.check(game.net.throws.fires.is_empty() and game.fire_nodes.is_empty(), "a smoke puts it out")
	game.net.throws.detonate(Strike.FIRE, Vector3(1, 0.1, 29), 77)
	t.check(game.net.throws.fires.is_empty(), "a fire in smoke never starts")
