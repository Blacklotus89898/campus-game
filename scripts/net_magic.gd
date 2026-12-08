class_name NetMagic
extends Node
## Magic party mode on the network: spells, bursts and runes. A child of NetSession named "Magic",
## made in NetSession._init on every peer so its RPC path always exists.

var net: NetSession

var spells: Array = [] # host: [kind, centre, caster, goes off at]
var spell_ready: Dictionary = {} # host: "id:kind" -> time the spell may be cast again

func request_spell(kind: int, eye: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_spell(1, kind, eye, dir)
	elif net.is_online():
		_rpc_cast.rpc_id(1, kind, eye, dir)

@rpc("any_peer", "reliable")
func _rpc_cast(kind: int, eye: Vector3, dir: Vector3) -> void:
	if multiplayer.is_server():
		host_spell(multiplayer.get_remote_sender_id(), kind, eye, dir)

func host_spell(sender: int, kind: int, eye: Vector3, dir: Vector3, at := NetSession.now()) -> bool:
	if net.strike_mode or net.party.mode != Party.MAGIC or net.round.phase != Round.RUNNING or (kind != Magic.FIREBALL and kind != Magic.BLAST):
		return false
	if (sender != 1 and not net.ready_peers.has(sender) and not net.bots.has(sender)) or not net._on_foot(sender) or not eye.is_finite() or not dir.is_finite() or dir.length() < 0.1:
		return false
	var caster := net.game.player_of(sender)
	if caster == null or not caster.can_shoot() or eye.distance_to(net._pos_of(sender) + Vector3.UP * 1.4) > 3.0:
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
	var land := Magic.landing(kind, eye, dir, net.game.get_world_3d().direct_space_state.intersect_ray(query))
	spells.append([kind, land[0], sender, at + land[1], size])
	for id in net.ready_peers:
		_rpc_spell.rpc_id(id, kind, sender, eye, land[0], land[1])
	apply_spell(kind, sender, eye, land[0], land[1])
	return true

@rpc("authority", "reliable")
func _rpc_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	apply_spell(kind, caster, from, to, delay)

func apply_spell(kind: int, caster: int, from: Vector3, to: Vector3, delay: float) -> void:
	net.game.spellbook.show_spell(kind, caster, from, to, delay)

# --- runes (magic power-ups on the pack spots) ---------------------------------

var runes: Array = [] # per pack spot: a Magic rune kind, or 0 while it comes back; every peer
var rune_timer: Array = [] # host
var buffs: Dictionary = {} # id -> [rune kind, until (haste)]; every peer (for the HUD)
var rune_rng := RandomNumberGenerator.new()

func hasted(id: int, at := NetSession.now()) -> bool:
	var b: Array = buffs.get(id, [0, 0.0])
	return b[0] == Magic.HASTE and at < b[1]

# Host: a shield soaks one hit (used up).
func take_shield(id: int) -> bool:
	if buffs.get(id, [0, 0.0])[0] != Magic.SHIELD:
		return false
	buffs.erase(id)
	_send_runes()
	return true

func host_tick_runes(delta: float, at := NetSession.now()) -> void:
	if runes.size() != net.game.pack_spots.size():
		runes = []
		rune_timer = []
		for i in net.game.pack_spots.size():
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
		for id in net.names:
			if not net._on_foot(id):
				continue
			var where := net._pos_of(id)
			if not where.is_finite() or Vector2(where.x, where.z).distance_to(Vector2(net.game.pack_spots[i].x, net.game.pack_spots[i].z)) > Magic.RUNE_REACH:
				continue
			buffs[id] = [runes[i], at + Magic.HASTE_TIME]
			runes[i] = 0
			rune_timer[i] = Magic.RUNE_BACK
			changed = true
			break
	if changed:
		_send_runes()

func reset() -> void:
	spells.clear()
	spell_ready.clear()
	buffs.clear()
	runes.clear() # all back at the next tick

# Host: a joiner gets the runes on offer.
func send_to(id: int) -> void:
	if not runes.is_empty():
		_rpc_runes.rpc_id(id, runes, buffs)

func _send_runes() -> void:
	for id in net.ready_peers:
		_rpc_runes.rpc_id(id, runes, buffs)
	apply_runes(runes, buffs)

@rpc("authority", "reliable")
func _rpc_runes(kinds: Array, all_buffs: Dictionary) -> void:
	apply_runes(kinds, all_buffs)

func apply_runes(kinds: Array, all_buffs: Dictionary) -> void:
	runes = kinds.duplicate()
	buffs = all_buffs.duplicate(true)
	net.game.spellbook.show_runes(runes)

# Host: spells whose time has come go off.
func host_tick_spells(at := NetSession.now()) -> void:
	for spell in spells.duplicate():
		if at < spell[3]:
			continue
		spells.erase(spell)
		var kind: int = spell[0]
		var center: Vector3 = spell[1]
		var caster: int = spell[2]
		var size: float = spell[4] if spell.size() > 4 else 1.0
		var positions := {}
		for id in net.names:
			if id != caster and net._on_foot(id):
				var p := net._pos_of(id)
				if p.is_finite():
					positions[id] = p
		var hits: Array = []
		for victim in Magic.caught(kind, center, positions, size):
			if take_shield(victim):
				continue
			if net.gate.try_score(victim, at):
				net.scores[caster] = net.scores.get(caster, 0) + 1
			hits.append([victim, Magic.push(kind, center, positions[victim], Magic.POWER_KNOCK if size > 1.0 else 1.0)])
		for id in net.ready_peers:
			_rpc_burst.rpc_id(id, kind, caster, center, hits, net.scores.get(caster, 0), size)
		apply_burst(kind, caster, center, hits, net.scores.get(caster, 0), size)

@rpc("authority", "reliable")
func _rpc_burst(kind: int, caster: int, center: Vector3, hits: Array, score: int, size := 1.0) -> void:
	apply_burst(kind, caster, center, hits, score, size)

func apply_burst(kind: int, caster: int, center: Vector3, hits: Array, score: int, size := 1.0) -> void:
	net.scores[caster] = score
	net.game.spellbook.show_burst(kind, center, size)
	for hit in hits:
		var victim: int = hit[0]
		var target := net.game.player_of(victim)
		if target != null:
			target.pop(hit[1], Magic.COLORS[kind])
		if victim == multiplayer.get_unique_id():
			net.game.on_local_hit(Magic.COLORS[kind], center)
			net.game.camera.shake(0.4)
		elif caster == multiplayer.get_unique_id():
			net.game.on_local_score()

