class_name Bot
extends RefCounted
## A computer player in Strike, run by the host. It walks grid paths, plants/defends, and shoots what it can see.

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
	net.history.erase(id)

func flash(at: Vector3) -> void:
	var eye := body.global_position + Vector3.UP * 1.4
	var look := Vector3(-sin(body.view_yaw), 0.0, -cos(body.view_yaw))
	var t := Throwable.blind_time(eye, look, at, _can_see_point(eye, at, null))
	blind_left = maxf(blind_left, t)

# One host physics step.
func update(delta: float) -> void:
	var s := net.strike
	net.states[id] = [id, body.global_position, body.view_yaw, -1, 0.0]
	if not s.is_alive(id) or s.phase == Strike.OVER:
		net.using[id] = false
		return
	if s.phase == Strike.WARMUP:
		net.using[id] = false
		if bought_round != s.round_no:
			bought_round = s.round_no
			_shop()
			plan_site = (s.round_no * 7 + (1 if s.teams.get(id, 0) == s.attacker_team() else int(id % 2))) % maxi(net.game.sites.size(), 1)
		body.step(Vector2.ZERO, false, delta)
		return
	blind_left = maxf(blind_left - delta, 0.0)
	fire_left = maxf(fire_left - delta, 0.0)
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
	_go(delta)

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
	if not net.host_throw(id, eye, best_lob(eye, at, body.get_world_3d().direct_space_state, [body.get_rid()])):
		return false
	if kind == Strike.FLASH:
		hide_left = HIDE_TIME
		hide_dir = Vector2(eye.x - at.x, eye.z - at.z)
	return true

func _eye() -> Vector3:
	return body.global_position + Vector3.UP * 1.4

func _can_see_point(eye: Vector3, at: Vector3, who: Node) -> bool:
	if Throwable.smoked(eye, at, net.smokes):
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
	var burning := Throwable.fire_at(body.global_position, net.fires)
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
	return [Vector2(site.x, site.z) + hold_offset, false]

func _go(delta: float) -> void:
	var objective := _objective()
	var want: Vector2 = objective[0]
	var here := Vector2(body.global_position.x, body.global_position.z)
	var arrive := Strike.DEFUSE_RANGE - 1.5 if net.strike.bomb == Strike.PLANTED and objective[1] else (Strike.SITE_RADIUS - 2.5 if objective[1] else 2.0)
	if here.distance_to(want) <= arrive:
		net.using[id] = objective[1]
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
	if path.is_empty() or goal.distance_to(want) > 4.0:
		goal = want
		path = net.bot_nav().path(here, want)
		if path.is_empty():
			path.append(want)
	while not path.is_empty() and here.distance_to(path[0]) < WAYPOINT_REACH:
		path.pop_front()
	var next: Vector2 = path[0] if not path.is_empty() else want
	var dir := next - here
	if dodge_left > 0.0:
		dodge_left -= delta
		dir = dodge_dir
	_face(dir)
	var jump := false
	stuck_check -= delta
	if stuck_check <= 0.0:
		stuck_check = 1.0
		if body.global_position.distance_to(stuck_from) < 1.0:
			jump = true
			dodge_left = 0.7
			dodge_dir = dir.orthogonal().normalized() * (1.0 if rng.randf() < 0.5 else -1.0)
			path.clear()
		stuck_from = body.global_position
	body.step(Vector2(0, -1), true, delta, jump)

# Turn to walk/look along a flat direction.
func _face(dir: Vector2) -> void:
	if dir.length() > 0.01:
		body.view_yaw = atan2(-dir.x, -dir.y)
		body.rotation.y = body.view_yaw
