class_name Party
extends RefCounted
## Rules for the free (non-Strike) modes. Paintball: a hit scores. King of the hill: whoever stands nearest
## the middle of the ring scores (half rate while others are in it too); a hit shoves. Tag: whoever is "it" passes it on with a hit; everyone else scores
## a point a second. Gun game: every hit is a point, and points move you down a ladder of weapons;
## the first to score with the last one wins the round. Pure rules: the host feeds in positions and hits, then syncs the result.

const PAINT := 0
const HILL := 1
const TAG := 2
const GUNS := 3
const MAGIC := 4
const NAMES: Array[String] = ["Paintball", "King of the hill", "Tag", "Gun game", "Magic"]
const LADDER: Array[int] = [Weapon.RAPID, Weapon.SCATTER, Weapon.BURST, Weapon.SNIPER, Weapon.PISTOL]
const HITS_PER_GUN := 2
const GUN_WIN := 10 # LADDER.size() * HITS_PER_GUN
const HILL_RADIUS := 8.0
const CONTESTED_RATE := 0.5 # the king's points per second while others stand in the ring too
const HILL_MOVE := 60.0 # seconds before the hill moves to the next spot
const TAG_IMMUNE := 3.0 # the new "it" cannot tag straight back

var mode := PAINT
var hill_index := 0
var hill_left := HILL_MOVE
var it := 0
var it_from := 0 # who passed it last: immune to the new "it" for a moment
var immune_left := 0.0
var points: Dictionary = {} # id -> part of a point not yet scored

static func parse(text: String) -> int:
	match text.to_lower():
		"hill", "koth", "king":
			return HILL
		"tag":
			return TAG
		"gun", "guns", "gungame", "gun game":
			return GUNS
		"magic", "staff", "spells":
			return MAGIC
	return PAINT

# Gun game: the weapon for this many points.
static func gun_for(score: int) -> int:
	return LADDER[clampi(score / HITS_PER_GUN, 0, LADDER.size() - 1)]

# The one player in the ring, or 0 if it is empty or contested.
static func holder(center: Vector3, positions: Dictionary) -> int:
	var k := king(center, positions)
	return k[0] if k[1] == 1 else 0

# The player in the ring closest to the centre and how many are in it: [id or 0, count].
# The king scores at full rate alone, CONTESTED_RATE with company: shove them off the middle.
static func king(center: Vector3, positions: Dictionary) -> Array:
	var best := 0
	var best_d := INF
	var count := 0
	for id in positions:
		var p: Vector3 = positions[id]
		var d := Vector2(p.x - center.x, p.z - center.z).length()
		if d <= HILL_RADIUS and absf(p.y - center.y) < 6.0:
			count += 1
			if d < best_d:
				best_d = d
				best = id
	return [best, count]

# A new round: a fresh "it" (picked from `ids`) and the next hill.
func new_round(ids: Array, round_no: int, spots: int) -> void:
	points.clear()
	immune_left = 0.0
	it_from = 0
	hill_left = HILL_MOVE
	if spots > 0:
		hill_index = round_no % spots
	it = 0
	if mode == TAG and not ids.is_empty():
		var sorted := ids.duplicate()
		sorted.sort()
		it = sorted[round_no % sorted.size()]

# Host step while the round runs. `positions`: id -> position of everyone on foot.
# Returns the ids that just earned a whole point (one entry per point).
func tick(delta: float, positions: Dictionary, hill_center: Vector3, spots: int) -> Array:
	var earned := []
	immune_left = maxf(immune_left - delta, 0.0)
	match mode:
		HILL:
			hill_left -= delta
			if hill_left <= 0.0 and spots > 0:
				hill_left = HILL_MOVE
				hill_index = (hill_index + 1) % spots
			var k := king(hill_center, positions)
			if k[0] != 0:
				_add(k[0], delta * (1.0 if k[1] == 1 else CONTESTED_RATE), earned)
		TAG:
			if it != 0 and not positions.has(it):
				return earned # "it" is driving or gone: the host picks again if they left
			for id in positions:
				if id != it:
					_add(id, delta, earned)
	return earned

func _add(id: int, amount: float, earned: Array) -> void:
	points[id] = points.get(id, 0.0) + amount
	while points[id] >= 1.0:
		points[id] -= 1.0
		earned.append(id)

# "it" hit `victim`: it passes, unless the victim just passed it.
func try_tag(shooter: int, victim: int) -> bool:
	if mode != TAG or shooter != it or victim == it or victim == 0:
		return false
	if victim == it_from and immune_left > 0.0:
		return false
	it_from = shooter
	it = victim
	immune_left = TAG_IMMUNE
	return true

func forget(id: int) -> void:
	points.erase(id)
	if it_from == id:
		it_from = 0

func to_array() -> Array:
	return [mode, hill_index, hill_left, it]

func from_array(a: Array) -> void:
	if a.size() < 4:
		return
	mode = clampi(int(a[0]), PAINT, MAGIC)
	hill_index = int(a[1])
	hill_left = float(a[2])
	it = int(a[3])
