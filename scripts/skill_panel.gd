class_name SkillPanel
extends Control
## The skill tree, drawn as a glowing neon map: Roots skills spread below the trunk, Canopy on the
## left, Spirit on the right, and the four evolutions in the crown. Each skill is a node wired to the
## skill it needs. Hover a node to read it, click to learn it. Laid out in a 1600 x 900 design space
## and scaled to the window.

signal close_requested

const DESIGN := Vector2(1600, 900)
const TRUNK := Vector2(800, 590)
const CROWN := Vector2(800, 334)
const BUS_Y := 302.0  # The evolution wires run along this line, under the evolution names.
const CLOSE_AT := Vector2(1548, 44)
const RADIUS := 24.0
const EVO_RADIUS := 30.0
const COLORS := {
	"Roots": Color(1.0, 0.62, 0.22),
	"Canopy": Color(0.32, 1.0, 0.55),
	"Spirit": Color(0.25, 0.9, 1.0),
	"evo_death": Color(0.78, 0.38, 1.0),
	"evo_storm": Color(0.42, 0.62, 1.0),
	"evo_sun": Color(1.0, 0.84, 0.28),
	"evo_spore": Color(1.0, 0.42, 0.85),
}
const INK := Color(0.86, 0.93, 1.0)
const DIM := Color(0.5, 0.58, 0.7)
const BG_TOP := Color(0.02, 0.03, 0.07)
const BG_BOTTOM := Color(0.03, 0.06, 0.1)
const OK := Color(0.45, 1.0, 0.7)
const WARN := Color(1.0, 0.55, 0.5)

var skills: Skills
var _hover := ""
var _close_hover := false
var _scale := 1.0
var _offset := Vector2.ZERO
var _font: Font
var _bold: FontVariation
var _caps: FontVariation
var _time := 0.0
var _flash := {}  # Skill id -> 1.0 just after it was learned, fading to 0.


func setup(p_skills: Skills) -> void:
	skills = p_skills
	skills.changed.connect(queue_redraw)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = ThemeDB.fallback_font
	_bold = FontVariation.new()
	_bold.base_font = _font
	_bold.variation_embolden = 0.7
	_caps = FontVariation.new()
	_caps.base_font = _font
	_caps.variation_embolden = 0.5
	_caps.spacing_glyph = 3
	resized.connect(_layout)
	_layout()


func refresh() -> void:
	_layout()
	queue_redraw()


func _layout() -> void:
	_scale = minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_offset = (size - DESIGN * _scale) * 0.5


func _to_screen(p: Vector2) -> Vector2:
	return _offset + p * _scale


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	for id in _flash.keys():
		_flash[id] -= delta * 1.6
		if _flash[id] <= 0.0:
			_flash.erase(id)
	queue_redraw()  # Pulses, rotating arcs and flashes.


## Which neon colour a node uses: its branch, or the evolution it belongs to.
func _color(id: String) -> Color:
	var d: Dictionary = Skills.DEFS[id]
	if d["branch"] != "Evolution":
		return COLORS[d["branch"]]
	return COLORS[_evo_root(id)]


func _evo_root(id: String) -> String:
	var root := id
	while not root in Skills.EVOLUTIONS:
		root = Skills.DEFS[root]["needs"]
	return root


## The node a skill hangs from: the skill it needs, the crown for evolutions, else the trunk.
func _parent_point(id: String) -> Vector2:
	var d: Dictionary = Skills.DEFS[id]
	if d["needs"] != "":
		return Skills.DEFS[d["needs"]]["at"]
	if d["branch"] == "Evolution":
		return CROWN
	return TRUNK


func _radius(id: String) -> float:
	return EVO_RADIUS if id in Skills.EVOLUTIONS else RADIUS


## True for evolution skills on a path the player can no longer take.
func _closed(id: String) -> bool:
	var chosen := skills.evolution()
	return chosen != "" and Skills.DEFS[id]["branch"] == "Evolution" and _evo_root(id) != chosen


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var found := ""
		for id in Skills.DEFS:
			if event.position.distance_to(_to_screen(Skills.DEFS[id]["at"])) <= _radius(id) * _scale + 5.0:
				found = id
				break
		var over_close: bool = event.position.distance_to(_to_screen(CLOSE_AT)) < 24.0 * _scale
		if found != _hover or over_close != _close_hover:
			_hover = found
			_close_hover = over_close
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if _hover != "":
				if skills.buy(_hover):
					_flash[_hover] = 1.0
				queue_redraw()
			elif _close_hover:
				close_requested.emit()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			close_requested.emit()
	accept_event()


