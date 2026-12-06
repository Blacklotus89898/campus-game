class_name Sfx
extends Node
# Sounds made in code: no audio files. Each kind is a short tone or noise burst.

const RATE := 22050
const KINDS := ["shot", "hit", "kill", "beep", "round", "win", "defuse", "jump", "boom"]

var players: Dictionary = {}
var muted := false

static func make(kind: String) -> AudioStreamWAV:
	var table := {
		"shot": [0.09, 900.0, 200.0, true],
		"hit": [0.06, 1500.0, 1500.0, false],
		"kill": [0.25, 700.0, 1400.0, false],
		"beep": [0.08, 1800.0, 1800.0, false],
		"round": [0.3, 500.0, 900.0, false],
		"win": [0.5, 600.0, 1200.0, false],
		"defuse": [0.35, 1200.0, 600.0, false],
		"jump": [0.08, 300.0, 500.0, false],
		"boom": [0.9, 140.0, 40.0, true],
	}
	var spec: Array = table[kind]
	var length: float = spec[0]
	var count := int(RATE * length)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	var noise := RandomNumberGenerator.new()
	noise.seed = 7
	for i in count:
		var k := float(i) / count
		var freq: float = lerpf(spec[1], spec[2], k)
		phase += TAU * freq / RATE
		var wave := signf(sin(phase)) * 0.5 + sin(phase) * 0.5
		if spec[3]:
			wave = noise.randf_range(-1.0, 1.0) * 0.7 + sin(phase) * 0.3
		var value := wave * (1.0 - k) * 0.6
		data.encode_s16(i * 2, int(clampf(value, -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	return stream

func _ready() -> void:
	for kind in KINDS:
		var p := AudioStreamPlayer.new()
		p.stream = make(kind)
		add_child(p)
		players[kind] = p

func play(kind: String, volume_db := 0.0) -> void:
	if muted or not players.has(kind):
		return
	var p: AudioStreamPlayer = players[kind]
	p.volume_db = volume_db
	p.play()

# Quieter the further away a sound is.
static func volume_for(distance: float) -> float:
	return -clampf(distance / 6.0, 0.0, 30.0)

func toggle_mute() -> bool:
	muted = not muted
	return muted
