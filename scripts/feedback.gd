class_name Feedback
extends Node3D
## Small rewards the player can see and hear: words that rise out of the ground, and a soft bell
## that climbs in pitch when rewards follow each other closely.

const RISE_TIME := 2.2
const CHAIN_TIME := 45.0  ## Real seconds within which the next bell rings one note higher.
const NOTES := [0, 2, 4, 7, 9, 12, 14, 16]  ## Semitones: a pentatonic scale, so any chain sounds right.
const RATE := 22050

var chain := 0
var _last := -INF
var _bell := AudioStreamPlayer.new()
var _main
var _rising: Array = []  ## [Label3D, seconds so far, start position]


func setup(main) -> void:
	_main = main
	_bell.stream = _bell_sound()
	_bell.volume_db = -14.0
	add_child(_bell)


## Words rising from `at`, with a bell.
func reward(text: String, at: Vector3, color: Color) -> void:
	bell()
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.font_size = 28
	l.outline_size = 8
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true  # The same size on screen at any zoom.
	l.pixel_size = 0.0009
	l.no_depth_test = true
	l.render_priority = 5
	l.outline_render_priority = 4
	add_child(l)
	var start := Vector3(at.x, _main.terrain.height_at(at.x, at.z) + 0.5, at.z)
	l.position = start
	_rising.append([l, 0.0, start])


func bell() -> void:
	var now := Time.get_ticks_msec() * 0.001
	chain = mini(chain + 1, NOTES.size() - 1) if now - _last < CHAIN_TIME else 0
	_last = now
	_bell.pitch_scale = pow(2.0, NOTES[chain] / 12.0)
	_bell.play()


func _process(delta: float) -> void:
	for r in _rising.duplicate():
		r[1] += delta
		var k: float = r[1] / RISE_TIME
		var l: Label3D = r[0]
		if k >= 1.0:
			l.queue_free()
			_rising.erase(r)
			continue
		l.position = r[2] + Vector3.UP * (_main.rig.distance * 0.12 * (1.0 - pow(1.0 - k, 2.0)))
		var a := clampf((1.0 - k) * 3.0, 0.0, 1.0)
		l.modulate.a = a
		l.outline_modulate.a = a * 0.85


## A soft struck bell, made here so the game needs no sound files.
static func _bell_sound() -> AudioStreamWAV:
	var n := int(RATE * 1.1)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t := float(i) / RATE
		var v := sin(TAU * 523.25 * t) * exp(-4.0 * t) + 0.35 * sin(TAU * 1046.5 * t) * exp(-6.0 * t) \
			+ 0.15 * sin(TAU * 1569.75 * t) * exp(-9.0 * t)
		data.encode_s16(i * 2, int(v * minf(t * 200.0, 1.0) * 20000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	return wav
