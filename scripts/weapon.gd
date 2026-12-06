class_name Weapon
extends RefCounted
## Weapon table. Pure data and a spread helper; the host applies it.

const PISTOL := 0
const RAPID := 1
const SCATTER := 2
# spread / move_spread are cone sizes (tan of the angle); damage is per pellet.
const TABLE: Array[Dictionary] = [
	{"name": "Pistol", "cooldown": 0.25, "mag": 8, "refill": 0.5, "damage": 34, "pellets": 1, "spread": 0.004, "move_spread": 0.05, "price": 0},
	{"name": "Rapid", "cooldown": 0.09, "mag": 20, "refill": 0.25, "damage": 14, "pellets": 1, "spread": 0.015, "move_spread": 0.09, "price": 1500},
	{"name": "Scatter", "cooldown": 0.7, "mag": 4, "refill": 1.0, "damage": 18, "pellets": 5, "spread": 0.07, "move_spread": 0.03, "price": 1800},
]

static func valid(id: int) -> bool:
	return id >= 0 and id < TABLE.size()

static func get_def(id: int) -> Dictionary:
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
