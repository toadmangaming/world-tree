class_name Hud
extends CanvasLayer
## On-screen readout: stage, resources, view mode, controls and short messages.

signal speed_chosen(speed: int)
signal skills_pressed
signal lords_pressed
signal seeds_pressed

var _skills_button := Button.new()
var _lords_button := Button.new()  ## Shown once the tree knows a lord.
var _seeds_button := Button.new()
var _stage := Label.new()
var _goals := VBoxContainer.new()
var _goal_rows: Array = []  ## [Label, ProgressBar] per goal.
var prayer_lines := PackedStringArray()  ## Who is praying to the tree, for what (Petitions).
var age_line := ""  ## The Age the run is in (Ages).
var season_line := ""  ## "Spring, day 2" (Seasons).
var fire_line := ""
var spirits_line := ""  ## Woken spirits waiting (Finds).
var _health := ProgressBar.new()
var _energy := ProgressBar.new()
var _water := ProgressBar.new()
var _nutrients := ProgressBar.new()
var _status := Label.new()
var towns_line := ""  ## How many towns are the tree's, once any are.
var threat_line := ""  ## Trouble at the tree right now (Threats).
var biome_line := ""  ## The biome under the camera, when it is not the home woodland.
var _help := Label.new()
var _globe := false  ## The planet view is open.
var _banner := Label.new()
var _hint := Label.new()
var _banner_time := 0.0
var _village := Label.new()
var _inspector := PanelContainer.new()
var _inspector_text := RichTextLabel.new()
var _log := Label.new()
var _log_lines: Array = []  ## [[text, seconds_left]]
var _speed_buttons := {}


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
	_goals.add_theme_constant_override("separation", 3)
	box.add_child(_goals)
	for pair in [["Health", _health, Color(0.9, 0.3, 0.3)],
			["Energy (sunlight)", _energy, Color(0.55, 0.85, 0.3)],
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
	_village.add_theme_font_size_override("font_size", 13)
	_village.add_theme_color_override("font_color", Color(0.95, 0.85, 0.65))
	box.add_child(_village)

	var inspector_style := style.duplicate()
	_inspector.add_theme_stylebox_override("panel", inspector_style)
	_inspector.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_inspector.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_inspector.position = Vector2(-16, 16)
	_inspector.custom_minimum_size = Vector2(380, 0)
	_inspector.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspector_text.bbcode_enabled = true
	_inspector_text.fit_content = true
	_inspector_text.scroll_active = false
	_inspector_text.custom_minimum_size = Vector2(360, 0)
	_inspector_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspector_text.add_theme_font_size_override("normal_font_size", 14)
	_inspector.add_child(_inspector_text)
	_inspector.visible = false
	add_child(_inspector)

	var speed_bar := HBoxContainer.new()
	speed_bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	speed_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	speed_bar.position.y = 12
	speed_bar.add_theme_constant_override("separation", 4)
	for sp in [0, 1, 2, 4, 8, 10]:
		var b := Button.new()
		b.text = "II" if sp == 0 else "%dx" % sp
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(44, 30)
		b.tooltip_text = "Pause (Space)" if sp == 0 else "Game speed %dx  (+ / - to change)" % sp
		b.pressed.connect(func(): speed_chosen.emit(sp))
		speed_bar.add_child(b)
		_speed_buttons[sp] = b
	add_child(speed_bar)

	# An on-screen way into the skill tree, next to the speed buttons.
	_skills_button.text = "Skill Tree (K)"
	_skills_button.focus_mode = Control.FOCUS_NONE
	_skills_button.custom_minimum_size = Vector2(150, 30)
	_skills_button.pressed.connect(func(): skills_pressed.emit())
	_skills_button.anchor_left = 0.5
	_skills_button.anchor_right = 0.5
	_skills_button.offset_left = 156
	_skills_button.offset_right = 316
	_skills_button.offset_top = 12
	_skills_button.offset_bottom = 42
	add_child(_skills_button)
	_lords_button.text = "Lords (H)"
	_lords_button.focus_mode = Control.FOCUS_NONE
	_lords_button.pressed.connect(func(): lords_pressed.emit())
	_lords_button.anchor_left = 0.5
	_lords_button.anchor_right = 0.5
	_lords_button.offset_left = 322
	_lords_button.offset_right = 412
	_lords_button.offset_top = 12
	_lords_button.offset_bottom = 42
	_lords_button.visible = false
	add_child(_lords_button)
	_seeds_button.text = "Seed (N)"
	_seeds_button.focus_mode = Control.FOCUS_NONE
	_seeds_button.pressed.connect(func(): seeds_pressed.emit())
	_seeds_button.anchor_left = 0.5
	_seeds_button.anchor_right = 0.5
	_seeds_button.offset_left = 418
	_seeds_button.offset_right = 508
	_seeds_button.offset_top = 12
	_seeds_button.offset_bottom = 42
	_seeds_button.visible = false
	add_child(_seeds_button)

	_log.add_theme_font_size_override("font_size", 15)
	_log.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_log.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_log.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_log.position = Vector2(18, -190)
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_log)

	_help.text = "You only see and hear near your roots.   Tab  root view: drag from a root to grow it, O offshoot   Click a person to listen in (F follow)   K skill tree\n" \
		+ "1 Fruit  2 Heal  3 Writhe  4 Rain  5 Whisper  6 Bloom  7 Evolution power  0 Second power     8 Wardens (click a band, right-click to send it)  9 Spirit\n" \
		+ "WASD pan   Wheel zoom   Q/E rotate   G auto-grow   R seeking roots   Space pause   +/- speed   M planet   H lords   C past Ages   N seeds   F3 graphics   Ctrl+S save   Ctrl+L load"
	_help.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	_help.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help.position.y -= 80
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


