class_name SkillPanel
extends PanelContainer
## The skill tree window (K). Three columns, one per branch. Click a skill to grow it.

var skills: Skills
var _points := Label.new()
var _buttons := {}
var _detail := Label.new()


func setup(p_skills: Skills) -> void:
	skills = p_skills
	skills.changed.connect(refresh)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.06, 0.04, 0.92)
	style.border_color = Color(0.55, 0.7, 0.35, 0.8)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(18)
	add_theme_stylebox_override("panel", style)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BOTH
	custom_minimum_size = Vector2(900, 0)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Skill Tree"
	title.add_theme_font_size_override("font_size", 26)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_points.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_points.add_theme_color_override("font_color", Color(0.95, 0.85, 0.5))
	box.add_child(_points)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	box.add_child(columns)
	var colors := {"Roots": Color(0.75, 0.6, 0.4), "Canopy": Color(0.55, 0.85, 0.4), "Spirit": Color(0.65, 0.7, 1.0)}
	for branch in Skills.BRANCHES:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 6)
		columns.add_child(col)
		var head := Label.new()
		head.text = branch
		head.add_theme_font_size_override("font_size", 20)
		head.add_theme_color_override("font_color", colors[branch])
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(head)
		for id in Skills.DEFS:
			if Skills.DEFS[id]["branch"] != branch:
				continue
			var b := Button.new()
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(0, 40)
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.pressed.connect(func(): skills.buy(id))
			b.mouse_entered.connect(func(): _show_detail(id))
			col.add_child(b)
			_buttons[id] = b
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(860, 48)
	_detail.add_theme_color_override("font_color", Color(0.9, 0.9, 0.85))
	box.add_child(_detail)
	var close := Label.new()
	close.text = "Earn points by growing taller (1 per meter) and from offerings (1 per 4).   K to close"
	close.add_theme_font_size_override("font_size", 13)
	close.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	close.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(close)
	refresh()


func refresh() -> void:
	_points.text = "%d skill point%s to spend" % [skills.points, "" if skills.points == 1 else "s"]
	for id in _buttons:
		var d: Dictionary = Skills.DEFS[id]
		var lvl := skills.level(id)
		var b: Button = _buttons[id]
		var pips := "●".repeat(lvl) + "○".repeat(int(d["max"]) - lvl)
		var block := skills.blocker(id)
		b.text = "%s   %s%s" % [d["name"], pips, "" if block != "" else "   (%d)" % d["cost"]]
		b.disabled = block != ""
		b.tooltip_text = d["desc"] + ("" if block == "" else "\n" + block)


func _show_detail(id: String) -> void:
	var d: Dictionary = Skills.DEFS[id]
	var block := skills.blocker(id)
	_detail.text = "%s: %s%s" % [d["name"], d["desc"], "" if block == "" else "   [%s]" % block]
