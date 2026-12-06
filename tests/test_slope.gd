extends RefCounted

const DT := 1.0 / 60

func run(t) -> void:
	t.check(is_zero_approx(World.height(0, 30)), "street level at the bottom")
	var last := 0.0
	var rising := true
	for u in range(0, 600, 10):
		var h := World.height(0, -u)
		rising = rising and h >= last
		last = h
	t.check(rising and last > 25.0, "climbs towards the mountain")

	var world := World.new()
	t.root.add_child(world)
	world.add_child(World.make_terrain(Rect2(-50, -400, 100, 450)))
	var z := -300.0
	var car := Car.new()
	car.position = Vector3(0, World.height(0, z) + 0.3, z) # faces -Z, uphill
	t.root.add_child(car)
	car.set_physics_process(false)
	for i in 60:
		await t.physics_frame
		car.step(0.0, 0.0, true, DT)
	var parked := car.position
	for i in 120:
		await t.physics_frame
		car.step(0.0, 0.0, true, DT)
	t.check(car.position.distance_to(parked) < 0.05, "brake holds on slope")
	for i in 180:
		await t.physics_frame
		car.step(0.0, 0.0, false, DT)
	t.check(car.speed < -0.5 and car.position.z > parked.z + 0.5, "rolls downhill, speed %f" % car.speed)
	t.check(car.model.global_transform.basis.y.z > 0.02, "model tilts with slope")

	var p := Player.new()
	p.active = false
	p.position = Vector3(10, World.height(10, z) + 0.3, z)
	t.root.add_child(p)
	for i in 60:
		await t.physics_frame
		p.step(Vector2.ZERO, false, DT)
	var stood := p.position
	for i in 120:
		await t.physics_frame
		p.step(Vector2.ZERO, false, DT)
	t.check(p.position.distance_to(stood) < 0.05, "idle player does not slide")
