class_name Bot
extends RefCounted
## A computer player, run by the host (Strike, zombies and every free mode). It walks grid paths, plants/defends, and shoots what it can see.

const NAMES: Array[String] = ["Ada", "Blaise", "Curie", "Dewey", "Euler", "Fermi", "Gauss", "Hopper", "Ito", "Joule"]
const SIGHT := 50.0
const REACTION := 0.45 # seconds before shooting someone just seen
const AIM_ERROR := 0.035
const AIM_FALLOFF := 25.0 # the aim error doubles every this many metres
const THROW_MIN := 10.0
const THROW_MAX := 21.0 # a throw reaches about 22 m on flat ground
const HIDE_TIME := 1.8 # look away from its own flash
const THINK_EVERY := 0.2
const WAYPOINT_REACH := 1.6
const STAIR_REACH := 0.45 # scripted stair points are tight: a switchback has no room to cut corners
const DUEL_RANGE := 20.0 # magic: walks closer than this before standing to fight
const SPELL_MIN := 8.0 # magic: no fireball or blast at anyone closer (it would catch the bot too)
const FLEE_FROM := 30.0 # tag: runs once "it" is this close
const PERCH_SHARE := 2 # about one defender in this many holds a window upstairs

static var _perches: Dictionary = {} # Interior plan id -> Interior.perches
static var _floors: Dictionary = {} # "plan id:level" -> BotNav of that upper floor

static func floor_nav(p: Dictionary, level: int) -> BotNav:
	var key := "%d:%d" % [p.id, level]
	if not _floors.has(key):
		var nav := BotNav.new()
		nav.build_floor(p, level)
		_floors[key] = nav
	return _floors[key]

var id := 0
var net: NetSession
var body: Player
var rng := RandomNumberGenerator.new()
var path: Array[Vector2] = []
var goal := Vector2.INF
var target := 0 # enemy being shot at
var reaction := 0.0
var blind_left := 0.0
var think_left := 0.0
var fire_left := 0.0
var stuck_check := 1.0
var stuck_from := Vector3.ZERO
var dodge_left := 0.0
var dodge_dir := Vector2.ZERO
var plan_site := 0 # the site this bot goes to this round
var bought_round := -1
var hold_offset := Vector2.ZERO
var hide_left := 0.0
var hide_dir := Vector2.ZERO
var route: Array[Vector3] = [] # stair points still to walk through
var route_to := Vector2i(-1, -1) # (building index, level) the route leads to
var lure := Vector3.INF # a decoy this bot turned to look at
var lure_left := 0.0
var perch: Array = [] # [position, outward direction (x, z)] of the window this defender holds, or []
var picked_gun := false # free modes: a random gun once
var flee_to := Vector3.INF # tag: where this bot runs from "it"
var flee_left := 0.0

func _init(bot_id: int, session: NetSession, player: Player) -> void:
	id = bot_id
	net = session
	body = player
	rng.seed = bot_id
	hold_offset = Vector2(rng.randf_range(-5, 5), rng.randf_range(-5, 5))

func teleport(spot: Vector3) -> void:
	body.global_position = spot
	body.velocity = Vector3.ZERO
	path.clear()
	goal = Vector2.INF
	target = 0
	blind_left = 0.0
	hide_left = 0.0
	lure_left = 0.0
	route.clear()
	route_to = Vector2i(-1, -1)
	net.history.erase(id)

# A decoy went off: an enemy's, close enough, and nobody to shoot: stop and look that way.
func hear(at: Vector3, thrower: int) -> void:
	var s := net.strike
	if not s.is_alive(id) or s.teams.get(thrower, -1) == s.teams.get(id, -2) or target != 0:
		return
	if body.global_position.distance_to(at) <= Throwable.DECOY_HEAR:
		lure = at
		lure_left = Throwable.DECOY_LOOK

func flash(at: Vector3) -> void:
	var eye := body.global_position + Vector3.UP * 1.4
	var look := Vector3(-sin(body.view_yaw), 0.0, -cos(body.view_yaw))
	var t := Throwable.blind_time(eye, look, at, _can_see_point(eye, at, null))
	blind_left = maxf(blind_left, t)

