class_name Magic
extends RefCounted
## Magic (a free mode): a staff instead of guns. Click: a lightning bolt (the STAFF weapon, hitscan).
## G: a fireball that flies straight and bursts where it lands. F: a blast that gathers where you aim and
## goes off a moment later (walk or dash out of the ring). Q: the stone wall, C: the dash, as everywhere.
## Every player a spell catches is a point for the caster and is thrown about. Pure rules; the host applies them.

const NONE := 0
const FIREBALL := 1
const BLAST := 2
const NAMES: Array[String] = ["", "Fireball", "Blast"]
const SPEED := [0.0, 32.0, 0.0] # fireball: metres a second
const REACH := [0.0, 70.0, 40.0]
const RADIUS := [0.0, 3.5, 6.0]
const DELAY := [0.0, 0.0, 1.2] # blast: seconds the ring shows before it goes (fireball: its flight)
const WAIT := [0.0, 1.5, 6.0] # seconds before the same spell again
const KNOCK := [0.0, 9.0, 15.0] # out along the ground
const LIFT := [0.0, 4.0, 9.0] # and up
const BOLT_COLOR := Color(0.75, 0.85, 1.0)
# Runes on the pack spots: walk over one to take it.
const HASTE := 1 # spells come back much faster for a while
const POWER := 2 # the next fireball or blast is bigger and throws harder
const SHIELD := 3 # the next spell or bolt that would score on you does nothing
const RUNE_NAMES: Array[String] = ["", "Haste", "Power", "Shield"]
const RUNE_COLORS := [Color.WHITE, Color(0.3, 1.0, 0.5), Color(1.0, 0.3, 0.2), Color(0.35, 0.6, 1.0)]
const HASTE_TIME := 10.0
const HASTE_WAIT := 0.35 # of the normal wait
const POWER_SIZE := 1.6
const POWER_KNOCK := 1.4
const RUNE_REACH := 1.6
const RUNE_BACK := 15.0 # seconds before a taken rune comes back (as a random kind)
const COLORS := [Color.WHITE, Color(1.0, 0.45, 0.1), Color(0.85, 0.2, 1.0)]

# Where a spell cast from `eye` along `dir` lands (`hit`: the first thing a ray along dir hits, or {}),
# and how long until it goes off. [point, seconds]
static func landing(kind: int, eye: Vector3, dir: Vector3, hit: Dictionary) -> Array:
	var reach: float = REACH[kind]
	var point: Vector3 = hit.position if not hit.is_empty() else eye + dir.normalized() * reach
	if eye.distance_to(point) > reach:
		point = eye + (point - eye).normalized() * reach
	var delay: float = DELAY[kind]
	if kind == FIREBALL:
		delay = eye.distance_to(point) / SPEED[kind]
	return [point, delay]

# Who a burst at `center` catches: id -> position of the players on foot.
static func caught(kind: int, center: Vector3, positions: Dictionary, size := 1.0) -> Array:
	var out: Array = []
	for id in positions:
		var p: Vector3 = positions[id]
		if Vector2(p.x - center.x, p.z - center.z).length() <= RADIUS[kind] * size and p.y > center.y - 2.5 and p.y < center.y + RADIUS[kind] * size:
			out.append(id)
	out.sort()
	return out

# The throw for someone caught at `at`: away from the centre (any way if right on it) and up.
static func push(kind: int, center: Vector3, at: Vector3, power := 1.0) -> Vector3:
	var away := Vector2(at.x - center.x, at.z - center.z)
	if away.length() < 0.1:
		away = Vector2(1, 0)
	away = away.normalized() * KNOCK[kind] * power
	return Vector3(away.x, LIFT[kind] * power, away.y)

# The wait before casting `kind` again, sped up by haste.
static func wait_of(kind: int, hasted: bool) -> float:
	return WAIT[kind] * (HASTE_WAIT if hasted else 1.0)
