class_name Main
extends Node

const VERSION := "0.29.0"
## Menu and game lifecycle.

var game: Game
var menu := CanvasLayer.new()
var message := Label.new()
var name_edit := LineEdit.new()
var address_edit := LineEdit.new()
var port_edit := LineEdit.new()
var color_index := 0
var color_buttons: Array[Button] = []
var team_pick := -1
var strike_check := CheckBox.new()
var zombie_check := CheckBox.new()
var team_button := OptionButton.new()
var codes_label := Label.new()
var small_check := CheckBox.new()
var bots_button := OptionButton.new()
var settings_panel := SettingsPanel.new()
var main_box: VBoxContainer
var rejoin_button: Button
var last_join: Array = [] # [name, address, port] of the last game joined, for Rejoin
var mode_button := OptionButton.new() # free modes (when Strike is off)
var remember := true # save name/colour/address when a game starts (not for command-line test runs)

func _ready() -> void:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(360, 0)
	box.add_theme_constant_override("separation", 8)
	var title := Label.new()
	title.text = "Campus Game v" + VERSION
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)
	name_edit.text = "Player"
	name_edit.placeholder_text = "Your name"
	box.add_child(name_edit)
	var swatches := HBoxContainer.new()
	for i in Palette.COLORS.size():
		var swatch := Button.new()
		swatch.custom_minimum_size = Vector2(36, 28)
		swatch.tooltip_text = Palette.NAMES[i]
		for state in ["normal", "hover", "pressed", "focus"]:
			var fill := StyleBoxFlat.new()
			fill.bg_color = Palette.COLORS[i] if state != "hover" else Palette.COLORS[i].lightened(0.25)
			fill.set_border_width_all(3 if state == "focus" else 0)
			swatch.add_theme_stylebox_override(state, fill)
		swatch.add_theme_color_override("font_color", Color.WHITE)
		swatch.add_theme_font_size_override("font_size", 22)
		swatch.pressed.connect(pick_color.bind(i))
		swatches.add_child(swatch)
		color_buttons.append(swatch)
	box.add_child(swatches)
	pick_color(0)
	team_button.add_item("Team: auto")
	team_button.add_item("Team: Blue")
	team_button.add_item("Team: Orange")
	team_button.item_selected.connect(func(i: int): pick_team(i - 1))
	box.add_child(team_button)
	for m in Party.NAMES.size():
		mode_button.add_item("Mode: " + Party.NAMES[m], m)
	mode_button.tooltip_text = "Free modes when Strike is off: paintball, king of the hill, tag"
	box.add_child(mode_button)
	strike_check.text = "Strike mode (host: teams, bomb, health)"
	strike_check.toggled.connect(func(on: bool): mode_button.disabled = on)
	box.add_child(strike_check)
	zombie_check.text = "Zombie waves (you and friends vs bot zombies; Bots = teammates)"
	zombie_check.toggled.connect(func(on: bool):
		if on:
			strike_check.button_pressed = true)
	strike_check.toggled.connect(func(on: bool):
		if not on:
			zombie_check.button_pressed = false)
	box.add_child(zombie_check)
	small_check.text = "Small play area (Strike: around the bomb sites)"
	box.add_child(small_check)
	for n in [0, 2, 3, 4]:
		bots_button.add_item("No bots" if n == 0 else "Bots: fill teams to %d (Strike, Magic)" % n, n)
	bots_button.item_selected.connect(func(_i: int):
		if bots_button.get_selected_id() > 0 and mode_button.get_selected_id() != Party.MAGIC:
			strike_check.button_pressed = true) # bots play Strike and Magic
	box.add_child(bots_button)
	port_edit.text = str(NetSession.DEFAULT_PORT)
	port_edit.placeholder_text = "Port (UDP)"
	box.add_child(port_edit)
	box.add_child(_button("Host a game on this port", func(): start_host(name_edit.text, parse_port(port_edit.text))))
	address_edit.placeholder_text = "Room code, or address e.g. 192.168.1.100"
	box.add_child(address_edit)
	box.add_child(_button("Join", func():
		var target := resolve_target(address_edit.text, parse_port(port_edit.text))
		start_join(name_edit.text, target[0], target[1])))
	box.add_child(_button("Play solo", start_solo))
	box.add_child(_button("Settings", func():
		settings_panel.sync_from_settings()
		settings_panel.visible = true
		main_box.visible = false))
	var addresses := Label.new()
	addresses.text = "Your addresses (tell friends): " + ", ".join(lan_addresses())
	addresses.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(addresses)
	codes_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	box.add_child(codes_label)
	port_edit.text_changed.connect(func(_t: String): refresh_codes())
	refresh_codes()
	message.add_theme_color_override("font_color", Color(1, 0.7, 0.3))
	box.add_child(message)
	rejoin_button = _button("Rejoin the last game", rejoin)
	rejoin_button.visible = false
	box.add_child(rejoin_button)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(box)
	main_box = box
	settings_panel.visible = false
	settings_panel.closed.connect(func():
		settings_panel.visible = false
		main_box.visible = true)
	center.add_child(settings_panel)
	menu.add_child(center)
	add_child(menu)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	load_profile()
	remember = OS.get_cmdline_user_args().is_empty()
	_run_command_line(OS.get_cmdline_user_args())

