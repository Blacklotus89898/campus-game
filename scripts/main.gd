class_name Main
extends Node
## Menu and game lifecycle.

var game: Game
var menu := CanvasLayer.new()
var message := Label.new()
var name_edit := LineEdit.new()
var address_edit := LineEdit.new()

func _ready() -> void:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Campus Game"
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)
	name_edit.text = "Player"
	name_edit.placeholder_text = "Your name"
	box.add_child(name_edit)
	box.add_child(_button("Host a game (port %d)" % NetSession.DEFAULT_PORT, func(): start_host(name_edit.text)))
	address_edit.placeholder_text = "Host address, e.g. 192.168.1.100"
	box.add_child(address_edit)
	box.add_child(_button("Join", func(): start_join(name_edit.text, address_edit.text)))
	box.add_child(_button("Play solo", start_solo))
	var addresses := Label.new()
	addresses.text = "Your addresses (tell friends): " + ", ".join(lan_addresses())
	addresses.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(addresses)
	message.add_theme_color_override("font_color", Color(1, 0.7, 0.3))
	box.add_child(message)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(box)
	menu.add_child(center)
	add_child(menu)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	return b

static func lan_addresses() -> Array:
	var out := []
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			out.append(ip)
	return out

func start_solo() -> void:
	_begin()

func start_host(player_name: String, port := NetSession.DEFAULT_PORT) -> void:
	_begin()
	var err := game.net.host(player_name, port)
	if err != OK:
		leave("Could not host on port %d (in use?)" % port)

func start_join(player_name: String, address: String, port := NetSession.DEFAULT_PORT) -> void:
	if address.strip_edges() == "":
		message.text = "Type the host's address first."
		return
	_begin()
	var err := game.net.join(player_name, address.strip_edges(), port)
	if err != OK:
		leave("Bad address")

func _begin() -> void:
	if game != null:
		return
	message.text = ""
	game = Game.new()
	add_child(game)
	game.net.connection_lost.connect(func(reason: String): leave(reason))
	menu.visible = false

func leave(reason := "") -> void:
	if game != null:
		game.net.leave()
		game.queue_free()
		game = null
	menu.visible = true
	message.text = reason
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F10 and game != null:
		leave("")
