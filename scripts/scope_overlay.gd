class_name ScopeOverlay
extends Control
## The sniper scope: black outside a circle, thin cross lines. Drawn only while `shown`.

const RADIUS := 0.42 # of the shorter screen side
var shown := false:
	set(v):
		if v != shown:
			shown = v
			visible = v
			queue_redraw()

func _init() -> void:
	visible = false

# Circle radius in pixels for a screen of this size.
static func radius_for(size_px: Vector2) -> float:
	return minf(size_px.x, size_px.y) * RADIUS

func _draw() -> void:
	var c := size / 2.0
	var r := radius_for(size)
	var far := c.length() + 4.0
	draw_arc(c, (r + far) / 2.0, 0.0, TAU, 160, Color.BLACK, far - r + 2.0)
	var line := Color(0, 0, 0, 0.9)
	draw_line(c + Vector2(-r, 0), c + Vector2(r, 0), line, 1.5)
	draw_line(c + Vector2(0, -r), c + Vector2(0, r), line, 1.5)
	draw_circle(c, 2.0, Color(1, 0.2, 0.2))

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
