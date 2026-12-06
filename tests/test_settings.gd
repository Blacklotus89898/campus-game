extends RefCounted

const PATH := "user://test_settings.cfg"

func run(t) -> void:
	Settings.reset()
	Settings.sensitivity = 2.5
	Settings.invert_y = true
	Settings.fov = 90.0
	Settings.volume = 0.3
	Settings.bindings = {"jump": KEY_J}
	t.check(Settings.save(PATH) == OK, "settings save")
	Settings.reset()
	t.check(Settings.sensitivity == 1.0 and Settings.bindings.is_empty(), "reset gives defaults")
	Settings.load_from(PATH)
	t.check(is_equal_approx(Settings.sensitivity, 2.5) and Settings.invert_y and is_equal_approx(Settings.fov, 90.0) and is_equal_approx(Settings.volume, 0.3), "settings load back")
	t.check(Settings.bindings.get("jump", 0) == KEY_J, "key changes load back")

	# Bad files: values out of range are clamped, junk is ignored, unknown actions dropped.
	var cfg := ConfigFile.new()
	cfg.set_value("mouse", "sensitivity", 999.0)
	cfg.set_value("view", "fov", "wide")
	cfg.set_value("sound", "volume", -3)
	cfg.set_value("keys", "jump", "space")
	cfg.set_value("keys", "self_destruct", KEY_X)
	cfg.save(PATH)
	Settings.load_from(PATH)
	t.check(Settings.sensitivity == 5.0 and Settings.fov == 75.0 and Settings.volume == 0.0, "bad values clamped or defaulted")
	t.check(Settings.bindings.is_empty(), "bad and unknown keys ignored")
	Settings.load_from("user://does_not_exist.cfg")
	t.check(Settings.sensitivity == 1.0, "a missing file gives defaults")

	# Rebinding changes the InputMap, and reset puts it back.
	Settings.bind("jump", KEY_J)
	t.check(Settings.key_name("jump") == "J", "jump is on J: " + Settings.key_name("jump"))
	var e := InputEventKey.new()
	e.physical_keycode = KEY_J
	t.check(InputMap.event_is_action(e, "jump"), "J now jumps")
	Settings.bind("fire_everything", KEY_K)
	t.check(not Settings.bindings.has("fire_everything"), "only known actions can be bound")
	Settings.reset()
	Settings.apply_keys()
	t.check(Settings.key_name("jump") == "Space", "reset brings Space back")
	t.check(Settings.key_name("throw") == "G" and Settings.key_name("map") == "N", "throw is G, map is N")

	# The panel: click a key, press a key; Esc cancels.
	var panel := SettingsPanel.new()
	panel.save_path = PATH
	t.root.add_child(panel)
	await t.frames(1)
	panel.start_rebind("wall")
	t.check(panel.key_buttons["wall"].text == "press a key", "button waits for a key")
	var k := InputEventKey.new()
	k.pressed = true
	k.physical_keycode = KEY_Z
	k.keycode = KEY_Z
	t.check(panel.take_key(k), "panel takes the key")
	t.check(Settings.bindings.get("wall", 0) == KEY_Z and panel.key_buttons["wall"].text == "Z", "wall is now Z")
	panel.start_rebind("use")
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	panel.take_key(esc)
	t.check(not Settings.bindings.has("use") and panel.waiting == "", "Esc cancels")
	panel.sens_slider.value = 3.0
	t.check(is_equal_approx(Settings.sensitivity, 3.0), "slider sets sensitivity")
	var stored := ConfigFile.new()
	stored.load(PATH)
	t.check(is_equal_approx(float(stored.get_value("mouse", "sensitivity", 0.0)), 3.0), "and saves it")

	# The camera uses sensitivity and invert.
	var cam := FollowCamera.new()
	Settings.sensitivity = 2.0
	Settings.invert_y = false
	var p0 := cam.pitch
	cam.look(Vector2(10, 10))
	t.check(is_equal_approx(cam.yaw, -10 * FollowCamera.SENSITIVITY * 2.0) and is_equal_approx(cam.pitch - p0, 10 * FollowCamera.SENSITIVITY * 2.0), "sensitivity scales the mouse")
	Settings.invert_y = true
	var p1 := cam.pitch
	cam.look(Vector2(0, 10))
	t.check(cam.pitch < p1, "invert flips up and down")
	cam.free()
	panel.queue_free()
	Settings.reset()
	Settings.apply_keys()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
