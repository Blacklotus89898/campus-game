class_name Minimap
extends Control
## Corner map, turned so that up is where the camera looks; N shows a big north-up map instead.

const RADIUS := 95.0 # pixels
const SCALE := 1.3 # metres per pixel in the corner map

var center := Vector2.ZERO # world x, z
var yaw := 0.0 # camera yaw
var big := false
var big_center := Vector2.ZERO
var big_scale := 1.0
var blips: Array = [] # {pos: Vector2 world, color: Color, kind: "me"/"dot"/"square"/"text"/"ring", text, size}
var area_center := Vector2.ZERO
var area_radius := 0.0 # 0: no limit shown

# A world point (x, z) on the map, in pixels from the map's middle.
static func to_map(from: Vector2, at_yaw: float, world: Vector2, metres_per_pixel: float) -> Vector2:
	var d := world - from
	var forward := Vector2(-sin(at_yaw), -cos(at_yaw))
	var right := Vector2(cos(at_yaw), -sin(at_yaw))
	return Vector2(d.dot(right), -d.dot(forward)) / metres_per_pixel

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	var middle: Vector2
	var reach: float
	var from: Vector2
	var turn: float
	var k: float
	if big:
		middle = size / 2.0
		reach = minf(size.x, size.y) * 0.45
		from = big_center
		turn = 0.0
		k = big_scale
		draw_rect(Rect2(middle - Vector2(reach, reach), Vector2(reach, reach) * 2.0), Color(0, 0, 0, 0.6))
	else:
		middle = Vector2(size.x - RADIUS - 16.0, RADIUS + 16.0)
		reach = RADIUS
		from = center
		turn = yaw
		k = SCALE
		draw_circle(middle, RADIUS, Color(0, 0, 0, 0.45))
	var font := get_theme_default_font()
	if area_radius > 0.0:
		var ring_center := middle + to_map(from, turn, area_center, k)
		draw_arc(ring_center, area_radius / k, 0.0, TAU, 96, Color(1, 0.3, 0.3, 0.8), 2.0)
	for b: Dictionary in blips:
		var p := middle + to_map(from, turn, b.pos, k)
		if not big and p.distance_to(middle) > reach - 4.0:
			if b.get("kind", "dot") != "text":
				continue
			p = middle + (p - middle).limit_length(reach - 8.0) # sites stay on the edge
		var c: Color = b.get("color", Color.WHITE)
		var s: float = b.get("size", 4.0)
		match b.get("kind", "dot"):
			"me":
				var dir := Vector2.UP.rotated(b.get("yaw", 0.0) - turn) if big else Vector2.UP
				var side := dir.orthogonal()
				draw_colored_polygon(PackedVector2Array([p + dir * 8.0, p - dir * 5.0 + side * 5.0, p - dir * 5.0 - side * 5.0]), c)
			"square":
				draw_rect(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), c)
			"ring":
				draw_arc(p, s / k, 0.0, TAU, 32, c, 2.0)
			"text":
				draw_string(font, p + Vector2(-6, 7), b.get("text", "?"), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, c)
			_:
				draw_circle(p, s, c)
	if not big:
		draw_arc(middle, RADIUS, 0.0, TAU, 64, Color(1, 1, 1, 0.6), 2.0)