# --- Drawing -----------------------------------------------------------------------------------

func _draw() -> void:
	_draw_background()
	var s := _scale

	# The spine: a lit wire from the roots up through the trunk to the crown.
	_glow_line(_to_screen(TRUNK + Vector2(0, 120)), _to_screen(CROWN), Color(0.55, 0.75, 1.0), 3.0, 0.55)

	# Wires from each skill to the one it grows from.
	for id in Skills.DEFS:
		var at: Vector2 = Skills.DEFS[id]["at"]
		var pts: Array[Vector2] = [_parent_point(id), at]
		if id in Skills.EVOLUTIONS:  # Up from the crown, along the bus, then up into the node.
			pts = [CROWN, Vector2(CROWN.x, BUS_Y), Vector2(at.x, BUS_Y), at]
		var col := _color(id)
		for i in pts.size() - 1:
			var from := _to_screen(pts[i])
			var to := _to_screen(pts[i + 1])
			if skills.has(id):
				_glow_line(from, to, col, 3.0, 1.0)
			elif skills.blocker(id) == "":
				draw_line(from, to, Color(col, 0.55), 2.0 * s, true)
			elif _closed(id):
				draw_dashed_line(from, to, Color(col, 0.12), 1.5 * s, 5.0 * s)
			else:
				draw_dashed_line(from, to, Color(col, 0.3), 1.5 * s, 6.0 * s)
		if id in Skills.EVOLUTIONS:  # A small joint where the wire turns.
			draw_circle(_to_screen(Vector2(at.x, BUS_Y)), 3.0 * s, Color(col, 0.9 if skills.has(id) else 0.35))

	_draw_hubs()
	for id in Skills.DEFS:
		_draw_node(id)

	# Branch titles.
	_section(Vector2(170, 495), "CANOPY", COLORS["Canopy"])
	_section(Vector2(1430, 495), "SPIRIT", COLORS["Spirit"])
	_section(Vector2(800, 878), "ROOTS", COLORS["Roots"])

	_draw_header()
	_draw_footer()
	if _hover != "":
		_draw_tooltip(_hover)


func _draw_background() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, 0), r.end, Vector2(0, r.end.y)]),
		PackedColorArray([BG_TOP, BG_TOP, BG_BOTTOM, BG_BOTTOM]))
	var s := _scale
	# A soft pool of light behind the tree.
	var centre := _to_screen(Vector2(800, 430))
	for i in 10:
		var k := 1.0 - i / 10.0
		draw_circle(centre, (120.0 + 560.0 * k) * s, Color(0.12, 0.3, 0.55, 0.012))
	# Faint blueprint grid.
	var step := 40.0
	var grid := Color(0.35, 0.55, 0.85, 0.045)
	var x := 0.0
	while x <= DESIGN.x:
		draw_line(_to_screen(Vector2(x, 0)), _to_screen(Vector2(x, DESIGN.y)), grid, 1.0)
		x += step
	var y := 0.0
	while y <= DESIGN.y:
		draw_line(_to_screen(Vector2(0, y)), _to_screen(Vector2(DESIGN.x, y)), grid, 1.0)
		y += step
	# Vignette edges.
	var edge := Color(0, 0, 0, 0.0)
	var dark := Color(0, 0, 0, 0.45)
	var band := 140.0 * s
	draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(band, 0), Vector2(band, size.y), Vector2(0, size.y)]),
		PackedColorArray([dark, edge, edge, dark]))
	draw_polygon(PackedVector2Array([Vector2(size.x - band, 0), Vector2(size.x, 0), Vector2(size.x, size.y),
		Vector2(size.x - band, size.y)]), PackedColorArray([edge, dark, dark, edge]))


## A neon wire: wide faint passes for the glow and a bright thin core.
func _glow_line(a: Vector2, b: Vector2, col: Color, width: float, strength: float) -> void:
	var s := _scale
	draw_line(a, b, Color(col, 0.05 * strength), width * 6.0 * s, true)
	draw_line(a, b, Color(col, 0.1 * strength), width * 3.5 * s, true)
	draw_line(a, b, Color(col, 0.3 * strength), width * 1.8 * s, true)
	draw_line(a, b, Color(col.lerp(Color.WHITE, 0.45), 0.95 * strength), width * 0.7 * s, true)


