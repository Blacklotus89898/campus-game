extends Node

const KEYS := {
	"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D,
	"run": KEY_SHIFT, "interact": KEY_E, "brake": KEY_SPACE, "scores": KEY_TAB, "jump": KEY_SPACE, "wall": KEY_Q, "use": KEY_F, "team": KEY_T, "mute": KEY_M, "buy1": KEY_1, "buy2": KEY_2, "buy3": KEY_3, "buy4": KEY_4, "buy5": KEY_5, "buy6": KEY_6, "buy7": KEY_7, "buy8": KEY_8, "buy9": KEY_9, "throw": KEY_G, "map": KEY_N, "crouch": KEY_CTRL, "melee": KEY_X, "ping": KEY_B, "dash": KEY_C,
}

# Controller: sticks move and look, triggers aim and shoot. [axis, direction] or a button.
const PAD_AXES := {
	"forward": [JOY_AXIS_LEFT_Y, -1.0], "back": [JOY_AXIS_LEFT_Y, 1.0], "left": [JOY_AXIS_LEFT_X, -1.0], "right": [JOY_AXIS_LEFT_X, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0], "look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
	"fire": [JOY_AXIS_TRIGGER_RIGHT, 1.0], "aim": [JOY_AXIS_TRIGGER_LEFT, 1.0],
}
const PAD_BUTTONS := {
	"jump": JOY_BUTTON_A, "brake": JOY_BUTTON_A, "run": JOY_BUTTON_LEFT_STICK, "crouch": JOY_BUTTON_RIGHT_STICK, "interact": JOY_BUTTON_Y, "use": JOY_BUTTON_X,
	"dash": JOY_BUTTON_MISC1, "team": JOY_BUTTON_B, "wall": JOY_BUTTON_RIGHT_SHOULDER, "throw": JOY_BUTTON_LEFT_SHOULDER, "scores": JOY_BUTTON_BACK,
	"pause": JOY_BUTTON_START, "map": JOY_BUTTON_DPAD_DOWN, "buy1": JOY_BUTTON_DPAD_LEFT, "buy2": JOY_BUTTON_DPAD_UP, "buy3": JOY_BUTTON_DPAD_RIGHT,
}

static func add_pad() -> void:
	for action in PAD_AXES:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.25)
		var motion := InputEventJoypadMotion.new()
		motion.axis = PAD_AXES[action][0]
		motion.axis_value = PAD_AXES[action][1]
		if not _has_event(action, motion):
			InputMap.action_add_event(action, motion)
	for action in PAD_BUTTONS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var button := InputEventJoypadButton.new()
		button.button_index = PAD_BUTTONS[action]
		if not _has_event(action, button):
			InputMap.action_add_event(action, button)

static func _has_event(action: String, event: InputEvent) -> bool:
	for e in InputMap.action_get_events(action):
		if e.is_match(event):
			return true
	return false

func _enter_tree() -> void:
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("fire", click)
	if not InputMap.has_action("aim"):
		InputMap.add_action("aim")
		var right := InputEventMouseButton.new()
		right.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("aim", right)
	Settings.load_from()
	Settings.apply_keys()
	add_pad()
	Settings.apply_volume()
	Settings.apply_video.call_deferred()

# F11 anywhere: fullscreen on/off (saved).
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		Settings.fullscreen = not Settings.fullscreen
		Settings.apply_video()
		Settings.save()
