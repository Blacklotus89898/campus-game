class_name Weapon
extends RefCounted
## Weapon table. Pure data and a spread helper; the host applies it.

const PISTOL := 0
const RAPID := 1
const SCATTER := 2
const BURST := 3
const SNIPER := 4
const STAFF := 9 # Magic mode only: not in TABLE, so never bought
const STAFF_DEF := {"name": "Staff", "cooldown": 0.55, "mag": 3, "refill": 1.1, "damage": 34, "pellets": 1, "spread": 0.002, "move_spread": 0.01, "price": 0}
# spread / move_spread are cone sizes (tan of the angle); damage is per pellet.
# Optional: burst (shots per trigger pull) + burst_gap (s between bursts); aim_spread (spread while aiming,
# instead of half); zoom (degrees of field of view taken off while aiming).
const TABLE: Array[Dictionary] = [
	{"name": "Pistol", "cooldown": 0.25, "mag": 8, "refill": 0.5, "damage": 34, "pellets": 1, "spread": 0.004, "move_spread": 0.05, "price": 0},
	{"name": "Rapid", "cooldown": 0.09, "mag": 20, "refill": 0.25, "damage": 14, "pellets": 1, "spread": 0.015, "move_spread": 0.09, "price": 1500},
	{"name": "Scatter", "cooldown": 0.7, "mag": 4, "refill": 1.0, "damage": 18, "pellets": 5, "spread": 0.07, "move_spread": 0.03, "price": 1800},
	{"name": "Burst", "cooldown": 0.07, "mag": 15, "refill": 0.3, "damage": 22, "pellets": 1, "spread": 0.008, "move_spread": 0.06, "price": 2100, "burst": 3, "burst_gap": 0.4},
	{"name": "Sniper", "cooldown": 1.3, "mag": 3, "refill": 1.6, "damage": 95, "pellets": 1, "spread": 0.06, "move_spread": 0.12, "price": 2700, "aim_spread": 0.0008, "zoom": 45.0},
]

# The cone a shot is bent in: moving adds, aiming tightens (snipers are only accurate scoped).
static func spread_of(id: int, moving: bool, aiming: bool, crouching := false) -> float:
	var d := get_def(id)
	var move: float = d.move_spread if moving else 0.0
	var cone: float = d.spread + move
	if aiming:
		cone = float(d.get("aim_spread", d.spread * Paint.AIM_SPREAD)) + move * Paint.AIM_SPREAD
	return cone * (Paint.CROUCH_SPREAD if crouching else 1.0)

static func aim_zoom(id: int) -> float:
	return float(get_def(id).get("zoom", 18.0))

static func valid(id: int) -> bool:
	return id >= 0 and id < TABLE.size()

static func get_def(id: int) -> Dictionary:
	if id == STAFF:
		return STAFF_DEF
	return TABLE[id if valid(id) else PISTOL]

# `dir` bent by a random amount inside a cone of size `spread`.
static func bend(dir: Vector3, spread: float, rng: RandomNumberGenerator) -> Vector3:
	var d := dir.normalized()
	if spread <= 0.0:
		return d
	var side := d.cross(Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT).normalized()
	var up := side.cross(d)
	var angle := rng.randf() * TAU
	var radius := sqrt(rng.randf()) * spread
	return (d + (side * cos(angle) + up * sin(angle)) * radius).normalized()
