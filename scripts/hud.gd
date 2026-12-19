class_name Hud
extends CanvasLayer
## On-screen readout: stage, resources, view mode, controls and short messages.

var _stage := Label.new()
var _goal := Label.new()
var _energy := ProgressBar.new()
var _water := ProgressBar.new()
var _nutrients := ProgressBar.new()
var _status := Label.new()
var _help := Label.new()
var _banner := Label.new()
var _hint := Label.new()
var _banner_time := 0.0


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.custom_minimum_size = Vector2(300, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.05, 0.72)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	_stage.add_theme_font_size_override("font_size", 22)
	box.add_child(_stage)
	_goal.add_theme_color_override("font_color", Color(0.85, 0.85, 0.7))
	box.add_child(_goal)
	for pair in [["Energy (sunlight)", _energy, Color(0.55, 0.85, 0.3)],
			["Water", _water, Color(0.3, 0.6, 1.0)],
			["Nutrients", _nutrients, Color(0.95, 0.75, 0.25)]]:
		var label := Label.new()
		label.text = pair[0]
		label.add_theme_font_size_override("font_size", 13)
		box.add_child(label)
		var bar: ProgressBar = pair[1]
		bar.custom_minimum_size = Vector2(270, 14)
		bar.show_percentage = false
		var fill := StyleBoxFlat.new()
		fill.bg_color = pair[2]
		fill.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)
	_status.add_theme_font_size_override("font_size", 13)
	box.add_child(_status)

	_help.text = "Tab  surface / root view     Root view: drag from a root to grow it\n" \
		+ "WASD pan   Wheel zoom   Q/E or right-drag rotate   G toggle auto-grow"
	_help.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	_help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help.position.y -= 56
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_help)

	_banner.add_theme_font_size_override("font_size", 34)
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_banner.add_theme_constant_override("shadow_offset_y", 2)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.position.y += 40
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_banner)

	_hint.add_theme_font_size_override("font_size", 15)
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	add_child(_hint)

	for c: Control in [_help, _banner, _hint]:
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE


func refresh(tree: TreeState, root_view: bool, light: float, raining: bool, root_length: float) -> void:
	_stage.text = "%s  ·  %.1f m tall" % [tree.stage_name(), tree.height]
	if tree.stage < TreeState.GOAL_STAGE:
		_goal.text = "Goal: grow into a %s (%.0f m)" % [tree.stage_name(TreeState.GOAL_STAGE),
			TreeState.STAGES[TreeState.GOAL_STAGE]["height"]]
	else:
		_goal.text = "Next: %s at %.0f m" % [tree.stage_name(mini(tree.stage + 1, TreeState.STAGES.size() - 1)),
			tree.next_stage_height()] if tree.next_stage_height() < INF else "Fully grown for now"
	_set_bar(_energy, tree.energy, tree.energy_cap())
	_set_bar(_water, tree.water, tree.water_cap())
	_set_bar(_nutrients, tree.nutrients, tree.nutrient_cap())
	var time_word := "Day" if light > 0.35 else ("Dusk" if light > 0.05 else "Night")
	var lines := PackedStringArray()
	lines.append("%s%s   ·   %s view" % [time_word, ", raining" if raining else "", "Root" if root_view else "Surface"])
	lines.append("Roots %.0f m   ·   reach %.0f m" % [root_length, tree.root_reach()])
	if tree.hydration < 0.6:
		lines.append("Thirsty! Grow roots toward blue soil.")
	elif tree.auto_grow and tree.nutrients < tree.growth_cost_per_meter().y * 0.05:
		lines.append("Out of nutrients. Find gold soil.")
	if not tree.auto_grow:
		lines.append("Auto-grow paused (G)")
	_status.text = "\n".join(lines)


func show_banner(text: String) -> void:
	_banner.text = text
	_banner.modulate.a = 1.0
	_banner_time = 4.0


func show_hint(text: String, screen_pos: Vector2, color: Color) -> void:
	_hint.text = text
	_hint.position = screen_pos + Vector2(18, 10)
	_hint.add_theme_color_override("font_color", color)
	_hint.visible = text != ""


func _process(delta: float) -> void:
	if _banner_time > 0.0:
		_banner_time -= delta
		_banner.modulate.a = clampf(_banner_time, 0.0, 1.0)


func _set_bar(bar: ProgressBar, value: float, cap: float) -> void:
	bar.max_value = cap
	bar.value = value
	bar.tooltip_text = "%.1f / %.0f" % [value, cap]
