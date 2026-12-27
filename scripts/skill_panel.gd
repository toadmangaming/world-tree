class_name SkillPanel
extends Control
## The skill tree: a large neon map you can drag around and zoom. Roots skills spread below the trunk,
## Canopy on the left, Spirit on the right, and the four evolutions in the crown.
##
## Fog of war: you see the skills you own and the ones you can learn. One step past them shows only as
## a padlock, and anything deeper stays hidden in drifting fog until you get closer. The four
## evolutions always show, so there is something to aim for; the skills behind them stay hidden
## until you evolve.
##
## Passives are circles, powers are diamonds and evolutions are hexagons. Hover a skill to read it,
## click to learn it. Drag (left, right or middle) to move, wheel to zoom at the cursor.

signal close_requested

const DESIGN := Vector2(1600, 900)
const CENTER := Vector2(800, 450)
const SPREAD := 1.3  ## The map is laid out this much wider than the screen, so it pans.
const TRUNK := Vector2(800, 590)
const CROWN := Vector2(800, 334)
const BUS_Y := 302.0  ## The evolution wires run along this line, under the evolution names.
const RADIUS := {"PASSIVE": 21.0, "POWER": 26.0, "EVOLUTION": 32.0}
const ZOOM_MIN := 0.45
const ZOOM_MAX := 1.8
const DRAG_START := 6.0  ## Pixels the mouse must move before a press becomes a drag (and never buys).
const EASE := 20.0  ## How quickly the view glides to where it's going.
const EASE_DRAG := 28.0
const BUY_TIME := 0.62  ## Seconds of the light pulse after learning a skill.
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
const LOCK := Color(0.42, 0.48, 0.65)
const BG_TOP := Color(0.02, 0.025, 0.06)
const BG_BOTTOM := Color(0.03, 0.05, 0.09)
const OK := Color(0.45, 1.0, 0.7)
const WARN := Color(1.0, 0.55, 0.5)
const CYAN := Color(0.4, 0.85, 1.0)
const GOLD := Color(1.0, 0.86, 0.45)
const FOG_SHADER := preload("res://scripts/skill_fog.gdshader")

enum Seen { HIDDEN, LOCKED, REVEALED }

var skills: Skills
var _hover := ""
var _close_hover := false
var _scale := 1.0
var _zoom := 1.0
var _cam := Vector2.ZERO  ## Map point (spread design space) at the centre of the screen.
var _zoom_to := 1.0
var _cam_to := Vector2.ZERO
var _font: Font
var _bold: FontVariation
var _caps: FontVariation
var _time := 0.0
var _buys: Array[Dictionary] = []  # {"id", "t", "opened"}: light pulses after learning a skill.
var _grow := {}  # Skill id -> 0..1, eases up while hovered.
var _press_pos := Vector2.ZERO
var _pressed := -1  # Mouse button held down, or -1.
var _dragging := false
var _stars: Array[Vector3] = []  # x, y in 0..1, layer (0 or 1).
var _fog := ColorRect.new()
var _fog_mat := ShaderMaterial.new()
var _overlay := Control.new()
var _ci: CanvasItem = self  # Where the draw helpers draw: the map itself, or the overlay above the fog.
var _bounds := Rect2()
var _glow_tex: GradientTexture2D  ## A soft radial spot, drawn as one quad for every halo and glow.


func setup(p_skills: Skills) -> void:
	skills = p_skills
	skills.changed.connect(queue_redraw)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	_font = ThemeDB.fallback_font
	_bold = FontVariation.new()
	_bold.base_font = _font
	_bold.variation_embolden = 0.7
	_caps = FontVariation.new()
	_caps.base_font = _font
	_caps.variation_embolden = 0.5
	_caps.spacing_glyph = 3
	# Fog above the map, then an overlay above the fog for the header, labels and tooltips.
	_fog_mat.shader = FOG_SHADER
	_fog.material = _fog_mat
	_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fog)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_overlay)
	add_child(_overlay)
	_bounds = Rect2(_at(TRUNK), Vector2.ZERO)
	for id in Skills.DEFS:
		_bounds = _bounds.expand(_at(Skills.DEFS[id]["at"]))
	_bounds = _bounds.grow(70.0)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
	_glow_tex = GradientTexture2D.new()
	_glow_tex.gradient = g
	_glow_tex.fill = GradientTexture2D.FILL_RADIAL
	_glow_tex.fill_from = Vector2(0.5, 0.5)
	_glow_tex.fill_to = Vector2(1.0, 0.5)
	_glow_tex.width = 128
	_glow_tex.height = 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 160:
		_stars.append(Vector3(rng.randf(), rng.randf(), 0.0 if i < 100 else 1.0))
	resized.connect(_layout)
	_layout()
	fit_view(true)


## Called each time the panel opens.
func refresh() -> void:
	_layout()
	fit_view(true)
	queue_redraw()


## Frames everything you know about (owned, learnable and padlocked skills) on screen.
func fit_view(instant := false) -> void:
	var r := _known_bounds().grow_individual(40.0, 40.0, 40.0, 120.0)  # Extra room below for the names and the ROOTS title.
	# The clear area between the header (top 118) and the footer and minimap (bottom 70).
	var room := Vector2(DESIGN.x * 0.9, DESIGN.y - 118.0 - 70.0)
	_zoom_to = clampf(minf(room.x / r.size.x, room.y / r.size.y), ZOOM_MIN, 1.0)
	var middle_y := (118.0 + DESIGN.y - 70.0) * 0.5  # Where that clear area's middle sits on screen.
	_cam_to = r.get_center() - Vector2(0, (middle_y - DESIGN.y * 0.5) / _zoom_to)
	if instant:
		_zoom = _zoom_to
		_cam = _cam_to


func _layout() -> void:
	_scale = minf(size.x / DESIGN.x, size.y / DESIGN.y)