# One host physics step.
func update(delta: float) -> void:
	var s := net.strike
	net.states[id] = [id, body.global_position, body.view_yaw, -1, 0.0]
	if not net.strike_mode:
		_free(delta)
		return
	if not s.is_alive(id) or s.phase == Strike.OVER:
		net.using[id] = false
		return
	if s.phase == Strike.WARMUP:
		net.using[id] = false
		if bought_round != s.round_no and is_zombie():
			bought_round = s.round_no
			perch = []
		if bought_round != s.round_no:
			bought_round = s.round_no
			_shop()
			plan_site = (s.round_no * 7 + (1 if s.teams.get(id, 0) == s.attacker_team() else int(id % 2))) % maxi(net.game.sites.size(), 1)
			_pick_perch()
		body.step(Vector2.ZERO, false, delta)
		return
	blind_left = maxf(blind_left - delta, 0.0)
	fire_left = maxf(fire_left - delta, 0.0)
	if is_zombie():
		_zombie(delta)
		return
	if hide_left > 0.0:
		hide_left -= delta
		net.using[id] = false
		_face(hide_dir)
		body.step(Vector2.ZERO, false, delta)
		return
	think_left -= delta
	if think_left <= 0.0:
		think_left = THINK_EVERY
		var seen := _find_target()
		if seen != target:
			target = seen
			reaction = REACTION
	if target != 0:
		reaction -= delta
		var enemy := net.game.player_of(target)
		if enemy == null or not s.is_alive(target):
			target = 0
		else:
			_fight(enemy, delta)
			return
	if lure_left > 0.0:
		lure_left -= delta
		_face(Vector2(lure.x - body.global_position.x, lure.z - body.global_position.z))
		body.step(Vector2.ZERO, false, delta)
		return
	_go(delta)

# Some defenders hold a window upstairs that sees their site.
func _pick_perch() -> void:
	perch = []
	var s := net.strike
	if s.teams.get(id, -1) != s.defender_team() or net.game.sites.is_empty() or (id + s.round_no) % PERCH_SHARE != 0:
		return
	var site: Vector3 = net.game.sites[plan_site % net.game.sites.size()]
	var space := body.get_world_3d().direct_space_state
	var best_d := SIGHT - 5.0
	for p in net.game.world.interiors:
		if not _perches.has(p.id):
			_perches[p.id] = Interior.perches(p)
		for spot in _perches[p.id]:
			var at: Vector3 = spot[0]
			var to_site := Vector2(site.x - at.x, site.z - at.z)
			var d := to_site.length()
			if d >= best_d or to_site.normalized().dot(spot[1]) < 0.4:
				continue
			var level: int = p.levels.find(at.y)
			if floor_nav(p, level).path(Interior.stair_exit(p), Vector2(at.x, at.z)).is_empty():
				continue
			# It must see at least part of the site: its centre and eight points round its edge.
			var seen := 0
			for k in 9:
				var pt: Vector3 = site + (Vector3.ZERO if k == 0 else Vector3(cos(k * PI / 4.0), 0.0, sin(k * PI / 4.0)) * Strike.SITE_RADIUS)
				pt.y = World.height(pt.x, pt.z) + 1.0
				var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.4, pt)
				query.exclude = [body.get_rid()]
				if space.intersect_ray(query).is_empty():
					seen += 1
			if seen >= 2:
				best_d = d
				perch = spot

