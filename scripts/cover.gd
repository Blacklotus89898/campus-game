class_name Cover
extends RefCounted
## Cover props (crates, low walls, hedges, benches) for the Strike fights. Fixed layout: the same on every peer.

const KINDS := {
	"crate": {"size": Vector3(2.0, 1.6, 2.0), "color": Color(0.55, 0.38, 0.2)},
	"lowwall": {"size": Vector3(5.0, 1.1, 0.6), "color": Color(0.6, 0.6, 0.62)},
	"hedge": {"size": Vector3(4.0, 1.3, 1.2), "color": Color(0.2, 0.5, 0.2)},
	"bench": {"size": Vector3(1.8, 0.6, 0.7), "color": Color(0.45, 0.3, 0.18)},
}
const ORDER := ["crate", "lowwall", "hedge", "bench", "lowwall", "crate"]
const BUILDING_GAP := 2.5
const SPAWN_GAP := 5.0
const PACK_GAP := 3.0
const MIN_APART := 2.5
const SITE_CLEAR := 8.0 # metres from a site centre where nothing stands: the bomb zone stays open

# Returns [{"kind", "pos" (flat Vector2), "yaw"}] in a fixed order. Anything that would block a site, spawn, pack or building is dropped.
static func plan(sites: Array, spawns: Array, packs: Array, outlines: Array) -> Array:
	var wanted: Array = [] # [kind, target, yaw]
	var n := 0
	for site: Vector3 in sites:
		var centre := Vector2(site.x, site.z)
		for k in 8:
			var angle := TAU * k / 8.0 + 0.4
			var dir := Vector2(cos(angle), sin(angle))
			var radius := 11.0 + (k % 2) * 3.0
			wanted.append([ORDER[n % ORDER.size()], centre + dir * radius, atan2(dir.x, dir.y)])
			n += 1
	if sites.size() >= 2:
		var a := Vector2(sites[0].x, sites[0].z)
		var b := Vector2(sites[1].x, sites[1].z)
		var along := (b - a).normalized()
		var side := Vector2(-along.y, along.x)
		for f in [0.2, 0.35, 0.5, 0.65, 0.8]:
			for s in [-1.0, 1.0]:
				wanted.append([ORDER[n % ORDER.size()], a.lerp(b, f) + side * s * 4.0, atan2(side.x, side.y)])
				n += 1
	for x in range(-30, 31, 15): # the attackers' lane
		wanted.append([ORDER[n % ORDER.size()], Vector2(x, 21.0), PI / 2.0])
		n += 1
	var out: Array = []
	for w in wanted:
		var kind: String = w[0]
		var target: Vector2 = w[1]
		if _ok(target, out, sites, spawns, packs, outlines):
			out.append({"kind": kind, "pos": target, "yaw": w[2]})
	return out

static func _ok(p: Vector2, placed: Array, sites: Array, spawns: Array, packs: Array, outlines: Array) -> bool:
	if not Strike._clear(p, outlines, BUILDING_GAP):
		return false
	for s: Vector3 in sites:
		if p.distance_to(Vector2(s.x, s.z)) < SITE_CLEAR:
			return false
	for s: Vector3 in spawns:
		if p.distance_to(Vector2(s.x, s.z)) < SPAWN_GAP:
			return false
	for s: Vector3 in packs:
		if p.distance_to(Vector2(s.x, s.z)) < PACK_GAP:
			return false
	for q: Dictionary in placed:
		if p.distance_to(q.pos) < MIN_APART:
			return false
	return true
