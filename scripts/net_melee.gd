class_name NetMelee
extends Node
## Knife (Strike) and map pings. A child of NetSession named "Melee", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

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
	elif net.is_online():
		_rpc_melee_send.rpc_id(1, dir)

@rpc("any_peer", "reliable")
func _rpc_melee_send(dir: Vector3) -> void:
	if multiplayer.is_server():
		host_melee(multiplayer.get_remote_sender_id(), dir)

# Host: a knife swing (Strike only). Hits the nearest enemy within reach, in front.
func host_melee(sender: int, dir: Vector3, at := NetSession.now()) -> bool:
	if not net.strike_mode or net.strike.phase != Strike.LIVE or not net.strike.is_alive(sender):
		return false
	var shooter := net.game.player_of(sender)
	if shooter == null or (sender != 1 and not net.ready_peers.has(sender) and not net.bots.has(sender)) or not shooter.can_shoot() or not dir.is_finite():
		return false
	var on_foot: bool = net.game.local_car == null if sender == 1 else (net.states.has(sender) and net.states[sender][3] == -1)
	var flat := Vector3(dir.x, 0.0, dir.z)
	if not on_foot or flat.length() < 0.1 or at - last_melee.get(sender, -999.0) < MELEE_GAP:
		return false
	flat = flat.normalized()
	last_melee[sender] = at
	var where: Vector3 = shooter.global_position
	var victim := 0
	var best := MELEE_RANGE + 1.0
	for id in net.strike.teams:
		var body := net.game.player_of(id)
		if id == sender or body == null or net.strike.teams[id] == net.strike.teams[sender] or not net.strike.is_alive(id):
			continue
		var d: Vector3 = body.global_position - where
		var planar := Vector3(d.x, 0.0, d.z)
		if planar.length() <= MELEE_RANGE and absf(d.y) < 1.5 and (planar.length() < 0.3 or planar.normalized().dot(flat) > 0.5) and planar.length() < best:
			best = planar.length()
			victim = id
	if victim != 0:
		var kind := net.strike.kind_of(sender)
		if net.strike.damage(sender, victim, Strike.ZOMBIE_BITE[kind] if kind >= 0 else MELEE_DAMAGE):
			net._host_kill(sender, victim)
		net.broadcast_strike(false)
	for id in net.ready_peers:
		_rpc_melee.rpc_id(id, sender, victim)
	net.game.on_melee(sender, victim)
	return true

@rpc("authority", "reliable")
func _rpc_melee(sender: int, victim: int) -> void:
	net.game.on_melee(sender, victim)

func request_mark(pos: Vector3) -> void:
	if multiplayer.is_server():
		host_mark(1, pos)
	elif net.is_online():
		_rpc_mark_send.rpc_id(1, pos)

@rpc("any_peer", "reliable")
func _rpc_mark_send(pos: Vector3) -> void:
	if multiplayer.is_server():
		host_mark(multiplayer.get_remote_sender_id(), pos)

# Host: a ping on the map. In Strike only the sender's team sees it.
func host_mark(sender: int, pos: Vector3, at := NetSession.now()) -> bool:
	if sender != 1 and not net.ready_peers.has(sender):
		return false
	if not pos.is_finite() or at - last_mark.get(sender, -999.0) < MARK_GAP:
		return false
	if net.strike_mode and (not net.strike.teams.has(sender) or not net.strike.is_alive(sender)):
		return false
	var shooter := net.game.player_of(sender)
	var where: Vector3 = shooter.global_position if shooter != null else Vector3.ZERO
	if sender != 1 and net.states.has(sender):
		where = net.states[sender][1]
	if where.distance_to(pos) > MARK_REACH:
		return false
	last_mark[sender] = at
	for id in net.ready_peers:
		if net.strike_mode and net.strike.teams.get(id, -1) != net.strike.teams[sender]:
			continue
		_rpc_mark.rpc_id(id, sender, pos)
	if not net.strike_mode or net.strike.teams.get(1, -1) == net.strike.teams[sender]:
		apply_mark(sender, pos)
	return true

@rpc("authority", "reliable")
func _rpc_mark(sender: int, pos: Vector3) -> void:
	apply_mark(sender, pos)

func apply_mark(sender: int, pos: Vector3) -> void:
	net.game.add_ping(net.names.get(sender, net.local_name if sender == multiplayer.get_unique_id() else "?"), pos)