# Magic (free mode): everyone is an enemy. Out of blast rings first, then bolts at the nearest seen
# player, fireballs and blasts at those far enough away; nobody seen: walk to the nearest one.
# Free modes (paintball, hill, tag, gun game, magic): everyone is fair game.
func _free(delta: float) -> void:
	net.using[id] = false
	if net.round.phase != Round.RUNNING:
		body.step(Vector2.ZERO, false, delta)
		return
	var p := net.party
	if not picked_gun and (p.mode == Party.PAINT or p.mode == Party.HILL or p.mode == Party.TAG):
		picked_gun = true
		net.host_buy(id, rng.randi_range(Weapon.PISTOL, Weapon.SNIPER))
	fire_left = maxf(fire_left - delta, 0.0)
	if p.mode == Party.MAGIC and _dodge_blast(delta):
		return
	# Tag: whoever is not "it" runs; hits do nothing for them.
	var runner := p.mode == Party.TAG and p.it != id and p.it != 0
	if runner:
		target = 0
		_flee(net.game.player_of(p.it), delta)
		return
	think_left -= delta
	if think_left <= 0.0:
		think_left = THINK_EVERY
		var seen := _find_anyone()
		if seen != target:
			target = seen
			reaction = REACTION
	var hill := _hill() if p.mode == Party.HILL else Vector3.INF
	var enemy := net.game.player_of(target) if target != 0 else null
	if enemy == null or not net.names.has(target):
		target = 0
		if hill.is_finite():
			_move(Vector2(hill.x, hill.z), hill.y, delta)
			return
		var rune := _near_rune(25.0) if p.mode == Party.MAGIC else Vector3.INF
		if rune.is_finite():
			_move(Vector2(rune.x, rune.z), rune.y, delta)
			return
		var near := _nearest_other()
		var other := net.game.player_of(near) if near != 0 else null
		if other == null:
			body.step(Vector2.ZERO, false, delta)
			return
		_move(Vector2(other.global_position.x, other.global_position.z), other.global_position.y, delta)
		return
	reaction -= delta
	var eye := _eye()
	var chest := enemy.global_position + Vector3.UP * 1.0
	var to := chest - eye
	var weapon := net.weapon_of(id)
	if hill.is_finite() and Vector2(body.global_position.x - hill.x, body.global_position.z - hill.z).length() > Party.HILL_RADIUS - 2.0:
		_move(Vector2(hill.x, hill.z), hill.y, delta) # the ring first, shooting on the way
	elif to.length() > duel_range(weapon):
		_move(Vector2(enemy.global_position.x, enemy.global_position.z), enemy.global_position.y, delta)
	else:
		if dodge_left <= 0.0:
			dodge_left = rng.randf_range(0.5, 1.2)
			dodge_dir = Vector2(rng.randf_range(-1, 1), 0.0)
		dodge_left -= delta
		body.step(dodge_dir * 0.6, false, delta)
	_face(Vector2(to.x, to.z))
	if reaction > 0.0 or fire_left > 0.0:
		return
	var now := NetSession.now()
	if p.mode == Party.MAGIC and to.length() > SPELL_MIN:
		# A blast where they stand (they may walk out), else a fireball led a little ahead.
		if rng.randf() < 0.5 and net.magic.host_spell(id, Magic.BLAST, eye, enemy.global_position + Vector3.UP * 0.3 - eye, now):
			fire_left = 0.4
			return
		var lead := enemy.velocity * minf(to.length() / Magic.SPEED[Magic.FIREBALL], 1.0) * 0.6
		var aim := Weapon.bend((chest + Vector3(lead.x, 0.0, lead.z) - eye).normalized(), AIM_ERROR, rng)
		if net.magic.host_spell(id, Magic.FIREBALL, eye, aim, now):
			fire_left = 0.4
			return
	var error := (AIM_ERROR + (0.03 if enemy.velocity.length() > 2.0 else 0.0)) * (1.0 + to.length() / AIM_FALLOFF)
	if net.host_fire(id, eye, Weapon.bend(to.normalized(), error, rng), now, weapon == Weapon.SNIPER):
		fire_left = Weapon.get_def(weapon).cooldown + rng.randf_range(0.1, 0.35)

# How close a bot walks before it stands and shoots, by weapon.
static func duel_range(weapon: int) -> float:
	match weapon:
		Weapon.SCATTER:
			return 9.0
		Weapon.RAPID:
			return 16.0
		Weapon.SNIPER:
			return 40.0
	return DUEL_RANGE

# Magic: inside someone else's blast ring, dash out. True while dashing.
func _dodge_blast(delta: float) -> bool:
	var here := Vector2(body.global_position.x, body.global_position.z)
	for spell in net.magic.spells:
		var c: Vector3 = spell[1]
		if spell[0] == Magic.BLAST and spell[2] != id and here.distance_to(Vector2(c.x, c.z)) < Magic.RADIUS[Magic.BLAST] + 1.0:
			var away := (here - Vector2(c.x, c.z)).normalized() if here.distance_to(Vector2(c.x, c.z)) > 0.1 else Vector2(1, 0)
			_face(away)
			body.step(Vector2(0, -1), true, delta, false, true, false, Player.DASH)
			return true
	return false

# King of the hill: the ring this round.
func _hill() -> Vector3:
	var spots := net.game.hill_spots()
	return spots[net.party.hill_index % spots.size()] if not spots.is_empty() else Vector3.INF

