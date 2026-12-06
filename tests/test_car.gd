extends RefCounted

const DT := 1.0 / 60

func run(t) -> void:
	var s := 0.0
	for i in 600:
		s = Car.next_speed(s, 1.0, false, DT)
	t.check(is_equal_approx(s, 18.0), "max speed")
	for i in 600:
		s = Car.next_speed(s, -1.0, false, DT)
	t.check(is_equal_approx(s, -6.0), "max reverse")
	s = 10.0
	for i in 600:
		s = Car.next_speed(s, 1.0, true, DT)
		t.check(s >= 0.0, "brake does not reverse")
	t.check(s == 0.0, "brake stops")
	t.check(Car.next_speed(10.0, 0.0, false, DT) < 10.0, "coasting slows")

	t.root.add_child(World.make_block("g", Vector3(0, -0.5, 0), Vector3(100, 1, 100), Color.GRAY))
	t.root.add_child(World.make_block("w", Vector3(0, 2, -30), Vector3(20, 4, 0.5), Color.GRAY))
	var car := Car.new()
	t.root.add_child(car)
	car.set_physics_process(false) # the test drives it
	await t.frames(2)
	car.step(0.0, 1.0, false, DT)
	t.check(is_zero_approx(car.rotation.y), "no turning while stopped")
	car.speed = Car.MAX_SPEED
	var min_z := 0.0
	for i in 240:
		await t.physics_frame
		car.step(1.0, 0.0, false, DT)
		min_z = minf(min_z, car.position.z)
	t.check(min_z > -29.75 and min_z < -26.0, "wall holds car, min z=%f" % min_z)
	t.check(absf(car.speed) < 2.0, "speed drops on impact")