func _halo(p: Vector2, r: float, col: Color, strength: float) -> void:
	draw_circle(p, r * 2.3, Color(col, 0.035 * strength))
	draw_circle(p, r * 1.75, Color(col, 0.06 * strength))
	draw_circle(p, r * 1.35, Color(col, 0.1 * strength))


func _draw_hubs() -> void:
	var s := _scale
	var blue := Color(0.55, 0.78, 1.0)
	# Trunk: the points you have to spend.
	var t := _to_screen(TRUNK)
	var gold := Color(1.0, 0.86, 0.45)
	_halo(t, 40.0 * s, gold, 0.9 + 0.3 * sin(_time * 2.0))
	draw_circle(t, 40.0 * s, Color(0.05, 0.06, 0.1))
	draw_arc(t, 40.0 * s, 0.0, TAU, 64, Color(gold, 0.85), 2.5 * s, true)
	draw_arc(t, 48.0 * s, _time * 0.8, _time * 0.8 + 1.3, 24, Color(gold, 0.7), 2.0 * s, true)
	draw_arc(t, 48.0 * s, _time * 0.8 + PI, _time * 0.8 + PI + 1.3, 24, Color(gold, 0.7), 2.0 * s, true)
	_text(t + Vector2(0, 11 * s), "%d" % skills.points, 32, gold.lerp(Color.WHITE, 0.3), true, _bold)
	_plate(t + Vector2(0, 72 * s), "POINTS", 12)
	_glow_text(t + Vector2(0, 72 * s), "POINTS", 12, gold, true, _caps)

	# Crown: where the evolutions branch off.
	var c := _to_screen(CROWN)
	var chosen := skills.evolution()
	var col := COLORS[chosen] as Color if chosen != "" else blue
	_halo(c, 22.0 * s, col, 1.0)
	draw_circle(c, 22.0 * s, Color(0.05, 0.06, 0.1))
	draw_arc(c, 22.0 * s, 0.0, TAU, 48, Color(col, 0.85), 2.5 * s, true)
	draw_arc(c, 29.0 * s, -_time, -_time + 1.6, 24, Color(col, 0.6), 2.0 * s, true)
	draw_circle(c, 6.0 * s, col.lerp(Color.WHITE, 0.4))
	var label := "EVOLVE  ·  CHOOSE ONE AT 4 M"
	if chosen != "":
		label = "EVOLVED  ·  %s" % String(Skills.DEFS[chosen]["name"]).to_upper()
	_plate(c + Vector2(0, 52 * s), label, 12)
	_glow_text(c + Vector2(0, 52 * s), label, 12, col, true, _caps)


