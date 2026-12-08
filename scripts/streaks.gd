class_name Streaks
extends RefCounted
## Kill (or hit, in free modes) streak callouts for the local player. Pure: feed it events, read the line.

const MULTI_GAP := 4.0 # seconds between kills that still chain
const MULTI: Array[String] = ["", "", "DOUBLE KILL", "TRIPLE KILL", "MULTI KILL", "RAMPAGE"]
const RUN := {3: "ON A ROLL", 5: "UNSTOPPABLE", 8: "LEGENDARY", 12: "CAMPUS LEGEND"}

var chain := 0 # kills within MULTI_GAP of each other
var run := 0 # kills since last down
var best := 0
var _last := -INF

# A kill at time `at`: the callout to show, or "".
func kill(at: float) -> String:
	chain = chain + 1 if at - _last <= MULTI_GAP else 1
	_last = at
	run += 1
	best = maxi(best, run)
	if RUN.has(run):
		return RUN[run]
	if chain >= 2:
		return MULTI[mini(chain, MULTI.size() - 1)]
	return ""

func died() -> void:
	run = 0
	chain = 0
	_last = -INF
