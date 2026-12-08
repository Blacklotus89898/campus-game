class_name HitArrows
extends Control
## Red wedges round the crosshair pointing where hits came from (turned with the camera), fading out.

const LIFE := 1.2
const RING := 90.0 # pixels from the middle

var hits: Array = [] # [world x/z of the source (Vector2), seconds left]
var from := Vector2.ZERO # the local player (x, z)
var yaw := 0.0 # camera yaw

func add(source: Vector3) -> void:
	if source.is_finite():
		hits.append([Vector2(source.x, source.z), LIFE])

# Screen angle (0 = straight up = ahead, clockwise) of a world point seen from `at` looking along `look_yaw`.
static func screen_angle(at: Vector2, look_yaw: float, source: Vector2) -> float:
	var p := Minimap.to_map(at, look_yaw, source, 1.0)
	return atan2(p.x, -p.y)

func _process(delta: float) -> void:
	for h in hits:
		h[1] -= delta
	hits = hits.filter(func(h): return h[1] > 0.0)
	queue_redraw()

func _draw() -> void:
	var middle := size / 2.0
	for h in hits:
		var a := screen_angle(from, yaw, h[0])
		var dir := Vector2(sin(a), -cos(a))
		var side := dir.orthogonal()
		var tip := middle + dir * (RING + 26.0)
		var base := middle + dir * RING
		var alpha: float = clampf(h[1] / LIFE, 0.0, 1.0) * 0.85
		draw_colored_polygon(PackedVector2Array([tip, base + side * 22.0, base - side * 22.0]), Color(1, 0.15, 0.1, alpha))
