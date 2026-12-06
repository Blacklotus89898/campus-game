class_name Chat
extends RefCounted
## Chat rules: cleaning, flood limit, radio lines. Pure; the host applies them.

const MAX_LENGTH := 120
const BURST := 3 # messages in a row, then one per REFILL seconds
const REFILL := 1.0
const SHOW_TIME := 10.0
const MAX_LINES := 6
const RADIO: Array[String] = ["Go A", "Go B", "Need help!", "Enemy spotted", "Defend the bomb", "Fall back"]

static var typing := false # the local player is writing a message: keys do not move or act

# No control or direction-override characters, trimmed, at most MAX_LENGTH.
static func clean(text: String) -> String:
	var out := ""
	for c in text:
		var code := c.unicode_at(0)
		if code < 32 or code == 127 or (code >= 0x202A and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069) or code == 0x200B:
			continue
		out += c
	out = out.strip_edges()
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.substr(0, MAX_LENGTH)

class Gate extends RefCounted:
	var _tokens: Dictionary = {} # id -> [tokens, time]

	func try_send(id: int, now: float) -> bool:
		var state: Array = _tokens.get(id, [float(Chat.BURST), now])
		var tokens := minf(state[0] + maxf(now - state[1], 0.0) / Chat.REFILL, Chat.BURST)
		if tokens < 1.0:
			_tokens[id] = [tokens, now]
			return false
		_tokens[id] = [tokens - 1.0, now]
		return true
