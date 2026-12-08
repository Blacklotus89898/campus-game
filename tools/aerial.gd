extends SceneTree
# Two aerial views of the whole map to PNGs (needs a window): "$GD" --path . --script res://tools/aerial.gd -- C:/out/dir
func _initialize() -> void:
	_go.call_deferred()
func _go() -> void:
	Settings.file = "user://shots_settings.cfg"
	var game := Game.new()
	game.name = "Game"
	root.add_child(game)
	game.player.global_position = Vector3(0, -50, 900)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.make_current()
	cam.far = 3000.0
	for v in [[Vector3(-26, 520, 200), Vector3(-26, 0, -280), "a"], [Vector3(-200, 90, 60), Vector3(-200, 0, -300), "b"]]:
		cam.global_position = v[0]
		cam.look_at(v[1])
		for i in 8:
			await process_frame
		root.get_viewport().get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + "/aerial_%s.png" % v[2])
	quit()
