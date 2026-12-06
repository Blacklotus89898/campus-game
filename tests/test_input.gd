extends RefCounted

func run(t) -> void:
	await t.process_frame
	for action in ["forward", "back", "left", "right", "run", "interact", "brake"]:
		t.check(InputMap.has_action(action), "missing action " + action)