# Tag: run from "it" to whichever start spot is furthest from them; idle when "it" is far.
func _flee(chaser: Player, delta: float) -> void:
	if chaser == null or chaser.global_position.distance_to(body.global_position) > FLEE_FROM:
		flee_to = Vector3.INF
		body.step(Vector2.ZERO, false, delta)
		return
	flee_left -= delta
	if not flee_to.is_finite() or flee_left <= 0.0 or Vector2(body.global_position.x - flee_to.x, body.global_position.z - flee_to.z).length() < 3.0:
		flee_left = 3.0
		flee_to = flee_spot(body.global_position, chaser.global_position, net.game.sites)
	_move(Vector2(flee_to.x, flee_to.z), flee_to.y, delta)

# Pure: of the start spots and `extra`, the one furthest from `chaser` that is not past it (the chaser is
# not between `from` and the spot).
static func flee_spot(from: Vector3, chaser: Vector3, extra: Array) -> Vector3:
	var best := from
	var best_score := -INF
	var spots: Array = extra.duplicate()
	for i in 8:
		spots.append(Game.start_spot(i))
	for spot: Vector3 in spots:
		var away := spot.distance_to(chaser) - spot.distance_to(from) * 0.5
		if (spot - from).normalized().dot((chaser - from).normalized()) > 0.5:
			continue # running into them
		if away > best_score:
			best_score = away
			best = spot
	return best

# The closest rune on offer within `reach` (Vector3.INF if none), unless this bot already holds one.
func _near_rune(reach: float) -> Vector3:
	if net.magic.buffs.has(id):
		return Vector3.INF
	var best := Vector3.INF
	var best_d := reach
	for i in net.magic.runes.size():
		if net.magic.runes[i] == 0 or i >= net.game.pack_spots.size():
			continue
		var d := net.game.pack_spots[i].distance_to(body.global_position)
		if d < best_d:
			best_d = d
			best = net.game.pack_spots[i]
	return best

func _find_anyone() -> int:
	var eye := _eye()
	var best := 0
	var best_d := SIGHT
	for other in net.names:
		if other == id or not net._on_foot(other):
			continue
		var p := net.game.player_of(other)
		if p == null or not p.visible:
			continue
		var chest := p.global_position + Vector3.UP * 1.0
		var d := eye.distance_to(chest)
		if d < best_d and _can_see_point(eye, chest, p):
			best = other
			best_d = d
	return best

func _nearest_other() -> int:
	var best := 0
	var best_d := INF
	for other in net.names:
		var p := net.game.player_of(other) if other != id else null
		if p == null:
			continue
		var d := p.global_position.distance_to(body.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best

func is_zombie() -> bool:
	return net.strike.zombies and net.strike.teams.get(id, -1) == Strike.ZOMBIES

# A zombie: after the nearest survivor (no need to see them), bites up close.
func _zombie(delta: float) -> void:
	net.using[id] = false
	think_left -= delta
	if think_left <= 0.0:
		think_left = THINK_EVERY
		target = _nearest_survivor()
	var prey := net.game.player_of(target) if target != 0 else null
	if prey == null or not net.strike.is_alive(target):
		target = 0
		body.step(Vector2.ZERO, false, delta)
		return
	var to := prey.global_position - body.global_position
	var flat := Vector2(to.x, to.z)
	if flat.length() < NetMelee.MELEE_RANGE - 0.5 and absf(to.y) < 1.4:
		_face(flat)
		net.melee.host_melee(id, Vector3(to.x, 0.0, to.z), NetSession.now())
		body.step(Vector2.ZERO, false, delta)
		return
	var kind := maxi(net.strike.kind_of(id), 0)
	_move(Vector2(prey.global_position.x, prey.global_position.z), prey.global_position.y, delta, Strike.ZOMBIE_PACE[kind])

func _nearest_survivor() -> int:
	var best := 0
	var best_d := INF
	for other in net.strike.teams:
		if net.strike.teams[other] != Strike.SURVIVORS or not net.strike.is_alive(other):
			continue
		var p := net.game.player_of(other)
		if p == null:
			continue
		var d := p.global_position.distance_to(body.global_position)
		if d < best_d:
			best_d = d
			best = other
	return best

func _shop() -> void:
	var money: int = net.strike.money.get(id, 0)
	if money >= Weapon.get_def(Weapon.RAPID).price + 300 and net.strike.weapon.get(id, 0) == Weapon.PISTOL:
		# The best it can afford, with a little variety.
		var wants: Array = [Weapon.SNIPER, Weapon.BURST, Weapon.SCATTER, Weapon.RAPID]
		if rng.randf() < 0.4:
			wants.shuffle()
		for w in wants:
			if money >= Weapon.get_def(w).price + 300 and net.host_buy(id, w):
				break
	# Spare money: a smoke or a flash.
	if net.strike.utility.get(id, Strike.NO_UTILITY) == Strike.NO_UTILITY and rng.randf() < 0.7:
		net.host_buy(id, Strike.BUY_SMOKE if rng.randf() < 0.45 else (Strike.BUY_FLASH if rng.randf() < 0.6 else Strike.BUY_FIRE))

# A direction that lobs a throwable from `from` to land near `to` (flat ground, 45 degrees at most).
static func lob_dir(from: Vector3, to: Vector3) -> Vector3:
	var flat := Vector2(to.x - from.x, to.z - from.z)
	var reach := Throwable.SPEED * Throwable.SPEED / Throwable.GRAVITY
	var angle := 0.5 * asin(clampf(flat.length() / reach, 0.0, 1.0))
	var h := flat.normalized() * cos(angle)
	return Vector3(h.x, sin(angle), h.y).normalized()

# Like lob_dir, but tries shorter throws with the real flight (bounces and all) and keeps the closest landing.
static func best_lob(from: Vector3, to: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID] = []) -> Vector3:
	var best := lob_dir(from, to)
	var best_miss := INF
	for i in 7:
		var aim := from.lerp(to, 1.0 - i * 0.1)
		var dir := lob_dir(from, aim)
		var points := Throwable.flight(from, dir, space, exclude)
		var land: Vector3 = points[points.size() - 1]
		var miss := Vector2(land.x - to.x, land.z - to.z).length()
		if miss < best_miss:
			best_miss = miss
			best = dir
	return best