# The menu starts as you left it.
func load_profile() -> void:
	name_edit.text = Settings.player_name
	pick_color(Settings.color)
	pick_team(Settings.team)
	address_edit.text = Settings.last_address
	port_edit.text = str(Settings.last_port)
	refresh_codes()

func save_profile() -> void:
	if not remember:
		return
	Settings.player_name = NetSession.clean(name_edit.text)
	Settings.color = color_index
	Settings.team = team_pick
	Settings.last_address = address_edit.text.strip_edges()
	Settings.last_port = parse_port(port_edit.text)
	Settings.clamp_all()
	Settings.save()

func pick_team(t: int) -> void:
	team_pick = clampi(t, -1, 1)
	team_button.select(team_pick + 1)

func pick_color(i: int) -> void:
	color_index = Palette.clamp_index(i)
	for b in color_buttons.size():
		color_buttons[b].text = "OK" if b == color_index else ""

# Options after "--": --host[=port]  --join=address[:port]  --name=X  --color=N  --strike  --zombies  --team=blue|orange  --mode=hill|tag|guns|magic  --small  --bots=N  --report=seconds
# --report prints the connection status after that many seconds and quits (for testing).
func _run_command_line(args: PackedStringArray) -> void:
	var options := {}
	for a in args:
		var kv := a.trim_prefix("--").split("=", true, 1)
		options[kv[0]] = kv[1] if kv.size() > 1 else ""
	var who: String = options.get("name", "Tester")
	if options.has("strike"):
		strike_check.button_pressed = true
	if options.has("zombies"):
		zombie_check.button_pressed = true
	if options.has("small"):
		small_check.button_pressed = true
	if options.has("mode"):
		mode_button.select(Party.parse(str(options.mode)))
	if options.has("bots"):
		bots_button.select(maxi(bots_button.get_item_index(clampi(int(options.bots), 0, 4)), 0))
	if options.has("team"):
		pick_team(1 if str(options.team).to_lower() == "orange" else 0)
	if options.has("color"):
		pick_color(int(options.color))
	if options.has("host"):
		start_host(who, parse_port(options.host))
	elif options.has("join"):
		var target := resolve_target(options.join, parse_port(options.get("port", "")))
		start_join(who, target[0], target[1])
	if options.has("report") and game != null:
		await get_tree().create_timer(float(options.report)).timeout
		if game == null:
			print("REPORT ", who, ": no game, menu says: ", message.text)
		else:
			print("REPORT ", who, ": ", game.net.status(), " | players: ", game.net.names.values(), " | remotes: ", game.remotes.size())
		get_tree().quit()

func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	return b

static func parse_port(text: String) -> int:
	var p := text.strip_edges().to_int()
	return p if p >= 1024 and p <= 65535 else NetSession.DEFAULT_PORT

# "1.2.3.4" or "1.2.3.4:8080" -> [address, port]. A port after the colon wins.
static func parse_address(text: String, default_port: int) -> Array:
	var t := text.strip_edges()
	if t.count(":") == 1:
		var parts := t.split(":")
		return [parts[0], parse_port(parts[1]) if parts[1].strip_edges() != "" else default_port]
	return [t, default_port]