## Shows the way to the seed once one has ripened.
func show_seeds(ripe: bool) -> void:
	if ripe and not _seeds_button.visible and not Legacy.trees.size() > 1:
		add_message("A seed has ripened in your crown. Press N to plant it in a new world, now or much later.")
	_seeds_button.visible = ripe


func refresh(tree: TreeState, root_view: bool, light: float, raining: bool, root_length: float) -> void:
	_stage.text = "%s  ·  %.1f m tall" % [tree.stage_name(), tree.height]
	_set_bar(_health, tree.health, TreeState.HEALTH_CAP)
	_set_bar(_energy, tree.energy, tree.energy_cap())
	_set_bar(_water, tree.water, tree.water_cap())
	_set_bar(_nutrients, tree.nutrients, tree.nutrient_cap())
	var time_word := "Day" if light > 0.35 else ("Dusk" if light > 0.05 else "Night")
	var lines := PackedStringArray()
	lines.append(age_line)
	lines.append("%s   ·   %s%s   ·   %s view" % [season_line, time_word, (", snowing" if season_line.begins_with("Winter") else ", raining") if raining else "", "Planet" if _globe else ("Root" if root_view else "Surface")])
	lines.append("Roots %.0f m   ·   reach %.0f m" % [root_length, tree.root_reach()])
	if fire_line != "":
		lines.append(fire_line)
	if threat_line != "":
		lines.append(threat_line)
	lines.append_array(prayer_lines)
	if spirits_line != "":
		lines.append(spirits_line)
	if towns_line != "":
		lines.append(towns_line)
	if biome_line != "":
		lines.append(biome_line)
	if tree.health < TreeState.HEALTH_CAP * 0.8:
		lines.append("Wounded! Growing at %d%% speed." % int(tree.health_factor() * 100.0) if tree.health > 0.0
			else "Your trunk is broken. You cannot grow until it heals.")
	if tree.hydration < 0.6:
		lines.append("Thirsty! Grow roots toward blue soil.")
	elif tree.auto_grow and tree.nutrients < tree.growth_cost_per_meter().y * 0.05:
		lines.append("Out of nutrients. Find gold soil.")
	if not tree.auto_grow:
		lines.append("Auto-grow paused (G)")
	if tree.skills.has("seeking_roots") and not tree.seeking_roots:
		lines.append("Seeking Roots paused (R)")
	if tree.skills.points > 0:
		lines.append("%d skill point%s to spend (K)" % [tree.skills.points, "" if tree.skills.points == 1 else "s"])
	_skills_button.text = "Skill Tree (K)" if tree.skills.points == 0 else "Skill Tree (K)  ●%d" % tree.skills.points
	var evo := tree.skills.evolution()
	if evo != "":
		lines.append("Evolved: %s" % tree.skills.title())
		if tree.skills.second_open():
			lines.append("You can take a second path! Open the skill tree (K)")
	elif tree.stage >= Skills.EVOLVE_STAGE:
		lines.append("You can evolve! Open the skill tree (K)")
	_status.text = "\n".join(lines)


func refresh_village(village: Village, hour: float) -> void:
	var clock := "%02d:%02d" % [int(hour), int(fmod(hour, 1.0) * 60.0)]
	if not village.discovered:
		_village.text = "%s   ·   The wild. Something lies beyond your senses." % clock
		return
	_village.text = "%s   ·   %s: %d people, food for %.1f days\nTheir love %d%%   ·   their fear %d%%" % [
		clock, WorldLayout.VILLAGE_NAME, village.villagers.size(), village.days_of_food(),
		int(village.average_love() * 100.0), int(village.average_fear() * 100.0)]


