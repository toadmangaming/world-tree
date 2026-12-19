class_name SkillPanel
extends Control
## The skill tree, drawn as a tree: roots skills spread below the trunk, Canopy on the left, Spirit
## on the right, and the four evolutions in the crown. Each skill is a node joined to the skill it
## needs. Hover a node to read it, click to grow it. Laid out in a 1600 x 900 design space and
## scaled to the window.

signal close_requested

const DESIGN := Vector2(1600, 900)
const TRUNK := Vector2(800, 590)
const CROWN := Vector2(800, 310)
const RADIUS := 25.0
const EVO_RADIUS := 31.0
const COLORS := {
	"Roots": Color(0.82, 0.62, 0.38),
	"Canopy": Color(0.5, 0.86, 0.38),
	"Spirit": Color(0.62, 0.72, 1.0),
	"evo_death": Color(0.66, 0.5, 0.78),
	"evo_storm": Color(0.45, 0.72, 1.0),
	"evo_sun": Color(1.0, 0.8, 0.3),
	"evo_spore": Color(0.86, 0.5, 0.9),
}

var skills: Skills
var _hover := ""
var _scale := 1.0
var _offset := Vector2.ZERO
var _font: Font
var _time := 0.0


func setup(p_skills: Skills) -> void:
	skills = p_skills
	skills.changed.connect(queue_redraw)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = ThemeDB.fallback_font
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
	if visible:
		_time += delta
		queue_redraw()  # Gentle pulse on skills you can afford.


## Which skill tree branch colour a node uses.
func _color(id: String) -> Color:
	var d: Dictionary = Skills.DEFS[id]
	if d["branch"] != "Evolution":
		return COLORS[d["branch"]]
	var root := id
	while not root in Skills.EVOLUTIONS:
		root = Skills.DEFS[root]["needs"]
	return COLORS[root]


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


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var found := ""
		for id in Skills.DEFS:
			if event.position.distance_to(_to_screen(Skills.DEFS[id]["at"])) <= _radius(id) * _scale + 4.0:
				found = id
				break
		if found != _hover:
			_hover = found
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if _hover != "":
				skills.buy(_hover)
				queue_redraw()
			elif event.position.distance_to(_to_screen(Vector2(1535, 50))) < 26.0 * _scale:
				close_requested.emit()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			close_requested.emit()
	accept_event()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.03, 0.04, 0.03, 0.97))
	var s := _scale
	# The tree itself: a trunk from the roots up to the crown.
	var bark := Color(0.32, 0.24, 0.16)
	draw_line(_to_screen(TRUNK + Vector2(0, 80)), _to_screen(CROWN), bark, 26.0 * s)
	draw_circle(_to_screen(TRUNK), 34.0 * s, bark.lightened(0.1))
	draw_circle(_to_screen(CROWN), 22.0 * s, bark.lightened(0.1))
	_text(_to_screen(CROWN) + Vector2(0, 56 * s), "EVOLVE: choose one, from 4 m", 14, Color(1, 1, 1, 0.8), true)

	# Branches: a line from each skill to the one it grows from.
	for id in Skills.DEFS:
		var from := _to_screen(_parent_point(id))
		var to := _to_screen(Skills.DEFS[id]["at"])
		var owned := skills.has(id)
		var parent_owned: bool = Skills.DEFS[id]["needs"] == "" or skills.has(Skills.DEFS[id]["needs"])
		var col := _color(id) if owned else (Color(0.5, 0.45, 0.38, 0.8) if parent_owned else Color(0.3, 0.28, 0.25, 0.6))
		draw_line(from, to, col, (6.0 if owned else 3.0) * s, true)

	# Nodes.
	var chosen := skills.evolution()
	for id in Skills.DEFS:
		var d: Dictionary = Skills.DEFS[id]
		var p := _to_screen(d["at"])
		var r := _radius(id) * s
		var col := _color(id)
		var lvl := skills.level(id)
		var block := skills.blocker(id)
		var closed_path: bool = chosen != "" and d["branch"] == "Evolution" and _color(id) != COLORS[chosen]
		var fill := Color(0.09, 0.09, 0.08)
		if lvl > 0:
			fill = col.darkened(0.35)
		elif closed_path:
			fill = Color(0.06, 0.06, 0.06)
		draw_circle(p, r, fill)
		var ring := col.darkened(0.55)
		var ring_w := 2.0
		if block == "":
			ring = col.lerp(Color.WHITE, 0.35 + 0.25 * sin(_time * 4.0))
			ring_w = 4.0
		elif lvl > 0:
			ring = col
			ring_w = 3.0
		if id == _hover:
			ring = Color.WHITE
			ring_w = 4.0
		draw_arc(p, r, 0.0, TAU, 40, ring, ring_w * s, true)
		var max_l := int(d["max"])
		if max_l > 1:
			for i in max_l:  # Level pips around the node.
				var a := -PI * 0.5 + (i - (max_l - 1) * 0.5) * 0.45
				var pip := p + Vector2(cos(a), sin(a)) * (r + 7.0 * s)
				draw_circle(pip, 3.6 * s, col if i < lvl else Color(0.25, 0.25, 0.22))
		var mark := _glyph(id)
		_text(p + Vector2(0, 6 * s), mark, 17 if id in Skills.EVOLUTIONS else 15,
			Color.WHITE if lvl > 0 or block == "" else Color(0.6, 0.6, 0.55), true)
		var name_col := Color(0.95, 0.93, 0.85) if not closed_path else Color(0.45, 0.45, 0.42)
		_text(p + Vector2(0, r + 18 * s), d["name"], 14 if id in Skills.EVOLUTIONS else 12, name_col, true)

	# Points, on the trunk, drawn over the branches.
	draw_circle(_to_screen(TRUNK), 30.0 * s, Color(0.22, 0.16, 0.1))
	_text(_to_screen(TRUNK) + Vector2(0, 9 * s), "%d" % skills.points, 26, Color(1, 0.92, 0.6), true)
	_text(_to_screen(TRUNK) + Vector2(0, 50 * s), "points to spend", 13, Color(1, 0.92, 0.6, 0.9), true)

	# Branch titles.
	_text(_to_screen(Vector2(170, 500)), "CANOPY", 18, COLORS["Canopy"], true)
	_text(_to_screen(Vector2(1430, 500)), "SPIRIT", 18, COLORS["Spirit"], true)
	_text(_to_screen(Vector2(800, 885)), "ROOTS", 18, COLORS["Roots"], true)

	# Title, close button and help.
	_text(Vector2(24 * s + _offset.x, 44 * s + _offset.y), "Skill Tree", 30, Color(0.92, 0.95, 0.8), false)
	_text(Vector2(24 * s + _offset.x, 72 * s + _offset.y),
		"1 point per meter of height, 1 per 4 offerings.  Click a glowing node to grow it.", 14, Color(1, 1, 1, 0.65), false)
	var close_at := _to_screen(Vector2(1535, 50))
	draw_circle(close_at, 22.0 * s, Color(0.2, 0.2, 0.18))
	_text(close_at + Vector2(0, 7 * s), "X", 20, Color.WHITE, true)
	_text(close_at + Vector2(0, 42 * s), "K / Esc", 12, Color(1, 1, 1, 0.6), true)

	if _hover != "":
		_draw_tooltip(_hover)


