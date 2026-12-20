extends SceneTree
## Headless check of how generated towns feel about the tree: roots reaching a town give it a
## record, fruit and bloom make it fond enough to leave offerings, roots through its fields make it
## hungry, Writhe frightens it into backing the church, and it all survives a save.
## Run: godot --headless --path . --script res://tests/town_life_test.gd

const DT := 0.5

var _main: Node
var _ok := true
var _messages: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var life: TownLife = _main.town_life
	life.message.connect(func(t: String): _messages.append(t))
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	var st: Settlements = _main.terrain.heights.settlements
	var town := {}
	for s in st.near(0, 0, 9000.0):
		if not s.get("capital", false):
			town = s
			break
	_check(not town.is_empty(), "a town near home")
	var c: Vector2 = town["pos"]
	print("town %s (%s, %d people, radius %.0f m) at %.1f km" % [town["name"], Settlements.TIER_NAMES[town["tier"]],
		town["people"], town["radius"], c.length() / 1000.0])

	# 1. Nothing yet.
	_steps(10.0)
	_check(life.towns.is_empty(), "no town knows the tree while roots stay home")

	# 2. A root reaches the town and spreads a little in its fields.
	_grow_to(c, 60, 2.0)
	_steps(TownLife.CHECK_EVERY + DT)
	var t: Dictionary = life.towns.get(town["id"], {})
	_check(not t.is_empty(), "town gets a record when roots reach it")
	if t.is_empty():
		return _finish()
	_check(_heard("found your roots"), "a message when a town finds the roots")
	print("roots in %s: %.0f m (%.0f m in its fields), mood: %s" % [town["name"], t["roots"], t["fields"], TownLife.mood_words(t)])
	_check(t["fields"] < float(town["radius"]) * TownLife.FIELD_ROOTS * 0.4, "a few roots don't starve a town")
	_check(t["roots"] > 50.0, "town counts the roots in its land")

	# 3. Bloom and fruit win it over; it leaves offerings the next morning.
	for i in 5:
		life.felt("bloom")
	life.felt("fruit")
	print("after bloom x5 and fruit: love %.2f fear %.2f food %.2f" % [t["love"], t["fear"], t["food"]])
	_check(t["love"] >= TownLife.OFFER_LOVE, "bloom and fruit make the town fond")
	tree.water = 0.0
	tree.nutrients = 0.0
	_next_morning()
	print("offerings: water %.1f nutrients %.1f (%d made)" % [tree.water, tree.nutrients, t["offerings"]])
	_check(t["offerings"] == 1 and tree.water > 5.0 and tree.nutrients > 3.0, "a fond town leaves offerings")
	_check(_heard("Offerings from %s" % town["name"]), "offerings are reported")

	# 4. Many roots through its fields drink its crops: food falls and fondness with it.
	_grow_to(c, 1100, 2.0)
	var love_before: float = t["love"]
	_steps(_main.DAY_LENGTH * 3.0)
	print("after 3 days with %.0f m of roots in the fields: food %.2f, love %.2f -> %.2f (%s)" % [t["fields"], t["food"],
		love_before, t["love"], TownLife.mood_words(t)])
	_check(t["food"] < 0.35, "roots in the fields make the town go hungry")
	_check(t["love"] < love_before - 0.05, "a hungry town grows less fond")
	_check(TownLife.talk_mood(t) == "hungry", "hungry town talks about hunger")
	_main.raining = true
	var food_dry: float = t["food"]
	_steps(_main.DAY_LENGTH * 0.5)
	_main.raining = false
	_check(t["food"] > food_dry, "rain gives the fields their water back")

	# 5. Writhe frightens it; with the church at war it backs the next crusade.
	var church: Church = _main.church
	church.active = true
	church.next_crusade = _main.sim_time + 5000.0
	for i in 6:
		life.felt("writhe")
	print("after writhe x6: fear %.2f faith %.2f" % [t["fear"], t["faith"]])
	_check(t["fear"] >= TownLife.CALL_FEAR, "Writhe frightens the town")
	_steps(_main.DAY_LENGTH * 0.4)
	print("faith a while later: %.2f" % t["faith"])
	_check(t["faith"] >= TownLife.CALL_FAITH, "fear sends folk to church")
	var next_before := church.next_crusade
	_next_morning()
	_check(church.recruits >= 1 and church.next_crusade < next_before, "a frightened devout town backs the crusade")
	_check(_heard("men and money"), "backing the crusade is reported")
	var fear_now: float = t["fear"]
	life.lightning(Vector3(c.x, 0, c.y))
	_check(t["fear"] > fear_now, "lightning in town frightens it")
	church.active = false
	church.recruits = 0

	# 6. Talk.
	var mood_lines := 0
	for seed in 100:
		for line in StrangerTalk.overheard(seed, StrangerTalk.who(seed, false), {"town": town["name"], "mood": "fond"}, 5000.0, 12.0):
			if StrangerTalk.LINES["fond"].has(line):
				mood_lines += 1
	_check(mood_lines > 10, "townsfolk talk about how their town feels (%d lines)" % mood_lines)

	# 7. Cutting roots (fire, frost, cleansers) doesn't make it look at every root again.
	var had: float = t["roots"]
	_main.roots.cut_area(Vector3(c.x + 20.0, 0, c.y), 15.0, [])
	var t_cut := Time.get_ticks_usec()
	_steps(TownLife.CHECK_EVERY + DT)
	var cut_ms := (Time.get_ticks_usec() - t_cut) / 1000.0
	print("after a cut: roots %.0f -> %.0f m, update %.2f ms" % [had, t["roots"], cut_ms])
	_check(t["roots"] < had, "cut roots leave the town's count")
	_check(cut_ms < 1.0, "update after a cut stays cheap")

	# 8. Save and load; root cells are matched again.
	var d := life.to_dict()
	var copy := JSON.parse_string(JSON.stringify(d)) as Dictionary
	var want := [t["love"], t["fear"], t["faith"], t["food"], t["offerings"]]
	life.towns.clear()
	life.from_dict(copy)
	var u: Dictionary = life.towns.get(town["id"], {})
	_check(not u.is_empty(), "save keeps the town")
	if not u.is_empty():
		var got := [u["love"], u["fear"], u["faith"], u["food"], u["offerings"]]
		var same := true
		for k in want.size():
			same = same and absf(float(want[k]) - float(got[k])) < 1e-4
		_check(same, "save keeps how the town feels (%s vs %s)" % [want, got])
		var n := _messages.size()
		var t0 := Time.get_ticks_usec()
		_steps(TownLife.CHECK_EVERY + DT)
		print("update after load (%d root cells): %.2f ms" % [roots.cell_lengths.size(), (Time.get_ticks_usec() - t0) / 1000.0])
		_check(u["roots"] > 100.0, "roots matched to the town again after loading")
		_check(_messages.size() == n, "no repeat 'found your roots' after loading")
	return _finish()


## Grows a chain of 100 m roots from the trunk to `c`, then `n` short pieces fanning out there.
func _grow_to(c: Vector2, n: int, piece: float) -> void:
	var roots: RootNetwork = _main.roots
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 100.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	var hub := pts.size() - 1
	var a := 0.0
	for i in n:
		var r := 3.0 + i * piece * 0.15
		a += piece / r  # A spiral of `piece`-meter steps.
		pts.append(Vector3(c.x + cos(a) * r, 0.0, c.y + sin(a) * r))
		parents.append(hub if i == 0 else pts.size() - 2)
	roots.load_points(pts, parents)


func _steps(seconds: float) -> void:
	for i in int(round(seconds / DT)):
		_main.town_life.sim_step(DT)
		_main.sim_time += DT


func _next_morning() -> void:
	var day_len: float = _main.DAY_LENGTH
	var target := (floorf(_main.sim_time / day_len) + 1.0) * day_len + DT
	_steps(target - _main.sim_time + TownLife.CHECK_EVERY)


func _heard(part: String) -> bool:
	for m in _messages:
		if part in m:
			return true
	return false


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false


func _finish() -> bool:
	for m in _messages:
		print("  msg: " + m)
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	return true