## A design-space point spread out over the larger map.
func _at(p: Vector2) -> Vector2:
	return CENTER + (p - CENTER) * SPREAD


## Map point (spread design space) to panel pixels.
func _to_screen(p: Vector2) -> Vector2:
	return size * 0.5 + (p - _cam) * _scale * _zoom


func _to_map(screen: Vector2) -> Vector2:
	return _cam + (screen - size * 0.5) / (_scale * _zoom)


func _node_screen(id: String) -> Vector2:
	return _to_screen(_at(Skills.DEFS[id]["at"]))


## Fixed-layout point (unscaled 1600 x 900 screen design) to panel pixels, for the header and footer.
func _ui(p: Vector2) -> Vector2:
	return (size - DESIGN * _scale) * 0.5 + p * _scale


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	var k := 1.0 - exp(-(EASE_DRAG if _dragging else EASE) * delta)
	_zoom = lerpf(_zoom, _zoom_to, k)
	_cam = _cam.lerp(_cam_to, k)
	for b in _buys:
		b["t"] += delta
	_buys = _buys.filter(func(b): return b["t"] < BUY_TIME)
	for id in Skills.DEFS:
		var g: float = move_toward(_grow.get(id, 0.0), 1.0 if id == _hover else 0.0, delta * 7.0)
		if g > 0.0:
			_grow[id] = g
		else:
			_grow.erase(id)
	_update_fog()
	queue_redraw()
	_overlay.queue_redraw()


# --- What the player knows -------------------------------------------------------------------

func _seen(id: String) -> int:
	var d: Dictionary = Skills.DEFS[id]
	if skills.has(id):
		return Seen.REVEALED
	if id in Skills.EVOLUTIONS:
		return Seen.LOCKED if _closed(id) else Seen.REVEALED
	if d["branch"] == "Evolution" and not skills.has(_evo_root(id)):
		return Seen.HIDDEN  # An evolution's own skills stay secret until you take it.
	if d["needs"] == "" or skills.has(d["needs"]):
		return Seen.REVEALED
	return Seen.LOCKED if _seen(d["needs"]) == Seen.REVEALED else Seen.HIDDEN


## Spread-space bounds of the known skills in one branch.
func _branch_bounds(branch: String) -> Rect2:
	var r := Rect2(_at(TRUNK), Vector2.ZERO)
	for id in Skills.DEFS:
		if Skills.DEFS[id]["branch"] == branch and _seen(id) != Seen.HIDDEN:
			r = r.expand(_at(Skills.DEFS[id]["at"]))
	return r


func _known_bounds() -> Rect2:
	var r := Rect2(_at(TRUNK), Vector2.ZERO).expand(_at(CROWN))
	for id in Skills.DEFS:
		if _seen(id) != Seen.HIDDEN:
			r = r.expand(_at(Skills.DEFS[id]["at"]))
	return r


func _update_fog() -> void:
	var holes := PackedVector4Array()
	var unit := _scale * _zoom
	var t := _to_screen(_at(TRUNK))
	holes.append(Vector4(t.x, t.y, 200.0 * unit, 1.0))
	var c := _to_screen(_at(CROWN))
	holes.append(Vector4(c.x, c.y, 190.0 * unit, 1.0))
	for id in Skills.DEFS:
		var s := _seen(id)
		if s == Seen.HIDDEN or holes.size() >= 64:
			continue
		var p := _node_screen(id)
		holes.append(Vector4(p.x, p.y, (150.0 if s == Seen.REVEALED else 95.0) * unit, 1.0 if s == Seen.REVEALED else 0.6))
	var count := holes.size()
	while holes.size() < 64:
		holes.append(Vector4.ZERO)
	_fog_mat.set_shader_parameter("holes", holes)
	_fog_mat.set_shader_parameter("hole_count", count)
	_fog_mat.set_shader_parameter("rect_size", size)
	_fog_mat.set_shader_parameter("drift", _to_screen(Vector2.ZERO))
	_fog_mat.set_shader_parameter("zoom", _zoom * _scale)


# --- Skill facts -----------------------------------------------------------------------------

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


func _kind(id: String) -> String:
	var desc: String = Skills.DEFS[id]["desc"]
	if desc.begins_with("EVOLVE."):
		return "EVOLUTION"
	if desc.begins_with("NEW POWER."):
		return "POWER"
	return "PASSIVE"


func _radius(id: String) -> float:
	return RADIUS[_kind(id)] * _scale * _zoom * (1.0 + 0.08 * _grow.get(id, 0.0))


## True for evolution skills on a path the player can no longer take.
func _closed(id: String) -> bool:
	return skills.evolution() != "" and Skills.DEFS[id]["branch"] == "Evolution" and not skills.has(_evo_root(id)) \
		and not skills.second_open()


## The wire from a skill back to what it grows from, as map points.
func _wire(id: String) -> Array[Vector2]:
	var d: Dictionary = Skills.DEFS[id]
	var at := _at(d["at"])
	if id in Skills.EVOLUTIONS:  # Up from the crown, along the bus, then up into the node.
		return [_at(CROWN), _at(Vector2(CROWN.x, BUS_Y)), _at(Vector2(d["at"].x, BUS_Y)), at]
	if d["needs"] != "":
		return [_at(Skills.DEFS[d["needs"]]["at"]), at]
	return [_at(TRUNK), at]


