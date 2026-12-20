extends SceneTree
## Headless check of towns becoming the tree's: held by roots, a loving town that has drifted from
## the church swears itself and tithes; the church's preachers win it back; a terrified town gives
## in and pays tribute, then rises up and burns roots when it stops being afraid; saves keep it.
## Run: godot --headless --path . --script res://tests/town_rule_test.gd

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
	var c: Vector2 = town["pos"]
	var radius: float = town["radius"]
	print("town %s (%d people, radius %.0f m) at %.1f km" % [town["name"], town["people"], radius, c.length() / 1000.0])
	# Enough roots through its streets and fields to hold it.
	var need := radius * TownLife.HOLD_ROOTS
	_grow_to(c, int(need / 2.0 * 1.3) + 10, 2.0, radius * 0.8)
	_steps(TownLife.CHECK_EVERY + DT)
	var t: Dictionary = life.towns.get(town["id"], {})
	_check(not t.is_empty(), "town gets a record")
	if t.is_empty():
		return _finish()
	print("roots in its bounds: %.0f m (need %.0f)" % [t["fields"], need])
	_check(t["fields"] >= need, "roots hold the town")

	# 1. Loved and drifting from the church: it swears itself after a few days.
	t["love"] = 0.95
	t["faith"] = 0.3
	t["faith_base"] = 0.2
	var days := 0
	while t["rule"] == "" and days < 8:
		_keep_fond(life)
		_steps(_main.DAY_LENGTH)
		days += 1
		print("day %d: sway %.2f love %.2f faith %.2f food %.2f (%s)" % [days, t["sway"], t["love"], t["faith"], t["food"], TownLife.mood_words(t)])
	_check(t["rule"] == "sworn", "a loving, held town swears itself to the tree")
	_check(days >= int(TownLife.SWEAR_DAYS) and days <= int(TownLife.SWEAR_DAYS) + 2, "it takes about %d days (%d)" % [TownLife.SWEAR_DAYS, days])
	_check(_heard("swears itself"), "swearing is reported")
	_check(TownLife.mood_words(t).begins_with("sworn"), "the panel says it's sworn")
	_check(life.ruled() == Vector2i(1, 0), "counted as one sworn town")
	_main.towns.set_rules(life.rules())
	_check(_main.towns.stats.get("banners", 0) == 1, "the town streamer is told to fly the tree's banner there")
	# Tithe: bigger than a fond town's offering.
	tree.water = 0.0
	_keep_fond(life)
	_next_morning()
	var tithe := _last_water()
	var size := 1.0 + log(float(town["people"])) / log(10.0)
	var offering: float = TownLife.OFFER_WATER * size * 0.9 * _main.village.offering_mult()
	print("tithe: %.1f water (a fond town's offering would be about %.1f)" % [tithe, offering])
	_check(tithe > offering * 1.8, "a sworn town tithes more than a fond one offers")

	# 2. The church at war sends preachers; left alone, the town drifts back.
	var church: Church = _main.church
	church.active = true
	church.next_crusade = _main.sim_time + 1e6
	var day_out := 0
	while t["rule"] == "sworn" and day_out < 30:
		_steps(_main.DAY_LENGTH)
		day_out += 1
	print("left alone with preachers: back to the church after %d days (faith %.2f, love %.2f)" % [day_out, t["faith"], t["love"]])
	_check(_heard("names %s heretic" % town["name"]), "the church names the sworn town heretic")
	_check(t["rule"] == "" and day_out > 5, "preachers win the town back if the tree does nothing")
	_check(_heard("goes back to the church"), "losing it is reported")

	# 3. Terrified, it gives in, pays tribute and goes hungry.
	t["fear"] = 0.95
	days = 0
	while t["rule"] == "" and days < 6:
		_main.town_life.felt("writhe")
		_steps(_main.DAY_LENGTH)
		days += 1
	print("terrified: gives in after %d days (fear %.2f)" % [days, t["fear"]])
	_check(t["rule"] == "taken", "a terrified, held town gives in")
	_check(_heard("gives in to you"), "giving in is reported")
	tree.water = 0.0
	var food0: float = t["food"]
	_next_morning()
	var tribute := _last_water()
	print("tribute: %.1f water; food %.2f -> %.2f" % [tribute, food0, t["food"]])
	_check(tribute > offering * 1.5, "a taken town pays tribute")
	_check(t["food"] < food0, "paying tribute leaves it hungry")

	# 4. Save and load keep who holds it.
	var copy := JSON.parse_string(JSON.stringify(life.to_dict())) as Dictionary
	life.from_dict(copy)
	t = life.towns.get(town["id"], {})
	_check(t.get("rule", "") == "taken", "a save keeps the town taken")
	_steps(TownLife.CHECK_EVERY + DT)

	# 5. Fear fades; it rises up and burns the roots in its streets.
	var before := roots.total_length
	var day_up := 0
	while t["rule"] == "taken" and day_up < 20:
		_steps(_main.DAY_LENGTH)
		day_up += 1
	print("no more terror: rises up after %d days; roots %.0f -> %.0f m" % [day_up, before, roots.total_length])
	_check(t["rule"] == "" and day_up > 3, "a taken town rises up when it stops being afraid")
	_check(roots.total_length < before - 50.0, "the rebels burn roots in the town")
	_check(_heard("rises up"), "the rising is reported")
	_check(church.recruits >= 2, "the rising sends men to the church")
	church.active = false

	# 6. Talk.
	var lines := 0
	for seed in 100:
		for line in StrangerTalk.overheard(seed, StrangerTalk.who(seed, false), {"town": town["name"], "mood": "sworn"}, 5000.0, 12.0):
			if StrangerTalk.LINES["sworn"].has(line):
				lines += 1
	_check(lines > 10, "folk in a sworn town talk about it (%d lines)" % lines)
	return _finish()


## Fruit and rain each day keep a town fed and fond while roots drink its fields.
func _keep_fond(life: TownLife) -> void:
	life.felt("fruit")
	life.felt("rain")
	life.felt("bloom")


## A chain of 100 m roots from the trunk to `c`, then `n` pieces of `piece` m spiralling out to `reach`.
func _grow_to(c: Vector2, n: int, piece: float, reach: float) -> void:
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
		var r := 3.0 + (reach - 3.0) * float(i) / n
		a += piece / r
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


## Water in the latest offerings message (the tree's own store may be full).
func _last_water() -> float:
	for i in range(_messages.size() - 1, -1, -1):
		if _messages[i].begins_with("Offerings from"):
			return float(_messages[i].get_slice(": ", 1).get_slice(" water", 0))
	return 0.0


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
	quit(0 if _ok else 1)
	return true
