class_name NetSession
extends Node
## Every @rpc lives here. The host owns the roster and who drives which car;
## players send their own state to the host, and the host sends snapshots back.

signal connection_lost(reason: String)

const DEFAULT_PORT := 7777
const MAX_CLIENTS := 5 # the host is the sixth player
const STATE_EVERY := 3 # physics frames, 20 Hz
const SLACK := 2.0 # extra enter range for latency

var game: Game
var bind_ip := "*"
var local_name := "Player"
var names: Dictionary = {} # id -> name
var colors: Dictionary = {} # id -> palette index
var ready_peers: Array[int] = []
var states: Dictionary = {} # host: id -> [pos, yaw, car idx, speed]
var address := ""
var connect_timeout := 10.0
var _connecting_for := 0.0
var _joining_for := 0.0
var _frame := 0

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	multiplayer.peer_disconnected.connect(_on_peer_left)

func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func host(player_name: String, port := DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip(bind_ip)
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = clean(player_name)
	names = {1: local_name}
	colors = {1: game.local_color}
	return OK

func join(player_name: String, address_text: String, port := DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address_text, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = clean(player_name)
	address = address_text
	_connecting_for = 0.0
	_joining_for = 0.0
	return OK

func leave() -> void:
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer:
		peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	for id in game.remotes.keys():
		game.remove_remote(id)
	names.clear()
	colors.clear()
	ready_peers.clear()
	states.clear()
	for c in game.cars:
		c.driver = 0
		c.puppet = false
		c.driven = c == game.local_car

static func clean(player_name: String) -> String:
	var n := player_name.strip_edges().substr(0, 16)
	return n if n != "" else "Player"

# --- sending state -----------------------------------------------------------

# What to show the player about the connection.
func status() -> String:
	var peer := multiplayer.multiplayer_peer
	if not peer is ENetMultiplayerPeer:
		return "Solo (not connected to anyone)"
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		return "Connecting to %s ... (wrong address or blocked port if this stays)" % address
	if multiplayer.is_server():
		return "Hosting: %d player(s)" % names.size()
	if names.is_empty():
		return "Connected, joining ..."
	return "Connected to host: %d player(s)" % names.size()

func _physics_process(delta: float) -> void:
	var peer := multiplayer.multiplayer_peer
	if peer is ENetMultiplayerPeer and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
		_connecting_for += delta
		if _connecting_for >= connect_timeout:
			var target := address
			leave()
			connection_lost.emit("Could not connect to %s. Check the address, the host's firewall and port %d." % [target, DEFAULT_PORT])
		return
	if not is_online():
		return
	if not multiplayer.is_server() and names.is_empty():
		_joining_for += delta
		if _joining_for >= connect_timeout:
			leave()
			connection_lost.emit("Connected, but the host did not answer. Everyone must have exactly the same version of the game.")
			return
	else:
		_joining_for = 0.0
	_frame += 1
	if _frame % STATE_EVERY != 0:
		return
	var s := game.local_state()
	if multiplayer.is_server():
		states[1] = [1] + s
		var all: Array = states.values()
		for id in ready_peers:
			_rpc_tick.rpc_id(id, all)
	else:
		_rpc_state.rpc_id(1, s[0], s[1], s[2], s[3])

@rpc("any_peer", "unreliable_ordered")
func _rpc_state(pos: Vector3, yaw: float, car_idx: int, speed: float) -> void:
	if multiplayer.is_server():
		handle_state(multiplayer.get_remote_sender_id(), pos, yaw, car_idx, speed)

func handle_state(sender: int, pos: Vector3, yaw: float, car_idx: int, speed: float) -> void:
	if not ready_peers.has(sender):
		return
	# Only the driver may move a car.
	if car_idx >= 0 and (car_idx >= game.cars.size() or game.cars[car_idx].driver != sender):
		return
	states[sender] = [sender, pos, yaw, car_idx, speed]
	game.apply_state(sender, pos, yaw, car_idx, speed)

@rpc("authority", "unreliable_ordered")
func _rpc_tick(all: Array) -> void:
	for s: Array in all:
		game.apply_state(s[0], s[1], s[2], s[3], s[4])

# --- joining and leaving -----------------------------------------------------

func _on_connected() -> void:
	_rpc_hello.rpc_id(1, local_name, game.local_color)

func _on_failed() -> void:
	leave()
	connection_lost.emit("Could not connect")

func _on_server_gone() -> void:
	leave()
	connection_lost.emit("Host left the game")

@rpc("any_peer", "reliable")
func _rpc_hello(player_name: String, color: int) -> void:
	if multiplayer.is_server():
		host_hello(multiplayer.get_remote_sender_id(), player_name, color)

func host_hello(id: int, player_name: String, color: int) -> void:
	if names.has(id):
		return
	names[id] = clean(player_name)
	colors[id] = Palette.clamp_index(color)
	var drivers: Array = []
	var transforms: Array = []
	for c in game.cars:
		drivers.append(c.driver)
		transforms.append([c.global_position, c.rotation.y])
	_rpc_snapshot.rpc_id(id, names, colors, drivers, transforms)
	for other in ready_peers:
		_rpc_joined.rpc_id(other, id, names[id], colors[id])
	game.add_remote(id, names[id], colors[id])
	ready_peers.append(id)

@rpc("authority", "reliable")
func _rpc_snapshot(roster: Dictionary, palette: Dictionary, drivers: Array, transforms: Array) -> void:
	names = roster
	colors = palette
	for id in roster:
		game.add_remote(id, roster[id], palette.get(id, -1))
	for i in game.cars.size():
		game.cars[i].global_position = transforms[i][0]
		game.cars[i].rotation.y = transforms[i][1]
		game.cars[i].net_pos = transforms[i][0]
		game.cars[i].net_yaw = transforms[i][1]
		apply_driver(i, drivers[i])
	game.player.position.x += ((multiplayer.get_unique_id() % 5) - 2) * 1.5

@rpc("authority", "reliable")
func _rpc_joined(id: int, player_name: String, color: int) -> void:
	names[id] = player_name
	colors[id] = Palette.clamp_index(color)
	game.add_remote(id, player_name, colors[id])

@rpc("authority", "reliable")
func _rpc_left(id: int) -> void:
	names.erase(id)
	game.remove_remote(id)

func _on_peer_left(id: int) -> void:
	if not multiplayer.is_server():
		return
	ready_peers.erase(id) # first, so nothing is sent to the peer that left
	states.erase(id)
	for i in game.cars.size():
		if game.cars[i].driver == id:
			set_driver(i, 0)
	names.erase(id)
	colors.erase(id)
	game.remove_remote(id)
	for other in ready_peers:
		_rpc_left.rpc_id(other, id)

# --- cars --------------------------------------------------------------------

func request_enter(idx: int) -> void:
	if multiplayer.is_server():
		host_enter(1, idx)
	elif is_online():
		_rpc_enter.rpc_id(1, idx)

func request_exit(idx: int) -> void:
	if multiplayer.is_server():
		host_exit(1, idx)
	elif is_online():
		_rpc_exit.rpc_id(1, idx)

@rpc("any_peer", "reliable")
func _rpc_enter(idx: int) -> void:
	if multiplayer.is_server():
		host_enter(multiplayer.get_remote_sender_id(), idx)

@rpc("any_peer", "reliable")
func _rpc_exit(idx: int) -> void:
	if multiplayer.is_server():
		host_exit(multiplayer.get_remote_sender_id(), idx)

func host_enter(sender: int, idx: int) -> bool:
	if idx < 0 or idx >= game.cars.size() or game.cars[idx].driver != 0:
		return false
	for c in game.cars:
		if c.driver == sender:
			return false
	# The last position the player reported, not the smoothed puppet.
	var where := Vector3.INF
	if sender == 1:
		where = game.player.global_position
	elif states.has(sender):
		where = states[sender][1]
	if where.distance_to(game.cars[idx].global_position) > Game.ENTER_RANGE + SLACK:
		return false
	set_driver(idx, sender)
	return true

func host_exit(sender: int, idx: int) -> void:
	if idx >= 0 and idx < game.cars.size() and game.cars[idx].driver == sender:
		set_driver(idx, 0)

func set_driver(idx: int, id: int) -> void:
	apply_driver(idx, id)
	for other in ready_peers:
		_rpc_driver.rpc_id(other, idx, id)

@rpc("authority", "reliable")
func _rpc_driver(idx: int, id: int) -> void:
	apply_driver(idx, id)

func apply_driver(idx: int, id: int) -> void:
	var c := game.cars[idx]
	c.driver = id
	if id == 0:
		c.reset_color()
	else:
		var index: int = game.local_color if id == multiplayer.get_unique_id() else colors.get(id, 0)
		c.set_color(Palette.COLORS[Palette.clamp_index(index)])
	if id == multiplayer.get_unique_id():
		game.begin_driving(c)
		return
	c.driven = false
	# The host simulates parked cars; everyone else only follows the network.
	c.puppet = not multiplayer.is_server() or id != 0
	if not c.puppet:
		c.speed = 0.0