# --- Input -----------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_SPACE, KEY_HOME]:
		fit_view()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _pressed >= 0:
			if not _dragging and event.position.distance_to(_press_pos) > DRAG_START:
				_dragging = true
				_hover = ""
			if _dragging:
				_cam_to -= event.relative / (_scale * _zoom)
				_cam -= event.relative / (_scale * _zoom)
				_clamp_cam()
		if not _dragging:
			_update_hover(event.position)
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			var factor: float = 1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
			var new_zoom: float = clampf(_zoom_to * factor, ZOOM_MIN, ZOOM_MAX)
			# Zoom around the point under the mouse.
			var at: Vector2 = _cam_to + (event.position - size * 0.5) / (_scale * _zoom_to)
			_cam_to = at - (at - _cam_to) * (_zoom_to / new_zoom)
			_zoom_to = new_zoom
			_clamp_cam()
		elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_pressed = event.button_index
				_press_pos = event.position
				_dragging = false
			elif event.button_index == _pressed:
				if not _dragging:
					_click(event.button_index, event.position)
				_pressed = -1
				_dragging = false
				_update_hover(event.position)
	accept_event()


## A press and release without a drag.
func _click(button: int, pos: Vector2) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		close_requested.emit()
		return
	if button != MOUSE_BUTTON_LEFT:
		return
	if _minimap_rect().has_point(pos):
		var r := _minimap_rect()
		_cam_to = _bounds.position + _bounds.size * (pos - r.position) / r.size
		_clamp_cam()
	elif _close_hover:
		close_requested.emit()
	elif _hover != "" and _seen(_hover) == Seen.REVEALED:
		var before := {}
		for id in Skills.DEFS:
			before[id] = _seen(id)
		if skills.buy(_hover):
			var opened: Array[String] = []  # Skills this one just brought out of the fog.
			for id in Skills.DEFS:
				if id != _hover and _seen(id) == Seen.REVEALED and before[id] != Seen.REVEALED:
					opened.append(id)
			_buys.append({"id": _hover, "t": 0.0, "opened": opened})
			if _hover in Skills.EVOLUTIONS:
				fit_view()  # Bring the evolution's newly revealed skills into view.
		queue_redraw()
	elif pos.distance_to(_to_screen(_at(TRUNK))) < 44.0 * _scale * _zoom:
		fit_view()


func _known_ids() -> Array[String]:
	var ids: Array[String] = []
	for id in Skills.DEFS:
		if _seen(id) != Seen.HIDDEN:
			ids.append(id)
	return ids


func _update_hover(pos: Vector2) -> void:
	var found := ""
	if not _minimap_rect().has_point(pos):
		for id in Skills.DEFS:
			if _seen(id) != Seen.HIDDEN and pos.distance_to(_node_screen(id)) <= _radius(id) + 5.0:
				found = id
				break
	_hover = found
	_close_hover = pos.distance_to(_ui(Vector2(1548, 44))) < 24.0 * _scale


## Keeps what you know about within reach of the middle of the screen.
func _clamp_cam() -> void:
	var r := _known_bounds().grow(48.0)
	_cam_to = _cam_to.clamp(r.position, r.end)


# --- Drawing: the map ------------------------------------------------------------------------

func _draw() -> void:
	_ci = self
	_draw_background()
	_draw_wires()
	_draw_hubs()
	for id in Skills.DEFS:
		match _seen(id):
			Seen.REVEALED:
				_draw_node(id)
			Seen.LOCKED:
				_draw_padlock(id)
	_draw_buys()


func _draw_background() -> void:
	var r := Rect2(Vector2.ZERO, size)
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, 0), r.end, Vector2(0, r.end.y)]),
		PackedColorArray([BG_TOP, BG_TOP, BG_BOTTOM, BG_BOTTOM]))
	var unit := _scale * _zoom
	# Stars in two layers that drift slower than the map, for depth.
	var pan := _cam * _scale
	for s in _stars:
		var speed := 0.15 if s.z == 0.0 else 0.35
		var p := Vector2(fposmod(s.x * size.x - pan.x * speed, size.x), fposmod(s.y * size.y - pan.y * speed, size.y))
		var twinkle := 0.5 + 0.5 * sin(_time * 1.3 + s.x * 40.0)
		var d := (1.4 if s.z == 0.0 else 2.2) * _scale
		draw_rect(Rect2(p, Vector2(d, d)), Color(0.7, 0.82, 1.0, (0.18 if s.z == 0.0 else 0.32) * (0.6 + 0.4 * twinkle)))
	# Soft colour glows behind each branch, and faint rings around the trunk.
	for g in [[Vector2(330, 520), "Canopy"], [Vector2(1270, 520), "Spirit"], [Vector2(800, 830), "Roots"]]:
		var p := _to_screen(_at(g[0]))
		_glow(p, 420.0 * unit, Color(COLORS[g[1]], 0.07))
	var t := _to_screen(_at(TRUNK))
	for i in 4:
		draw_arc(t, (150.0 + 120.0 * i) * unit, 0.0, TAU, 96, Color(0.55, 0.75, 1.0, 0.05), 1.0, true)


func _draw_wires() -> void:
	var unit := _scale * _zoom
	# The spine: a lit wire from the roots up through the trunk to the crown.
	_glow_line(_to_screen(_at(TRUNK + Vector2(0, 120))), _to_screen(_at(CROWN)), Color(0.55, 0.75, 1.0), 3.0, 0.55)
	for id in Skills.DEFS:
		var seen := _seen(id)
		if seen == Seen.HIDDEN:
			continue
		var pts := _wire(id)
		var col := _color(id)
		var owned := skills.has(id)
		var can_buy := seen == Seen.REVEALED and skills.blocker(id) == ""
		for i in pts.size() - 1:
			var from := _to_screen(pts[i])
			var to := _to_screen(pts[i + 1])
			if owned:
				_glow_line(from, to, col, 3.0, 1.0)
			elif can_buy:
				_glow_line(from, to, col, 2.0, 0.55)
			elif seen == Seen.REVEALED:
				draw_dashed_line(from, to, Color(col, 0.3), 1.5 * unit, 6.0 * unit)
			else:
				draw_dashed_line(from, to, Color(LOCK, 0.46), 1.5 * unit, 5.0 * unit)
		if id in Skills.EVOLUTIONS:  # A small joint where the wire turns.
			draw_circle(_to_screen(pts[2]), 3.0 * unit, Color(col, 0.9 if owned else 0.35))
		if owned:  # Sap running out along learned wires.
			_draw_bead(pts, col, fmod(_time * 0.45 + float(id.hash() % 100) / 100.0, 1.0), 1.0)


