class_name RoomCode
extends RefCounted
## A short code for "IP and port": 10 letters/digits, written XXXXX-XXXXX. Easier to read out than an address.
## 48 bits (IPv4 + port) plus 2 check bits, in base 32 without the confusing letters (I L O U).

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

static func encode(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4 or port < 1 or port > 65535:
		return ""
	var value := 0
	for p in parts:
		if not p.is_valid_int() or p.to_int() < 0 or p.to_int() > 255:
			return ""
		value = (value << 8) | p.to_int()
	value = (value << 16) | port
	value |= _check(value) << 48
	var text := ""
	for i in 10:
		text = ALPHABET[(value >> (5 * i)) & 31] + text
	return text.substr(0, 5) + "-" + text.substr(5)

# Returns {"ip", "port"}, or {} if this is not a valid code.
static func decode(text: String) -> Dictionary:
	var clean := text.to_upper().replace("-", "").replace(" ", "").replace("O", "0").replace("I", "1").replace("L", "1")
	if clean.length() != 10:
		return {}
	var value := 0
	for c in clean:
		var digit := ALPHABET.find(c)
		if digit < 0:
			return {}
		value = (value << 5) | digit
	var check := (value >> 48) & 3
	value &= (1 << 48) - 1
	if check != _check(value):
		return {}
	var port := value & 0xFFFF
	var ip := value >> 16
	if port < 1:
		return {}
	return {"ip": "%d.%d.%d.%d" % [(ip >> 24) & 255, (ip >> 16) & 255, (ip >> 8) & 255, ip & 255], "port": port}

static func _check(value: int) -> int:
	var sum := 0
	for i in 12:
		sum += (value >> (4 * i)) & 15
	return sum & 3
