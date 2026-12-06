extends SceneTree

var failures := 0
var checks := 0

func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures += 1
		printerr("FAIL: " + msg)

func frames(n: int) -> void:
	for i in n:
		await physics_frame

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Settings.file = "user://test_run_settings.cfg"
	Settings.reset()
	for file in DirAccess.get_files_at("res://tests"):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		if OS.get_environment("ONLY") != "": # comma list of name parts
			var wanted := false
			for part in OS.get_environment("ONLY").split(","):
				wanted = wanted or file.contains(part)
			if not wanted:
				continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			check(false, file + " did not load")
			continue
		var before := checks
		await script.new().run(self)
		check(checks > before, file + " ran no checks")
		for child in root.get_children():
			if child.name != "InputSetup":
				child.free()
		print("ran " + file)
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
