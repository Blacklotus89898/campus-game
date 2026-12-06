extends RefCounted

func run(t) -> void:
	var world := World.new()
	t.root.add_child(world)
	world.build()
	var walls := 0
	for b in World.BLOCKS:
		var body := world.get_node_or_null(NodePath(b.name))
		t.check(body is StaticBody3D, b.name + " is a static body")
		t.check(body != null and body.get_children().any(func(c): return c is CollisionShape3D), b.name + " collides")
		t.check(not b.name.to_lower().contains("Campus"), "no real name")
		if b.name.begins_with("Boundary"):
			walls += 1
	t.check(walls == 4, "four boundary walls")
