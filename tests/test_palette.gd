extends RefCounted

func run(t) -> void:
	t.check(Palette.COLORS.size() == 8, "8 colours")
	var seen := {}
	for c in Palette.COLORS:
		seen[c] = true
	t.check(seen.size() == 8, "colours are distinct")
	t.check(Palette.NAMES.size() == 8, "8 names")
	t.check(Palette.clamp_index(99) == 0 and Palette.clamp_index(-1) == 0 and Palette.clamp_index(5) == 5, "clamp_index")
	var game := Game.new()
	t.root.add_child(game)
	for i in 3:
		t.check(game.cars[i].base_color == Palette.COLORS[i], "car %d base colour" % i)
		t.check(game.cars[i].body_material.albedo_color == Palette.COLORS[i], "car %d painted" % i)
	game.cars[0].set_color(Color.GREEN)
	t.check(game.cars[0].body_material.albedo_color == Color.GREEN, "set_color")
	game.cars[0].reset_color()
	t.check(game.cars[0].body_material.albedo_color == Palette.COLORS[0], "reset_color")