## Short letters inside each node.
func _glyph(id: String) -> String:
	var words: PackedStringArray = Skills.DEFS[id]["name"].split(" ")
	var g := ""
	for w in words:
		if w.length() > 0 and g.length() < 2 and w != "the":
			g += w[0]
	return g.to_upper()


func _draw_tooltip(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var s := _scale
	var w := 360.0 * s
	var lvl := skills.level(id)
	var block := skills.blocker(id)
	var head := "%s   %d/%d" % [d["name"], lvl, d["max"]]
	var foot := "Click to grow it (%d point%s)" % [d["cost"], "" if int(d["cost"]) == 1 else "s"] if block == "" else block
	var body: String = d["desc"]
	var font_size := int(14 * s)
	var wrapped := _font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, w - 24 * s, font_size)
	var h := wrapped.y + 70.0 * s
	var at := _to_screen(d["at"]) + Vector2(40 * s, -h * 0.5)
	if at.x + w > size.x - 10:
		at.x = _to_screen(d["at"]).x - 40 * s - w
	at.y = clampf(at.y, 10, size.y - h - 10)
	draw_rect(Rect2(at, Vector2(w, h)), Color(0.08, 0.09, 0.07, 0.97))
	draw_rect(Rect2(at, Vector2(w, h)), _color(id), false, 2.0)
	draw_string(_font, at + Vector2(12 * s, 24 * s), head, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * s), _color(id).lightened(0.3))
	draw_multiline_string(_font, at + Vector2(12 * s, 46 * s), body, HORIZONTAL_ALIGNMENT_LEFT, w - 24 * s, font_size, -1,
		Color(0.92, 0.92, 0.88))
	draw_string(_font, at + Vector2(12 * s, h - 12 * s), foot, HORIZONTAL_ALIGNMENT_LEFT, w - 24 * s, int(13 * s),
		Color(0.6, 1.0, 0.6) if block == "" else Color(1.0, 0.7, 0.5))


func _text(pos: Vector2, text: String, font_size: int, color: Color, centered: bool) -> void:
	var fs := maxi(int(font_size * _scale), 8)
	if centered:
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		pos.x -= width * 0.5
	draw_string(_font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
