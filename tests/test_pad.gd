extends RefCounted
# Controller: every action has a stick or button, and the right stick turns the camera.

func run(t) -> void:
	InputSetup.add_pad()
	InputSetup.add_pad() # twice: no duplicates
	for action in ["forward", "back", "left", "right", "fire", "aim", "jump", "interact", "use", "pause", "look_left", "look_up"]:
		var pads := InputMap.action_get_events(action).filter(func(e): return e is InputEventJoypadMotion or e is InputEventJoypadButton)
		t.check(pads.size() == 1, "%s has one controller input (%d)" % [action, pads.size()])
	t.check(InputMap.action_get_events("fire").any(func(e): return e is InputEventMouseButton), "the mouse still fires")
	Settings.apply_keys()
	t.check(InputMap.action_get_events("forward").any(func(e): return e is InputEventJoypadMotion), "rebinding keys keeps the controller")
	# The stick moves the camera.
	var cam := FollowCamera.new()
	var target := Node3D.new()
	t.root.add_child(target)
	t.root.add_child(cam)
	cam.target = target
	cam.set_physics_process(false)
	var yaw := cam.yaw
	Input.action_press("look_right", 1.0)
	var stick_now := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	Input.action_release("look_right")
	t.check(stick_now.x > 0.9, "the right stick reads as look right")
	cam.pad_look(stick_now, 0.1)
	t.check(cam.yaw < yaw - 0.1, "and turns the view right (%f -> %f)" % [yaw, cam.yaw])
	var stick := Input.get_vector("left", "right", "forward", "back")
	t.check(stick == Vector2.ZERO, "sticks at rest: no movement")
	cam.queue_free()
	target.queue_free()
