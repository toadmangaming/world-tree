class_name SkillSymbols
## Small line drawings for the skill map, in place of letters. Each symbol is a list of strokes, and
## each stroke is a list of points in a -1..1 box (y down). Built once, then shared.

const FOR_SKILL := {
	"deep_roots": "roots", "root_runners": "runners", "long_roots": "reach", "root_web": "web",
	"taproot": "taproot", "listening_roots": "ear", "offshoot": "sprout",
	"broad_leaves": "leaf", "tall_crown": "crown", "evergreen": "pine", "call_rain": "rain",
	"dew_catcher": "drop", "sweet_fruit": "fruit", "heavy_boughs": "bough", "bloom": "flower",
	"soothing_sap": "heart", "kindly_shade": "shade", "whisper": "whisper", "watchers_eye": "eye",
	"patience": "hourglass", "ironbark": "shield", "strangling_roots": "spiral", "dread_presence": "horns",
	"evo_death": "skull", "grave_call": "hand", "rot_bloom": "wilt", "legion": "legion",
	"evo_storm": "bolt", "lightning": "bolt", "thunderhead": "cloud", "static_roots": "spark",
	"evo_sun": "sun", "sanctuary": "sun", "dawnlight": "dawn", "pilgrims": "star",
	"evo_spore": "mushroom", "spore_cloud": "cloud", "mycelium": "threads", "fruiting_bodies": "mushroom",
}

static var _cache := {}


static func for_skill(id: String) -> Array:
	if _cache.is_empty():
		_build()
	return _cache.get(FOR_SKILL.get(id, "leaf"), [])


static func _circle(c: Vector2, r: float, from := 0.0, to := TAU, n := 20) -> Array:
	var pts: Array = []
	for i in n + 1:
		var a := lerpf(from, to, float(i) / n)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts


