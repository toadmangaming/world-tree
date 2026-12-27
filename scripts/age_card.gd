class_name AgeCard
extends Control
## The card at the end of an Age (Ages): the game waits while the player reads it and picks a gift.
## With C it opens again to page through the Ages already finished.

signal chosen(gift: String)
signal closed

const GOLD := Color(0.93, 0.8, 0.48)
const SOFT := Color(0.86, 0.86, 0.78)
const DIM := Color(0.62, 0.65, 0.58)

var choosing := false
var _cards: Array = []
var _page := 0
var _box := VBoxContainer.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame(self, _box, 720)
	visible = false


## A dark screen with a framed column in the middle, for cards that stop the game.
static func frame(on: Control, box: VBoxContainer, width: float) -> void:
	on.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.03, 0.02, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(shade)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(middle)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.085, 0.06, 0.97)
	style.border_color = Color(GOLD, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(26)
	panel.add_theme_stylebox_override("panel", style)
	middle.add_child(panel)
	box.add_theme_constant_override("separation", 10)
	box.custom_minimum_size.x = width
	panel.add_child(box)


## Opens on the last of `cards`. With `pick`, it asks for that Age's gift and can't be closed first.
func open(cards: Array, pick: bool) -> void:
	_cards = cards
	_page = cards.size() - 1
	choosing = pick
	visible = true
	_build()


func close() -> void:
	if choosing or not visible:
		return
	visible = false
	closed.emit()


## No key reaches the game behind the card.
func _input(event: InputEvent) -> void:
	if visible and event is InputEventKey:
		get_viewport().set_input_as_handled()
		if event.pressed and not event.echo:
			key(event.keycode)


## Keys while the card is open: 1 to 3 pick a gift, arrows turn the pages, Escape or C closes.
func key(code: Key) -> void:
	if choosing:
		var i := [KEY_1, KEY_2, KEY_3].find(code)
		if i >= 0:
			pick(i)
		return
	match code:
		KEY_LEFT:
			_turn(-1)
		KEY_RIGHT:
			_turn(1)
		KEY_ESCAPE, KEY_C, KEY_SPACE, KEY_ENTER:
			close()


func pick(i: int) -> void:
	if not choosing:
		return
	choosing = false
	visible = false
	chosen.emit(Ages.AGES[_cards[_page]["age"]]["gifts"][i])


func _turn(by: int) -> void:
	_page = clampi(_page + by, 0, _cards.size() - 1)
	_build()


func _build() -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var card: Dictionary = _cards[_page]
	var info: Dictionary = Ages.AGES[card["age"]]
	_label("The %s" % info["name"], 30, GOLD)
	_label("%s It took %.1f days." % [info["ends"], card["days"]], 15, SOFT)
	_box.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	for r: Array in card["rows"]:
		_cell(grid, r[0], DIM, 220)
		_cell(grid, r[1], Color.WHITE, 110)
	_box.add_child(grid)
	var feelings := PackedStringArray()
	for f: String in [card["loves"], card["fears"]]:
		if f != "":
			feelings.append(f)
	if not feelings.is_empty():
		_label(".  ".join(feelings) + ".", 14, SOFT)
	_box.add_child(HSeparator.new())
	_label("\"%s\"" % card["story"], 17, Color(0.95, 0.93, 0.84))
	_label(card["teller"], 14, DIM)
	_box.add_child(HSeparator.new())
	if choosing:
		_label("Choose one gift to keep", 16, GOLD)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		for i in info["gifts"].size():
			row.add_child(_gift_button(i, Ages.GIFTS[info["gifts"][i]]))
		_box.add_child(row)
		return
	if card["gift"] != "":
		var g: Dictionary = Ages.GIFTS[card["gift"]]
		_label("You chose %s. %s" % [g["name"], g["text"]], 15, GOLD)
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", 14)
	_nav_button(nav, "Earlier", _page > 0, _turn.bind(-1))
	_nav_button(nav, "Close (C)", true, close)
	_nav_button(nav, "Later", _page < _cards.size() - 1, _turn.bind(1))
	_box.add_child(nav)


func _label(text: String, size: int, color: Color) -> void:
	_box.add_child(text_label(text, size, color, 720))


static func text_label(text: String, size: int, color: Color, width: float) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	return l


func _cell(grid: GridContainer, text: String, color: Color, width: float) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", color)
	l.custom_minimum_size.x = width
	grid.add_child(l)


func _gift_button(i: int, gift: Dictionary) -> Button:
	var b := gift_button("%d   %s\n%s" % [i + 1, gift["name"], gift["text"]], Vector2(232, 92))
	b.pressed.connect(pick.bind(i))
	return b


## A choice on a card. `on`: already chosen.
static func gift_button(text: String, size_min: Vector2, on := false) -> Button:
	var b := Button.new()
	b.text = text
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = size_min
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 15)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		var lit := state in ["hover", "pressed"]
		s.bg_color = Color(0.29, 0.36, 0.17) if on else (Color(0.22, 0.29, 0.16) if lit else Color(0.14, 0.18, 0.11, 0.4 if state == "disabled" else 1.0))
		s.border_color = Color(GOLD, 0.9 if on or lit else (0.12 if state == "disabled" else 0.35))
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.set_content_margin_all(8)
		b.add_theme_stylebox_override(state, s)
	return b


func _nav_button(nav: HBoxContainer, text: String, on: bool, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.disabled = not on
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	nav.add_child(b)
