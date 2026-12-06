class_name Palette
extends RefCounted

const COLORS: Array[Color] = [
	Color(0.85, 0.15, 0.15), Color(0.15, 0.3, 0.85), Color(0.95, 0.8, 0.15), Color(0.2, 0.7, 0.3),
	Color(0.9, 0.5, 0.1), Color(0.6, 0.25, 0.8), Color(0.15, 0.75, 0.8), Color(0.9, 0.4, 0.65),
]
const NAMES: Array[String] = ["Red", "Blue", "Yellow", "Green", "Orange", "Purple", "Teal", "Pink"]

static func clamp_index(i: int) -> int:
	return i if i >= 0 and i < COLORS.size() else 0
