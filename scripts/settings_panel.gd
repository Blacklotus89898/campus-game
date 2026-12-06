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
var extra := VBoxContainer.new() # the pause menu adds its buttons here
var save_path := Settings.PATH

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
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
		Settings.reset()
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
	refresh_keys()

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

func sync_from_settings() -> void:
	sens_slider.set_value_no_signal(Settings.sensitivity)
	fov_slider.set_value_no_signal(Settings.fov)
	volume_slider.set_value_no_signal(Settings.volume)
	invert_check.set_pressed_no_signal(Settings.invert_y)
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

func _store() -> void:
	Settings.clamp_all()
	Settings.save(save_path)
	changed.emit()
