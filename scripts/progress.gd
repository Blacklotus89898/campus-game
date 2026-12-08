class_name Progress
extends RefCounted
## Experience and levels, kept between games (Settings.xp). Hats unlock with levels. Pure rules.

const KILL := 100 # Strike / zombies: a kill
const SCORE := 25 # free modes: a scoring hit, tag or spell
const PLAYED := 50 # any round you finish
const WIN := 200 # your side (or you, in free modes) took the round
const WAVE := 40 # zombies: times the wave number, for surviving it
const HATS: Array[Dictionary] = [
	{"name": "No hat", "level": 1},
	{"name": "Cap", "level": 2},
	{"name": "Beanie", "level": 4},
	{"name": "Grad cap", "level": 6},
	{"name": "Top hat", "level": 9},
	{"name": "Crown", "level": 12},
	{"name": "Halo", "level": 16},
]

# XP needed to go from `level` to the next: a little more every level.
static func need(level: int) -> int:
	return 400 + 100 * (level - 1)

static func level_of(xp: int) -> int:
	var level := 1
	var left := xp
	while left >= need(level):
		left -= need(level)
		level += 1
	return level

# [xp into the current level, xp that level needs]
static func into(xp: int) -> Array:
	var level := 1
	var left := xp
	while left >= need(level):
		left -= need(level)
		level += 1
	return [left, need(level)]

static func hat_unlocked(hat: int, level: int) -> bool:
	return hat >= 0 and hat < HATS.size() and level >= int(HATS[hat].level)

# Hats unlocked going from one level to another (for the "new hat" line).
static func unlocked_between(old_level: int, new_level: int) -> Array:
	var out := []
	for i in HATS.size():
		if HATS[i].level > old_level and HATS[i].level <= new_level:
			out.append(i)
	return out

# The best hat a level has.
static func best_hat(level: int) -> int:
	var best := 0
	for i in HATS.size():
		if level >= int(HATS[i].level):
			best = i
	return best
