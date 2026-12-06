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
var scores: Dictionary = {} # id -> points
var hoppers: Dictionary = {} # host: id -> Paint.Hopper
var gate := Paint.ScoreGate.new() # host
var nudge_gate := Paint.ScoreGate.new() # host
var round := Round.new()
var _resync := 0.0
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
	scores.clear()
	hoppers.clear()
	gate = Paint.ScoreGate.new()
	nudge_gate = Paint.ScoreGate.new()
	nudge_gate.gap = Paint.NUDGE_GAP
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
	_tick_round(delta)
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
	if multiplayer.is_server():
		host_check_rams()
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
	_rpc_round.rpc_id(id, round.phase, round.left, round.number, scores, false)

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
	hoppers.erase(id)
	scores.erase(id)
	for i in game.cars.size():
		if game.cars[i].driver == id:
			set_driver(i, 0)
	names.erase(id)
	colors.erase(id)
	game.remove_remote(id)
	for other in ready_peers:
		_rpc_left.rpc_id(other, id)

# --- rounds -----------------------------------------------------------------

func _tick_round(delta: float) -> void:
	var authority := multiplayer.is_server()
	var entered := round.tick(delta, authority)
	if not authority:
		return
	if entered == Round.RUNNING:
		host_new_round()
	elif entered == Round.ENDED:
		broadcast_round(false)
	else:
		_resync += delta
		if _resync >= 5.0:
			broadcast_round(false)

func broadcast_round(fresh: bool) -> void:
	_resync = 0.0
	for id in ready_peers:
		_rpc_round.rpc_id(id, round.phase, round.left, round.number, scores, fresh)
	apply_round(round.phase, round.left, round.number, scores, fresh)

# Host: scores and paint reset, everyone on foot goes to their own start spot.
func host_new_round() -> void:
	scores = {}
	hoppers.clear()
	gate = Paint.ScoreGate.new()
	nudge_gate = Paint.ScoreGate.new()
	nudge_gate.gap = Paint.NUDGE_GAP
	broadcast_round(true)
	var ids: Array = names.keys()
	ids.sort()
	for i in ids.size():
		var spot := Game.start_spot(i)
		if ids[i] == multiplayer.get_unique_id():
			game.teleport_local(spot)
		elif ready_peers.has(ids[i]):
			_rpc_spawn.rpc_id(ids[i], spot)

@rpc("authority", "reliable")
func _rpc_spawn(spot: Vector3) -> void:
	game.teleport_local(spot)

@rpc("authority", "reliable")
func _rpc_round(phase: int, left: float, number: int, all_scores: Dictionary, fresh: bool) -> void:
	apply_round(phase, left, number, all_scores, fresh)

func apply_round(phase: int, left: float, number: int, all_scores: Dictionary, fresh: bool) -> void:
	round.apply(phase, left, number)
	scores = all_scores.duplicate()
	game.on_round(fresh)

# --- paintball ---------------------------------------------------------------