func _draw_node(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var s := _scale
	var p := _to_screen(d["at"])
	var r := _radius(id) * s
	var col := _color(id)
	var lvl := skills.level(id)
	var max_l := int(d["max"])
	var can_buy := skills.blocker(id) == ""
	var closed := _closed(id)
	var is_evo: bool = id in Skills.EVOLUTIONS
	var hovered := id == _hover
	var pulse := 0.5 + 0.5 * sin(_time * 3.5 + p.x * 0.01)

	# Halo and body.
	if lvl > 0:
		_halo(p, r, col, 1.4 if lvl >= max_l else 1.0)
	elif can_buy:
		_halo(p, r, col, 0.5 + 0.6 * pulse)
	if hovered:
		_halo(p, r, Color.WHITE, 0.6)
	var fill := Color(0.035, 0.045, 0.08)
	if lvl > 0:
		fill = Color(col.darkened(0.7), 1.0)
	draw_circle(p, r, fill)
	if lvl > 0:  # A lit inner disc that fills up with each level.
		draw_circle(p, r * (0.45 + 0.4 * float(lvl) / max_l), Color(col, 0.22))

	# Rings.
	var ring := Color(col, 0.35)
	var ring_w := 1.5
	if closed:
		ring = Color(col, 0.12)
	elif lvl > 0:
		ring = col.lerp(Color.WHITE, 0.2)
		ring_w = 2.5
	elif can_buy:
		ring = Color(col.lerp(Color.WHITE, 0.25 * pulse), 0.75 + 0.25 * pulse)
		ring_w = 2.5
	if hovered:
		ring = Color.WHITE
		ring_w = 3.0
	draw_arc(p, r, 0.0, TAU, 48, ring, ring_w * s, true)
	if is_evo:  # Evolutions wear a second, broken ring.
		var outer := Color(ring, ring.a * 0.7)
		for i in 4:
			var a := i * TAU / 4.0 + _time * (0.4 if can_buy or lvl > 0 else 0.0)
			draw_arc(p, r + 7.0 * s, a + 0.2, a + TAU / 4.0 - 0.2, 16, outer, 1.5 * s, true)
	if _flash.has(id):  # Burst ring just after learning.
		var f: float = _flash[id]
		draw_arc(p, r + (1.0 - f) * 40.0 * s, 0.0, TAU, 48, Color(col.lerp(Color.WHITE, 0.5), f), 3.0 * s * f + 1.0, true)

	# Glyph.
	var glyph_col := Color.WHITE if lvl > 0 else (col.lerp(Color.WHITE, 0.5) if can_buy else Color(DIM, 0.45 if closed else 0.8))
	_text(p + Vector2(0, (7 if is_evo else 6) * s), _glyph(id), 17 if is_evo else 14, glyph_col, true, _bold)

	# Level segments under the node.
	var seg_w := 10.0 * s
	var gap := 3.0 * s
	var total := max_l * seg_w + (max_l - 1) * gap
	var sx := p.x - total * 0.5
	var sy := p.y + r + (11.0 if is_evo else 6.0) * s
	for i in max_l:
		var rect := Rect2(Vector2(sx + i * (seg_w + gap), sy), Vector2(seg_w, 3.0 * s))
		if i < lvl:
			draw_rect(rect.grow(1.5 * s), Color(col, 0.25))
			draw_rect(rect, col.lerp(Color.WHITE, 0.3))
		else:
			draw_rect(rect, Color(col, 0.08 if closed else 0.22))

	# Name.
	var name_col := INK if (lvl > 0 or can_buy) else Color(DIM, 0.4 if closed else 0.85)
	if hovered:
		name_col = Color.WHITE
	var label := String(d["name"]).to_upper()
	var lfs := maxi(int((11 if is_evo else 9) * s), 8)
	var lw := _caps.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x
	var plate := StyleBoxFlat.new()  # A dark plate, so wires pass cleanly behind the name.
	plate.bg_color = Color(BG_TOP, 0.9)
	plate.set_corner_radius_all(int(4 * s))
	draw_style_box(plate, Rect2(Vector2(p.x - lw * 0.5 - 5 * s, sy + 6.0 * s), Vector2(lw + 10 * s, lfs + 6.0 * s)))
	_text(Vector2(p.x, sy + 18.0 * s), label, 11 if is_evo else 9, name_col, true, _caps)


func _section(at: Vector2, title: String, col: Color) -> void:
	var s := _scale
	var p := _to_screen(at)
	_glow_text(p, title, 16, col, true, _caps)
	var w := _caps.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(16 * s), 8)).x
	var y := p.y + 9.0 * s
	draw_line(Vector2(p.x - w * 0.5, y), Vector2(p.x + w * 0.5, y), Color(col, 0.6), 1.5 * s, true)
	draw_line(Vector2(p.x - w * 0.5 - 24 * s, y), Vector2(p.x - w * 0.5 - 4 * s, y), Color(col, 0.2), 1.0 * s)
	draw_line(Vector2(p.x + w * 0.5 + 4 * s, y), Vector2(p.x + w * 0.5 + 24 * s, y), Color(col, 0.2), 1.0 * s)


