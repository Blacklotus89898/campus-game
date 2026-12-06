class_name Round
extends RefCounted
## Round clock. The host's clock decides when a round ends and the next one starts; clients only count down.

const RUNNING := 0
const ENDED := 1
const ROUND_TIME := 300.0
const END_TIME := 10.0

var round_time := ROUND_TIME
var end_time := END_TIME
var phase := RUNNING
var left := ROUND_TIME
var number := 1

# Returns the phase just entered (RUNNING or ENDED) when the authority's clock crosses a boundary, else -1.
func tick(delta: float, authority := true) -> int:
	left = maxf(left - delta, 0.0)
	if left > 0.0 or not authority:
		return -1
	if phase == RUNNING:
		phase = ENDED
		left = end_time
		return ENDED
	phase = RUNNING
	left = round_time
	number += 1
	return RUNNING

func apply(new_phase: int, new_left: float, new_number: int) -> void:
	phase = new_phase
	left = new_left
	number = new_number

# Ids with the best score, or [] if nobody scored.
static func winners(scores: Dictionary) -> Array:
	var best := 0
	var out := []
	for id in scores:
		if scores[id] > best:
			best = scores[id]
			out = [id]
		elif scores[id] == best and best > 0:
			out.append(id)
	return out

static func clock_text(seconds: float) -> String:
	var s := int(ceilf(seconds))
	return "%d:%02d" % [s / 60, s % 60]
