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
var strike_mode := false
var strike := Strike.new()
var small_area := false # host menu choice, copied into strike.small
var bot_fill := 0 # host: add bots until each team has this many players (zombie waves: survivor teammates)
var zombie_mode := false # host: Strike as zombie waves
var bots: Dictionary = {} # host: id -> Bot
var _nav: BotNav
var _next_bot := 0
const BOT_ID_BASE := 1900000000 # bot ids: far from the small ids ENet hands out in practice
var using: Dictionary = {} # host: id -> holding the use key
var walls: Array = [] # [pos, yaw] of every wall in the world
var wall_counts: Dictionary = {} # host: id -> walls placed this round
var _strike_sync := 0.0
var chat_gate := Chat.Gate.new()
var ping_ms := -1.0 # client: round trip to the host, smoothed; -1 until measured
var _ping_timer := 0.0
const PING_EVERY := 2.0
var rng := RandomNumberGenerator.new()
var history: Dictionary = {} # host: id -> [[time, position], ...] for lag compensation
var _resync := 0.0
var ready_peers: Array[int] = []
var states: Dictionary = {} # host: id -> [pos, yaw, car idx, speed]
var address := ""
var connect_timeout := 10.0
var _connecting_for := 0.0
var _joining_for := 0.0
var _frame := 0
var version := "" # the game version (Main.VERSION); peers must match
var verified: Array[int] = [] # host: peers whose version matched
var last_ok: Dictionary = {} # host: id -> [time, position] of the last accepted state
var corrections: Dictionary = {} # host: id -> times a move was refused (for logs and tests)
var free_weapons: Dictionary = {} # outside Strike: id -> weapon, free to switch
const REJOIN_TIME := 180.0 # s the host remembers a player who dropped
var departed: Dictionary = {} # host: name -> what to give back if they rejoin
var party := Party.new() # free-mode rules: paintball, king of the hill, tag
var check_moves := true # host: refuse impossible moves
const MAX_FOOT_SPEED := 22.0 # m/s, with slack over running and knock-backs
const MAX_CAR_SPEED := 40.0
const MOVE_SLACK := 3.0 # metres allowed on top, for jitter
const VERSION_TAG := "CGV:"
const REFUSE_TAG := "CGX:"

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	multiplayer.peer_disconnected.connect(_on_peer_left)
	if multiplayer is SceneMultiplayer:
		(multiplayer as SceneMultiplayer).peer_packet.connect(_on_packet)

# Raw packets (not RPCs) carry the version check, so they work between any two versions.
func _on_packet(id: int, data: PackedByteArray) -> void:
	var text := data.get_string_from_utf8()
	if multiplayer.is_server() and text.begins_with(VERSION_TAG):
		var theirs := text.trim_prefix(VERSION_TAG)
		if theirs == version:
			if not verified.has(id):
				verified.append(id)
		else:
			(multiplayer as SceneMultiplayer).send_bytes((REFUSE_TAG + version).to_utf8_buffer(), id)
			get_tree().create_timer(0.5).timeout.connect(func():
				var peer := multiplayer.multiplayer_peer
				if peer is ENetMultiplayerPeer and multiplayer.is_server():
					peer.disconnect_peer(id))
	elif not multiplayer.is_server() and text.begins_with(REFUSE_TAG):
		var theirs := text.trim_prefix(REFUSE_TAG)
		leave()
		connection_lost.emit("Wrong version: the host has %s, you have %s. Everyone needs the same version." % [theirs if theirs != "" else "?", version if version != "" else "?"])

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
	looks = {1: game.my_hat()}
	if strike_mode:
		strike.small = small_area
		strike.zombies = zombie_mode
		strike.add_player(1, game.local_team)
		host_strike_respawn()
		host_fill_bots()
	else:
		party.new_round(names.keys(), round.number, game.hill_spots().size())
		apply_party(party.to_array())
		host_fill_bots()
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
	looks.clear()
	using.clear()
	walls.clear()
	wall_counts.clear()
	strike = Strike.new()
	strike_mode = false
	zombie_mode = false
	scores.clear()
	hoppers.clear()
	gate = Paint.ScoreGate.new()
	nudge_gate = Paint.ScoreGate.new()
	nudge_gate.gap = Paint.NUDGE_GAP
	ready_peers.clear()
	verified.clear()
	last_ok.clear()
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
	return "Connected to host: %d player(s)%s" % [names.size(), "" if ping_ms < 0.0 else ", ping %d ms" % int(ping_ms)]

func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		for id in bots:
			bots[id].update(delta)
		record_history(now())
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
	if not multiplayer.is_server():
		_ping_timer -= delta
		if _ping_timer <= 0.0:
			_ping_timer = PING_EVERY
			_rpc_ping.rpc_id(1, now())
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

@rpc("any_peer", "unreliable")
func _rpc_ping(sent: float) -> void:
	if multiplayer.is_server():
		_rpc_pong.rpc_id(multiplayer.get_remote_sender_id(), sent)

@rpc("authority", "unreliable")
func _rpc_pong(sent: float) -> void:
	record_ping(now() - sent)

func record_ping(seconds: float) -> void:
	var ms := clampf(seconds * 1000.0, 0.0, 5000.0)
	ping_ms = ms if ping_ms < 0.0 else lerpf(ping_ms, ms, 0.3)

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
	if not move_ok(sender, pos, car_idx >= 0, now()):
		return
	states[sender] = [sender, pos, yaw, car_idx, speed]
	game.apply_state(sender, pos, yaw, car_idx, speed)

@rpc("authority", "unreliable_ordered")
func _rpc_tick(all: Array) -> void:
	for s: Array in all:
		game.apply_state(s[0], s[1], s[2], s[3], s[4])

# --- joining and leaving -----------------------------------------------------

func _on_connected() -> void:
	if multiplayer is SceneMultiplayer:
		(multiplayer as SceneMultiplayer).send_bytes((VERSION_TAG + version).to_utf8_buffer(), 1)
	_rpc_hello.rpc_id(1, local_name, game.local_color, game.local_team)
	_rpc_look.rpc_id(1, game.my_hat())

func _on_failed() -> void:
	leave()
	connection_lost.emit("Could not connect")

func _on_server_gone() -> void:
	leave()
	connection_lost.emit("Host left the game")

@rpc("any_peer", "reliable")
func _rpc_hello(player_name: String, color: int, team: int) -> void:
	if multiplayer.is_server():
		host_hello(multiplayer.get_remote_sender_id(), player_name, color, team)

# Host: keep a dropped player's score (and Strike side, money, weapon, stats) for REJOIN_TIME.
func remember_departed(id: int) -> void:
	if not names.has(id) or bots.has(id):
		return
	var keep := {"at": now(), "score": scores.get(id, 0)}
	if strike_mode and strike.teams.has(id):
		keep.team = strike.teams[id]
		keep.money = strike.money.get(id, Strike.START_MONEY)
		keep.weapon = strike.weapon.get(id, Weapon.PISTOL)
		keep.stats = strike.stats.get(id, [0, 0, 0, 0, 0, 0]).duplicate()
	departed[names[id]] = keep

