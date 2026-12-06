class_name Bot
extends RefCounted
## A computer player in Strike, run by the host. It walks grid paths, plants/defends, and shoots what it can see.

const NAMES: Array[String] = ["Ada", "Blaise", "Curie", "Dewey", "Euler", "Fermi", "Gauss", "Hopper", "Ito", "Joule"]
const SIGHT := 50.0
const REACTION := 0.45 # seconds before shooting someone just seen
const AIM_ERROR := 0.035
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
		net.host_buy(id, Weapon.SCATTER if rng.randf() < 0.3 and money >= Weapon.get_def(Weapon.SCATTER).price else Weapon.RAPID)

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
	if reaction > 0.0 or blind_left > 0.0 or fire_left > 0.0:
		return
	var dir := Weapon.bend(to.normalized(), AIM_ERROR + (0.03 if enemy.velocity.length() > 2.0 else 0.0), rng)
	if net.host_fire(id, eye, dir):
		fire_left = Weapon.get_def(net.strike.weapon.get(id, 0)).cooldown + rng.randf_range(0.05, 0.25)

# Where this bot wants to stand, and whether to hold "use" there.
func _objective() -> Array:
	var s := net.strike
	var sites: Array[Vector3] = net.game.sites
	var attacking: bool = s.teams.get(id, -1) == s.attacker_team()
	if s.bomb == Strike.PLANTED:
		var bomb := Vector2(s.bomb_pos.x, s.bomb_pos.z)
		if attacking:
			return [bomb + hold_offset, false]
		return [bomb, true]
	var site: Vector3 = sites[plan_site % sites.size()]
	if attacking:
		return [Vector2(site.x, site.z), true]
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