func show_villager(village: Village, index: int) -> void:
	_inspector.visible = index >= 0
	if index < 0:
		return
	var v := village.villagers[index]
	var lines := PackedStringArray()
	lines.append("[b][font_size=20]%s[/font_size][/b]" % v.full_name())
	var family := PackedStringArray()
	if v.spouse >= 0:
		family.append("married to %s" % village.villagers[v.spouse].first_name)
	if not v.children.is_empty():
		var names := PackedStringArray()
		for c in v.children:
			names.append(village.villagers[c].first_name)
		family.append("parent of %s" % ", ".join(names))
	lines.append("%s, age %d, %s%s" % [v.job_name().capitalize(), v.age, ", ".join(v.traits),
		("" if family.is_empty() else ". " + "; ".join(family))])
	lines.append("Doing: %s%s" % [_activity_words(v), "  [color=#ff8866](sick)[/color]" if v.sick else ""])
	lines.append("Love [color=#9be37a]%d%%[/color]   Fear [color=#e38a7a]%d%%[/color]   Hunger %d%%   Health %d%%" % [
		int(v.love * 100), int(v.fear * 100), int(v.hunger * 100), int(v.health * 100)])
	lines.append("Calls you: [i]%s[/i]" % Dialogue.tree_name(v))
	lines.append("")
	lines.append("[b]Overheard[/b]")
	if v.transcript.is_empty():
		lines.append("[color=#aaaaaa]Nothing yet. Keep listening.[/color]")
	for t in v.transcript:
		lines.append("[color=#e8e2cc]%s[/color]" % t)
	_inspector_text.text = "\n".join(lines)


## The panel for someone in a generated town or on a road (see Crowds.describe): nobody there is
## simulated, so it's only who they are, where they're going and what the tree overhears.
func show_stranger(info: Dictionary) -> void:
	_inspector.visible = not info.is_empty()
	if info.is_empty():
		return
	var lines := PackedStringArray()
	lines.append("[b][font_size=20]%s[/font_size][/b]" % info["name"])
	lines.append(String(info["job"]).capitalize() + (", %d" % info["age"] if info.has("age") else ""))
	lines.append("Doing: %s" % info["doing"])
	if info.has("home"):
		lines.append(info["home"])
	if info.has("district"):
		lines.append("[color=#b8d8c0]%s[/color]" % info["district"])
	if info.has("town_mood"):
		lines.append("[color=#c8b8f0]%s[/color]" % info["town_mood"])
	if info.has("lord"):
		lines.append("[color=#e6cf96]%s[/color]" % info["lord"])
	lines.append("")
	lines.append("[b]Overheard[/b]")
	var heard: PackedStringArray = info["lines"]
	if heard.is_empty():
		lines.append("[color=#aaaaaa]Nothing yet. Keep listening.[/color]")
	for t in heard:
		lines.append("[color=#e8e2cc]\"%s\"[/color]" % t)
	lines.append("")
	lines.append("[color=#aaaaaa]F follow   Esc let go[/color]")
	_inspector_text.text = "\n".join(lines)


func _activity_words(v: Villager) -> String:
	match v.activity:
		"home":
			return "at home" if v.inside else "heading home"
		"work":
			if v.task != "":
				return Chores.describe(v)
			return "playing" if v.job == Villager.Job.CHILD else "working"
		"gather":
			return "chatting by the well"
		"to_tree":
			return {"pray": "coming to pray to you", "offering": "bringing you %s" % v.carrying, "chop": "coming to chop you down",
				"wander": "walking toward you", "visit": "coming to look at you"}.get(v.errand, "walking to you")
		"at_tree":
			return "standing beneath you"
		"chop":
			return "chopping your trunk!"
		"return":
			return "walking home"
		"flee":
			return "running away"
		"wander", "wander_village":
			return "wandering"
	return v.activity


func show_lords_button(on: bool) -> void:
	_lords_button.visible = on


func show_speed(speed: int) -> void:
	for sp in _speed_buttons:
		_speed_buttons[sp].set_pressed_no_signal(sp == speed)


## The goals, each with a thin bar: [text, progress 0..1, reward].
func show_goals(goals: Array) -> void:
	while _goal_rows.size() < goals.size():
		var label := Label.new()
		label.add_theme_font_size_override("font_size", 13)
		label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.72))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(320, 0)
		_goals.add_child(label)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.001
		bar.custom_minimum_size = Vector2(270, 5)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.95, 0.85, 0.45)
		fill.set_corner_radius_all(2)
		bar.add_theme_stylebox_override("fill", fill)
		_goals.add_child(bar)
		_goal_rows.append([label, bar])
	for i in goals.size():
		_goal_rows[i][0].text = "%s  ·  %s" % [goals[i][0], goals[i][2]]
		_goal_rows[i][1].value = goals[i][1]


func add_message(text: String) -> void:
	_log_lines.append([text, 8.0])
	if _log_lines.size() > 5:
		_log_lines.pop_front()


## The planet view is open: hide the ground's key hints (it shows its own).
func set_globe(open: bool) -> void:
	_help.visible = not open
	_globe = open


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
	for entry in _log_lines:
		entry[1] -= delta
	_log_lines = _log_lines.filter(func(e): return e[1] > 0.0)
	var texts := PackedStringArray()
	for entry in _log_lines:
		texts.append(entry[0])
	_log.text = "\n".join(texts)
	if _banner_time > 0.0:
		_banner_time -= delta
		_banner.modulate.a = clampf(_banner_time, 0.0, 1.0)


func _set_bar(bar: ProgressBar, value: float, cap: float) -> void:
	bar.max_value = cap
	bar.value = value
	bar.tooltip_text = "%.1f / %.0f" % [value, cap]