func take_departed(player_name: String) -> Dictionary:
	for n in departed.keys():
		if now() - float(departed[n].at) > REJOIN_TIME:
			departed.erase(n)
	if not departed.has(player_name):
		return {}
	var back: Dictionary = departed[player_name]
	departed.erase(player_name)
	return back

func host_hello(id: int, player_name: String, color: int, team := -1) -> void:
	if names.has(id) or not verified.has(id):
		return
	names[id] = clean(player_name)
	colors[id] = Palette.clamp_index(color)
	var back := take_departed(names[id])
	if back.has("score"):
		scores[id] = back.score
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
	broadcast_looks()
	_rpc_round.rpc_id(id, round.phase, round.left, round.number, scores, false)
	if not strike_mode:
		_rpc_party.rpc_id(id, party.to_array())
		_rpc_weapons.rpc_id(id, free_weapons)
		if not runes.is_empty():
			_rpc_runes.rpc_id(id, runes, buffs)
		if back.has("score"):
			broadcast_round(false) # everyone sees the restored score
	for w in walls:
		_rpc_wall.rpc_id(id, w[0], w[1])
	if strike_mode and not pack_on.is_empty():
		_rpc_packs.rpc_id(id, pack_on)
	if strike_mode:
		strike.add_player(id, team)
		if back.has("team"):
			strike.teams[id] = back.team # back on the old side; host_fill_bots makes room
			strike.money[id] = back.money
			strike.weapon[id] = back.weapon
			strike.stats[id] = back.stats
		if strike.phase == Strike.WARMUP:
			host_strike_respawn()
		else:
			broadcast_strike(false)
		host_fill_bots() # a bot makes room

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
	colors.erase(id)
	scores.erase(id)
	game.remove_remote(id)

func _on_peer_left(id: int) -> void:
	if not multiplayer.is_server():
		return
	ready_peers.erase(id) # first, so nothing is sent to the peer that left
	remember_departed(id)
	verified.erase(id)
	last_ok.erase(id)
	states.erase(id)
	hoppers.erase(id)
	scores.erase(id)
	using.erase(id)
	party.forget(id)
	free_weapons.erase(id)
	if strike_mode:
		strike.remove_player(id)
		broadcast_strike(false)
		host_fill_bots.call_deferred() # a bot takes the place
	for i in game.cars.size():
		if game.cars[i].driver == id:
			set_driver(i, 0)
	names.erase(id)
	colors.erase(id)
	game.remove_remote(id)
	for other in ready_peers:
		_rpc_left.rpc_id(other, id)

# --- bots (host only, Strike only) ------------------------------------------------

# Grid paths over the ground the bots use, built once.
func bot_nav() -> BotNav:
	if _nav == null:
		_nav = BotNav.new()
		var area := Game.small_area_of(game.sites, game.defender_spots)
		var reach: float = area[1] + 40.0
		var props: Array = []
		for c in game.cover_plan:
			var size: Vector3 = Cover.KINDS[c.kind].size
			props.append([c.pos, maxf(size.x, size.z) / 2.0])
		_nav.build(Rect2(area[0] - Vector2(reach, reach), Vector2(reach, reach) * 2.0), game.building_outlines + game.world.ramp_footprints, props, 1.0, game.world.interiors)
	return _nav

# Add or remove bots so each team has `bot_fill` players (people count first).
func host_fill_bots() -> void:
	if not multiplayer.is_server():
		return
	if not strike_mode:
		if party.mode != Party.MAGIC:
			return
		while bots.size() < bot_fill:
			var added := _add_bot(-1)
			host_teleport_bot(added, Game.start_spot(names.size() - 1))
		while bots.size() > bot_fill:
			remove_bot(bots.keys()[bots.size() - 1])
		return
	var changed := false
	for team in [Strike.BLUE, Strike.ORANGE]:
		var count := strike.team_count(team)
		var want := bot_fill
		if strike.zombies:
			want = Strike.wave_size(strike.round_no) if team == Strike.ZOMBIES else bot_fill
		while count < want:
			_add_bot(team)
			count += 1
			changed = true
		while count > want:
			var gone := 0
			for id in bots:
				if strike.teams.get(id, -1) == team:
					gone = id
			if gone == 0:
				break
			remove_bot(gone)
			count -= 1
			changed = true
	if changed:
		if strike.phase == Strike.WARMUP:
			host_strike_respawn()
		else:
			broadcast_strike(false)

func _add_bot(team: int) -> int:
	var id := BOT_ID_BASE + _next_bot
	var label := "BOT " + Bot.NAMES[_next_bot % Bot.NAMES.size()]
	if strike.zombies and team == Strike.ZOMBIES:
		label = "ZOMBIE %d" % (_next_bot + 1)
	_next_bot += 1
	names[id] = label
	colors[id] = 0
	looks[id] = rng_looks.randi_range(0, Progress.HATS.size() - 1)
	game.add_remote(id, label, 0)
	var body: Player = game.remotes[id]
	body.puppet = false # the host moves it
	body.active = false
	bots[id] = Bot.new(id, self, body)
	if strike_mode:
		strike.add_player(id, team)
		strike.teams[id] = team
		strike.hp[id] = strike.start_hp(id) if strike.phase == Strike.WARMUP else 0
	for other in ready_peers:
		_rpc_joined.rpc_id(other, id, label, 0)
	broadcast_looks()
	return id

func host_teleport_bot(id: int, spot: Vector3) -> void:
	if bots.has(id):
		bots[id].teleport(spot)
		states[id] = [id, spot, 0.0, -1, 0.0]

func remove_bot(id: int) -> void:
	bots.erase(id)
	looks.erase(id)
	states.erase(id)
	hoppers.erase(id)
	using.erase(id)
	scores.erase(id)
	strike.remove_player(id)
	names.erase(id)
	colors.erase(id)
	game.remove_remote(id)
	for other in ready_peers:
		_rpc_left.rpc_id(other, id)

# --- rounds -----------------------------------------------------------------

func _tick_round(delta: float) -> void:
	if strike_mode:
		_tick_strike(delta)
		return
	var authority := multiplayer.is_server()
	var entered := round.tick(delta, authority)
	if not authority:
		return
	if entered == Round.RUNNING:
		host_new_round()
	elif entered == Round.ENDED:
		broadcast_round(false)
	elif round.phase == Round.RUNNING and party.mode == Party.MAGIC:
		host_tick_spells()
		host_tick_runes(delta)
	elif round.phase == Round.RUNNING and party.mode != Party.PAINT:
		host_party_tick(delta)
	else:
		_resync += delta
		if _resync >= 5.0:
			broadcast_round(false)

