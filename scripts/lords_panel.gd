class_name LordsPanel
extends PanelContainer
## The noble houses the tree knows (H): who they are, what they want, what they think of the tree
## and why. The game keeps running while it is open.

const BAR := 10  ## Blocks each side of the middle of a standing bar.

var _main
var _text := RichTextLabel.new()
var _wait := 0.0


func setup(main) -> void:
	_main = main
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.05, 0.86)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(14)
	add_theme_stylebox_override("panel", style)
	# Under the speed buttons, clear of the readout on the left and the listen-in panel on the right.
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	offset_top = 140  # Clear of a two-line banner above and the messages below.
	offset_bottom = 140
	mouse_filter = Control.MOUSE_FILTER_STOP
	_text.bbcode_enabled = true
	_text.custom_minimum_size = Vector2(500, 440)
	_text.add_theme_font_size_override("normal_font_size", 14)
	_text.add_theme_font_size_override("bold_font_size", 17)
	_text.mouse_force_pass_scroll_events = false  # At either end of the list the wheel stops here.
	mouse_force_pass_scroll_events = false
	_text.meta_clicked.connect(_pressed)
	add_child(_text)
	visible = false


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _process(delta: float) -> void:
	if not visible:
		return
	_wait -= delta
	if _wait <= 0.0:
		refresh()


func refresh() -> void:
	_wait = 1.0
	var today: float = _main.sim_time / _main.DAY_LENGTH
	var lines := crowns(_main.realms, today)
	lines += describe(_main.houses, _main.town_life, today, not lines.is_empty())
	var body := "\n".join(lines)
	if _text.text != body:
		_text.text = body


## A link in the text was clicked: "gift crown:0" or "aid capital".
func _pressed(meta: Variant) -> void:
	var parts := String(meta).split(" ")
	var why: String = _main.realms.gift(parts[1]) if parts[0] == "gift" else _main.realms.aid(parts[1])
	if why != "":
		_main.hud.add_message(why)
	refresh()


## The kingdoms the tree has heard of, for the top of the panel (nothing before the first).
static func crowns(realms: Realms, today: float) -> PackedStringArray:
	var out := PackedStringArray()
	var known := realms.met()
	if known.is_empty():
		return out
	out.append("[b]Kingdoms[/b]   [color=#aaaaaa]H closes[/color]")
	if not realms.war.is_empty():
		out.append("[color=#e0a05c]%s[/color]" % realms.war_line())
	out.append("")
	for r: Dictionary in known:
		out.append("[color=#%s]██[/color] [b]%s[/b], %s" % [(r["color"] as Color).to_html(false), r["name"], Realms.TEMPERS[r["temper"]]])
		out.append("Ruled by %s, to the %s." % [r["crown"], Realms.compass(r["capital"]["pos"])])
		out.append("%s  %s" % [bar(r["attitude"]), Realms.feeling(r)])
		var deeds: Array = r["deeds"]
		for i in range(deeds.size() - 1, maxi(deeds.size() - 3, -1), -1):
			out.append("   [color=#%s]%s[/color] [color=#888888]%s[/color]" % ["9be37a" if deeds[i][1] else "e38a7a", deeds[i][2],
				ago(today, deeds[i][0] / realms._main.DAY_LENGTH)])
		var g := realms.cost(Realms.GIFT_COST)
		var links := "[url=gift %s]Send a gift[/url] [color=#888888](%d energy, %d nutrients)[/color]" % [r["id"], g.x, g.y]
		if not realms.war.is_empty() and [realms.war["a"], realms.war["b"]].has(r["id"]):
			var a := realms.cost(Realms.AID_COST)
			links += "   [url=aid %s]Feed their army[/url] [color=#888888](%d, %d)[/color]" % [r["id"], a.x, a.y]
		out.append(links)
		out.append("")
	return out


## The lords' part of the panel. `today` is the game time in days, `titled` whether the kingdoms are above.
static func describe(houses: Houses, life: TownLife, today: float, titled := false) -> PackedStringArray:
	var out := PackedStringArray(["[b]Lords of the land[/b]" + ("" if titled else "   [color=#aaaaaa]H closes[/color]"), ""])
	if houses.houses.is_empty():
		out.append("No lord knows you yet. Grow your roots onto a village's fields, and whoever holds it will hear of you.")
		return out
	var order := houses.houses.keys()
	order.sort_custom(func(a: String, b: String) -> bool:
		return absf(houses.houses[a]["standing"]) > absf(houses.houses[b]["standing"]))
	for seat: String in order:
		var h: Dictionary = houses.houses[seat]
		var taken: bool = life.towns.has(seat) and life.towns[seat]["rule"] == "taken"
		out.append("[color=#%s]██[/color][color=#%s]█[/color] [b]%s[/b]" % [
			(h["field"] as Color).lightened(0.15).to_html(false), (h["charge"] as Color).to_html(false), Houses.title(h)])
		out.append("Seat: %s.   Wants %s." % [h["seat"]["name"], Houses.WANTS[h["want"]]])
		out.append("%s  %s" % [bar(h["standing"]), "has fled the seat" if taken else Houses.feeling(h)])
		var names := PackedStringArray()
		for id in houses.lands(seat):
			names.append(life.place(id)["s"]["name"])
		if not names.is_empty():
			out.append("[color=#b8d8c0]Your roots are in %s.[/color]" % ", ".join(names))
		var deeds: Array = h["deeds"]
		for i in range(deeds.size() - 1, maxi(deeds.size() - 4, -1), -1):
			var d: Array = deeds[i]
			var what: Array = Houses.DEEDS[d[1]]
			var good: bool = what[0][h["want"]] > 0.0
			out.append("   [color=#%s]%s[/color] [color=#888888]%s[/color]" % ["9be37a" if good else "e38a7a", what[1] % d[2], ago(today, d[0] / houses._main.DAY_LENGTH)])
		out.append("")
	return out


## A standing from -1 to 1 as a bar with its middle marked: red to the left, green to the right.
static func bar(standing: float) -> String:
	var n := clampi(roundi(absf(standing) * BAR), 0, BAR)
	var dim := "[color=#3c4038]%s[/color]"
	if standing < 0.0:
		return (dim % "▮".repeat(BAR - n)) + "[color=#e0705c]%s[/color]" % "▮".repeat(n) + "|" + (dim % "▮".repeat(BAR))
	return (dim % "▮".repeat(BAR)) + "|" + "[color=#8fd86a]%s[/color]" % "▮".repeat(n) + (dim % "▮".repeat(BAR - n))


static func ago(today: float, then: float) -> String:
	var days := int(today) - int(then)
	return "today" if days <= 0 else ("yesterday" if days == 1 else "%d days ago" % days)