# A room code or an address -> [address, port].
static func resolve_target(text: String, default_port: int) -> Array:
	var code := RoomCode.decode(text)
	if not code.is_empty() and not text.contains("."):
		return [code.ip, code.port]
	return parse_address(text, default_port)

# Room codes for this machine's addresses, best first (home/campus Wi-Fi, then Tailscale).
static func room_codes(port: int) -> Array:
	var out := []
	for ip in lan_addresses():
		var code := RoomCode.encode(ip, port)
		if code != "":
			out.append("%s  (%s)" % [code, ip])
	return out

func refresh_codes() -> void:
	var codes := room_codes(parse_port(port_edit.text))
	codes_label.text = "Room code to share: " + (", ".join(codes) if not codes.is_empty() else "none (no network found)")

static func lan_addresses() -> Array:
	var out := []
	for ip in IP.get_local_addresses():
		if ip.count(".") == 3 and not ip.begins_with("127.") and not ip.begins_with("169.254."):
			out.append(ip)
	return out

# Solo with Strike on (or bots picked, or Magic) is a private game on this computer only, so bots can play.
func start_solo() -> void:
	var magic := not strike_check.button_pressed and mode_button.get_selected_id() == Party.MAGIC
	if not strike_check.button_pressed and bots_button.get_selected_id() == 0 and not magic:
		_begin()
		return
	_begin()
	game.net.bind_ip = "127.0.0.1"
	if magic:
		game.net.party.mode = Party.MAGIC # bots duel with spells
		game.net.bot_fill = maxi(bots_button.get_selected_id(), 2)
		for port in range(NetSession.DEFAULT_PORT, NetSession.DEFAULT_PORT + 10):
			if game.net.host(name_edit.text, port) == OK:
				return
		leave("Could not start a solo game (ports in use?)")
		return
	game.net.strike_mode = true
	game.net.small_area = small_check.button_pressed
	game.net.zombie_mode = zombie_check.button_pressed
	game.net.bot_fill = bots_button.get_selected_id() if zombie_check.button_pressed else maxi(bots_button.get_selected_id(), 2)
	for port in range(NetSession.DEFAULT_PORT, NetSession.DEFAULT_PORT + 10):
		if game.net.host(name_edit.text, port) == OK:
			return
	leave("Could not start a solo game (ports in use?)")

func start_host(player_name: String, port := NetSession.DEFAULT_PORT) -> void:
	_begin()
	game.net.strike_mode = strike_check.button_pressed
	game.net.party.mode = mode_button.get_selected_id() if not strike_check.button_pressed else Party.PAINT
	game.net.small_area = small_check.button_pressed
	game.net.bot_fill = bots_button.get_selected_id() if strike_check.button_pressed or game.net.party.mode == Party.MAGIC else 0
	game.net.zombie_mode = zombie_check.button_pressed and strike_check.button_pressed
	var err := game.net.host(player_name, port)
	if err != OK:
		leave("Could not host on port %d (in use?)" % port)

func start_join(player_name: String, address: String, port := NetSession.DEFAULT_PORT) -> void:
	if address.strip_edges() == "":
		message.text = "Type the host's address first."
		return
	_begin()
	last_join = [player_name, address.strip_edges(), port]
	var err := game.net.join(player_name, address.strip_edges(), port)
	if err != OK:
		leave("Bad address")

func _begin() -> void:
	if game != null:
		return
	message.text = ""
	save_profile()
	game = Game.new()
	game.name = "Game" # RPC paths must match on every machine
	game.local_color = color_index
	game.local_team = team_pick
	game.net.version = VERSION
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
	# Dropped out of a joined game: offer to go straight back (the host keeps your score and team for a while).
	rejoin_button.visible = reason != "" and not last_join.is_empty() and not reason.begins_with("Wrong version")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func rejoin() -> void:
	if last_join.is_empty():
		return
	rejoin_button.visible = false
	start_join(last_join[0], last_join[1], last_join[2])

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F10 and game != null:
		leave("")
