class_name SettingsPanel
extends PanelContainer
## Settings screen, used by the main menu and the in-game pause menu.

signal changed
signal closed

var waiting := "" # action waiting for a key
var key_buttons: Dictionary = {} # action -> Button
var sens_slider := HSlider.new()
var fov_slider := HSlider.new()
var volume_slider := HSlider.new()
var invert_check := CheckBox.new()
var fullscreen_check := CheckBox.new()
var music_check := CheckBox.new()
var vsync_check := CheckBox.new()
var shadows_check := CheckBox.new()
var shake_check := CheckBox.new()
var fps_button := OptionButton.new()
var hat_button := OptionButton.new()
var level_label := Label.new()
var scale_slider := HSlider.new()
var extra := VBoxContainer.new() # the pause menu adds its buttons here
var save_path := ""

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	var look := HBoxContainer.new()
	look.add_child(level_label)
	hat_button.item_selected.connect(func(i: int):
		Settings.hat = hat_button.get_item_id(i)
		_store())
	look.add_child(hat_button)
	box.add_child(look)
	box.add_child(_slider_row("Mouse sensitivity", sens_slider, 0.1, 5.0, 0.05, Settings.sensitivity, func(v: float): Settings.sensitivity = v))
	invert_check.text = "Invert mouse up/down"
	invert_check.button_pressed = Settings.invert_y
	invert_check.toggled.connect(func(on: bool):
		Settings.invert_y = on
		_store())
	box.add_child(invert_check)
	box.add_child(_slider_row("Field of view", fov_slider, 50.0, 110.0, 1.0, Settings.fov, func(v: float): Settings.fov = v))
	box.add_child(_slider_row("Volume", volume_slider, 0.0, 1.0, 0.05, Settings.volume, func(v: float):
		Settings.volume = v
		Settings.apply_volume()))
	music_check.text = "Music"
	music_check.toggled.connect(func(on: bool):
		Settings.music = on
		_store())
	box.add_child(music_check)
	var video := HBoxContainer.new()
	fullscreen_check.text = "Fullscreen (F11)"
	fullscreen_check.toggled.connect(func(on: bool):
		Settings.fullscreen = on
		_store_video())
	video.add_child(fullscreen_check)
	vsync_check.text = "VSync"
	vsync_check.toggled.connect(func(on: bool):
		Settings.vsync = on
		_store_video())
	video.add_child(vsync_check)
	shadows_check.text = "Shadows"
	shadows_check.toggled.connect(func(on: bool):
		Settings.shadows = on
		_store_video())
	video.add_child(shadows_check)
	shake_check.text = "Camera shake"
	shake_check.toggled.connect(func(on: bool):
		Settings.shake = on
		_store_video())
	video.add_child(shake_check)
	for fps in Settings.FPS_CHOICES:
		fps_button.add_item("No FPS cap" if fps == 0 else "Max %d FPS" % fps, fps)
	fps_button.item_selected.connect(func(i: int):
		Settings.max_fps = fps_button.get_item_id(i)
		_store_video())
	video.add_child(fps_button)
	box.add_child(video)
	box.add_child(_slider_row("3D resolution (lower = faster)", scale_slider, 0.5, 1.0, 0.05, Settings.render_scale, func(v: float):
		Settings.render_scale = v
		Settings.apply_video()))
	var keys_title := Label.new()
	keys_title.text = "Keys (click, then press a key)"
	box.add_child(keys_title)
	var grid := GridContainer.new()
	grid.columns = 4
	for pair in Settings.REBINDABLE:
		var name_label := Label.new()
		name_label.text = pair[1]
		name_label.custom_minimum_size = Vector2(150, 0)
		grid.add_child(name_label)
		var b := Button.new()
		b.custom_minimum_size = Vector2(90, 0)
		var action: String = pair[0]
		b.pressed.connect(func(): start_rebind(action))
		grid.add_child(b)
		key_buttons[action] = b
	box.add_child(grid)
	var row := HBoxContainer.new()
	var reset := Button.new()
	reset.text = "Reset to defaults"
	reset.pressed.connect(func():
		var profile := [Settings.player_name, Settings.color, Settings.team, Settings.last_address, Settings.last_port]
		Settings.reset()
		Settings.player_name = profile[0]
		Settings.color = profile[1]
		Settings.team = profile[2]
		Settings.last_address = profile[3]
		Settings.last_port = profile[4]
		Settings.apply_video()
		Settings.apply_keys()
		Settings.apply_volume()
		sync_from_settings()
		_store())
	row.add_child(reset)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func(): closed.emit())
	row.add_child(back)
	box.add_child(row)
	box.add_child(extra)
	add_child(box)
	sync_from_settings()