# Host: king of the hill and tag points, the hill moving, a new "it" when "it" has left.
func host_party_tick(delta: float) -> void:
	var before := party.to_array()
	if party.mode == Party.TAG and not names.has(party.it) and not names.is_empty():
		var ids: Array = names.keys()
		ids.sort()
		party.it = ids[randi() % ids.size()]
	var positions := {}
	for id in names:
		if _on_foot(id):
			var at := _pos_of(id)
			if at.is_finite():
				positions[id] = at
	var spots := game.hill_spots()
	var center: Vector3 = spots[party.hill_index % spots.size()] if not spots.is_empty() else Vector3.INF
	var earned := party.tick(delta, positions, center, spots.size())
	for id in earned:
		scores[id] = scores.get(id, 0) + 1
	if not earned.is_empty():
		broadcast_round(false)
	if party.hill_index != before[1] or party.it != before[3]:
		broadcast_party()

func broadcast_party() -> void:
	var state := party.to_array()
	for id in ready_peers:
		_rpc_party.rpc_id(id, state)
	apply_party(state)

@rpc("authority", "reliable")
func _rpc_weapons(all: Dictionary) -> void:
	apply_weapons(all)

func apply_weapons(all: Dictionary) -> void:
	free_weapons = all.duplicate()
	game.on_weapons()

@rpc("authority", "reliable")
func _rpc_party(state: Array) -> void:
	apply_party(state)

func apply_party(state: Array) -> void:
	party.from_array(state)
	game.on_party()

func broadcast_round(fresh: bool) -> void:
	_resync = 0.0
	for id in ready_peers:
		_rpc_round.rpc_id(id, round.phase, round.left, round.number, scores, fresh)
	apply_round(round.phase, round.left, round.number, scores, fresh)

# Host: scores and paint reset, everyone on foot goes to their own start spot.
func host_new_round() -> void:
	scores = {}
	spells.clear()
	spell_ready.clear()
	buffs.clear()
	runes.clear() # all back at the next tick
	hoppers.clear()
	gate = Paint.ScoreGate.new()
	nudge_gate = Paint.ScoreGate.new()
	nudge_gate.gap = Paint.NUDGE_GAP
	broadcast_round(true)
	party.new_round(names.keys(), round.number, game.hill_spots().size())
	broadcast_party()
	history.clear() # everyone is teleported: old positions must not be rewound to
	var ids: Array = names.keys()
	ids.sort()
	for i in ids.size():
		var spot := Game.start_spot(i)
		if ids[i] == multiplayer.get_unique_id():
			game.teleport_local(spot)
		elif bots.has(ids[i]):
			host_teleport_bot(ids[i], spot)
		elif ready_peers.has(ids[i]):
			host_send_spawn(ids[i], spot)

# Host: is this move possible since the last accepted one? If not, the client is put back.
func move_ok(sender: int, pos: Vector3, driving: bool, at: float) -> bool:
	if not pos.is_finite():
		return false
	if not check_moves:
		return true
	var frozen := strike_mode and strike.phase == Strike.WARMUP and not driving
	if last_ok.has(sender):
		var t: float = last_ok[sender][0]
		var from: Vector3 = last_ok[sender][1]
		var dt := clampf(at - t, 0.0, 2.0)
		var flat := Vector2(pos.x - from.x, pos.z - from.z).length()
		var limit := (0.0 if frozen else (MAX_CAR_SPEED if driving else MAX_FOOT_SPEED)) * dt + MOVE_SLACK
		if flat > limit or pos.y > from.y + 12.0 + 10.0 * dt:
			corrections[sender] = corrections.get(sender, 0) + 1
			if ready_peers.has(sender):
				_rpc_spawn.rpc_id(sender, from)
			last_ok[sender] = [at, from]
			return false
	last_ok[sender] = [at, pos]
	return true

# Host: move a client somewhere (spawns), and expect its next state there.
func host_send_spawn(id: int, spot: Vector3) -> void:
	last_ok[id] = [now(), spot]
	_rpc_spawn.rpc_id(id, spot)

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

@rpc("authority", "reliable")
func _rpc_kill(killer: int, victim: int, head := false) -> void:
	apply_kill(killer, victim, head)

func apply_kill(killer: int, victim: int, head := false) -> void:
	if victim == multiplayer.get_unique_id():
		game.on_killed_by(killer, names.get(killer, "?"))
		game.streaks.died()
	elif killer == multiplayer.get_unique_id():
		game.on_local_score()
	game.add_feed("%s %s %s" % [names.get(killer, "?"), "[head]>" if head else ">", names.get(victim, "?")], killer == multiplayer.get_unique_id())

# --- strike mode ---------------------------------------------------------------

func _pos_of(id: int) -> Vector3:
	if id == multiplayer.get_unique_id():
		return game.player.global_position
	return states[id][1] if states.has(id) else Vector3.INF

func _tick_strike(delta: float) -> void:
	if not multiplayer.is_server():
		strike.left = maxf(strike.left - delta, 0.0) # cosmetic countdown between host updates
		if strike.bomb == Strike.PLANTED:
			strike.bomb_left = maxf(strike.bomb_left - delta, 0.0)
		return
	host_strike_use(delta)
	if strike.phase == Strike.LIVE:
		host_check_packs(delta)
		host_burn(delta)
		host_track_bomb()
	var event := strike.tick(delta)
	if event == "next_round" or event == "match_reset":
		if event == "match_reset":
			scores = {}
		if strike.zombies:
			host_fill_bots() # the next wave's size
		host_strike_respawn()
	elif event != "":
		broadcast_strike(false)
	else:
		_strike_sync += delta
		var busy := strike.progress > 0.0 or strike.bomb == Strike.PLANTED
		if _strike_sync >= (0.25 if busy else 1.0):
			broadcast_strike(false)

# Host: nobody who is out of the round keeps driving.
func host_eject_dead() -> void:
	for i in game.cars.size():
		var d: int = game.cars[i].driver
		if d != 0 and strike_mode and not strike.is_alive(d):
			set_driver(i, 0)

# Host: the bomb follows its carrier; a dropped one is picked up by the next attacker over it.
func host_track_bomb() -> void:
	if strike.bomb != Strike.NO_BOMB or strike.zombies:
		return
	if strike.carrier != 0 and strike.is_alive(strike.carrier):
		var at := _pos_of(strike.carrier)
		if at.is_finite():
			strike.bomb_pos = at
		return
	var was := strike.carrier
	if was != 0:
		return # strike.tick drops it this frame
	for id in strike.teams:
		if strike.try_pick_up(id, _pos_of(id)):
			broadcast_strike(false)
			return

func host_strike_use(delta: float) -> void:
	if strike.phase != Strike.LIVE or strike.zombies:
		return
	var site := -1
	var defusing := false
	var defuser := 0
	for id in using:
		if not using[id] or not strike.is_alive(id) or not _on_foot(id):
			continue
		var where := _pos_of(id)
		var flat := Vector2(where.x, where.z)
		if id == strike.carrier and strike.bomb == Strike.NO_BOMB:
			for i in game.sites.size():
				if flat.distance_to(Vector2(game.sites[i].x, game.sites[i].z)) <= Strike.SITE_RADIUS:
					site = i
		elif strike.teams.get(id, -1) == strike.defender_team() and strike.bomb == Strike.PLANTED:
			if flat.distance_to(Vector2(strike.bomb_pos.x, strike.bomb_pos.z)) <= Strike.DEFUSE_RANGE:
				defusing = true
				defuser = id
	var before := strike.bomb
	strike.use(site, defusing, delta, defuser)
	if before == Strike.NO_BOMB and strike.bomb == Strike.PLANTED:
		strike.bomb_pos = game.sites[strike.bomb_site]
	if before != strike.bomb:
		broadcast_strike(false)