## A bright bead a fraction `t` of the way along a wire.
func _draw_bead(pts: Array[Vector2], col: Color, t: float, size_k: float) -> void:
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	var want := total * clampf(t, 0.0, 1.0)
	for i in pts.size() - 1:
		var seg := pts[i].distance_to(pts[i + 1])
		if want <= seg or i == pts.size() - 2:
			var p := _to_screen(pts[i].lerp(pts[i + 1], clampf(want / maxf(seg, 0.001), 0.0, 1.0)))
			var unit := _scale * _zoom * size_k
			_glow(p, 11.0 * unit, Color(col, 0.55))
			draw_circle(p, 2.6 * unit, col.lerp(Color.WHITE, 0.7))
			return
		want -= seg


## Learning a skill: light runs up the wire, bursts at the skill, then runs on to what it opened.
func _draw_buys() -> void:
	var unit := _scale * _zoom
	for b in _buys:
		var id: String = b["id"]
		var col := _color(id)
		var t: float = b["t"] / BUY_TIME
		if t < 0.45:
			_draw_bead(_wire(id), col, t / 0.45, 1.6)
			continue
		var k := (t - 0.45) / 0.55
		var p := _node_screen(id)
		var r := _radius(id)
		draw_arc(p, r + k * 48.0 * unit, 0.0, TAU, 48, Color(col.lerp(Color.WHITE, 0.5), 1.0 - k), 3.0 * unit * (1.0 - k) + 1.0, true)
		for i in 8:
			var a := i * TAU / 8.0 + 0.2
			var dir := Vector2(cos(a), sin(a))
			draw_line(p + dir * (r + 6.0 * unit + k * 20.0 * unit), p + dir * (r + 16.0 * unit + k * 34.0 * unit),
				Color(col.lerp(Color.WHITE, 0.6), 1.0 - k), 2.0 * unit, true)
		for o in b["opened"]:
			_draw_bead(_wire(o), _color(o), k, 1.2)


## A neon wire: wide faint passes for the glow and a bright thin core.
func _glow_line(a: Vector2, b: Vector2, col: Color, width: float, strength: float) -> void:
	var unit := _scale * _zoom
	_ci.draw_line(a, b, Color(col, 0.11 * strength), width * 2.8 * unit, true)
	_ci.draw_line(a, b, Color(col, 0.32 * strength), width * 1.4 * unit, true)
	_ci.draw_line(a, b, Color(col, 0.94 * strength), width * 0.66 * unit, true)
	_ci.draw_line(a, b, Color(col.lerp(Color.WHITE, 0.76), 0.95 * strength), width * 0.32 * unit, true)


func _halo(p: Vector2, r: float, col: Color, strength: float) -> void:
	_glow(p, r * 2.3, Color(col, minf(0.3 * strength, 1.0)))


## A soft round glow of radius `r`: one textured quad.
func _glow(p: Vector2, r: float, col: Color) -> void:
	_ci.draw_texture_rect(_glow_tex, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)


