class_name NetThrows
extends Node
## Grenades: throws, smoke, flash, fire, decoys. A child of NetSession named "Throws", made in
## NetSession._init on every peer so its RPC paths always exist.

var net: NetSession

var smokes: Array = [] # [centre, ends at] on every peer; the host's list also hides players from bots
var fires: Array = [] # [centre, ends at, thrower] on every peer; the host burns players in them
var _burn_left := 0.0

func request_throw(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_throw(1, from, dir)
	elif net.is_online():
		_rpc_throw_send.rpc_id(1, from, dir)

@rpc("any_peer", "reliable")
func _rpc_throw_send(from: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_throw(multiplayer.get_remote_sender_id(), from, dir)

func host_throw(sender: int, from: Vector3, dir: Vector3) -> bool:
	if not net.strike_mode or (sender != 1 and not net.ready_peers.has(sender) and not net.bots.has(sender)):
		return false
	if not from.is_finite() or not dir.is_finite() or dir.length() < 0.5 or not net._on_foot(sender):
		return false
	var body := net.game.player_of(sender)
	if body == null or body.global_position.distance_to(from) > Paint.MAX_ORIGIN_DISTANCE:
		return false
	var kind := net.strike.take_utility(sender)
	if kind == Strike.NO_UTILITY:
		return false
	var points := Throwable.flight(from, dir, net.game.get_world_3d().direct_space_state, [body.get_rid()])
	for id in net.ready_peers:
		_rpc_throw.rpc_id(id, sender, kind, points)
	apply_throw(sender, kind, points)
	net.broadcast_strike(false)
	return true

@rpc("authority", "reliable")
func _rpc_throw(sender: int, kind: int, points: Array) -> void:
	apply_throw(sender, kind, points)

func apply_throw(sender: int, kind: int, points: Array) -> void:
	net.game.show_throw(sender, kind, points)

# Called on every peer when a throwable goes off (after its flight).
func detonate(kind: int, at: Vector3, thrower := 0) -> void:
	if kind == Strike.SMOKE:
		smokes.append([at, NetSession.now() + Throwable.SMOKE_TIME])
		net.game.add_smoke(at)
		var out := fires.filter(func(f): return Throwable.doused(f[0], at))
		if not out.is_empty():
			fires = fires.filter(func(f): return not Throwable.doused(f[0], at))
			net.game.douse_fires(at)
	elif kind == Strike.FIRE:
		for c in smokes:
			if Throwable.doused(at, c[0]):
				net.game.add_puff(at, Color(0.7, 0.7, 0.7))
				return
		fires.append([at, NetSession.now() + Throwable.FIRE_TIME, thrower])
		net.game.add_fire(at)
	elif kind == Strike.DECOY:
		net.game.add_decoy(at)
		if multiplayer.is_server():
			for id in net.bots:
				net.bots[id].hear(at, thrower)
	elif kind == Strike.FLASH:
		net.game.on_flash(at)
		if multiplayer.is_server():
			for id in net.bots:
				net.bots[id].flash(at)

func expire_smokes() -> void:
	var t := NetSession.now()
	smokes = smokes.filter(func(c): return c[1] > t)
	fires = fires.filter(func(f): return f[1] > t)

# Host: every FIRE_TICK, hurt enemies of the thrower standing in a fire.
func host_burn(delta: float, at := NetSession.now()) -> void:
	if fires.is_empty():
		_burn_left = 0.0
		return
	_burn_left -= delta
	if _burn_left > 0.0:
		return
	_burn_left = Throwable.FIRE_TICK
	var hurt := false
	for id in net.strike.teams.keys():
		var body := net.game.player_of(id)
		if body == null or not net.strike.is_alive(id) or (id != 1 and net.states.has(id) and net.states[id][3] != -1):
			continue
		var f := Throwable.fire_at(body.global_position, fires.filter(func(x): return x[1] > at))
		if f.is_empty():
			continue
		var before: int = net.strike.hp[id]
		if net.strike.burn(f[2], id, Throwable.FIRE_DAMAGE):
			net._host_kill(f[2], id)
		hurt = hurt or net.strike.hp[id] < before
	if hurt:
		net.broadcast_strike(false)