func _draw_header() -> void:
	var s := _scale
	var cyan := Color(0.4, 0.85, 1.0)
	# Title block on the left.
	var left := _offset.x + 32 * s
	draw_rect(Rect2(Vector2(left, _offset.y + 26 * s), Vector2(3 * s, 46 * s)), cyan)
	draw_rect(Rect2(Vector2(left - 2 * s, _offset.y + 26 * s), Vector2(7 * s, 46 * s)), Color(cyan, 0.2))
	_glow_text(Vector2(left + 16 * s, _offset.y + 52 * s), "SKILL TREE", 26, cyan, false, _caps)
	_text(Vector2(left + 16 * s, _offset.y + 72 * s), "1 point per meter grown, 1 per 4 offerings",
		12, Color(DIM, 0.95), false, _font)

	# Points pill beside the close button.
	var pill_text := "%d  POINT%s" % [skills.points, "" if skills.points == 1 else "S"]
	var fs := maxi(int(13 * s), 8)
	var tw := _caps.get_string_size(pill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pill_h := 32.0 * s
	var pill := Rect2(Vector2(_to_screen(CLOSE_AT).x - 40 * s - tw - 36 * s, _to_screen(CLOSE_AT).y - pill_h * 0.5),
		Vector2(tw + 36 * s, pill_h))
	var gold := Color(1.0, 0.86, 0.45)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.08, 0.07, 0.03, 0.9)
	box.border_color = Color(gold, 0.8 if skills.points > 0 else 0.3)
	box.set_border_width_all(maxi(int(1.5 * s), 1))
	box.set_corner_radius_all(int(pill_h * 0.5))
	box.shadow_color = Color(gold, 0.25 if skills.points > 0 else 0.0)
	box.shadow_size = int(10 * s)
	draw_style_box(box, pill)
	draw_string(_caps, pill.position + Vector2(18 * s, pill_h * 0.5 + fs * 0.36), pill_text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, fs, gold if skills.points > 0 else Color(gold, 0.5))

	# Close button.
	var c := _to_screen(CLOSE_AT)
	var r := 18.0 * s
	var col := Color(1.0, 0.4, 0.5) if _close_hover else Color(0.6, 0.72, 0.9)
	if _close_hover:
		_halo(c, r, col, 1.0)
	draw_circle(c, r, Color(0.05, 0.06, 0.1))
	draw_arc(c, r, 0.0, TAU, 40, Color(col, 0.9), 2.0 * s, true)
	var k := 6.0 * s
	draw_line(c + Vector2(-k, -k), c + Vector2(k, k), col.lerp(Color.WHITE, 0.3), 2.0 * s, true)
	draw_line(c + Vector2(k, -k), c + Vector2(-k, k), col.lerp(Color.WHITE, 0.3), 2.0 * s, true)

	# A thin rule under the header.
	var y := _offset.y + 92 * s
	draw_line(Vector2(left, y), Vector2(left + 220 * s, y), Color(cyan, 0.35), 1.0 * s)


func _draw_footer() -> void:
	var s := _scale
	var y := 872.0
	# Legend, bottom left.
	var x := 36.0
	var items := [["LEARNED", 2], ["AVAILABLE", 1], ["LOCKED", 0]]
	var col := Color(0.4, 0.85, 1.0)
	for item in items:
		var p := _to_screen(Vector2(x + 6, y - 4))
		match int(item[1]):
			2:
				draw_circle(p, 6 * s, Color(col.darkened(0.6), 1.0))
				draw_arc(p, 6 * s, 0, TAU, 24, col, 2 * s, true)
			1:
				draw_circle(p, 6 * s, Color(0.035, 0.045, 0.08))
				draw_arc(p, 6 * s, 0, TAU, 24, Color(col, 0.6 + 0.4 * sin(_time * 3.5)), 2 * s, true)
			_:
				draw_arc(p, 6 * s, 0, TAU, 24, Color(col, 0.3), 1.5 * s, true)
		_text(_to_screen(Vector2(x + 18, y)), item[0], 9, Color(DIM, 0.95), false, _caps)
		x += 112.0
	# Controls, bottom right.
	_text(_to_screen(Vector2(1564, y)), "LEFT CLICK  LEARN     RIGHT CLICK / K / ESC  CLOSE", 9, Color(DIM, 0.95), false,
		_caps, true)


## Short letters inside each node.
func _glyph(id: String) -> String:
	var words: PackedStringArray = Skills.DEFS[id]["name"].split(" ")
	var g := ""
	for w in words:
		if w.length() > 0 and g.length() < 2 and w != "the":
			g += w[0]
	return g.to_upper()


func _kind(id: String) -> String:
	var desc: String = Skills.DEFS[id]["desc"]
	if desc.begins_with("EVOLVE."):
		return "EVOLUTION"
	if desc.begins_with("NEW POWER."):
		return "POWER"
	return "PASSIVE"