## The outline of a node: circle for passives, diamond for powers, hexagon for evolutions.
func _shape(kind: String, p: Vector2, r: float, spin: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match kind:
		"POWER":
			for i in 4:
				var a := i * TAU / 4.0 - PI * 0.5 + spin
				pts.append(p + Vector2(cos(a), sin(a)) * r * 1.15)
		"EVOLUTION":
			for i in 6:
				var a := i * TAU / 6.0 - PI * 0.5 + spin
				pts.append(p + Vector2(cos(a), sin(a)) * r)
		_:
			for i in 40:
				var a := i * TAU / 40.0
				pts.append(p + Vector2(cos(a), sin(a)) * r)
	return pts


func _outline(pts: PackedVector2Array, col: Color, width: float) -> void:
	var closed := pts.duplicate()
	closed.append(pts[0])
	_ci.draw_polyline(closed, col, width, true)


func _draw_hubs() -> void:
	var unit := _scale * _zoom
	# Trunk: the points you have to spend. Click it to frame the whole tree again.
	var t := _to_screen(_at(TRUNK))
	_halo(t, 40.0 * unit, GOLD, 0.9 + 0.3 * sin(_time * 2.0))
	draw_circle(t, 40.0 * unit, Color(0.05, 0.06, 0.1))
	draw_circle(t + Vector2(0, -12) * unit, 26.0 * unit, Color(GOLD, 0.05))
	draw_arc(t, 40.0 * unit, 0.0, TAU, 64, Color(GOLD, 0.85), 2.5 * unit, true)
	draw_arc(t, 48.0 * unit, _time * 0.8, _time * 0.8 + 1.3, 24, Color(GOLD, 0.7), 2.0 * unit, true)
	draw_arc(t, 48.0 * unit, _time * 0.8 + PI, _time * 0.8 + PI + 1.3, 24, Color(GOLD, 0.7), 2.0 * unit, true)
	_text(t + Vector2(0, 11 * unit), "%d" % skills.points, 32, GOLD.lerp(Color.WHITE, 0.3), true, _bold, false, unit)
	_plate(t + Vector2(0, 72 * unit), "POINTS", 12, unit)
	_glow_text(t + Vector2(0, 72 * unit), "POINTS", 12, GOLD, true, _caps, unit)

	# Crown: where the evolutions branch off.
	var c := _to_screen(_at(CROWN))
	var chosen := skills.evolution()
	var col := COLORS[chosen] as Color if chosen != "" else Color(0.55, 0.78, 1.0)
	_halo(c, 22.0 * unit, col, 1.0)
	draw_circle(c, 22.0 * unit, Color(0.05, 0.06, 0.1))
	draw_arc(c, 22.0 * unit, 0.0, TAU, 48, Color(col, 0.85), 2.5 * unit, true)
	draw_arc(c, 29.0 * unit, -_time, -_time + 1.6, 24, Color(col, 0.6), 2.0 * unit, true)
	draw_circle(c, 6.0 * unit, col.lerp(Color.WHITE, 0.4))
	var label := "EVOLVE  ·  CHOOSE ONE AT 4 M"
	if chosen != "":
		label = "EVOLVED  ·  %s" % skills.title().to_upper()
		if skills.second_open():
			label = "ELDER  ·  CHOOSE A SECOND PATH"
	_plate(c + Vector2(0, 52 * unit), label, 12, unit)
	_glow_text(c + Vector2(0, 52 * unit), label, 12, col, true, _caps, unit)


func _draw_node(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var unit := _scale * _zoom
	var p := _node_screen(id)
	var r := _radius(id)
	var col := _color(id)
	var kind := _kind(id)
	var lvl := skills.level(id)
	var max_l := int(d["max"])
	var maxed := lvl >= max_l
	var can_buy := skills.blocker(id) == ""
	var closed := _closed(id)
	var hovered := id == _hover
	var pulse := 0.5 + 0.5 * sin(_time * 3.5 + p.x * 0.01)
	var lit := 1.0 if lvl > 0 else (0.3 if can_buy else 0.0)

	# Halo, then a glassy body: dark glass tinted by how lit it is, with a soft light near the top.
	if lit > 0.0:
		_halo(p, r, col, (1.4 if maxed else 1.0) * (lit if lvl > 0 else 0.5 + 0.6 * pulse))
	if hovered:
		_halo(p, r, Color.WHITE, 0.5)
	var body := _shape(kind, p, r)
	var glass := Color(0.064, 0.067, 0.12)
	draw_colored_polygon(body, glass.lerp(col, 0.03 + 0.19 * lit))
	draw_colored_polygon(_shape(kind, p + Vector2(0, -r * 0.3), r * 0.55), Color(col, 0.05 + 0.1 * lit))
	draw_colored_polygon(_shape(kind, p + Vector2(0, -r * 0.35), r * 0.28), Color(Color.WHITE, 0.03 + 0.06 * lit))

	# Rim.
	var rim := Color(col, 0.35)
	var rim_w := 1.5
	if closed:
		rim = Color(col, 0.12)
	elif lvl > 0:
		rim = col.lerp(Color.WHITE, 0.25 + 0.4 * lit)
		rim_w = 2.5
	elif can_buy:
		rim = Color(col.lerp(Color.WHITE, 0.25 * pulse), 0.75 + 0.25 * pulse)
		rim_w = 2.2
	if hovered:
		rim = Color.WHITE
		rim_w = 2.8
	_outline(body, rim, rim_w * unit)
	if maxed:  # A gold ring marks a skill grown as far as it goes.
		_outline(_shape(kind, p, r + 4.5 * unit), Color(GOLD, 0.85), 1.6 * unit)
	if kind != "PASSIVE":  # Powers and evolutions wear a second, turning frame.
		var spin := _time * 0.35 if can_buy or lvl > 0 else 0.0
		_outline(_shape(kind, p, r + (10.0 if maxed else 7.0) * unit, spin), Color(rim, rim.a * 0.4), 1.2 * unit)
	if hovered:  # Focus ring.
		draw_arc(p, r * 1.22, 0.0, TAU, 48, Color(Color.WHITE, 0.35), 1.2 * unit, true)

	# Glyph.
	var glyph_col := Color.WHITE if lvl > 0 else (col.lerp(Color.WHITE, 0.5) if can_buy else Color(DIM, 0.45 if closed else 0.8))
	_symbol(SkillSymbols.for_skill(id), p, r * (0.5 if kind == "PASSIVE" else 0.44), glyph_col, (1.9 if lvl > 0 else 1.6) * unit)

	# Level under the node, then the name, both on a dark plate so wires pass behind them.
	var below := p.y + r + (12.0 if kind != "PASSIVE" else 7.0) * unit
	var text_unit := maxf(unit, 0.8 * _scale)  # Labels stay readable when zoomed out.
	var lvl_text := "%d/%d" % [lvl, max_l]
	_plate(Vector2(p.x, below + 12.0 * text_unit), lvl_text, 11, text_unit)
	_text(Vector2(p.x, below + 12.0 * text_unit), lvl_text, 11, (GOLD if maxed else (col.lerp(Color.WHITE, 0.3) if lvl > 0
		else Color(DIM, 0.9))), true, _caps, false, text_unit)
	var name_col := INK if (lvl > 0 or can_buy) else Color(DIM, 0.4 if closed else 0.85)
	if hovered:
		name_col = Color.WHITE
	var label := String(d["name"]).to_upper()
	var fs := 13 if kind == "EVOLUTION" else 11
	# Zoomed far out, names would crowd each other: show them only on hover (and always for evolutions).
	if _zoom < 0.62 and not hovered and kind != "EVOLUTION":
		return
	_plate(Vector2(p.x, below + 30.0 * text_unit), label, fs, text_unit)
	_text(Vector2(p.x, below + 30.0 * text_unit), label, fs, name_col, true, _caps, false, text_unit)


## A skill one step past what you know: a dim shape with a padlock, no name or level.
func _draw_padlock(id: String) -> void:
	var unit := _scale * _zoom
	var p := _node_screen(id)
	var r := _radius(id)
	var body := _shape(_kind(id), p, r)
	var hovered := id == _hover
	draw_colored_polygon(body, Color(0.035, 0.04, 0.075))
	var col := Color(LOCK, 0.55 if hovered else 0.38)
	_outline(body, col, 1.4 * unit)
	# The padlock: a rounded body and a shackle.
	var k := r / 21.0
	var lock_body := Rect2(p + Vector2(-6.5, -1.0) * k, Vector2(13.0, 10.0) * k)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(LOCK, 0.75 if hovered else 0.55)
	box.set_corner_radius_all(int(maxf(2.0 * k, 1.0)))
	draw_style_box(box, lock_body)
	draw_arc(p + Vector2(0, -1.0) * k, 4.2 * k, PI, TAU, 16, Color(LOCK, 0.75 if hovered else 0.55), 1.8 * k, true)
	draw_circle(p + Vector2(0, 3.5) * k, 1.4 * k, Color(0.035, 0.04, 0.075))


# --- Drawing: above the fog --------------------------------------------------------------------

func _draw_overlay() -> void:
	_ci = _overlay
	var unit := _scale * _zoom
	# Branch titles sit just outside the skills you know of, so they move out as the tree opens up.
	var mid_y := _at(Vector2(0, 520)).y
	_section(_to_screen(Vector2(_branch_bounds("Canopy").position.x - 130.0, mid_y)), "CANOPY", COLORS["Canopy"], unit)
	_section(_to_screen(Vector2(_branch_bounds("Spirit").end.x + 130.0, mid_y)), "SPIRIT", COLORS["Spirit"], unit)
	_section(_to_screen(Vector2(_at(TRUNK).x, _branch_bounds("Roots").end.y + 95.0)), "ROOTS", COLORS["Roots"], unit)
	_draw_header()
	_draw_footer()
	_draw_minimap()
	if _hover != "" and _seen(_hover) != Seen.HIDDEN:
		_draw_tooltip(_hover)
	_ci = self


func _section(p: Vector2, title: String, col: Color, unit: float) -> void:
	_glow_text(p, title, 16, col, true, _caps, unit)
	var w := _caps.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(16 * unit), 8)).x
	var y := p.y + 9.0 * unit
	_ci.draw_line(Vector2(p.x - w * 0.5, y), Vector2(p.x + w * 0.5, y), Color(col, 0.6), 1.5 * unit, true)
	_ci.draw_line(Vector2(p.x - w * 0.5 - 24 * unit, y), Vector2(p.x - w * 0.5 - 4 * unit, y), Color(col, 0.2), 1.0 * unit)
	_ci.draw_line(Vector2(p.x + w * 0.5 + 4 * unit, y), Vector2(p.x + w * 0.5 + 24 * unit, y), Color(col, 0.2), 1.0 * unit)


