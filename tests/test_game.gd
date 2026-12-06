extends RefCounted

func run(t) -> void:
	var game := Game.new()
	t.root.add_child(game)
	await t.frames(30)
	game.player.global_position = game.car.global_position + Vector3(10, 0, 0)
	game.interact()
	t.check(not game.car.driven and game.player.visible, "out of range does nothing")
	await t.frames(2)
	t.check(not game.prompt.visible, "no prompt when far")
	game.player.global_position = game.car.global_position + Vector3(2, 0, 0)
	await t.frames(2)
	t.check(game.prompt.visible, "prompt near car")
	game.interact()
	t.check(game.car.driven and not game.player.visible and not game.player.active, "entered")
	t.check(game.camera.target == game.car, "camera follows car")
	var hidden: Vector3 = game.player.global_position
	await t.frames(30)
	t.check(game.player.global_position.is_equal_approx(hidden), "hidden player stays put")
	game.car.speed = 5.0
	game.interact()
	t.check(game.car.driven, "no exit at speed")
	game.car.speed = 0.0
	var left: Vector3 = -game.car.global_transform.basis.x
	var wall := World.make_block("w", game.car.global_position + left * 1.8 + Vector3.UP, Vector3(8, 3, 0.5), Color.GRAY)
	game.add_child(wall)
	await t.frames(3)
	game.interact()
	t.check(not game.car.driven and game.player.visible, "exited")
	t.check(game.camera.target == game.player, "camera follows player")
	t.check((game.player.global_position - game.car.global_position).dot(left) < -1.0, "lands on free side")
	await t.frames(60)
	t.check(game.player.is_on_floor(), "standing after exit")