func _draw_tooltip(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var s := _scale
	var col := _color(id)
	var w := 380.0 * s
	var pad := 18.0 * s
	var lvl := skills.level(id)
	var block := skills.blocker(id)
	var body: String = d["desc"]
	for prefix in ["NEW POWER. ", "EVOLVE. "]:
		if body.begins_with(prefix):
			body = body.substr(prefix.length())
	var cost := int(d["cost"])
	var foot := "CLICK TO LEARN  ·  %d POINT%s" % [cost, "" if cost == 1 else "S"] if block == "" else block
	if lvl >= int(d["max"]):
		foot = "FULLY GROWN"
	var body_fs := maxi(int(14 * s), 8)
	var wrapped := _font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, body_fs)
	var foot_fs := maxi(int(10 * s), 8)
	var foot_size := _caps.get_multiline_string_size(foot, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, foot_fs)
	var h := 76.0 * s + wrapped.y + 26.0 * s + foot_size.y
	var node := _to_screen(d["at"])
	var at := node + Vector2(46 * s, -h * 0.5)
	if at.x + w > size.x - 12:
		at.x = node.x - 46 * s - w
	at.y = clampf(at.y, 12, size.y - h - 12)
	var rect := Rect2(at, Vector2(w, h))

	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.05, 0.1, 0.95)
	box.border_color = Color(col, 0.85)
	box.set_border_width_all(maxi(int(1.5 * s), 1))
	box.set_corner_radius_all(int(10 * s))
	box.shadow_color = Color(col, 0.28)
	box.shadow_size = int(18 * s)
	draw_style_box(box, rect)
	# Accent bar along the top.
	draw_rect(Rect2(at + Vector2(pad, 0), Vector2(w - pad * 2, 2.0 * s)), Color(col.lerp(Color.WHITE, 0.3), 0.9))

	# Kind tag.
	var tag := _kind(id)
	var tag_fs := maxi(int(9 * s), 8)
	var tag_w := _caps.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs).x + 16 * s
	var tag_rect := Rect2(at + Vector2(pad, 16 * s), Vector2(tag_w, 18 * s))
	var tag_box := StyleBoxFlat.new()
	tag_box.bg_color = Color(col, 0.14)
	tag_box.border_color = Color(col, 0.6)
	tag_box.set_border_width_all(1)
	tag_box.set_corner_radius_all(int(9 * s))
	draw_style_box(tag_box, tag_rect)
	draw_string(_caps, tag_rect.position + Vector2(8 * s, 13 * s), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs, col)
	# Level, right aligned.
	var lvl_text := "LEVEL %d / %d" % [lvl, d["max"]]
	var lvl_w := _caps.get_string_size(lvl_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs).x
	draw_string(_caps, at + Vector2(w - pad - lvl_w, 29 * s), lvl_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs, Color(DIM, 1.0))

	# Name and body.
	var name_fs := maxi(int(20 * s), 8)
	draw_string(_bold, at + Vector2(pad, 60 * s), d["name"], HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs,
		col.lerp(Color.WHITE, 0.55))
	draw_multiline_string(_font, at + Vector2(pad, 84 * s), body, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, body_fs, -1,
		Color(INK, 0.92))
	# Footer, under a divider.
	var fy := at.y + 76.0 * s + wrapped.y + 6.0 * s
	draw_line(Vector2(at.x + pad, fy), Vector2(at.x + w - pad, fy), Color(col, 0.25), 1.0)
	var foot_col := OK if block == "" else (Color(col, 0.9) if lvl >= int(d["max"]) else WARN)
	draw_multiline_string(_caps, Vector2(at.x + pad, fy + 18.0 * s), foot, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, foot_fs,
		-1, foot_col)


## A dark plate behind centred caps text, so wires pass cleanly behind it.
func _plate(baseline: Vector2, text: String, font_size: int) -> void:
	var s := _scale
	var fs := maxi(int(font_size * s), 8)
	var w := _caps.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(BG_TOP, 0.92)
	plate.set_corner_radius_all(int(4 * s))
	draw_style_box(plate, Rect2(Vector2(baseline.x - w * 0.5 - 8 * s, baseline.y - fs - 3 * s), Vector2(w + 16 * s, fs + 9 * s)))


## Text with a soft neon bloom behind it.
func _glow_text(pos: Vector2, text: String, font_size: int, color: Color, centered: bool, font: Font) -> void:
	var s := _scale
	for o in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
		_text(pos + o * s * 1.4, text, font_size, Color(color, 0.12), centered, font)
	_text(pos, text, font_size, color.lerp(Color.WHITE, 0.35), centered, font)


func _text(pos: Vector2, text: String, font_size: int, color: Color, centered: bool, font: Font = null,
		right := false) -> void:
	if font == null:
		font = _font
	var fs := maxi(int(font_size * _scale), 8)
	if centered or right:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		pos.x -= width * (1.0 if right else 0.5)
	draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