func _draw_header() -> void:
	var s := _scale
	# A dark band fading down from the top edge, so the header reads over the map.
	var band := 118.0 * s
	var dark := Color(BG_TOP, 0.92)
	var clear := Color(BG_TOP, 0.0)
	_ci.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(size.x, band), Vector2(0, band)]),
		PackedColorArray([dark, dark, clear, clear]))
	var left := _ui(Vector2(32, 0)).x
	var top := _ui(Vector2.ZERO).y
	_ci.draw_rect(Rect2(Vector2(left, top + 26 * s), Vector2(3 * s, 46 * s)), CYAN)
	_ci.draw_rect(Rect2(Vector2(left - 2 * s, top + 26 * s), Vector2(7 * s, 46 * s)), Color(CYAN, 0.2))
	_glow_text(Vector2(left + 16 * s, top + 52 * s), "SKILL TREE", 26, CYAN, false, _caps, s)
	var known := _known_ids().size()
	var owned := 0
	for id in Skills.DEFS:
		if skills.has(id):
			owned += 1
	_text(Vector2(left + 16 * s, top + 72 * s), "%d of %d skills learned  ·  %d still in the fog" % [owned,
		Skills.DEFS.size(), Skills.DEFS.size() - known], 12, Color(DIM, 0.95), false, _font, false, s)

	# Points pill beside the close button.
	var close_at := _ui(Vector2(1548, 44))
	var pill_text := "%d  POINT%s" % [skills.points, "" if skills.points == 1 else "S"]
	var fs := maxi(int(13 * s), 8)
	var tw := _caps.get_string_size(pill_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var pill_h := 32.0 * s
	var pill := Rect2(Vector2(close_at.x - 40 * s - tw - 36 * s, close_at.y - pill_h * 0.5), Vector2(tw + 36 * s, pill_h))
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.08, 0.07, 0.03, 0.9)
	box.border_color = Color(GOLD, 0.8 if skills.points > 0 else 0.3)
	box.set_border_width_all(maxi(int(1.5 * s), 1))
	box.set_corner_radius_all(int(pill_h * 0.5))
	box.shadow_color = Color(GOLD, 0.25 if skills.points > 0 else 0.0)
	box.shadow_size = int(10 * s)
	_ci.draw_style_box(box, pill)
	_ci.draw_string(_caps, pill.position + Vector2(18 * s, pill_h * 0.5 + fs * 0.36), pill_text, HORIZONTAL_ALIGNMENT_LEFT,
		-1, fs, GOLD if skills.points > 0 else Color(GOLD, 0.5))
	var earn := "1 PER METER  ·  %d PER STAGE  ·  1 PER %d OFFERINGS" % [Skills.STAGE_POINTS, 3 if skills.has("old_soul") else 4]
	_text(Vector2(close_at.x + 18 * s, pill.end.y + 16 * s), earn, 8, Color(DIM, 0.8), false, _caps, true, s)

	# Close button.
	var r := 18.0 * s
	var col := Color(1.0, 0.4, 0.5) if _close_hover else Color(0.6, 0.72, 0.9)
	if _close_hover:
		_halo(close_at, r, col, 1.0)
	_ci.draw_circle(close_at, r, Color(0.05, 0.06, 0.1))
	_ci.draw_arc(close_at, r, 0.0, TAU, 40, Color(col, 0.9), 2.0 * s, true)
	var k := 6.0 * s
	_ci.draw_line(close_at + Vector2(-k, -k), close_at + Vector2(k, k), col.lerp(Color.WHITE, 0.3), 2.0 * s, true)
	_ci.draw_line(close_at + Vector2(k, -k), close_at + Vector2(-k, k), col.lerp(Color.WHITE, 0.3), 2.0 * s, true)