static func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func request_fire(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_fire(1, from, dir)
	elif is_online():
		_rpc_fire.rpc_id(1, from, dir)

@rpc("any_peer", "reliable")
func _rpc_fire(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_fire(multiplayer.get_remote_sender_id(), from, dir)

# The host decides everything. Returns true if the shot was fired.
func host_fire(sender: int, from: Vector3, dir: Vector3, at := now()) -> bool:
	if round.phase != Round.RUNNING:
		return false
	var shooter := game.player_of(sender)
	if shooter == null or (sender != 1 and not ready_peers.has(sender)):
		return false
	if not shooter.can_shoot() or not from.is_finite() or not dir.is_finite() or dir.length() < 0.5:
		return false
	var on_foot: bool = game.local_car == null if sender == 1 else (states.has(sender) and states[sender][3] == -1)
	if not on_foot:
		return false
	var where: Vector3 = shooter.global_position if sender == 1 else states[sender][1]
	if where.distance_to(from) > Paint.MAX_ORIGIN_DISTANCE:
		return false
	if not hoppers.has(sender):
		hoppers[sender] = Paint.Hopper.new()
	if not hoppers[sender].try_fire(at):
		return false
	var query := PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * Paint.RANGE)
	query.exclude = [shooter.get_rid()]
	var hit := game.get_world_3d().direct_space_state.intersect_ray(query)
	var to: Vector3 = hit.position if not hit.is_empty() else query.to
	var normal: Vector3 = hit.normal if not hit.is_empty() else Vector3.UP
	var victim := 0
	if not hit.is_empty() and hit.collider is Player:
		victim = game.id_of(hit.collider)
	var scored := victim != 0 and gate.try_score(victim, at)
	if scored:
		scores[sender] = scores.get(sender, 0) + 1
	for id in ready_peers:
		_rpc_shot.rpc_id(id, sender, to, normal, victim if scored else 0, scores.get(sender, 0))
	apply_shot(sender, to, normal, victim if scored else 0, scores.get(sender, 0))
	return true

@rpc("authority", "reliable")
func _rpc_shot(shooter: int, to: Vector3, normal: Vector3, victim: int, score: int) -> void:
	apply_shot(shooter, to, normal, victim, score)

func apply_shot(shooter: int, to: Vector3, normal: Vector3, victim: int, score: int) -> void:
	scores[shooter] = score
	game.show_shot(shooter, to, Paint.TRACER_COLOR)
	if victim != 0:
		var target := game.player_of(victim)
		if target != null:
			target.hit_by(Paint.HIT_COLOR)
		if victim == multiplayer.get_unique_id():
			game.on_local_hit(Paint.HIT_COLOR)
	else:
		game.add_splat(to, normal, Paint.HOLE_COLOR)

# Host: cars driven fast enough hit walkers. Called every physics frame.
func host_check_rams(at := now()) -> void:
	if round.phase != Round.RUNNING:
		return
	for car in game.cars:
		var speed := absf(car.speed)
		if car.driver == 0 or speed < Paint.NUDGE_MIN:
			continue
		for id in game.on_foot_ids(self):
			if id == car.driver:
				continue
			var where: Vector3 = game.player.global_position if id == 1 else states[id][1]
			if not Paint.car_hits(car.global_position, car.rotation.y, where):
				continue
			var hard := speed >= Paint.RAM_SPEED
			if not (gate if hard else nudge_gate).try_score(id, at):
				continue
			var forward := Vector3(-sin(car.rotation.y), 0.0, -cos(car.rotation.y)) * signf(car.speed)
			var away := Vector3(where.x - car.global_position.x, 0.0, where.z - car.global_position.z).normalized()
			var impulse := (forward + away).normalized() * (Paint.RAM_KNOCK if hard else Paint.NUDGE_KNOCK)
			if hard:
				scores[car.driver] = scores.get(car.driver, 0) + 1
			for peer in ready_peers:
				_rpc_ram.rpc_id(peer, car.driver, id, impulse, hard, scores.get(car.driver, 0))
			apply_ram(car.driver, id, impulse, hard, scores.get(car.driver, 0))

@rpc("authority", "reliable")
func _rpc_ram(driver: int, victim: int, impulse: Vector3, hard: bool, score: int) -> void:
	apply_ram(driver, victim, impulse, hard, score)

func apply_ram(driver: int, victim: int, impulse: Vector3, hard: bool, score: int) -> void:
	scores[driver] = score
	var color := color_of(driver)
	var target := game.player_of(victim)
	if target != null:
		target.rammed(color, impulse, hard)
	if victim == multiplayer.get_unique_id() and hard:
		game.on_local_hit(color)

func color_of(id: int) -> Color:
	if id == multiplayer.get_unique_id():
		return Palette.COLORS[Palette.clamp_index(game.local_color)]
	return Palette.COLORS[Palette.clamp_index(colors.get(id, 0))]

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
