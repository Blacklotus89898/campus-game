class_name Settings
extends RefCounted
## Player settings, saved between sessions: mouse, field of view, volume, keys.

const PATH := "user://settings.cfg"
# Actions the player may rebind, with the names shown in the settings panel.
const REBINDABLE: Array = [
	["forward", "Forward"], ["back", "Back"], ["left", "Left"], ["right", "Right"],
	["run", "Run / drift"], ["jump", "Jump"], ["brake", "Brake"], ["interact", "Enter / exit car"],
	["use", "Plant / defuse"], ["wall", "Drop wall"], ["throw", "Throw smoke / flash"], ["team", "Switch team"],
	["scores", "Scoreboard"], ["mute", "Mute"], ["map", "Big map"], ["crouch", "Crouch (hold)"], ["melee", "Knife"], ["ping", "Ping"], ["dash", "Dash (+ Space: up)"],
]

static var file := PATH # tests point this elsewhere so they never touch the player's settings
static var sensitivity := 1.0 # times FollowCamera.SENSITIVITY
static var invert_y := false
static var fov := 75.0
static var volume := 0.8 # 0..1, the whole game
static var music := true
static var tips_done := false # first-game tips were shown
static var strike_tips_done := false
static var bindings: Dictionary = {} # action -> physical keycode, only the changed ones
static var fullscreen := false
static var vsync := true
static var shadows := true
static var shake := true # camera shake on hits and blasts
static var max_fps := 0 # 0: no cap
static var render_scale := 1.0 # 3D resolution, 0.5..1: lower is faster
const FPS_CHOICES: Array[int] = [0, 30, 60, 120, 144, 240]
# The menu remembers who you are and where you last joined.
static var player_name := "Player"
static var xp := 0 # Progress: kept between games
static var hat := -1 # Progress.HATS index; -1 = the best one unlocked
static var color := 0
static var team := -1
static var last_address := ""
static var last_port := 7777

static func clamp_all() -> void:
	sensitivity = clampf(sensitivity, 0.1, 5.0)
	fov = clampf(fov, 50.0, 110.0)
	volume = clampf(volume, 0.0, 1.0)
	render_scale = clampf(render_scale, 0.5, 1.0)
	if not FPS_CHOICES.has(max_fps):
		max_fps = 0
	color = clampi(color, 0, 7)
	team = clampi(team, -1, 1)
	last_port = clampi(last_port, 1024, 65535)
	player_name = player_name.substr(0, 16)

static func save(path := "") -> Error:
	if path == "":
		path = file
	var cfg := ConfigFile.new()
	cfg.set_value("mouse", "sensitivity", sensitivity)
	cfg.set_value("mouse", "invert_y", invert_y)
	cfg.set_value("view", "fov", fov)
	cfg.set_value("sound", "volume", volume)
	cfg.set_value("sound", "music", music)
	cfg.set_value("profile", "tips_done", tips_done)
	cfg.set_value("profile", "strike_tips_done", strike_tips_done)
	for action in bindings:
		cfg.set_value("keys", action, bindings[action])
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "shadows", shadows)
	cfg.set_value("video", "shake", shake)
	cfg.set_value("video", "max_fps", max_fps)
	cfg.set_value("video", "render_scale", render_scale)
	cfg.set_value("profile", "name", player_name)
	cfg.set_value("profile", "xp", xp)
	cfg.set_value("profile", "hat", hat)
	cfg.set_value("profile", "color", color)
	cfg.set_value("profile", "team", team)
	cfg.set_value("profile", "address", last_address)
	cfg.set_value("profile", "port", last_port)
	return cfg.save(path)

# Missing or broken values keep their defaults.
static func load_from(path := "") -> void:
	if path == "":
		path = file
	reset()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	sensitivity = _num(cfg.get_value("mouse", "sensitivity", sensitivity), sensitivity)
	invert_y = cfg.get_value("mouse", "invert_y", invert_y) == true
	fov = _num(cfg.get_value("view", "fov", fov), fov)
	volume = _num(cfg.get_value("sound", "volume", volume), volume)
	music = cfg.get_value("sound", "music", music) != false
	tips_done = cfg.get_value("profile", "tips_done", tips_done) == true
	strike_tips_done = cfg.get_value("profile", "strike_tips_done", strike_tips_done) == true
	fullscreen = cfg.get_value("video", "fullscreen", fullscreen) == true
	vsync = cfg.get_value("video", "vsync", vsync) != false
	shadows = cfg.get_value("video", "shadows", shadows) != false
	shake = cfg.get_value("video", "shake", shake) != false
	max_fps = int(_num(cfg.get_value("video", "max_fps", max_fps), max_fps))
	render_scale = _num(cfg.get_value("video", "render_scale", render_scale), render_scale)
	var saved_name = cfg.get_value("profile", "name", player_name)
	player_name = saved_name if saved_name is String and saved_name.strip_edges() != "" else player_name
	color = int(_num(cfg.get_value("profile", "color", color), color))
	xp = maxi(int(_num(cfg.get_value("profile", "xp", xp), xp)), 0)
	hat = int(_num(cfg.get_value("profile", "hat", hat), hat))
	team = int(_num(cfg.get_value("profile", "team", team), team))
	var saved_address = cfg.get_value("profile", "address", last_address)
	last_address = saved_address if saved_address is String else ""
	last_port = int(_num(cfg.get_value("profile", "port", last_port), last_port))
	if cfg.has_section("keys"):
		for action in cfg.get_section_keys("keys"):
			var code = cfg.get_value("keys", action)
			if _rebindable(action) and (code is int) and code > 0:
				bindings[action] = code
	clamp_all()

static func _num(value, fallback: float) -> float:
	return float(value) if (value is float or value is int) and is_finite(float(value)) else fallback

static func _rebindable(action: String) -> bool:
	for pair in REBINDABLE:
		if pair[0] == action:
			return true
	return false

static func reset() -> void:
	sensitivity = 1.0
	invert_y = false
	fov = 75.0
	volume = 0.8
	music = true
	tips_done = false
	strike_tips_done = false
	bindings = {}
	fullscreen = false
	vsync = true
	shadows = true
	shake = true
	max_fps = 0
	render_scale = 1.0
	player_name = "Player"
	xp = 0
	hat = -1
	color = 0
	team = -1
	last_address = ""
	last_port = 7777

static func bind(action: String, keycode: int) -> void:
	if _rebindable(action):
		bindings[action] = keycode
		apply_keys()

# The key for an action right now, as text.
static func key_name(action: String) -> String:
	if not InputMap.has_action(action):
		return "?"
	for e in InputMap.action_get_events(action):
		if e is InputEventKey:
			return OS.get_keycode_string(e.physical_keycode if e.physical_keycode != 0 else e.keycode)
	return "-"

# Keys: the defaults from InputSetup, then the player's changes.
static func apply_keys() -> void:
	for action in InputSetup.KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for e in InputMap.action_get_events(action):
			if e is InputEventKey:
				InputMap.action_erase_event(action, e)
		var event := InputEventKey.new()
		event.physical_keycode = bindings.get(action, InputSetup.KEYS[action])
		InputMap.action_add_event(action, event)

# Window and speed settings. Safe to call headless (the window calls are skipped).
static func apply_video() -> void:
	Engine.max_fps = max_fps
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		tree.root.scaling_3d_scale = render_scale
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)

static func apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
