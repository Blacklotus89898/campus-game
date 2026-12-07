class_name Sfx
extends Node
# Sounds made in code: no audio files. Each kind is a short tone or noise burst.

const RATE := 22050
const KINDS := ["shot", "hit", "kill", "beep", "round", "win", "defuse", "jump", "boom", "step", "skid", "throw", "pickup", "head", "stab"]
const MUSIC_DB := -18.0

var players: Dictionary = {}
var muted := false
var engine := AudioStreamPlayer.new()
var music := AudioStreamPlayer.new()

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
		"step": [0.05, 180.0, 90.0, true],
		"skid": [0.3, 400.0, 300.0, true],
		"throw": [0.12, 600.0, 250.0, true],
		"pickup": [0.15, 800.0, 1600.0, false],
		"head": [0.14, 2400.0, 1300.0, false],
		"stab": [0.1, 500.0, 120.0, true],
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
		p.max_polyphony = 4
		add_child(p)
		players[kind] = p
	engine.stream = make_engine()
	engine.volume_db = -60.0
	add_child(engine)
	music.stream = make_music()
	music.volume_db = MUSIC_DB
	add_child(music)
	if Settings.music:
		music.play()

# A rough engine: a looping buzz; set_engine changes its pitch and loudness with speed.
static func make_engine() -> AudioStreamWAV:
	var count := RATE / 2
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / RATE
		var v := fposmod(t * 70.0, 1.0) * 2.0 - 1.0 # 70 Hz saw: 35 whole waves in the loop
		v = v * 0.5 + sin(TAU * 140.0 * t) * 0.25
		data.encode_s16(i * 2, int(clampf(v * 0.5, -1.0, 1.0) * 32000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = count
	return stream

# Background music: a calm 4-chord arpeggio, 8 seconds, looped.
static func make_music() -> AudioStreamWAV:
	var chords := [[220.0, 277.18, 329.63], [196.0, 246.94, 293.66], [174.61, 220.0, 261.63], [196.0, 246.94, 329.63]]
	var note_len := 0.25
	var count := int(RATE * note_len * 32)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / RATE
		var step := int(t / note_len)
		var chord: Array = chords[(step / 8) % 4]
		var f: float = chord[step % 3] * (2.0 if step % 8 >= 6 else 1.0)
		var into := fmod(t, note_len) / note_len
		var bass: float = chord[0] / 2.0
		var v := sin(TAU * f * t) * (1.0 - into) * 0.35 + sin(TAU * bass * t) * 0.18
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_end = count
	return stream

func set_engine(speed: float, driving: bool) -> void:
	if not driving or muted:
		if engine.playing:
			engine.stop()
		return
	if not engine.playing:
		engine.play()
	var k := clampf(absf(speed) / Car.MAX_SPEED, 0.0, 1.0)
	engine.pitch_scale = 0.7 + k * 1.6
	engine.volume_db = -20.0 + k * 10.0

func set_music(on: bool) -> void:
	if on and not music.playing and not muted:
		music.play()
	elif not on and music.playing:
		music.stop()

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
	set_music(Settings.music and not muted)
	if muted:
		engine.stop()
	return muted
