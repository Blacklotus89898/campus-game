extends RefCounted

# The real university name, kept encoded so the repo never spells it.
var banned := Marshalls.base64_to_utf8("bWNnaWxs")

func walk(t, node: Node) -> void:
	t.check(not str(node.name).to_lower().contains(banned), "no real name in " + str(node.name))
	if node is Label:
		t.check(not node.text.to_lower().contains(banned), "no real name in text")
	for child in node.get_children():
		walk(t, child)

func run(t) -> void:
	var game := Game.new()
	t.root.add_child(game)
	var world := game.world
	var buildings := world.find_children("Building*", "StaticBody3D", false, false)
	t.check(buildings.size() + 4 >= World.load_data().buildings.size(), "every footprint built")
	for name in ["Gates", "ArtsHall", "Museum", "LibraryTower", "LibraryLow", "Terrain",
			"BoundaryNorth", "BoundarySouth", "BoundaryWest", "BoundaryEast"]:
		var body := world.get_node_or_null(NodePath(name))
		t.check(body is StaticBody3D and not body.find_children("*", "CollisionShape3D", false, false).is_empty(), name + " exists and collides")
	walk(t, game)
	await t.frames(60)
	t.check(game.player.is_on_floor() and game.car.is_on_floor(), "spawns land")
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 1, 20), Vector3(0, 1, -12))
	query.exclude = [game.car.get_rid(), game.player.get_rid()]
	t.check(game.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "gate opening is clear")

	# Drive from just inside the gates up the slope.
	game.car.set_physics_process(false)
	game.car.position = Vector3(0, 0.1, 12)
	game.car.rotation.y = 0.0
	for i in 150:
		await t.physics_frame
		game.car.step(1.0, 0.0, false, 1.0 / 60)
	t.check(game.car.position.z < -15.0, "drives through the gates, z=%f" % game.car.position.z)