# Throw what it holds at `at`. After a flash it looks away until it goes off.
func _throw_at(at: Vector3) -> bool:
	var kind: int = net.strike.utility.get(id, Strike.NO_UTILITY)
	if kind == Strike.NO_UTILITY:
		return false
	var eye := _eye()
	var d := Vector2(at.x - eye.x, at.z - eye.z).length()
	if d < THROW_MIN or d > THROW_MAX:
		return false
	if not net.throws.host_throw(id, eye, best_lob(eye, at, body.get_world_3d().direct_space_state, [body.get_rid()])):
		return false
	if kind == Strike.FLASH:
		hide_left = HIDE_TIME
		hide_dir = Vector2(eye.x - at.x, eye.z - at.z)
	return true

func _eye() -> Vector3:
	return body.global_position + Vector3.UP * 1.4

func _can_see_point(eye: Vector3, at: Vector3, who: Node) -> bool:
	if Throwable.smoked(eye, at, net.throws.smokes):
		return false
	var query := PhysicsRayQueryParameters3D.create(eye, at)
	query.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return who != null and hit.collider == who

func _find_target() -> int:
	var s := net.strike
	var eye := _eye()
	var best := 0
	var best_d := SIGHT
	for other in s.teams:
		if s.teams[other] == s.teams.get(id, -1) or not s.is_alive(other):
			continue
		var p := net.game.player_of(other)
		if p == null or not p.visible:
			continue
		var chest := p.global_position + Vector3.UP * 1.0
		var d := eye.distance_to(chest)
		if d < best_d and _can_see_point(eye, chest, p):
			best = other
			best_d = d
	return best

func _fight(enemy: Player, delta: float) -> void:
	net.using[id] = false
	var eye := _eye()
	var chest := enemy.global_position + Vector3.UP * 1.0
	var to := chest - eye
	_face(Vector2(to.x, to.z))
	# Small side steps while shooting.
	if dodge_left <= 0.0:
		dodge_left = rng.randf_range(0.5, 1.2)
		dodge_dir = Vector2(rng.randf_range(-1, 1), 0.0)
	dodge_left -= delta
	body.step(dodge_dir * 0.5, false, delta)
	if reaction > 0.0 and net.strike.utility.get(id, 0) == Strike.SMOKE and net.strike.teams.get(id, -1) == net.strike.defender_team():
		_throw_at(eye + to * 0.5) # defenders smoke off an attacker push
	if reaction > 0.0 or blind_left > 0.0 or fire_left > 0.0:
		return
	var error := (AIM_ERROR + (0.03 if enemy.velocity.length() > 2.0 else 0.0)) * (1.0 + to.length() / AIM_FALLOFF)
	var dir := Weapon.bend(to.normalized(), error, rng)
	var scoped: bool = net.strike.weapon.get(id, 0) == Weapon.SNIPER # bots always scope a sniper
	if net.host_fire(id, eye, dir, NetSession.now(), scoped):
		fire_left = Weapon.get_def(net.strike.weapon.get(id, 0)).cooldown + rng.randf_range(0.05, 0.25)

