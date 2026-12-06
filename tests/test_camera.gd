extends RefCounted

func run(t) -> void:
	var o := FollowCamera.offset(0.0, 0.5, 10.0)
	t.check(o.z > 0.0 and o.y > 0.0 and is_equal_approx(o.length(), 10.0), "behind and above")
	t.check(FollowCamera.offset(PI / 2, 0.5, 10.0).x > 8.0, "yaw orbits")
	var cam := FollowCamera.new()
	cam.look(Vector2(0, 100000))
	t.check(is_equal_approx(cam.pitch, FollowCamera.MAX_PITCH), "pitch clamped high")
	cam.look(Vector2(0, -100000))
	t.check(is_equal_approx(cam.pitch, FollowCamera.MIN_PITCH), "pitch clamped low")
	cam.zoom(1000.0)
	t.check(is_equal_approx(cam.distance, FollowCamera.MAX_DIST), "zoom clamped")
	cam.free()
	var v := Player.planar_velocity(Vector2(0, -1), false, PI / 2)
	t.check(is_equal_approx(v.x, -Player.WALK) and absf(v.z) < 0.001, "walking is camera relative")
