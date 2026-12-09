class_name Paint
extends RefCounted
## Paintball rules, pure functions of time (seconds) so the host can decide and tests can drive them.

const COOLDOWN := 0.25
const HOPPER_SIZE := 8
const REFILL := 0.5 # seconds per shot back
const SLOW_TIME := 3.0
const SLOW_FACTOR := 0.4
const SCORE_GAP := 3.0
const RANGE := 80.0
const MAX_ORIGIN_DISTANCE := 45.0 # the camera can be 40 m behind the player
const WALLS_PER_ROUND := 3
const WALL_SIZE := Vector3(4.0, 2.5, 0.4)
const WALL_REACH := 8.0
const MAX_WALLS := 24
const HEAD_MULT := 2.0 # a hit on the head does this times the damage
const CROUCH_SPREAD := 0.7 # crouching tightens the shot cone
const AIM_SPREAD := 0.5 # aiming (right mouse) halves the spread
const LAG_COMP := 0.1 # s: the host tests a shot against where targets were this long ago
const HISTORY_TIME := 1.0
const WALL_SPAWN_GAP := 4.0
const WALL_PLAYER_GAP := 1.8
const WALL_BUILDING_GAP := 1.0
const MAX_SPLATS := 200 # bullet holes kept
const TRACER_COLOR := Color(1.0, 0.9, 0.5)
const HOLE_COLOR := Color(0.08, 0.08, 0.08)
const HIT_COLOR := Color(0.6, 0.1, 0.1) # tint on a player who was hit
const RAM_SPEED := 6.0 # m/s; at or above this a car hit scores
const NUDGE_MIN := 1.0 # m/s; below this a car does nothing
const RAM_STUN := 2.0
const RAM_KNOCK := 7.0 # m/s at the start, fades fast: about 4 m
const NUDGE_KNOCK := 2.5
const HILL_KNOCK := 10.0 # king of the hill: a hit shoves the victim away from the shooter (v*v/12: about 8 m, out of the ring)
const HILL_LIFT := 3.0
const NUDGE_GAP := 0.5

# Is a walker at `point` touching a car at `car_pos` facing `yaw`? The car is a 2 x 4 m box, the walker a 0.4 m circle.
# King of the hill: the push a hit gives, away from the shooter.
static func hill_push(shooter: Vector3, victim: Vector3) -> Vector3:
	var away := Vector2(victim.x - shooter.x, victim.z - shooter.z)
	away = away.normalized() if away.length() > 0.1 else Vector2(1, 0)
	return Vector3(away.x * HILL_KNOCK, HILL_LIFT, away.y * HILL_KNOCK)

static func car_hits(car_pos: Vector3, yaw: float, point: Vector3) -> bool:
	var local := (point - car_pos).rotated(Vector3.UP, -yaw)
	return absf(local.x) <= 1.0 + 0.4 and absf(local.z) <= 2.0 + 0.4 and absf(local.y) < 1.5

class Hopper extends RefCounted:
	var weapon := 0
	var cooldown := Paint.COOLDOWN
	var size := Paint.HOPPER_SIZE
	var refill := Paint.REFILL
	var _shots := float(Paint.HOPPER_SIZE)
	var _at := 0.0
	var _last_fire := -INF
	var burst := 0 # shots per burst (0: none)
	var burst_gap := 0.0
	var _in_burst := 0

	func _init(weapon_id := 0) -> void:
		var def := Weapon.get_def(weapon_id)
		weapon = weapon_id
		cooldown = def.cooldown
		size = def.mag
		refill = def.refill
		burst = int(def.get("burst", 0))
		burst_gap = float(def.get("burst_gap", 0.0))
		_shots = float(size)

	func shots(now: float) -> int:
		return int(minf(_shots + maxf(now - _at, 0.0) / refill, size))

	func try_fire(now: float) -> bool:
		if now - _last_fire < cooldown or shots(now) < 1:
			return false
		if burst > 0:
			if now - _last_fire >= burst_gap:
				_in_burst = 0
			elif _in_burst >= burst:
				return false # wait out the gap between bursts
			_in_burst += 1
		_shots = minf(_shots + maxf(now - _at, 0.0) / refill, size) - 1.0
		_at = now
		_last_fire = now
		return true

class ScoreGate extends RefCounted:
	var gap := Paint.SCORE_GAP
	var _last: Dictionary = {} # victim id -> time of the last point

	func try_score(victim: int, now: float) -> bool:
		if _last.has(victim) and now - _last[victim] < gap:
			return false
		_last[victim] = now
		return true
