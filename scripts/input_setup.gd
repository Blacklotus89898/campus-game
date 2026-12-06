extends Node

const KEYS := {
	"forward": KEY_W, "back": KEY_S, "left": KEY_A, "right": KEY_D,
	"run": KEY_SHIFT, "interact": KEY_E, "brake": KEY_SPACE, "scores": KEY_TAB, "jump": KEY_SPACE, "wall": KEY_Q, "use": KEY_F, "team": KEY_T, "mute": KEY_M, "buy1": KEY_1, "buy2": KEY_2, "buy3": KEY_3,
}

func _enter_tree() -> void:
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("fire", click)
	for action in KEYS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var event := InputEventKey.new()
		event.physical_keycode = KEYS[action]
		InputMap.action_add_event(action, event)
