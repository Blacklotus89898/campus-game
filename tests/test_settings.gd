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
	# Video and profile survive a save; the profile survives "Reset to defaults".
	Settings.fullscreen = true
	Settings.shadows = false
	Settings.max_fps = 144
	Settings.render_scale = 0.7
	Settings.player_name = "Robin"
	Settings.color = 5
	Settings.team = 1
	Settings.last_address = "ABCDE-FGHJK"
	Settings.last_port = 7790
	Settings.save(PATH)
	Settings.reset()
	Settings.load_from(PATH)
	t.check(Settings.fullscreen and not Settings.shadows and Settings.max_fps == 144 and is_equal_approx(Settings.render_scale, 0.7), "video settings load back")
	t.check(Settings.player_name == "Robin" and Settings.color == 5 and Settings.team == 1 and Settings.last_address == "ABCDE-FGHJK" and Settings.last_port == 7790, "name, colour, team and address load back")
	var junk := ConfigFile.new()
	junk.set_value("video", "max_fps", 77)
	junk.set_value("video", "render_scale", 0.01)
	junk.set_value("profile", "name", 42)
	junk.set_value("profile", "color", 99)
	junk.set_value("profile", "port", 3)
	junk.save(PATH)
	Settings.load_from(PATH)
	t.check(Settings.max_fps == 0 and Settings.render_scale == 0.5 and Settings.player_name == "Player" and Settings.color == 7 and Settings.last_port == 1024, "bad video/profile values are fixed")
	Settings.render_scale = 0.75
	Settings.max_fps = 60
	Settings.apply_video()
	t.check(Engine.max_fps == 60 and is_equal_approx(t.root.scaling_3d_scale, 0.75), "FPS cap and 3D resolution are applied")
	Settings.reset()
	Settings.apply_video()
	t.check(Engine.max_fps == 0 and t.root.scaling_3d_scale == 1.0, "and reset")
	# The menu fills itself from the profile and saves it when a game starts.
	Settings.file = PATH
	Settings.player_name = "Kai"
	Settings.color = 3
	Settings.last_address = "10.0.0.5"
	var main := Main.new()
	t.root.add_child(main)
	await t.frames(2)
	t.check(main.name_edit.text == "Kai" and main.color_index == 3 and main.address_edit.text == "10.0.0.5", "the menu remembers you")
	main.name_edit.text = "Kai2"
	main.pick_color(6)
	main.start_solo()
	await t.frames(2)
	Settings.reset()
	Settings.load_from(PATH)
	t.check(Settings.player_name == "Kai2" and Settings.color == 6, "starting a game saves name and colour")
	main.leave("")
	main.queue_free()
	await t.frames(2)
	Settings.file = "user://test_run_settings.cfg"
	Settings.reset()
	Settings.apply_keys()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