func broadcast_strike(fresh: bool) -> void:
	_strike_sync = 0.0
	var state := strike.to_dict()
	for id in ready_peers:
		_rpc_strike.rpc_id(id, state, fresh)
	apply_strike(state, fresh)

# Host: new round. Everyone to their team's spawn, healed, walls and bullet holes gone.
func host_strike_respawn() -> void:
	walls.clear()
	wall_counts.clear()
	hoppers.clear()
	for i in game.cars.size():
		if game.cars[i].driver != 0:
			set_driver(i, 0)
	history.clear()
	for id in strike.teams:
		var spot := game.team_spawn(strike, id)
		if id == multiplayer.get_unique_id():
			game.teleport_local(spot)
		elif ready_peers.has(id):
			host_send_spawn(id, spot)
		elif bots.has(id):
			bots[id].teleport(spot)
	host_reset_packs()
	broadcast_strike(true)

@rpc("authority", "reliable")
func _rpc_strike(state: Dictionary, fresh: bool) -> void:
	apply_strike(state, fresh)

func apply_strike(state: Dictionary, fresh: bool) -> void:
	strike_mode = true
	strike.from_dict(state)
	game.on_strike(fresh)

func request_use(holding: bool) -> void:
	if multiplayer.is_server():
		using[1] = holding
	elif is_online():
		_rpc_use.rpc_id(1, holding)

@rpc("any_peer", "reliable")
func _rpc_use(holding: bool) -> void:
	if multiplayer.is_server() and ready_peers.has(multiplayer.get_remote_sender_id()):
		using[multiplayer.get_remote_sender_id()] = holding

func request_team(team: int) -> void:
	if multiplayer.is_server():
		host_team(1, team)
	elif is_online():
		_rpc_team.rpc_id(1, team)

@rpc("any_peer", "reliable")
func _rpc_team(team: int) -> void:
	if multiplayer.is_server():
		host_team(multiplayer.get_remote_sender_id(), team)

func host_team(sender: int, team: int) -> bool:
	if not strike_mode or (sender != 1 and not ready_peers.has(sender)) or team < 0 or team > 1:
		return false
	if not strike.switch_team(sender, team):
		return false
	host_strike_respawn()
	host_fill_bots()
	return true

func request_buy(want: int) -> void:
	if multiplayer.is_server():
		host_buy(1, want)
	elif is_online():
		_rpc_buy.rpc_id(1, want)

@rpc("any_peer", "reliable")
func _rpc_buy(want: int) -> void:
	if multiplayer.is_server():
		host_buy(multiplayer.get_remote_sender_id(), want)

# The weapon a player holds: bought in Strike, picked freely in the other modes.
# Gun game (host): the hit with the last gun ends the round. (The gun itself follows the score: weapon_of.)
func _host_gun_level(id: int) -> void:
	if scores.get(id, 0) >= Party.GUN_WIN and round.phase == Round.RUNNING:
		round.left = 0.0 # the round clock ends the round on its next tick

func weapon_of(id: int) -> int:
	if strike_mode:
		return strike.weapon.get(id, Weapon.PISTOL)
	if party.mode == Party.GUNS:
		return Party.gun_for(scores.get(id, 0)) # every peer knows the scores
	if party.mode == Party.MAGIC:
		return Weapon.STAFF
	return free_weapons.get(id, Weapon.PISTOL)

func host_buy(sender: int, want: int) -> bool:
	if sender != 1 and not ready_peers.has(sender) and not bots.has(sender):
		return false
	if not strike_mode:
		if party.mode == Party.GUNS or party.mode == Party.MAGIC or not Weapon.valid(want) or free_weapons.get(sender, Weapon.PISTOL) == want:
			return false
		free_weapons[sender] = want
		hoppers.erase(sender)
		for id in ready_peers:
			_rpc_weapons.rpc_id(id, free_weapons)
		apply_weapons(free_weapons)
		return true
	if not strike.buy(sender, want):
		return false
	hoppers.erase(sender)
	broadcast_strike(false)
	return true

# --- smoke and flash -------------------------------------------------------------

var smokes: Array = [] # [centre, ends at] on every peer; the host's list also hides players from bots
var fires: Array = [] # [centre, ends at, thrower] on every peer; the host burns players in them
var _burn_left := 0.0