# Where this bot wants to stand, and whether to hold "use" there.
func _objective() -> Array:
	var s := net.strike
	# Standing in a fire: get out first (straight away from its centre).
	var burning := Throwable.fire_at(body.global_position, net.throws.fires)
	if not burning.is_empty():
		var away := Vector2(body.global_position.x - burning[0].x, body.global_position.z - burning[0].z)
		if away.length() < 0.1:
			away = Vector2(1, 0)
		return [Vector2(burning[0].x, burning[0].z) + away.normalized() * (Throwable.FIRE_RADIUS + 2.0), false]
	var sites: Array[Vector3] = net.game.sites
	var attacking: bool = s.teams.get(id, -1) == s.attacker_team()
	if s.bomb == Strike.PLANTED:
		var bomb := Vector2(s.bomb_pos.x, s.bomb_pos.z)
		if attacking:
			return [bomb + hold_offset, false]
		return [bomb, true]
	var site: Vector3 = sites[plan_site % sites.size()]
	if attacking and s.carrier == 0 and s.phase == Strike.LIVE:
		return [Vector2(s.bomb_pos.x, s.bomb_pos.z), false] # get the dropped bomb
	if attacking:
		return [Vector2(site.x, site.z), s.carrier == id]
	if not perch.is_empty():
		var at: Vector3 = perch[0]
		return [Vector2(at.x, at.z), false, at.y]
	return [Vector2(site.x, site.z) + hold_offset, false]

func _go(delta: float) -> void:
	var objective := _objective()
	var want: Vector2 = objective[0]
	var here := Vector2(body.global_position.x, body.global_position.z)
	var want_y: float = objective[2] if objective.size() > 2 else NAN
	var arrive := Strike.DEFUSE_RANGE - 1.5 if net.strike.bomb == Strike.PLANTED and objective[1] else (Strike.SITE_RADIUS - 2.5 if objective[1] else 2.0)
	if not is_nan(want_y):
		arrive = 0.6
	if here.distance_to(want) <= arrive and (is_nan(want_y) or absf(body.global_position.y - want_y) < 1.0):
		net.using[id] = objective[1]
		if not perch.is_empty() and is_equal_approx(want_y, perch[0].y):
			_face(perch[1])
		body.step(Vector2.ZERO, false, delta)
		return
	net.using[id] = false
	# Attackers near their site: smoke or flash it first.
	if net.strike.carrier != 0 and net.strike.bomb == Strike.NO_BOMB and net.strike.teams.get(id, -1) == net.strike.attacker_team():
		var d := here.distance_to(want)
		if d > THROW_MIN + 1.0 and d < THROW_MAX - 1.0:
			var site_y: float = net.game.sites[plan_site % net.game.sites.size()].y
			if _throw_at(Vector3(want.x, site_y, want.y)):
				return
	_move(want, want_y, delta)

# Walk one step towards `want` (at height want_y; NAN: on the ground), round things and up or down stairs.
func _move(want: Vector2, want_y: float, delta: float, pace := 1.0) -> void:
	var here := Vector2(body.global_position.x, body.global_position.z)
	var next := _next_point(want, want_y)
	var dir := next - here
	if dodge_left > 0.0:
		dodge_left -= delta
		dir = dodge_dir
	_face(dir)
	var jump := false
	stuck_check -= delta
	if stuck_check <= 0.0:
		stuck_check = 1.0
		if body.global_position.distance_to(stuck_from) < 1.0 and not route.is_empty():
			jump = true
			route.clear() # start again from the nearest stair point
		elif body.global_position.distance_to(stuck_from) < 1.0:
			jump = true
			dodge_left = 0.7
			dodge_dir = dir.orthogonal().normalized() * (1.0 if rng.randf() < 0.5 else -1.0)
			path.clear()
		stuck_from = body.global_position
	body.step(Vector2(0, -pace), true, delta, jump)