func _draw_footer() -> void:
	var s := _scale
	var band := 60.0 * s
	var dark := Color(BG_TOP, 0.92)
	var clear := Color(BG_TOP, 0.0)
	_ci.draw_polygon(PackedVector2Array([Vector2(0, size.y - band), Vector2(size.x, size.y - band), Vector2(size.x, size.y),
		Vector2(0, size.y)]), PackedColorArray([clear, clear, dark, dark]))
	var y := 878.0
	# Legend, bottom left: the three shapes and the padlock.
	var x := 36.0
	for item in [["PASSIVE", "PASSIVE"], ["POWER", "POWER"], ["EVOLUTION", "EVOLUTION"], ["LOCKED", ""]]:
		var p := _ui(Vector2(x + 7, y - 4))
		if item[1] == "":
			_ci.draw_rect(Rect2(p + Vector2(-4.5, -2.0) * s, Vector2(9, 7) * s), Color(LOCK, 0.8))
			_ci.draw_arc(p + Vector2(0, -2.0) * s, 3.0 * s, PI, TAU, 12, Color(LOCK, 0.8), 1.4 * s, true)
		else:
			_outline(_shape(item[1], p, 6.5 * s), CYAN, 1.5 * s)
		_text(_ui(Vector2(x + 20, y)), item[0], 9, Color(DIM, 0.95), false, _caps, false, s)
		x += 112.0
	_text(_ui(Vector2(1300, y)), "DRAG  MOVE     WHEEL  ZOOM     SPACE  FIT     CLICK  LEARN     RIGHT CLICK / K / ESC  CLOSE",
		9, Color(DIM, 0.95), false, _caps, true, s)


func _minimap_rect() -> Rect2:
	var s := _scale
	var w := 210.0 * s
	var h := w * _bounds.size.y / _bounds.size.x
	return Rect2(_ui(Vector2(1568, 862)) - Vector2(w, h), Vector2(w, h))


func _draw_minimap() -> void:
	var s := _scale
	var r := _minimap_rect()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.02, 0.03, 0.065, 0.92)
	box.border_color = Color(CYAN, 0.35)
	box.set_border_width_all(1)
	box.set_corner_radius_all(int(6 * s))
	box.shadow_color = Color(0, 0, 0, 0.4)
	box.shadow_size = int(8 * s)
	_ci.draw_style_box(box, r.grow(5 * s))
	var to_mini := func(p: Vector2) -> Vector2:
		return r.position + (p - _bounds.position) / _bounds.size * r.size
	_ci.draw_line(to_mini.call(_at(TRUNK)), to_mini.call(_at(CROWN)), Color(0.55, 0.75, 1.0, 0.4), 1.0)
	for id in Skills.DEFS:
		var seen := _seen(id)
		if seen == Seen.HIDDEN:
			continue
		var p: Vector2 = to_mini.call(_at(Skills.DEFS[id]["at"]))
		if skills.has(id):
			_ci.draw_circle(p, 2.6 * s, _color(id))
		elif seen == Seen.REVEALED:
			_ci.draw_circle(p, 2.0 * s, Color(_color(id), 0.5))
		else:
			_ci.draw_circle(p, 1.5 * s, Color(LOCK, 0.5))
	_ci.draw_circle(to_mini.call(_at(TRUNK)), 3.0 * s, GOLD)
	# What the screen shows right now.
	var view := Rect2(to_mini.call(_to_map(Vector2.ZERO)), Vector2.ZERO).expand(to_mini.call(_to_map(size)))
	view = view.intersection(r)
	_ci.draw_rect(view, Color(CYAN, 0.08))
	_ci.draw_rect(view, Color(CYAN, 0.7), false, 1.0)
	_text(r.position + Vector2(0, -10 * s), "MAP  ·  CLICK TO JUMP", 8, Color(DIM, 0.9), false, _caps, false, s)