func request_throw(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_throw(1, from, dir)
	elif is_online():
		_rpc_throw_send.rpc_id(1, from, dir)

@rpc("any_peer", "reliable")
func _rpc_throw_send(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_throw(multiplayer.get_remote_sender_id(), from, dir)

func host_throw(sender: int, from: Vector3, dir: Vector3) -> bool:
	if not strike_mode or (sender != 1 and not ready_peers.has(sender) and not bots.has(sender)):
		return false
	if not from.is_finite() or not dir.is_finite() or dir.length() < 0.5 or not _on_foot(sender):
		return false
	var body := game.player_of(sender)
	if body == null or body.global_position.distance_to(from) > Paint.MAX_ORIGIN_DISTANCE:
		return false
	var kind := strike.take_utility(sender)
	if kind == Strike.NO_UTILITY:
		return false
	var points := Throwable.flight(from, dir, game.get_world_3d().direct_space_state, [body.get_rid()])
	for id in ready_peers:
		_rpc_throw.rpc_id(id, sender, kind, points)
	apply_throw(sender, kind, points)
	broadcast_strike(false)
	return true

@rpc("authority", "reliable")
func _rpc_throw(sender: int, kind: int, points: Array) -> void:
	apply_throw(sender, kind, points)

func apply_throw(sender: int, kind: int, points: Array) -> void:
	game.show_throw(sender, kind, points)

# Called on every peer when a throwable goes off (after its flight).
func detonate(kind: int, at: Vector3, thrower := 0) -> void:
	if kind == Strike.SMOKE:
		smokes.append([at, now() + Throwable.SMOKE_TIME])
		game.add_smoke(at)
		var out := fires.filter(func(f): return Throwable.doused(f[0], at))
		if not out.is_empty():
			fires = fires.filter(func(f): return not Throwable.doused(f[0], at))
			game.douse_fires(at)
	elif kind == Strike.FIRE:
		for c in smokes:
			if Throwable.doused(at, c[0]):
				game.add_puff(at, Color(0.7, 0.7, 0.7))
				return
		fires.append([at, now() + Throwable.FIRE_TIME, thrower])
		game.add_fire(at)
	elif kind == Strike.DECOY:
		game.add_decoy(at)
		if multiplayer.is_server():
			for id in bots:
				bots[id].hear(at, thrower)
	elif kind == Strike.FLASH:
		game.on_flash(at)
		if multiplayer.is_server():
			for id in bots:
				bots[id].flash(at)

func expire_smokes() -> void:
	var t := now()
	smokes = smokes.filter(func(c): return c[1] > t)
	fires = fires.filter(func(f): return f[1] > t)

# Host: every FIRE_TICK, hurt enemies of the thrower standing in a fire.
func host_burn(delta: float, at := now()) -> void:
	if fires.is_empty():
		_burn_left = 0.0
		return
	_burn_left -= delta
	if _burn_left > 0.0:
		return
	_burn_left = Throwable.FIRE_TICK
	var hurt := false
	for id in strike.teams.keys():
		var body := game.player_of(id)
		if body == null or not strike.is_alive(id) or (id != 1 and states.has(id) and states[id][3] != -1):
			continue
		var f := Throwable.fire_at(body.global_position, fires.filter(func(x): return x[1] > at))
		if f.is_empty():
			continue
		var before: int = strike.hp[id]
		if strike.burn(f[2], id, Throwable.FIRE_DAMAGE):
			_host_kill(f[2], id)
		hurt = hurt or strike.hp[id] < before
	if hurt:
		broadcast_strike(false)

# Extra money for downing a big zombie.
func _bounty(victim: int) -> int:
	var kind := strike.kind_of(victim)
	return Strike.ZOMBIE_BOUNTY[kind] if kind >= 0 else 0

# Host: book a Strike elimination done by `killer`.
func _host_kill(killer: int, victim: int, head := false) -> void:
	scores[killer] = scores.get(killer, 0) + 1
	strike.add_money(killer, Strike.KILL_BONUS + _bounty(victim))
	for id in ready_peers:
		_rpc_kill.rpc_id(id, killer, victim, head)
	apply_kill(killer, victim, head)
	host_eject_dead()

# --- health packs ----------------------------------------------------------------

const PACK_RESPAWN := 20.0
const PACK_REACH := 1.8
var pack_on: Array = [] # host: one flag per Game.pack_spots
var pack_timer: Array = []

func host_reset_packs() -> void:
	pack_on = []
	pack_timer = []
	for i in game.pack_spots.size():
		pack_on.append(true)
		pack_timer.append(0.0)
	_send_packs()

func _send_packs() -> void:
	for id in ready_peers:
		_rpc_packs.rpc_id(id, pack_on)
	game.show_packs(pack_on)

func host_check_packs(delta: float) -> void:
	if pack_on.size() != game.pack_spots.size():
		host_reset_packs()
	var changed := false
	for i in pack_on.size():
		if not pack_on[i]:
			pack_timer[i] -= delta
			if pack_timer[i] <= 0.0:
				pack_on[i] = true
				changed = true
			continue
		for id in strike.teams:
			if not strike.is_alive(id) or not _on_foot(id):
				continue
			var where := _pos_of(id)
			if Vector2(where.x, where.z).distance_to(Vector2(game.pack_spots[i].x, game.pack_spots[i].z)) > PACK_REACH:
				continue
			if strike.heal(id):
				pack_on[i] = false
				pack_timer[i] = PACK_RESPAWN
				changed = true
				broadcast_strike(false)
				break
	if changed:
		_send_packs()

@rpc("authority", "reliable")
func _rpc_packs(flags: Array) -> void:
	game.show_packs(flags)

# --- chat ----------------------------------------------------------------------

func request_chat(text: String, team_only := false) -> void:
	if multiplayer.is_server():
		host_chat(1, text, team_only)
	elif is_online():
		_rpc_chat_send.rpc_id(1, text, team_only)
	else:
		var clean := Chat.clean(text)
		if clean != "":
			apply_chat(multiplayer.get_unique_id(), clean, false)

@rpc("any_peer", "reliable")
func _rpc_chat_send(text: String, team_only: bool) -> void:
	if multiplayer.is_server():
		host_chat(multiplayer.get_remote_sender_id(), text, team_only)

# Host: clean, limit, then pass on (team chat only to the sender's team in Strike).
func host_chat(sender: int, text: String, team_only := false, at := now()) -> bool:
	if sender != 1 and not ready_peers.has(sender):
		return false
	var clean := Chat.clean(text)
	if clean == "" or not chat_gate.try_send(sender, at):
		return false
	var team := team_only and strike_mode and strike.teams.has(sender)
	for id in ready_peers:
		if team and strike.teams.get(id, -1) != strike.teams[sender]:
			continue
		_rpc_chat.rpc_id(id, sender, clean, team)
	if not team or strike.teams.get(1, -1) == strike.teams[sender]:
		apply_chat(sender, clean, team)
	return true

@rpc("authority", "reliable")
func _rpc_chat(sender: int, text: String, team: bool) -> void:
	apply_chat(sender, text, team)

func apply_chat(sender: int, text: String, team: bool) -> void:
	var who: String = names.get(sender, local_name if sender == multiplayer.get_unique_id() else "?")
	game.add_chat(("[TEAM] " if team else "") + who + ": " + text)

# --- knife and map pings ------------------------------------------------------------

const MELEE_RANGE := 2.4
const MELEE_DAMAGE := 40
const MELEE_GAP := 0.7
const MARK_GAP := 1.0
const MARK_REACH := 400.0
var last_melee := {} # id -> time
var last_mark := {}

func request_melee(dir: Vector3) -> void:
	if multiplayer.is_server():
		host_melee(1, dir)
	elif is_online():
		_rpc_melee_send.rpc_id(1, dir)

@rpc("any_peer", "reliable")
func _rpc_melee_send(dir: Vector3) -> void:
	if multiplayer.is_server():
		host_melee(multiplayer.get_remote_sender_id(), dir)

# Host: a knife swing (Strike only). Hits the nearest enemy within reach, in front.
func host_melee(sender: int, dir: Vector3, at := now()) -> bool:
	if not strike_mode or strike.phase != Strike.LIVE or not strike.is_alive(sender):
		return false
	var shooter := game.player_of(sender)
	if shooter == null or (sender != 1 and not ready_peers.has(sender) and not bots.has(sender)) or not shooter.can_shoot() or not dir.is_finite():
		return false
	var on_foot: bool = game.local_car == null if sender == 1 else (states.has(sender) and states[sender][3] == -1)
	var flat := Vector3(dir.x, 0.0, dir.z)
	if not on_foot or flat.length() < 0.1 or at - last_melee.get(sender, -999.0) < MELEE_GAP:
		return false
	flat = flat.normalized()
	last_melee[sender] = at
	var where: Vector3 = shooter.global_position
	var victim := 0
	var best := MELEE_RANGE + 1.0
	for id in strike.teams:
		var body := game.player_of(id)
		if id == sender or body == null or strike.teams[id] == strike.teams[sender] or not strike.is_alive(id):
			continue
		var d: Vector3 = body.global_position - where
		var planar := Vector3(d.x, 0.0, d.z)
		if planar.length() <= MELEE_RANGE and absf(d.y) < 1.5 and (planar.length() < 0.3 or planar.normalized().dot(flat) > 0.5) and planar.length() < best:
			best = planar.length()
			victim = id
	if victim != 0:
		var kind := strike.kind_of(sender)
		if strike.damage(sender, victim, Strike.ZOMBIE_BITE[kind] if kind >= 0 else MELEE_DAMAGE):
			_host_kill(sender, victim)
		broadcast_strike(false)
	for id in ready_peers:
		_rpc_melee.rpc_id(id, sender, victim)
	game.on_melee(sender, victim)
	return true

@rpc("authority", "reliable")
func _rpc_melee(sender: int, victim: int) -> void:
	game.on_melee(sender, victim)

func request_mark(pos: Vector3) -> void:
	if multiplayer.is_server():
		host_mark(1, pos)
	elif is_online():
		_rpc_mark_send.rpc_id(1, pos)

@rpc("any_peer", "reliable")
func _rpc_mark_send(pos: Vector3) -> void:
	if multiplayer.is_server():
		host_mark(multiplayer.get_remote_sender_id(), pos)

# Host: a ping on the map. In Strike only the sender's team sees it.
func host_mark(sender: int, pos: Vector3, at := now()) -> bool:
	if sender != 1 and not ready_peers.has(sender):
		return false
	if not pos.is_finite() or at - last_mark.get(sender, -999.0) < MARK_GAP:
		return false
	if strike_mode and (not strike.teams.has(sender) or not strike.is_alive(sender)):
		return false
	var shooter := game.player_of(sender)
	var where: Vector3 = shooter.global_position if shooter != null else Vector3.ZERO
	if sender != 1 and states.has(sender):
		where = states[sender][1]
	if where.distance_to(pos) > MARK_REACH:
		return false
	last_mark[sender] = at
	for id in ready_peers:
		if strike_mode and strike.teams.get(id, -1) != strike.teams[sender]:
			continue
		_rpc_mark.rpc_id(id, sender, pos)
	if not strike_mode or strike.teams.get(1, -1) == strike.teams[sender]:
		apply_mark(sender, pos)
	return true

@rpc("authority", "reliable")
func _rpc_mark(sender: int, pos: Vector3) -> void:
	apply_mark(sender, pos)

func apply_mark(sender: int, pos: Vector3) -> void:
	game.add_ping(names.get(sender, local_name if sender == multiplayer.get_unique_id() else "?"), pos)

# --- walls ---------------------------------------------------------------------

func request_wall(pos: Vector3, yaw: float) -> void:
	if multiplayer.is_server():
		host_wall(1, pos, yaw)
	elif is_online():
		_rpc_place_wall.rpc_id(1, pos, yaw)

@rpc("any_peer", "reliable")
func _rpc_place_wall(pos: Vector3, yaw: float) -> void:
	if multiplayer.is_server():
		host_wall(multiplayer.get_remote_sender_id(), pos, yaw)

func _on_foot(id: int) -> bool:
	if id == 1:
		return game.local_car == null
	return states.has(id) and states[id][3] == -1

func host_wall(sender: int, pos: Vector3, yaw: float) -> bool:
	if not pos.is_finite() or not is_finite(yaw) or game.player_of(sender) == null:
		return false
	if sender != 1 and not ready_peers.has(sender):
		return false
	if strike_mode and (not strike.is_alive(sender) or strike.phase == Strike.OVER):
		return false
	if not _on_foot(sender) or _pos_of(sender).distance_to(pos) > Paint.WALL_REACH:
		return false
	if wall_counts.get(sender, 0) >= Paint.WALLS_PER_ROUND:
		return false
	if game.wall_blocked(pos):
		return false
	wall_counts[sender] = wall_counts.get(sender, 0) + 1
	for id in ready_peers:
		_rpc_wall.rpc_id(id, pos, yaw)
	apply_wall(pos, yaw)
	return true

@rpc("authority", "reliable")
func _rpc_wall(pos: Vector3, yaw: float) -> void:
	apply_wall(pos, yaw)

func apply_wall(pos: Vector3, yaw: float) -> void:
	walls.append([pos, yaw])
	while walls.size() > Paint.MAX_WALLS:
		walls.pop_front()
	game.add_wall(pos, yaw)

# --- paintball ---------------------------------------------------------------

static func now() -> float:
	return Time.get_ticks_msec() / 1000.0

func request_fire(from: Vector3, dir: Vector3, aiming := false) -> void:
	if multiplayer.is_server():
		host_fire(1, from, dir, now(), aiming)
	elif is_online():
		_rpc_fire.rpc_id(1, from, dir, aiming)

@rpc("any_peer", "reliable")
func _rpc_fire(from: Vector3, dir: Vector3, aiming: bool) -> void:
	if multiplayer.is_server():
		host_fire(multiplayer.get_remote_sender_id(), from, dir, now(), aiming)

# Host: remember where every player was for the last second.
func record_history(at: float) -> void:
	var all: Array = [1]
	all.append_array(game.remotes.keys())
	for id in all:
		var body := game.player_of(id)
		if body == null:
			continue
		var list: Array = history.get_or_add(id, [])
		list.append([at, body.global_position])
		while list.size() > 2 and at - list[0][0] > Paint.HISTORY_TIME:
			list.pop_front()
	for id in history.keys():
		if not all.has(id):
			history.erase(id)

# Where `id` was at time `t`. Falls back to the first or last sample.
func pos_at(id: int, t: float, fallback: Vector3) -> Vector3:
	var list: Array = history.get(id, [])
	if list.is_empty():
		return fallback
	if t <= list[0][0]:
		return list[0][1]
	for i in range(1, list.size()):
		if t <= list[i][0]:
			var span: float = list[i][0] - list[i - 1][0]
			var k: float = 0.0 if span <= 0.0 else (t - list[i - 1][0]) / span
			return (list[i - 1][1] as Vector3).lerp(list[i][1], k)
	return list[list.size() - 1][1]

# The host decides everything. Returns true if the shot was fired.
func host_fire(sender: int, from: Vector3, dir: Vector3, at := now(), aiming := false) -> bool:
	if strike_mode:
		if strike.phase != Strike.LIVE or not strike.is_alive(sender):
			return false
	elif round.phase != Round.RUNNING:
		return false
	var shooter := game.player_of(sender)
	if shooter == null or (sender != 1 and not ready_peers.has(sender) and not bots.has(sender)):
		return false
	if not shooter.can_shoot() or not from.is_finite() or not dir.is_finite() or dir.length() < 0.5:
		return false
	var on_foot: bool = game.local_car == null if sender == 1 else (states.has(sender) and states[sender][3] == -1)
	if not on_foot:
		return false
	var where: Vector3 = shooter.global_position if sender == 1 else states[sender][1]
	if where.distance_to(from) > Paint.MAX_ORIGIN_DISTANCE:
		return false
	var weapon_id: int = weapon_of(sender)
	var def := Weapon.get_def(weapon_id)
	if not hoppers.has(sender) or hoppers[sender].weapon != weapon_id:
		hoppers[sender] = Paint.Hopper.new(weapon_id)
	if not hoppers[sender].try_fire(at):
		return false
	var ducking: bool = shooter.crouching if sender == 1 else (states.has(sender) and states[sender][3] == -1 and states[sender][4] > 0.5)
	var moving := pos_at(sender, at, where).distance_to(pos_at(sender, at - 0.25, where)) > 1.0
	var spread := Weapon.spread_of(weapon_id, moving, aiming, ducking)
	var eye := where + Vector3.UP * 1.4
	# Lag compensation: put the other players where the shooter saw them, shoot every pellet, put them back.
	var moved := {}
	for id in history:
		var body := game.player_of(id)
		if id == sender or body == null:
			continue
		moved[id] = body.global_position
		body.global_position = pos_at(id, at - Paint.LAG_COMP, body.global_position)
	var space := game.get_world_3d().direct_space_state
	var shots: Array = [] # per pellet: [to, normal, victim]
	var pellet_hits := {} # victim id -> pellets that hit
	var head_hits := {} # victim id -> pellets that hit the head
	for i in int(def.pellets):
		var pellet_dir := Weapon.bend(dir, spread, rng)
		var query := PhysicsRayQueryParameters3D.create(from, from + pellet_dir * Paint.RANGE)
		query.exclude = [shooter.get_rid()]
		var hit := space.intersect_ray(query)
		# The camera is behind the player: it must not shoot round corners the player cannot see past.
		var aim_at: Vector3 = hit.position if not hit.is_empty() else query.to
		var eye_query := PhysicsRayQueryParameters3D.create(eye, aim_at)
		eye_query.exclude = [shooter.get_rid()]
		var eye_hit := space.intersect_ray(eye_query)
		if not eye_hit.is_empty() and eye_hit.position.distance_to(aim_at) > 0.3 and (hit.is_empty() or eye_hit.collider != hit.collider):
			hit = eye_hit
		var to: Vector3 = hit.position if not hit.is_empty() else query.to
		var normal: Vector3 = hit.normal if not hit.is_empty() else Vector3.UP
		var victim := 0
		var head := false
		if not hit.is_empty() and hit.collider is Player:
			victim = game.id_of(hit.collider)
			head = hit.position.y - hit.collider.global_position.y >= hit.collider.head_line()
		elif strike_mode and not hit.is_empty() and hit.collider is Car:
			victim = hit.collider.driver # a driver is exposed: bullets hit the car and hurt whoever is in it
		if victim != 0:
			pellet_hits[victim] = pellet_hits.get(victim, 0) + 1
			if head:
				head_hits[victim] = head_hits.get(victim, 0) + 1
		shots.append([to, normal, victim, head])
	for id in moved:
		game.player_of(id).global_position = moved[id]
	var scored_victims := {}
	for victim in pellet_hits:
		if strike_mode:
			var before: int = strike.hp.get(victim, 0)
			var heads: int = head_hits.get(victim, 0)
			var dealt := int(def.damage) * (int(pellet_hits[victim]) + int(heads * (Paint.HEAD_MULT - 1.0)))
			var eliminated := strike.damage(sender, victim, dealt, heads > 0)
			if strike.hp.get(victim, 0) < before:
				scored_victims[victim] = true
			if eliminated:
				scores[sender] = scores.get(sender, 0) + 1
				strike.add_money(sender, Strike.KILL_BONUS + _bounty(victim))
				for id in ready_peers:
					_rpc_kill.rpc_id(id, sender, victim, heads > 0)
				apply_kill(sender, victim, heads > 0)
				host_eject_dead()
		elif party.mode == Party.TAG:
			if party.try_tag(sender, victim):
				scored_victims[victim] = true
				broadcast_party()
		elif party.mode == Party.MAGIC and take_shield(victim):
			pass # the shield took it
		elif gate.try_score(victim, at):
			scored_victims[victim] = true
			if party.mode == Party.PAINT or party.mode == Party.GUNS or party.mode == Party.MAGIC:
				scores[sender] = scores.get(sender, 0) + 1
			if party.mode == Party.GUNS:
				_host_gun_level(sender)
	for shot in shots:
		var shown: int = shot[2] if scored_victims.has(shot[2]) else 0
		var head: bool = shot[3] and shown != 0
		for id in ready_peers:
			_rpc_shot.rpc_id(id, sender, shot[0], shot[1], shown, scores.get(sender, 0), head)
		apply_shot(sender, shot[0], shot[1], shown, scores.get(sender, 0), head)
	if strike_mode and not scored_victims.is_empty():
		broadcast_strike(false)
	return true

@rpc("authority", "reliable")
func _rpc_shot(shooter: int, to: Vector3, normal: Vector3, victim: int, score: int, head := false) -> void:
	apply_shot(shooter, to, normal, victim, score, head)

func apply_shot(shooter: int, to: Vector3, normal: Vector3, victim: int, score: int, head := false) -> void:
	scores[shooter] = score
	game.on_shot_heard(shooter, victim, head)
	game.show_shot(shooter, to, Magic.BOLT_COLOR if party.mode == Party.MAGIC and not strike_mode else Paint.TRACER_COLOR)
	if victim != 0:
		game.add_puff(to, Paint.HIT_COLOR)
		var target := game.player_of(victim)
		if target != null and not strike_mode:
			target.hit_by(Paint.HIT_COLOR)
		if victim == multiplayer.get_unique_id():
			var from := game.player_of(shooter)
			game.on_local_hit(Paint.HIT_COLOR, from.global_position if from != null else Vector3.INF)
		elif shooter == multiplayer.get_unique_id() and not strike_mode:
			game.on_local_score() # free modes: a scoring hit counts for streaks
	else:
		game.add_splat(to, normal, Paint.HOLE_COLOR)

# --- looks (hats) ---------------------------------------------------------------

var looks: Dictionary = {} # id -> Progress.HATS index, on every peer
var rng_looks := RandomNumberGenerator.new()

@rpc("any_peer", "reliable")
func _rpc_look(hat: int) -> void:
	if multiplayer.is_server():
		host_look(multiplayer.get_remote_sender_id(), hat)

func host_look(sender: int, hat: int) -> bool:
	if hat < 0 or hat >= Progress.HATS.size():
		return false
	looks[sender] = hat
	broadcast_looks()
	return true

func request_look(hat: int) -> void:
	if multiplayer.is_server():
		host_look(1, hat)
	elif is_online():
		_rpc_look.rpc_id(1, hat)

func broadcast_looks() -> void:
	for id in ready_peers:
		_rpc_looks.rpc_id(id, looks)
	apply_looks(looks)

@rpc("authority", "reliable")
func _rpc_looks(all: Dictionary) -> void:
	apply_looks(all)

func apply_looks(all: Dictionary) -> void:
	looks = all.duplicate()
	game.on_looks()

# --- magic (free mode) ---------------------------------------------------------

var spells: Array = [] # host: [kind, centre, caster, goes off at]
var spell_ready: Dictionary = {} # host: "id:kind" -> time the spell may be cast again

func request_spell(kind: int, eye: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_spell(1, kind, eye, dir)
	elif is_online():
		_rpc_cast.rpc_id(1, kind, eye, dir)

@rpc("any_peer", "reliable")
func _rpc_cast(kind: int, eye: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_spell(multiplayer.get_remote_sender_id(), kind, eye, dir)

func host_spell(sender: int, kind: int, eye: Vector3, dir: Vector3, at := now()) -> bool:
	if strike_mode or party.mode != Party.MAGIC or round.phase != Round.RUNNING or (kind != Magic.FIREBALL and kind != Magic.BLAST):
		return false
	if (sender != 1 and not ready_peers.has(sender) and not bots.has(sender)) or not _on_foot(sender) or not eye.is_finite() or not dir.is_finite() or dir.length() < 0.1:
		return false
	var caster := game.player_of(sender)
	if caster == null or not caster.can_shoot() or eye.distance_to(_pos_of(sender) + Vector3.UP * 1.4) > 3.0:
		return false
	var key := "%d:%d" % [sender, kind]
	if at < spell_ready.get(key, -INF):
		return false
	spell_ready[key] = at + Magic.wait_of(kind, hasted(sender, at))
	var size := 1.0
	if buffs.get(sender, [0, 0.0])[0] == Magic.POWER:
		size = Magic.POWER_SIZE
		buffs.erase(sender)
		_send_runes()
	var query := PhysicsRayQueryParameters3D.create(eye, eye + dir.normalized() * Magic.REACH[kind])
	query.exclude = [caster.get_rid()]
	var land := Magic.landing(kind, eye, dir, game.get_world_3d().direct_space_state.intersect_ray(query))
	spells.append([kind, land[0], sender, at + land[1], size])
	for id in ready_peers:
		_rpc_spell.rpc_id(id, kind, sender, eye, land[0], land[1])
	apply_spell(kind, sender, eye, land[0], land[1])
	return true

@rpc("authority", "reliable")
func _rpc_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	apply_spell(kind, caster, from, to, delay)

func apply_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	game.show_spell(kind, caster, from, to, delay)

# --- runes (magic power-ups on the pack spots) ---------------------------------

var runes: Array = [] # per pack spot: a Magic rune kind, or 0 while it comes back; every peer
var rune_timer: Array = [] # host
var buffs: Dictionary = {} # id -> [rune kind, until (haste)]; every peer (for the HUD)
var rune_rng := RandomNumberGenerator.new()

func hasted(id: int, at := now()) -> bool:
	var b: Array = buffs.get(id, [0, 0.0])
	return b[0] == Magic.HASTE and at < b[1]

# Host: a shield soaks one hit (used up).
func take_shield(id: int) -> bool:
	if buffs.get(id, [0, 0.0])[0] != Magic.SHIELD:
		return false
	buffs.erase(id)
	_send_runes()
	return true

func host_tick_runes(delta: float, at := now()) -> void:
	if runes.size() != game.pack_spots.size():
		runes = []
		rune_timer = []
		for i in game.pack_spots.size():
			runes.append(rune_rng.randi_range(Magic.HASTE, Magic.SHIELD))
			rune_timer.append(0.0)
		_send_runes()
	var changed := false
	for id in buffs.keys():
		if buffs[id][0] == Magic.HASTE and at >= buffs[id][1]:
			buffs.erase(id)
			changed = true
	for i in runes.size():
		if runes[i] == 0:
			rune_timer[i] -= delta
			if rune_timer[i] <= 0.0:
				runes[i] = rune_rng.randi_range(Magic.HASTE, Magic.SHIELD)
				changed = true
			continue
		for id in names:
			if not _on_foot(id):
				continue
			var where := _pos_of(id)
			if not where.is_finite() or Vector2(where.x, where.z).distance_to(Vector2(game.pack_spots[i].x, game.pack_spots[i].z)) > Magic.RUNE_REACH:
				continue
			buffs[id] = [runes[i], at + Magic.HASTE_TIME]
			runes[i] = 0
			rune_timer[i] = Magic.RUNE_BACK
			changed = true
			break
	if changed:
		_send_runes()

func _send_runes() -> void:
	for id in ready_peers:
		_rpc_runes.rpc_id(id, runes, buffs)
	apply_runes(runes, buffs)

@rpc("authority", "reliable")
func _rpc_runes(kinds: Array, all_buffs: Dictionary) -> void:
	apply_runes(kinds, all_buffs)

func apply_runes(kinds: Array, all_buffs: Dictionary) -> void:
	runes = kinds.duplicate()
	buffs = all_buffs.duplicate(true)
	game.show_runes(runes)

# Host: spells whose time has come go off.
func host_tick_spells(at := now()) -> void:
	for spell in spells.duplicate():
		if at < spell[3]:
			continue
		spells.erase(spell)
		var kind: int = spell[0]
		var center: Vector3 = spell[1]
		var caster: int = spell[2]
		var size: float = spell[4] if spell.size() > 4 else 1.0
		var positions := {}
		for id in names:
			if id != caster and _on_foot(id):
				var p := _pos_of(id)
				if p.is_finite():
					positions[id] = p
		var hits: Array = []
		for victim in Magic.caught(kind, center, positions, size):
			if take_shield(victim):
				continue
			if gate.try_score(victim, at):
				scores[caster] = scores.get(caster, 0) + 1
			hits.append([victim, Magic.push(kind, center, positions[victim], Magic.POWER_KNOCK if size > 1.0 else 1.0)])
		for id in ready_peers:
			_rpc_burst.rpc_id(id, kind, caster, center, hits, scores.get(caster, 0), size)
		apply_burst(kind, caster, center, hits, scores.get(caster, 0), size)

@rpc("authority", "reliable")
func _rpc_burst(kind: int, caster: int, center: Vector3, hits: Array, score: int, size := 1.0) -> void:
	apply_burst(kind, caster, center, hits, score, size)

func apply_burst(kind: int, caster: int, center: Vector3, hits: Array, score: int, size := 1.0) -> void:
	scores[caster] = score
	game.show_burst(kind, center, size)
	for hit in hits:
		var victim: int = hit[0]
		var target := game.player_of(victim)
		if target != null:
			target.pop(hit[1], Magic.COLORS[kind])
		if victim == multiplayer.get_unique_id():
			game.on_local_hit(Magic.COLORS[kind], center)
			game.camera.shake(0.4)
		elif caster == multiplayer.get_unique_id():
			game.on_local_score()

# Host: cars driven fast enough hit walkers. Called every physics frame.
func host_check_rams(at := now()) -> void:
	if strike_mode or round.phase != Round.RUNNING:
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
			if hard and party.mode == Party.PAINT:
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
		var car := game.player_of(driver)
		game.on_local_hit(color, car.global_position if car != null else Vector3.INF)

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