# Where to walk now on the way to `want` (at height want_y; NAN: on the ground). Upper floors are
# reached only by the stairs: ground paths (2D) are used only on the ground floor or outside.
func _next_point(want: Vector2, want_y: float) -> Vector2:
	var here := Vector2(body.global_position.x, body.global_position.z)
	var plans: Array = net.game.world.interiors
	var me := Interior.locate(plans, body.global_position)
	var to := [-1, 0, false]
	if not is_nan(want_y):
		to = Interior.locate(plans, Vector3(want.x, want_y, want.y))
	var building: int = me[0]
	var level: int = me[1]
	var need := 0 # the floor to be on in this building
	if building != -1 and to[0] == building:
		need = to[1]
	var upstairs: bool = building != -1 and (level > 0 or me[2])
	if upstairs and (level != need or me[2]):
		var exit := Interior.stair_exit(plans[building])
		if not me[2] and route.is_empty() and here.distance_to(exit) > 0.6:
			return _floor_next(plans[building], level, exit) # round the furniture to the stairs first
		return _follow_stairs(building, need)
	if upstairs:
		route.clear()
		return _floor_next(plans[building], level, want if to[0] == building else Interior.stair_exit(plans[building]))
	if to[0] != -1 and to[1] > 0:
		# On the ground: first to the foot of the stairs of the target's building.
		var p: Dictionary = plans[to[0]]
		var foot := Interior.stair_foot(p)
		var climbing := not route.is_empty() and route_to == Vector2i(to[0], to[1])
		if building == to[0] and (climbing or here.distance_to(foot) < STAIR_REACH):
			return _follow_stairs(building, to[1])
		var approach: Vector2 = net.bot_nav().approaches.get(p.id, foot)
		if building == to[0] and (here.distance_to(approach) < WAYPOINT_REACH or net.bot_nav().clear_line(here, foot) and here.distance_to(foot) < 5.0):
			return foot
		return _ground_next(approach)
	route.clear()
	return _ground_next(want)

# On an upper floor: round the furniture and the stairwell.
func _floor_next(p: Dictionary, level: int, want: Vector2) -> Vector2:
	var here := Vector2(body.global_position.x, body.global_position.z)
	if goal.distance_to(want) > 1.0 or (path.is_empty() and here.distance_to(want) > 1.5):
		goal = want
		path = floor_nav(p, level).path(here, want)
		if path.is_empty():
			path.append(want)
	while not path.is_empty() and here.distance_to(path[0]) < 0.6:
		path.pop_front()
	return path[0] if not path.is_empty() else want # the last step (by a wall the grid closes) straight there

func _ground_next(want: Vector2) -> Vector2:
	var here := Vector2(body.global_position.x, body.global_position.z)
	if path.is_empty() or goal.distance_to(want) > 4.0:
		goal = want
		path = net.bot_nav().path(here, want)
		if path.is_empty():
			path.append(want)
	while not path.is_empty() and here.distance_to(path[0]) < WAYPOINT_REACH:
		path.pop_front()
	return path[0] if not path.is_empty() else want

# The scripted way up or down to `level` of building `index`, from the nearest stair point.
func _follow_stairs(index: int, level: int) -> Vector2:
	var at := body.global_position
	if route.is_empty() or route_to != Vector2i(index, level):
		var p: Dictionary = net.game.world.interiors[index]
		var from := 0
		for k in p.levels.size():
			if at.y >= p.levels[k] - 1.0:
				from = k
		var down: bool = level < from or (level == from and at.y > p.levels[from] + 0.4)
		var full := Interior.stair_route(p, p.levels.size() - 1, level) if down else Interior.stair_route(p, 0, level)
		var nearest := 0
		for k in full.size():
			var d: float = Vector2(full[k].x - at.x, full[k].z - at.z).length() + absf(full[k].y - at.y) * 3.0
			var best: float = Vector2(full[nearest].x - at.x, full[nearest].z - at.z).length() + absf(full[nearest].y - at.y) * 3.0
			if d < best:
				nearest = k
		route = full.slice(nearest)
		route_to = Vector2i(index, level)
		path.clear()
	while not route.is_empty() and Vector2(route[0].x - at.x, route[0].z - at.z).length() < STAIR_REACH and absf(route[0].y - at.y) < 1.2:
		route.pop_front()
	if route.is_empty():
		return Vector2(at.x, at.z)
	return Vector2(route[0].x, route[0].z)

# Turn to walk/look along a flat direction.
func _face(dir: Vector2) -> void:
	if dir.length() > 0.01:
		body.view_yaw = atan2(-dir.x, -dir.y)
		body.rotation.y = body.view_yaw
