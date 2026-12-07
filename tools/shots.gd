extends SceneTree
# Renders a few views of the walk-in buildings to PNGs (needs a window, not --headless).
# "$GD" --path . --script res://tools/shots.gd -- --out=C:/somewhere

var out_dir := "user://shots"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out_dir = arg.get_slice("=", 1)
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
	cam.fov = 75.0
	DirAccess.make_dir_recursive_absolute(out_dir)
	var n := 0
	for plan in game.world.interiors:
		var outline: PackedVector2Array = plan.outline
		var box := Rect2(outline[0], Vector2.ZERO)
		for q in outline:
			box = box.expand(q)
		var door: Dictionary = plan.doors[0]
		for d in plan.doors:
			if not d.stair.is_empty():
				door = d
		var g: float = plan.ground
		var outside: Vector2 = door.pos + door.out * 18.0
		var views := [
			[Vector3(outside.x, g + 4.0, outside.y), Vector3(door.pos.x, g + 1.0, door.pos.y)],
			[Vector3((door.pos - door.out * 1.5).x, g + 1.6, (door.pos - door.out * 1.5).y), Vector3(box.get_center().x, g + 1.2, box.get_center().y)],
		]
		var core: Dictionary = plan.core
		var c: Vector2 = core.start - core.along * 3.0 + core.inward * 2.0
		var c_to: Vector2 = core.start + core.along * 3.0 + core.inward * 1.5
		views.append([Vector3(c.x, g + 2.0, c.y), Vector3(c_to.x, g + 2.0, c_to.y)])
		views.append([Vector3(c.x, plan.levels[1] + 1.6, c.y), Vector3(box.get_center().x, plan.levels[1] + 1.2, box.get_center().y)])
		for v in views:
			cam.global_position = v[0]
			cam.look_at(v[1])
			for i in 8:
				await process_frame
			var img := root.get_viewport().get_texture().get_image()
			img.save_png(out_dir.path_join("shot_%d.png" % n))
			n += 1
	print("saved %d shots to %s" % [n, out_dir])
	quit()