func _slider_row(text: String, slider: HSlider, lo: float, hi: float, step_size: float, value: float, setter: Callable) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(170, 0)
	row.add_child(label)
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step_size
	slider.value = value
	slider.custom_minimum_size = Vector2(220, 0)
	var shown := Label.new()
	shown.text = _fmt(value)
	slider.value_changed.connect(func(v: float):
		setter.call(v)
		shown.text = _fmt(v)
		_store())
	row.add_child(slider)
	row.add_child(shown)
	return row

static func _fmt(v: float) -> String:
	return str(snappedf(v, 0.01))

# Hats: the unlocked ones can be picked; locked ones show the level they need.
func refresh_hats() -> void:
	var level := Progress.level_of(Settings.xp)
	var bar: Array = Progress.into(Settings.xp)
	level_label.text = "Level %d (%d / %d xp)   Hat:" % [level, bar[0], bar[1]]
	hat_button.clear()
	hat_button.add_item("Best unlocked", -1)
	for i in Progress.HATS.size():
		var open := Progress.hat_unlocked(i, level)
		hat_button.add_item(Progress.HATS[i].name if open else "%s (level %d)" % [Progress.HATS[i].name, Progress.HATS[i].level], i)
		hat_button.set_item_disabled(hat_button.get_item_count() - 1, not open)
	hat_button.select(maxi(hat_button.get_item_index(Settings.hat), 0))

func sync_from_settings() -> void:
	refresh_hats()
	sens_slider.set_value_no_signal(Settings.sensitivity)
	fov_slider.set_value_no_signal(Settings.fov)
	volume_slider.set_value_no_signal(Settings.volume)
	invert_check.set_pressed_no_signal(Settings.invert_y)
	fullscreen_check.set_pressed_no_signal(Settings.fullscreen)
	music_check.set_pressed_no_signal(Settings.music)
	vsync_check.set_pressed_no_signal(Settings.vsync)
	shadows_check.set_pressed_no_signal(Settings.shadows)
	shake_check.set_pressed_no_signal(Settings.shake)
	fps_button.select(maxi(fps_button.get_item_index(Settings.max_fps), 0))
	scale_slider.set_value_no_signal(Settings.render_scale)
	refresh_keys()

func refresh_keys() -> void:
	for action in key_buttons:
		key_buttons[action].text = "press a key" if action == waiting else Settings.key_name(action)

func start_rebind(action: String) -> void:
	waiting = action
	refresh_keys()

# A key while waiting: bind it (Esc cancels).
func take_key(event: InputEventKey) -> bool:
	if waiting == "" or not event.pressed or event.echo:
		return false
	if event.keycode != KEY_ESCAPE:
		var code := event.physical_keycode if event.physical_keycode != 0 else event.keycode
		Settings.bind(waiting, code)
		_store()
	waiting = ""
	refresh_keys()
	return true

func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey and take_key(event):
		get_viewport().set_input_as_handled()

func _store_video() -> void:
	Settings.apply_video()
	_store()

func _store() -> void:
	Settings.clamp_all()
	Settings.save(save_path)
	changed.emit()
