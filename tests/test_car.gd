extends RefCounted

const DT := 1.0 / 60

func run(t) -> void:
	var s := 0.0
	for i in 600:
		s = Car.next_speed(s, 1.0, false, DT)
	t.check(is_equal_approx(s, Car.MAX_SPEED), "max speed")
	for i in 600:
		s = Car.next_speed(s, -1.0, false, DT)
	t.check(is_equal_approx(s, -Car.MAX_REVERSE), "max reverse")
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

	# Drift: heading and travel direction diverge only while drifting.
	car.set_physics_process(false)
	for case in [["drift", true, 15.0, false], ["normal", false, 15.0, false], ["slow drift", true, 3.0, false, 0.0], ["brake drift", true, 15.0, true]]:
		car.position = Vector3(0, 0.1, 40)
		car.rotation = Vector3.ZERO
		car.velocity = Vector3.ZERO
		car.speed = case[2]
		car.travel = -car.global_transform.basis.z * case[2]
		for i in 30:
			await t.physics_frame
			car.step(case[4] if case.size() > 4 else (0.0 if case[3] else 1.0), 1.0, case[3], DT, case[1])
		var heading := -car.global_transform.basis.z
		var angle := rad_to_deg(heading.angle_to(car.travel)) if car.travel.length() > 0.1 else 0.0
		case.append(angle)
		if case[0] == "drift":
			t.check(angle > 20.0, "drift slides, angle=%f" % angle)
		elif case[0] == "brake drift":
			t.check(car.speed < case[2], "braking while drifting slows")
		else:
			t.check(angle < 5.0, "%s does not slide, angle=%f" % [case[0], angle])
	car.position = Vector3(0, 0.1, 40)
	car.rotation = Vector3.ZERO
	car.speed = 15.0
	car.travel = -car.global_transform.basis.z * 15.0
	for i in 30:
		await t.physics_frame
		car.step(1.0, 1.0, false, DT, true)
	for i in 120:
		await t.physics_frame
		car.step(1.0, 0.0, false, DT, false)
	t.check(rad_to_deg((-car.global_transform.basis.z).angle_to(car.travel)) < 2.0, "grip returns after drifting")
	car.speed = 10.0
	for i in 240:
		await t.physics_frame
		car.step(0.0, 0.0, true, DT, true)
	t.check(car.speed == 0.0, "full brake still stops while drifting")

	# No drifting in reverse.
	car.position = Vector3(0, 0.1, 40)
	car.rotation = Vector3.ZERO
	car.velocity = Vector3.ZERO
	car.speed = -Car.MAX_REVERSE
	car.travel = -car.global_transform.basis.z * car.speed
	for i in 30:
		await t.physics_frame
		car.step(-1.0, 1.0, false, DT, true)
	var back := car.global_transform.basis.z
	t.check(rad_to_deg(back.angle_to(car.travel)) < 5.0, "reverse does not drift, angle=%f" % rad_to_deg(back.angle_to(car.travel)))

	# A slide carries on in the air: start a drift, then lift the car off the ground.
	car.position = Vector3(0, 0.1, 40)
	car.rotation = Vector3.ZERO
	car.velocity = Vector3.ZERO
	car.speed = 15.0
	car.travel = -car.global_transform.basis.z * 15.0
	for i in 20:
		await t.physics_frame
		car.step(1.0, 1.0, false, DT, true)
	var before_air := Vector3(car.travel.x, 0.0, car.travel.z)
	car.position.y += 30.0
	for i in 3: # the first step still remembers the floor
		await t.physics_frame
		car.step(1.0, 0.0, false, DT, true)
	var air := Vector3(car.velocity.x, 0.0, car.velocity.z)
	var heading_air := -car.global_transform.basis.z
	t.check(not car.is_on_floor() and rad_to_deg(air.angle_to(heading_air)) > 10.0 and rad_to_deg(air.angle_to(before_air)) < 10.0, "airborne slide keeps its direction (%f from heading)" % rad_to_deg(air.angle_to(heading_air)))
