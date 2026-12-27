class_name SeedPanel
extends Control
## Where a seed is planted (N): pick a land, traits and hardships within your memories, or go back to
## a tree you grew before. The game waits while it is open.

signal planted(land: String, traits: Array, hardships: Array)
signal returned(tree: int)
signal closed

const WIDTH := 1000.0

var _land := "woodland"
var _traits: Array = []
var _hardships: Array = []
var _box := VBoxContainer.new()
var _ripe := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	AgeCard.frame(self, _box, WIDTH)
	visible = false


func open(ripe: bool) -> void:
	_ripe = ripe
	_land = "woodland"
	for land: String in Legacy.LANDS:  # Offer a land no tree has grown in yet.
		if not Legacy.trees.any(func(t): return t["land"] == land):
			_land = land
			break
	_traits.clear()
	_hardships.clear()
	visible = true
	_build("")


func close() -> void:
	visible = false
	closed.emit()


func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_N]:
			close()


## Shows why planting failed.
func refuse(why: String) -> void:
	visible = true
	_build(why)


func _build(problem: String) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_label("Plant a seed", 28, AgeCard.GOLD)
	_label("A new tree in a new world. This one is saved, and you can come back to it whenever you like.", 15, AgeCard.SOFT)
	if _ripe:
		_heading("Land")
		_row(Legacy.LANDS, func(id): return id == _land, func(id): return "", func(id): _land = id)
		var left := Legacy.left(_traits, _hardships)
		_heading("Traits    %d of %d memories left" % [left, Legacy.left([], _hardships)])
		_row(Legacy.TRAITS, func(id): return id in _traits, func(id): return "  (%d)" % Legacy.TRAITS[id]["cost"],
			func(id): _toggle(_traits, id), func(id): return id in _traits or Legacy.TRAITS[id]["cost"] <= left)
		_heading("Hardships    each gives memories to spend above")
		_row(Legacy.HARDSHIPS, func(id): return id in _hardships, func(id): return "  (+%d)" % Legacy.HARDSHIPS[id]["gives"],
			func(id): _toggle(_hardships, id), func(id): return not id in _hardships or left >= Legacy.HARDSHIPS[id]["gives"])
	else:
		_label("No seed has ripened yet. One drops when the Age of the Valley ends, or when a Sapling is broken and grows back.", 16, Color.WHITE)
	if Legacy.trees.size() > 1:
		_heading("Your trees")
		var scroll := ScrollContainer.new()  # The list of trees can outgrow the screen.
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size.y = 56.0 if Legacy.trees.size() <= 4 else 118.0
		_box.add_child(scroll)
		var flow := _flow(scroll)
		for i in Legacy.trees.size():
			var t: Dictionary = Legacy.trees[i]
			var b := _button("%d   %s\n%.0f m, %d Age%s finished%s" % [i + 1, Legacy.LANDS[t["land"]]["name"], t["height"], t["ages"],
				"" if t["ages"] == 1 else "s", "   (here)" if i == Legacy.current else ""], i == Legacy.current, Vector2(240, 54))
			b.disabled = i == Legacy.current
			b.pressed.connect(func(): returned.emit(i))
			flow.add_child(b)
	if problem != "":
		_label(problem, 15, Color(1.0, 0.6, 0.45))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	if _ripe:
		var plant := _button("Plant it in the %s" % Legacy.LANDS[_land]["name"], true, Vector2(260, 42))
		plant.pressed.connect(func(): planted.emit(_land, _traits.duplicate(), _hardships.duplicate()))
		row.add_child(plant)
	var back := _button("Not now (N)", false, Vector2(140, 42))
	back.pressed.connect(close)
	row.add_child(back)
	_box.add_child(row)


static func _toggle(list: Array, id: String) -> void:
	if id in list:
		list.erase(id)
	else:
		list.append(id)


func _row(from: Dictionary, on: Callable, price: Callable, press: Callable, allowed := Callable()) -> void:
	var flow := _flow()
	for id: String in from:
		var b := _button("%s%s\n%s" % [from[id]["name"], price.call(id), from[id]["text"]], on.call(id), Vector2(240, 76))
		b.disabled = allowed.is_valid() and not allowed.call(id)
		b.pressed.connect(func():
			press.call(id)
			_build(""))
		flow.add_child(b)


func _flow(into: Container = _box) -> GridContainer:
	var flow := GridContainer.new()
	flow.columns = 4
	flow.add_theme_constant_override("h_separation", 12)
	flow.add_theme_constant_override("v_separation", 8)
	into.add_child(flow)
	return flow


func _button(text: String, on: bool, size_min: Vector2) -> Button:
	var b := AgeCard.gift_button(text, size_min, on)
	b.add_theme_font_size_override("font_size", 14)
	return b


func _heading(text: String) -> void:
	_label(text, 16, AgeCard.GOLD)


func _label(text: String, size_px: int, color: Color) -> void:
	_box.add_child(AgeCard.text_label(text, size_px, color, WIDTH))
