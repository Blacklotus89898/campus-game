class_name NetSmoother
extends RefCounted
## Draws remote things a little in the past (DELAY seconds), between the last network samples, so movement is smooth at 20 updates a second.

const DELAY := 0.1
const SNAP_DISTANCE := 8.0 # a bigger jump is a teleport: do not slide
const MAX_SAMPLES := 16

var _t: Array[float] = []
var _p: Array[Vector3] = []
var _y: Array[float] = []

func size() -> int:
	return _t.size()

func clear() -> void:
	_t.clear()
	_p.clear()
	_y.clear()

# Returns true if this sample was a teleport (the old ones were dropped).
func push(at: float, pos: Vector3, yaw: float) -> bool:
	var snapped := false
	if not _p.is_empty() and _p[_p.size() - 1].distance_to(pos) > SNAP_DISTANCE:
		clear()
		snapped = true
	_t.append(at)
	_p.append(pos)
	_y.append(yaw)
	while _t.size() > MAX_SAMPLES:
		_t.pop_front()
		_p.pop_front()
		_y.pop_front()
	return snapped

# [position, yaw] at time t. Never goes past the newest sample.
func sample(t: float) -> Array:
	if _t.is_empty():
		return [Vector3.ZERO, 0.0]
	if t <= _t[0]:
		return [_p[0], _y[0]]
	for i in range(1, _t.size()):
		if t <= _t[i]:
			var span := _t[i] - _t[i - 1]
			var k := 0.0 if span <= 0.0 else (t - _t[i - 1]) / span
			return [_p[i - 1].lerp(_p[i], k), lerp_angle(_y[i - 1], _y[i], k)]
	return [_p[_p.size() - 1], _y[_y.size() - 1]]