static func _build() -> void:
	var s := _cache
	s["roots"] = [
		[Vector2(0, -0.95), Vector2(0, 0.15), Vector2(-0.6, 0.9)],
		[Vector2(0, 0.15), Vector2(0.15, 0.95)],
		[Vector2(0, -0.2), Vector2(0.65, 0.55)],
		[Vector2(0, -0.45), Vector2(-0.55, 0.1)],
	]
	s["runners"] = [  # Roots racing sideways, with speed lines.
		[Vector2(-0.95, 0.1), Vector2(0.95, 0.1)], [Vector2(-0.2, 0.1), Vector2(0.4, 0.75)],
		[Vector2(0.3, 0.1), Vector2(0.85, 0.6)], [Vector2(-0.95, -0.35), Vector2(-0.3, -0.35)],
		[Vector2(-0.75, -0.7), Vector2(0.1, -0.7)],
	]
	s["reach"] = [  # A long root ending in an arrow.
		[Vector2(-0.95, 0.75), Vector2(0.85, -0.85)], [Vector2(0.85, -0.85), Vector2(0.3, -0.8)],
		[Vector2(0.85, -0.85), Vector2(0.8, -0.3)], [Vector2(-0.4, 0.25), Vector2(-0.6, -0.15)],
	]
	s["web"] = [
		_circle(Vector2.ZERO, 0.3),
		[Vector2(0, -0.3), Vector2(0, -0.95)], [Vector2(0.26, 0.15), Vector2(0.85, 0.5)],
		[Vector2(-0.26, 0.15), Vector2(-0.85, 0.5)],
		_circle(Vector2(0, -0.95), 0.1, 0, TAU, 8), _circle(Vector2(0.85, 0.5), 0.1, 0, TAU, 8),
		_circle(Vector2(-0.85, 0.5), 0.1, 0, TAU, 8),
	]
	var drop: Array = [Vector2(0, -0.95)]
	drop.append_array(_circle(Vector2(0, 0.3), 0.6, deg_to_rad(-30), deg_to_rad(210), 16))
	drop.append(Vector2(0, -0.95))
	s["drop"] = [drop]
	s["rain"] = [
		[Vector2(-0.4, -0.7), Vector2(-0.6, -0.1)], [Vector2(0.1, -0.9), Vector2(-0.1, -0.3)],
		[Vector2(0.6, -0.6), Vector2(0.4, 0.0)], [Vector2(-0.15, 0.2), Vector2(-0.35, 0.8)],
		[Vector2(0.45, 0.3), Vector2(0.25, 0.9)],
	]
	var leaf: Array = []
	for i in 25:
		var t := float(i) / 24.0 * TAU
		var v := Vector2(0.42 * sin(t) * (1.0 + 0.2 * cos(t)), -0.9 * cos(t))
		leaf.append(v.rotated(0.45))
	s["leaf"] = [leaf, [Vector2(0, 0).rotated(0.45) + Vector2(0, 0), Vector2(0, 0.95).rotated(0.45)],
		[Vector2(0, -0.7).rotated(0.45), Vector2(0, 0.6).rotated(0.45)]]
	s["pine"] = [
		[Vector2(0, -0.95), Vector2(-0.45, -0.3), Vector2(-0.2, -0.3), Vector2(-0.65, 0.4), Vector2(0.65, 0.4),
			Vector2(0.2, -0.3), Vector2(0.45, -0.3), Vector2(0, -0.95)],
		[Vector2(0, 0.4), Vector2(0, 0.9)],
	]
	s["fruit"] = [_circle(Vector2(0, 0.25), 0.6), [Vector2(0, -0.35), Vector2(0.15, -0.9)],
		[Vector2(0.12, -0.7), Vector2(0.55, -0.85), Vector2(0.3, -0.55), Vector2(0.12, -0.7)]]
	var flower: Array = []
	for i in 5:
		var a := i * TAU / 5.0 - PI * 0.5
		flower.append(_circle(Vector2(cos(a), sin(a)) * 0.52, 0.3, 0, TAU, 12))
	flower.append(_circle(Vector2.ZERO, 0.2, 0, TAU, 10))
	s["flower"] = flower
	var heart: Array = []
	for i in 33:
		var t := float(i) / 32.0 * TAU
		heart.append(Vector2(16.0 * pow(sin(t), 3), -(13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t))) / 17.0)
	s["heart"] = [heart]
	s["whisper"] = [_circle(Vector2(-0.7, 0), 0.35, -0.8, 0.8, 8), _circle(Vector2(-0.7, 0), 0.8, -0.7, 0.7, 10),
		_circle(Vector2(-0.7, 0), 1.25, -0.6, 0.6, 12)]
	var eye_top: Array = []
	var eye_bottom: Array = []
	for i in 17:
		var x := lerpf(-0.95, 0.95, float(i) / 16.0)
		eye_top.append(Vector2(x, -0.5 * (1.0 - x * x)))
		eye_bottom.append(Vector2(x, 0.5 * (1.0 - x * x)))
	s["eye"] = [eye_top, eye_bottom, _circle(Vector2.ZERO, 0.28, 0, TAU, 12)]
	s["ear"] = [_circle(Vector2(0.05, -0.2), 0.6, deg_to_rad(160), deg_to_rad(400), 16) + [Vector2(0.1, 0.9), Vector2(-0.25, 0.8)],
		_circle(Vector2(0.05, -0.2), 0.25, deg_to_rad(180), deg_to_rad(380), 10)]
	s["sprout"] = [[Vector2(0, 0.85), Vector2(0, -0.2)],
		[Vector2(0, -0.05), Vector2(-0.45, -0.45), Vector2(-0.8, -0.2), Vector2(0, -0.05)],
		[Vector2(0, -0.25), Vector2(0.4, -0.75), Vector2(0.8, -0.5), Vector2(0, -0.25)],
		[Vector2(-0.65, 0.85), Vector2(0.65, 0.85)]]
	s["shield"] = [[Vector2(-0.7, -0.8), Vector2(0, -0.95), Vector2(0.7, -0.8), Vector2(0.7, 0.05), Vector2(0, 0.95),
		Vector2(-0.7, 0.05), Vector2(-0.7, -0.8)], [Vector2(0, -0.6), Vector2(0, 0.6)]]
	s["hourglass"] = [[Vector2(-0.6, -0.9), Vector2(0.6, -0.9), Vector2(-0.6, 0.9), Vector2(0.6, 0.9), Vector2(-0.6, -0.9)],
		[Vector2(-0.75, -0.9), Vector2(0.75, -0.9)], [Vector2(-0.75, 0.9), Vector2(0.75, 0.9)]]
	var spiral: Array = []
	for i in 41:
		var t := float(i) / 40.0
		var a := t * TAU * 2.2
		spiral.append(Vector2(cos(a), sin(a)) * (0.1 + 0.85 * t))
	s["spiral"] = [spiral]
	s["skull"] = [_circle(Vector2(0, -0.15), 0.7, deg_to_rad(150), deg_to_rad(390), 18)
		+ [Vector2(0.4, 0.75), Vector2(-0.4, 0.75)] + [_circle(Vector2(0, -0.15), 0.7, deg_to_rad(150), deg_to_rad(150), 1)[0]],
		_circle(Vector2(-0.28, -0.1), 0.17, 0, TAU, 8), _circle(Vector2(0.28, -0.1), 0.17, 0, TAU, 8),
		[Vector2(-0.15, 0.75), Vector2(-0.15, 0.5)], [Vector2(0.15, 0.75), Vector2(0.15, 0.5)]]
	var small_skull := func(c: Vector2, k: float) -> Array:
		return [_circle(c + Vector2(0, -0.1) * k, 0.45 * k, deg_to_rad(150), deg_to_rad(390), 12)
			+ [c + Vector2(0.25, 0.45) * k, c + Vector2(-0.25, 0.45) * k, c + Vector2(-0.39, 0.12) * k],
			_circle(c + Vector2(-0.17, -0.05) * k, 0.11 * k, 0, TAU, 6), _circle(c + Vector2(0.17, -0.05) * k, 0.11 * k, 0, TAU, 6)]
	s["legion"] = small_skull.call(Vector2(-0.45, 0.25), 1.0) + small_skull.call(Vector2(0.45, 0.25), 1.0) \
		+ small_skull.call(Vector2(0, -0.45), 0.9)
	s["horns"] = s["skull"] + [[Vector2(-0.55, -0.6), Vector2(-0.95, -0.95), Vector2(-0.8, -0.45)],
		[Vector2(0.55, -0.6), Vector2(0.95, -0.95), Vector2(0.8, -0.45)]]
	s["spark"] = [[Vector2(0, -0.95), Vector2(0, -0.35)], [Vector2(0, 0.35), Vector2(0, 0.95)],
		[Vector2(-0.95, 0), Vector2(-0.35, 0)], [Vector2(0.35, 0), Vector2(0.95, 0)],
		[Vector2(-0.6, -0.6), Vector2(-0.25, -0.25)], [Vector2(0.6, 0.6), Vector2(0.25, 0.25)],
		[Vector2(0.6, -0.6), Vector2(0.25, -0.25)], [Vector2(-0.6, 0.6), Vector2(-0.25, 0.25)],
		_circle(Vector2.ZERO, 0.15, 0, TAU, 8)]
	s["taproot"] = [[Vector2(0, -0.95), Vector2(0, 0.95)], [Vector2(-0.3, 0.6), Vector2(0, 0.95), Vector2(0.3, 0.6)],
		[Vector2(-0.8, -0.55), Vector2(0.8, -0.55)], [Vector2(0, -0.2), Vector2(-0.35, 0.1)], [Vector2(0, 0.15), Vector2(0.3, 0.4)]]
	s["crown"] = [[Vector2(-0.85, 0.6), Vector2(-0.85, -0.5), Vector2(-0.4, 0.0), Vector2(0, -0.8), Vector2(0.4, 0.0),
		Vector2(0.85, -0.5), Vector2(0.85, 0.6), Vector2(-0.85, 0.6)]]
	s["bough"] = [[Vector2(-0.95, -0.6), Vector2(0.95, -0.2)], [Vector2(-0.4, -0.48), Vector2(-0.4, -0.1)],
		[Vector2(0.35, -0.31), Vector2(0.35, 0.1)], _circle(Vector2(-0.4, 0.25), 0.33, 0, TAU, 12),
		_circle(Vector2(0.35, 0.45), 0.33, 0, TAU, 12)]
	s["shade"] = [_circle(Vector2(0, 0.05), 0.9, PI, TAU, 16) + [Vector2(-0.9, 0.05)], [Vector2(0, 0.05), Vector2(0, 0.85),
		Vector2(-0.25, 0.85)], [Vector2(-0.5, 0.05), Vector2(-0.3, -0.75)], [Vector2(0.5, 0.05), Vector2(0.3, -0.75)]]
	s["wilt"] = [[Vector2(0, 0.95), Vector2(0, 0.1), Vector2(0.2, -0.3), Vector2(0.5, -0.4)], _circle(Vector2(0.55, -0.1), 0.25, 0, TAU, 10),
		_circle(Vector2(0.85, 0.15), 0.18, 0, TAU, 8), [Vector2(0, 0.5), Vector2(-0.5, 0.75)], [Vector2(0.75, 0.45), Vector2(0.7, 0.7)]]
	s["threads"] = [[Vector2(-0.95, -0.6), Vector2(-0.3, -0.2), Vector2(0.2, -0.6), Vector2(0.95, -0.3)],
		[Vector2(-0.95, 0.2), Vector2(-0.3, -0.2), Vector2(0.3, 0.35), Vector2(0.95, 0.2)],
		[Vector2(-0.6, 0.9), Vector2(0.3, 0.35), Vector2(0.5, 0.95)], _circle(Vector2(-0.3, -0.2), 0.1, 0, TAU, 6),
		_circle(Vector2(0.3, 0.35), 0.1, 0, TAU, 6)]
	s["hand"] = [[Vector2(-0.5, 0.95), Vector2(-0.5, -0.1), Vector2(-0.5, -0.7)], [Vector2(-0.17, 0.0), Vector2(-0.17, -0.95)],
		[Vector2(0.17, 0.0), Vector2(0.17, -0.85)], [Vector2(0.5, 0.05), Vector2(0.5, -0.6)],
		[Vector2(-0.5, 0.95), Vector2(0.55, 0.95), Vector2(0.75, 0.2), Vector2(0.5, 0.05)]]
	s["bolt"] = [[Vector2(0.25, -1.0), Vector2(-0.45, 0.1), Vector2(0.02, 0.1), Vector2(-0.2, 1.0), Vector2(0.5, -0.2),
		Vector2(0.02, -0.2), Vector2(0.25, -1.0)]]
	s["cloud"] = [_circle(Vector2(-0.42, 0.15), 0.35, deg_to_rad(90), deg_to_rad(270), 10)
		+ _circle(Vector2(0, -0.1), 0.48, deg_to_rad(190), deg_to_rad(350), 12)
		+ _circle(Vector2(0.45, 0.15), 0.35, deg_to_rad(270), deg_to_rad(450), 10) + [Vector2(-0.42, 0.5)]]
	var sun: Array = [_circle(Vector2.ZERO, 0.4)]
	for i in 8:
		var a := i * TAU / 8.0
		sun.append([Vector2(cos(a), sin(a)) * 0.6, Vector2(cos(a), sin(a)) * 0.95])
	s["sun"] = sun
	var dawn: Array = [_circle(Vector2(0, 0.35), 0.45, PI, TAU, 12), [Vector2(-0.95, 0.35), Vector2(0.95, 0.35)]]
	for i in 5:
		var a := PI + (i + 0.5) * PI / 5.0
		dawn.append([Vector2(0, 0.35) + Vector2(cos(a), sin(a)) * 0.62, Vector2(0, 0.35) + Vector2(cos(a), sin(a)) * 0.92])
	s["dawn"] = dawn
	var star: Array = []
	for i in 11:
		var a := i * TAU / 10.0 - PI * 0.5
		star.append(Vector2(cos(a), sin(a)) * (0.95 if i % 2 == 0 else 0.4))
	s["star"] = [star]
	var cap: Array = []
	for i in 17:
		var a := PI + float(i) / 16.0 * PI
		cap.append(Vector2(cos(a) * 0.9, sin(a) * 0.75 + 0.05))
	cap.append(Vector2(-0.9, 0.05))
	s["mushroom"] = [cap, [Vector2(-0.25, 0.05), Vector2(-0.3, 0.85), Vector2(0.3, 0.85), Vector2(0.25, 0.05)],
		_circle(Vector2(-0.35, -0.3), 0.1, 0, TAU, 6), _circle(Vector2(0.25, -0.45), 0.12, 0, TAU, 6)]
