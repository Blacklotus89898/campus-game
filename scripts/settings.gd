class_name Settings
extends RefCounted
## Player settings, saved between sessions: mouse, field of view, volume, keys.

const PATH := "user://settings.cfg"
# Actions the player may rebind, with the names shown in the settings panel.
const REBINDABLE: Array = [
	["forward", "Forward"], ["back", "Back"], ["left", "Left"], ["right", "Right"],
	["run", "Run / drift"], ["jump", "Jump"], ["brake", "Brake"], ["interact", "Enter / exit car"],
	["use", "Plant / defuse"], ["wall", "Drop wall"], ["throw", "Throw smoke / flash"], ["team", "Switch team"],
	["scores", "Scoreboard"], ["mute", "Mute"], ["map", "Big map"],
]

static var sensitivity := 1.0 # times FollowCamera.SENSITIVITY
static var invert_y := false
static var fov := 75.0
static var volume := 0.8 # 0..1, the whole game
static var bindings: Dictionary = {} # action -> physical keycode, only the changed ones

static func clamp_all() -> void:
	sensitivity = clampf(sensitivity, 0.1, 5.0)
	fov = clampf(fov, 50.0, 110.0)
	volume = clampf(volume, 0.0, 1.0)

static func save(path := PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("mouse", "sensitivity", sensitivity)
	cfg.set_value("mouse", "invert_y", invert_y)
	cfg.set_value("view", "fov", fov)
	cfg.set_value("sound", "volume", volume)
	for action in bindings:
		cfg.set_value("keys", action, bindings[action])
	return cfg.save(path)

# Missing or broken values keep their defaults.
static func load_from(path := PATH) -> void:
	reset()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return
	sensitivity = _num(cfg.get_value("mouse", "sensitivity", sensitivity), sensitivity)
	invert_y = cfg.get_value("mouse", "invert_y", invert_y) == true
	fov = _num(cfg.get_value("view", "fov", fov), fov)
	volume = _num(cfg.get_value("sound", "volume", volume), volume)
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
	bindings = {}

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

static func apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)
