extends RefCounted

func run(t) -> void:
	# Streak callouts.
	var s := Streaks.new()
	t.check(s.kill(0.0) == "", "one kill: nothing")
	t.check(s.kill(2.0) == "DOUBLE KILL", "two quick kills: a double")
	t.check(s.kill(3.0) == "ON A ROLL", "three in a life: on a roll (wins over triple)")
	t.check(s.kill(20.0) == "", "a slow fourth: no chain")
	t.check(s.kill(21.0) == "UNSTOPPABLE", "five in a life")
	s.died()
	t.check(s.run == 0 and s.best == 5 and s.kill(22.0) == "", "dying ends the run, best stays")

	# Hit arrows point the right way: ahead is up, right is right.
	t.check(is_zero_approx(HitArrows.screen_angle(Vector2.ZERO, 0.0, Vector2(0, -10))), "a hit from ahead points up")
	t.check(is_equal_approx(HitArrows.screen_angle(Vector2.ZERO, 0.0, Vector2(10, 0)), PI / 2.0), "from the right points right")
	t.check(is_equal_approx(absf(HitArrows.screen_angle(Vector2.ZERO, 0.0, Vector2(0, 10))), PI), "from behind points down")

	# The figure: a weapon in hand, legs swing when moving, a squat when crouched.
	var mat := StandardMaterial3D.new()
	var f := Figure.new(mat)
	t.root.add_child(f)
	await t.frames(1)
	f.set_item(Weapon.RAPID)
	t.check(f.hand.get_child_count() == 1, "a gun in the hand")
	f.set_item(Weapon.STAFF)
	await t.frames(1)
	t.check(f.hand.get_child_count() == 2, "a staff (with its orb) instead")
	f.set_item(Figure.NONE)
	await t.frames(1)
	t.check(f.hand.get_child_count() == 0, "empty hands")
	for i in 30:
		f.animate(1.0 / 60.0, Vector3(i * 0.1, 0, 0), true)
	t.check(absf(f.legs[0].rotation.x) > 0.05, "running swings the legs")
	f.crouch = true
	for i in 10:
		f.animate(1.0 / 60.0, Vector3(3, 0, 0), true)
	t.check(f.hips.position.y < 0.7, "crouching lowers the hips")
	t.check(f.get_child(0).get_child(1).get_child(0) is MeshInstance3D and (f.torso.get_child(0) as MeshInstance3D).mesh.material == mat, "the shirt is the player's material (team colours tint it)")
	f.queue_free()

	# A player has a figure and a hit tints its shirt.
	var p := Player.new()
	t.root.add_child(p)
	await t.frames(1)
	t.check(p.figure != null and p.get_node_or_null("Figure") != null, "players are drawn as figures")
	p.hit_by(Color.RED)
	t.check((p.figure.torso.get_child(0) as MeshInstance3D).mesh.material.albedo_color == Color.RED, "a hit shows on the shirt")
	p.queue_free()
