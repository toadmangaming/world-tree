extends SceneTree
## Headless check of the skill map: fog of war (revealed, padlocked, hidden), a drag that pans but never
## buys, a click that buys, wheel zoom, and right click closing.
## Run: godot --headless --path . --script res://tests/skill_panel_test.gd

var _main: Node
var _ok := true


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _check(cond: bool, what: String) -> void:
	print(("ok    " if cond else "FAIL  ") + what)
	_ok = _ok and cond


func _mouse_button(panel: SkillPanel, pos: Vector2, button: int, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = pos
	e.button_index = button
	e.pressed = pressed
	panel._gui_input(e)


func _mouse_move(panel: SkillPanel, from: Vector2, to: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = to
	e.relative = to - from
	panel._gui_input(e)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	var panel: SkillPanel = _main.skill_panel
	var sk: Skills = _main.tree.skills
	_main.toggle_skill_panel(true)
	panel.size = Vector2(1600, 900)
	panel.refresh()
	sk.points = 5

	# Fog of war.
	var S := SkillPanel.Seen
	_check(panel._seen("deep_roots") == S.REVEALED, "starting skill is revealed")
	_check(panel._seen("taproot") == S.LOCKED, "skill one step past what you know shows a padlock")
	_check(panel._seen("root_web") == S.HIDDEN, "skill two steps past is hidden")
	_check(panel._seen("evo_storm") == S.REVEALED, "evolutions always show")
	_check(panel._seen("lightning") == S.HIDDEN, "an evolution's skills stay hidden until you evolve")

	# A drag across a skill pans the map and buys nothing.
	var at := panel._node_screen("deep_roots")
	var cam_before := panel._cam_to
	_mouse_move(panel, at, at)
	_mouse_button(panel, at, MOUSE_BUTTON_LEFT, true)
	_mouse_move(panel, at, at + Vector2(25, 0))
	_mouse_move(panel, at + Vector2(25, 0), at + Vector2(60, 10))
	_mouse_button(panel, at + Vector2(60, 10), MOUSE_BUTTON_LEFT, false)
	_check(sk.level("deep_roots") == 0, "dragging never buys")
	_check(panel._cam_to.distance_to(cam_before) > 20.0, "dragging moves the map (%.0f)" % panel._cam_to.distance_to(cam_before))

	# A click buys, and opens the next skill out of the fog.
	panel._cam = panel._cam_to
	panel._zoom = panel._zoom_to
	at = panel._node_screen("deep_roots")
	_mouse_move(panel, at, at)
	_mouse_button(panel, at, MOUSE_BUTTON_LEFT, true)
	_mouse_button(panel, at, MOUSE_BUTTON_LEFT, false)
	_check(sk.level("deep_roots") == 1, "clicking buys")
	_check(panel._seen("taproot") == S.REVEALED, "learning a skill reveals the next one")
	_check(panel._buys.size() == 1 and "taproot" in panel._buys[0]["opened"], "the buy pulse runs on to the opened skill")

	# Wheel zoom, and space fits the view again.
	var z := panel._zoom_to
	_mouse_button(panel, Vector2(400, 300), MOUSE_BUTTON_WHEEL_UP, true)
	_check(panel._zoom_to > z, "wheel zooms in")
	panel.fit_view()
	_check(absf(panel._zoom_to - z) < 0.2, "fit view returns to a framed zoom")

	# A right click without dragging closes the panel.
	_mouse_button(panel, Vector2(300, 600), MOUSE_BUTTON_RIGHT, true)
	_mouse_button(panel, Vector2(300, 600), MOUSE_BUTTON_RIGHT, false)
	_check(not panel.visible, "right click closes")

	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true
