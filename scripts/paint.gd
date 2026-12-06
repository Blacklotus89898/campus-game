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
const MAX_ORIGIN_DISTANCE := 15.0
const MAX_SPLATS := 200

class Hopper extends RefCounted:
	var _shots := float(Paint.HOPPER_SIZE)
	var _at := 0.0
	var _last_fire := -INF

	func shots(now: float) -> int:
		return int(minf(_shots + maxf(now - _at, 0.0) / Paint.REFILL, Paint.HOPPER_SIZE))

	func try_fire(now: float) -> bool:
		if now - _last_fire < Paint.COOLDOWN or shots(now) < 1:
			return false
		_shots = minf(_shots + maxf(now - _at, 0.0) / Paint.REFILL, Paint.HOPPER_SIZE) - 1.0
		_at = now
		_last_fire = now
		return true

class ScoreGate extends RefCounted:
	var _last: Dictionary = {} # victim id -> time of the last point

	func try_score(victim: int, now: float) -> bool:
		if _last.has(victim) and now - _last[victim] < Paint.SCORE_GAP:
			return false
		_last[victim] = now
		return true
