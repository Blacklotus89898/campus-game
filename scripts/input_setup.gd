extends Node

const KEYS := {
	"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D,
	"run": KEY_SHIFT, "interact": KEY_E, "brake": KEY_SPACE, "scores": KEY_TAB, "jump": KEY_SPACE, "wall": KEY_Q, "use": KEY_F, "team": KEY_T, "mute": KEY_M, "buy1": KEY_1, "buy2": KEY_2, "buy3": KEY_3, "buy4": KEY_4, "buy5": KEY_5, "throw": KEY_G, "map": KEY_N,
}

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
	Settings.apply_volume()
	Settings.apply_video.call_deferred()

# F11 anywhere: fullscreen on/off (saved).
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F11:
		Settings.fullscreen = not Settings.fullscreen
		Settings.apply_video()
		Settings.save()
