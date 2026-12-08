extends RefCounted

func run(t) -> void:
	var data := World.load_data()
	var ramps := Ramps.build_all(data)
	var marked: Array = data.buildings.filter(func(e): return Ramps.wanted(e))
	t.check(marked.size() >= 32 and marked.size() < data.buildings.size(), "ramps on the campus buildings only (%d of %d)" % [marked.size(), data.buildings.size()])
	t.check(ramps.size() == marked.size() + 1, "every marked building has a ramp plus the stunt ramp, got %d for %d buildings" % [ramps.size(), marked.size()])
	var outlines: Array = []
	var clipped := 0
	for entry in data.buildings:
		outlines.append(World.points(entry.pts))
	for entry in marked:
		var p := Ramps.plan(entry, outlines, data.bounds)
		t.check(not p.is_empty(), "building %d has a ramp" % int(entry.id))
		if p.is_empty():
			continue
		var rise: float = p.top - p.base.y
		var slope := rad_to_deg(atan(rise / p.length))
		t.check(slope <= 41.0 and slope > 5.0, "building %d slope %f" % [int(entry.id), slope])
		t.check(Ramps.clear(Ramps.footprint(p.base, p.up, 8.0, p.width), outlines, data.bounds), "building %d ramp entrance is on open ground" % int(entry.id))
		var own := World.points(entry.pts)
		if Ramps.overlap_area(Ramps.footprint(p.base, p.up, p.length - 0.4, p.width), outlines, own) > 1.0:
			clipped += 1
		var top_end: Vector2 = Vector2(p.base.x, p.base.z) + p.up * p.length
		var inside := false
		for o: PackedVector2Array in outlines:
			if Geometry2D.is_point_in_polygon(top_end + p.up * 1.0, o):
				inside = true
		t.check(inside, "building %d ramp ends at its roof" % int(entry.id))

	t.check(clipped == 0, "no ramp cuts into a neighbouring building, got %d" % clipped)

	# Geometry: a ray down the middle hits the slope at half height.
	var w := Ramps.wedge("T", Vector3(0, 0, 0), Vector2(1, 0), 20.0, 6.0, 8.0)
	t.root.add_child(w)
	await t.frames(2)
	var q := PhysicsRayQueryParameters3D.create(Vector3(10, 20, 0), Vector3(10, -5, 0))
	var hit: Dictionary = t.root.world_3d.direct_space_state.intersect_ray(q)
	t.check(not hit.is_empty() and absf(hit.position.y - 4.0) < 0.2, "wedge is at half height midway")
	w.free()

	# A car can drive up the Arts ramp onto the roof.
	var game := Game.new()
	t.root.add_child(game)
	await t.frames(2)
	var arts := {}
	for entry in data.buildings:
		if entry.kind == "arts":
			arts = Ramps.plan(entry, outlines, data.bounds)
	var car := game.car
	car.set_physics_process(false)
	car.position = arts.base - Vector3(arts.up.x, 0, arts.up.y) * 6.0 + Vector3(0, 0.3, 0)
	car.rotation.y = atan2(-arts.up.x, -arts.up.y)
	car.speed = 0.0
	car.travel = Vector3.ZERO
	car.velocity = Vector3.ZERO
	var max_y := 0.0
	var slope_lag := 0.0
	var last_normal := Vector3.UP
	for i in 450:
		await t.physics_frame
		car.step(1.0, 0.0, false, 1.0 / 60)
		max_y = maxf(max_y, car.position.y)
		var steady := car.is_on_floor() and car.get_floor_normal().is_equal_approx(last_normal)
		last_normal = car.get_floor_normal() if car.is_on_floor() else Vector3.UP
		if steady and car.get_floor_normal().y < 0.97:
			slope_lag = maxf(slope_lag, rad_to_deg(car.travel.angle_to(-car.global_transform.basis.z.slide(car.get_floor_normal()))))
	t.check(max_y > arts.top - 1.5, "car reaches the roof, max y=%f top=%f" % [max_y, arts.top])
	var start := game.world.get_node_or_null("RampStart")
	t.check(start != null and start.global_position.distance_to(Game.SPAWN) < 40.0, "stunt ramp near the spawn")
	t.check(slope_lag < 3.0, "travel follows the slope on a ramp, lag=%f deg" % slope_lag)

	# Every face of a wedge looks outward (the solid is convex, so every corner lies behind every face).
	var wedge := Ramps.wedge("W", Vector3(0, 0, 0), Vector2(0, -1), 20.0, 6.0, 8.0)
	var mesh_instance: MeshInstance3D
	for child in wedge.get_children():
		if child is MeshInstance3D:
			mesh_instance = child
	var arrays := (mesh_instance.mesh as ArrayMesh).surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var inside_out := 0
	for i in range(0, verts.size(), 3):
		var n := normals[i]
		for v in verts:
			if n.dot(v - verts[i]) > 0.01:
				inside_out += 1
				break
	t.check(verts.size() > 0 and inside_out == 0, "no wedge face is inside out (%d bad)" % inside_out)
	wedge.free()