func _draw_tooltip(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var s := _scale
	var col := _color(id)
	var seen := _seen(id)
	var w := 380.0 * s
	var pad := 18.0 * s
	var lvl := skills.level(id)
	var block := skills.blocker(id)
	var title: String = d["name"]
	var body: String = d["desc"]
	for prefix in ["NEW POWER. ", "EVOLVE. "]:
		if body.begins_with(prefix):
			body = body.substr(prefix.length())
	var cost := int(d["cost"])
	var foot := "CLICK TO LEARN  ·  %d POINT%s" % [cost, "" if cost == 1 else "S"] if block == "" else block
	if lvl >= int(d["max"]):
		foot = "FULLY GROWN"
	var tag := _kind(id)
	if seen == Seen.LOCKED:  # The fog hides what grows here.
		col = LOCK
		title = "Locked"
		tag = "UNKNOWN"
		if _closed(id):
			body = "Another path. You have walked two, and there is no third." if skills.second() != "" \
				else "Another path. An Elder Tree (30 m) can take a second one, and the two blend."
		else:
			body = "Something grows here, hidden in the fog. Learn %s to see it." % Skills.DEFS[d["needs"]]["name"]
		foot = "LOCKED"
	elif id in Skills.EVOLUTIONS:
		var blend := ""
		if skills.has(id):
			blend = skills.blend()
		elif skills.second_open():
			blend = Skills.blend_of(skills.evolution(), id)
		if blend != "":
			body += "\n\nWith the %s: %s. %s" % [Skills.DEFS[skills.second() if id == skills.evolution() else skills.evolution()]["name"],
				String(Skills.BLENDS[blend]["name"]).to_upper(), Skills.BLENDS[blend]["text"]]
	var body_fs := maxi(int(14 * s), 8)
	var wrapped := _font.get_multiline_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, body_fs)
	var foot_fs := maxi(int(10 * s), 8)
	var foot_size := _caps.get_multiline_string_size(foot, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, foot_fs)
	var h := 76.0 * s + wrapped.y + 26.0 * s + foot_size.y
	var node := _node_screen(id)
	var at := node + Vector2(50 * s, -h * 0.5)
	if at.x + w > size.x - 12:
		at.x = node.x - 50 * s - w
	at.y = clampf(at.y, 12, size.y - h - 12)
	var rect := Rect2(at, Vector2(w, h))

	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.045, 0.09, 0.96)
	box.border_color = Color(col, 0.85)
	box.set_border_width_all(maxi(int(1.5 * s), 1))
	box.set_corner_radius_all(int(10 * s))
	box.shadow_color = Color(col, 0.28)
	box.shadow_size = int(18 * s)
	_ci.draw_style_box(box, rect)
	_ci.draw_rect(Rect2(at + Vector2(pad, 0), Vector2(w - pad * 2, 2.0 * s)), Color(col.lerp(Color.WHITE, 0.3), 0.9))

	# Kind tag and level.
	var tag_fs := maxi(int(9 * s), 8)
	var tag_w := _caps.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs).x + 16 * s
	var tag_rect := Rect2(at + Vector2(pad, 16 * s), Vector2(tag_w, 18 * s))
	var tag_box := StyleBoxFlat.new()
	tag_box.bg_color = Color(col, 0.14)
	tag_box.border_color = Color(col, 0.6)
	tag_box.set_border_width_all(1)
	tag_box.set_corner_radius_all(int(9 * s))
	_ci.draw_style_box(tag_box, tag_rect)
	_ci.draw_string(_caps, tag_rect.position + Vector2(8 * s, 13 * s), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs, col)
	if seen == Seen.REVEALED:
		var lvl_text := "LEVEL %d / %d" % [lvl, d["max"]]
		var lvl_w := _caps.get_string_size(lvl_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs).x
		_ci.draw_string(_caps, at + Vector2(w - pad - lvl_w, 29 * s), lvl_text, HORIZONTAL_ALIGNMENT_LEFT, -1, tag_fs, DIM)

	# Name and body.
	_ci.draw_string(_bold, at + Vector2(pad, 60 * s), title, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(20 * s), 8),
		col.lerp(Color.WHITE, 0.55))
	_ci.draw_multiline_string(_font, at + Vector2(pad, 84 * s), body, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2, body_fs, -1,
		Color(INK, 0.92))
	# Footer, under a divider.
	var fy := at.y + 76.0 * s + wrapped.y + 6.0 * s
	_ci.draw_line(Vector2(at.x + pad, fy), Vector2(at.x + w - pad, fy), Color(col, 0.25), 1.0)
	var foot_col := OK if block == "" else (Color(col, 0.9) if lvl >= int(d["max"]) else WARN)
	if seen == Seen.LOCKED:
		foot_col = Color(DIM, 0.9)
	_ci.draw_multiline_string(_caps, Vector2(at.x + pad, fy + 18.0 * s), foot, HORIZONTAL_ALIGNMENT_LEFT, w - pad * 2,
		foot_fs, -1, foot_col)


# --- Text helpers ------------------------------------------------------------------------------

## Draws one of the line symbols from SkillSymbols, centred on `p`, `r` pixels from middle to edge.
func _symbol(strokes: Array, p: Vector2, r: float, col: Color, width: float) -> void:
	for stroke in strokes:
		var pts := PackedVector2Array()
		for v in stroke:
			pts.append(p + v * r)
		if pts.size() >= 2:
			_ci.draw_polyline(pts, col, width, true)


## Short letters inside each node.
func _glyph(id: String) -> String:
	var words: PackedStringArray = Skills.DEFS[id]["name"].split(" ")
	var g := ""
	for w in words:
		if w.length() > 0 and g.length() < 2 and w != "the":
			g += w[0]
	return g.to_upper()


## A dark plate behind centred caps text, so wires pass cleanly behind it.
func _plate(baseline: Vector2, text: String, font_size: int, unit: float) -> void:
	var fs := maxi(int(font_size * unit), 8)
	var w := _caps.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_ci.draw_rect(Rect2(Vector2(baseline.x - w * 0.5 - 6 * unit, baseline.y - fs - 2 * unit),
		Vector2(w + 12 * unit, fs + 7 * unit)), Color(BG_TOP, 0.88))


## Text with a soft neon bloom behind it.
func _glow_text(pos: Vector2, text: String, font_size: int, color: Color, centered: bool, font: Font, unit: float) -> void:
	for o in [Vector2(-1.5, 0), Vector2(1.5, 0), Vector2(0, -1.5), Vector2(0, 1.5)]:
		_text(pos + o * unit * 1.4, text, font_size, Color(color, 0.12), centered, font, false, unit)
	_text(pos, text, font_size, color.lerp(Color.WHITE, 0.35), centered, font, false, unit)


func _text(pos: Vector2, text: String, font_size: int, color: Color, centered: bool, font: Font = null,
		right := false, unit: float = -1.0) -> void:
	if font == null:
		font = _font
	if unit < 0.0:
		unit = _scale
	var fs := maxi(int(font_size * unit), 8)
	if centered or right:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		pos.x -= width * (1.0 if right else 0.5)
	_ci.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, color)
