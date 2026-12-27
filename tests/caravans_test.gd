extends SceneTree
## Headless check of trade between towns: a town the roots reach sends wagons down a real road,
## walking its ends and hurrying the middle; they feed the town they reach and carry word of the
## tree; friendly traders leave a share; Writhe tips the wagons and both towns remember; saves keep
## who has heard what.
## Run: godot --headless --path . --script res://tests/caravans_test.gd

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
	var trade: Caravans = _main.caravans
	var life: TownLife = _main.town_life
	var st: Settlements = _main.terrain.heights.settlements
	trade.message.connect(func(t: String): _messages.append(t))
	life.message.connect(func(t: String): _messages.append(t))

	# 1. Roots reach a village and wagons set out.
	var town: Dictionary = st.near(0, 0, 12000.0).filter(func(s: Dictionary) -> bool: return s["tier"] < Settlements.TOWN)[0]
	var id: String = town["id"]
	var pos: Vector2 = town["pos"]
	_grow([pos])
	_steps(TownLife.CHECK_EVERY + Caravans.CHECK_EVERY * 2.0)
	trade.finish()
	_check(life.towns.has(id) and trade._links.has(id), "%s's roads are known" % town["name"])
	var links: Array = trade._links[id]
	for l in links:
		print("  road to %s, %.1f km" % [l[0]["name"], l[2][l[2].size() - 1] / 1000.0])
	_check(not links.is_empty(), "it has a neighbour to trade with")
	var days := 0
	while trade.out.is_empty() and days < 20:
		_steps(_main.DAY_LENGTH * 0.1)
		days += 1
	_check(trade.out.size() == 1 and _heard("Traders set out from"), "wagons of %s set out" % Caravans.GOODS[Caravans.good_of(town)][0])
	var c: Dictionary = trade.out[0]
	var length: float = c["cum"][c["cum"].size() - 1]
	print("  %.1f km in %.1f days" % [length / 1000.0, c["days"] / _main.DAY_LENGTH])
	var smooth := true
	var last := 0.0
	for k in 201:
		var m := Caravans.meters_at(c, float(c["start"]) + float(c["days"]) * k / 200.0)
		smooth = smooth and m >= last
		last = m
	_check(smooth and absf(last - length) < 1.0, "they get there, never going backward")
	var step := Caravans.meters_at(c, float(c["start"]) + 11.0) - Caravans.meters_at(c, float(c["start"]) + 10.0)
	_check(absf(step - Caravans.WALK) < 0.05, "near a town they go at a walk (%.1f m/s)" % step)

	# 2. A neighbour that hasn't met the tree hears of it.
	var other: String = c["to"]["id"]
	life.towns[id]["love"] = 0.8
	life.towns[id]["fear"] = 0.0
	trade._arrive(c)
	_check(trade.fame.has(other) and trade.fame[other]["love"] > 0.35 and _heard("speak well of you"), "%s hears good things" % c["to"]["name"])
	var rec := life._new_record(c["to"])
	var line := trade.meet(rec)
	_check(rec["love"] > 0.35 and line.contains("hoped you would come") and not trade.fame.has(other), "and is glad when the roots come")

	# 3. Between two towns the tree knows, a load feeds the buyer and feelings spread.
	life.towns[other] = rec
	rec["food"] = 0.3
	rec["love"] = 0.2
	trade._arrive(c)
	_check(rec["food"] >= 0.3 + Caravans.FILL - 1e-4 and rec["love"] > 0.2, "a load fills the buyer's barns (%.2f)" % rec["food"])

	# 4. Friendly traders leave a share where the roots touch the road.
	c["start"] = _main.sim_time - 20.0
	c["paid"] = false
	c["wreck"] = -1.0
	trade.out = [c]
	_check(not trade.over_roots(c) or trade.close_by(c), "wagons are only touched near a town")
	var on_road: Vector2 = trade.wagon_at(c, 0)[0]
	_grow([on_road])
	_main.tree.nutrients = 0.0
	life.towns[id]["love"] = 0.3
	trade.sim_step(Caravans.CHECK_EVERY)
	_check(not c["paid"], "traders from a town that isn't fond of you leave nothing")
	life.towns[id]["love"] = 0.8
	trade.sim_step(Caravans.CHECK_EVERY)
	_check(c["paid"] and _main.tree.nutrients > 0.0 and _heard("leave you a share"), "fond ones do")

	# 5. Writhe.
	_main.houses.of[id] = ""
	var before: float = _main.tree.nutrients
	life.towns[id]["love"] = 0.5
	var food: float = rec["food"]
	_check(trade.writhe() == 1 and _heard("wagons from"), "Writhe tips the wagons over")
	_check(_main.tree.nutrients > before and life.towns[id]["love"] < 0.4 and rec["fear"] > 0.05, "the load is yours and both towns mind")
	_check(trade.writhe() == 0, "but only once")
	var where: Vector2 = trade.wagon_at(c, 0)[0]
	_main.sim_time += 30.0
	_check(trade.wagon_at(c, 0)[0] == where, "the wreck stays put")
	_main.sim_time += 40.0
	trade.sim_step(Caravans.CHECK_EVERY)
	_check(trade.out.is_empty() and rec["food"] == food, "then it's cleared away, and nothing arrives")

	# 6. Nobody trades with a town that has given in to fear.
	life.towns[id]["rule"] = "taken"
	trade.next[id] = 0.0
	trade.next[other] = _main.sim_time + 1e6
	trade.sim_step(Caravans.CHECK_EVERY)
	_check(trade.out.is_empty(), "no one trades with a taken town")
	life.towns[id]["rule"] = ""

	# 7. Thornwick trades too, along the valley road past the tree, and answers to a lord.
	_main.village.discovered = true
	trade.out.clear()
	trade.next = {id: 1e9, other: 1e9}
	for k in 3:  # One place's roads at a time.
		trade._learn_roads()
		trade.finish()
	_main.houses._ask()
	_main.houses.finish()
	_check(not _main.houses.holder(Roads.THORNWICK).is_empty(), "Thornwick is held by %s" % Houses.title(_main.houses.holder(Roads.THORNWICK)))
	_main.houses.deed(Roads.THORNWICK, "prayer")
	_check(_main.houses.holder(Roads.THORNWICK)["deeds"].size() == 1, "who hears when you answer a prayer there")
	var home_links: Array = trade._links.get(Roads.THORNWICK, [])
	_check(home_links.size() > 0, "its road leads somewhere")
	trade.trips[Roads.THORNWICK] = 0
	trade._send(Roads.THORNWICK)
	var h: Dictionary = trade.out[0]
	_check(h["good"] == 1 and trade.wagon_at(h, 0)[0].distance_to(Vector2(120, -95)) < 1.0, "wool goes out from its green")
	var closest := INF
	var jump := 0.0
	var path: PackedVector2Array = h["path"]
	for i in path.size():
		closest = minf(closest, path[i].length())
		if i > 0:
			jump = maxf(jump, path[i].distance_to(path[i - 1]))
	_check(closest < 26.0 and jump < 310.0, "past the tree (%.0f m), with no gap in the road (%.0f m)" % [closest, jump])
	var pass_s := 0.0
	for i in range(1, 7):
		pass_s += WorldLayout.flat_distance(WorldLayout.ROAD[i], WorldLayout.ROAD[i + 1])
	_check(Caravans.near_ends(h["from"], h["to"], 1e5).x > pass_s, "walking the whole valley")
	life.towns.erase(h["to"]["id"])
	trade._send(Roads.THORNWICK)
	var back: Dictionary = trade.out[1]
	_check(back["to"]["id"] == Roads.THORNWICK and back["path"][back["path"].size() - 1].distance_to(Vector2(120, -95)) < 1.0, "and a neighbour's wagons come in")
	var stores: float = _main.village.food
	trade._arrive(back)
	_check(_main.village.food > stores and _heard("on Thornwick's green"), "with something to eat")
	_main.village.discovered = false
	trade.out.clear()

	# 8. Saving and drawing.
	trade._hear("somewhere", 0.9, 0.0)
	trade.from_dict(JSON.parse_string(JSON.stringify(trade.to_dict())))
	_check(trade.fame["somewhere"]["love"] > 0.4 and trade.told and trade.next.has(id), "a save keeps who has heard what")
	trade.next[id] = 0.0
	trade.sim_step(Caravans.CHECK_EVERY)
	_check(trade.out.size() == 1, "wagons roll again after loading")
	_main.sim_time += 30.0
	trade._process(0.1)
	_check(trade._views.size() == 1 and trade._views[0].get_child_count() == Caravans.WAGONS * 3, "there are wagons, oxen and carters to see")
	var worst := 0.0  # Wheels on the road, over a stretch of it.
	for k in 80:
		var s := float(trade.out[0]["from"]["radius"]) + 40.0 + k * 3.1
		var stand := trade._standing(trade.out[0], s, Caravans.WHEELS)
		for corner: Vector2 in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			var wheel := stand * Vector3(-corner.x * Caravans.WHEELS.x, 0, corner.y * Caravans.WHEELS.y)
			worst = maxf(worst, absf(wheel.y - _main.road_surface.height(trade.out[0], s + corner.y * Caravans.WHEELS.y, corner.x * Caravans.WHEELS.x)))
	print("wheels off the road by %.2f m at most" % worst)
	_check(worst < 0.12, "wagons stand on their wheels")
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


## Roots from the trunk straight to each place in `spots`, one after another.
func _grow(spots: Array) -> void:
	var pts := PackedVector3Array([_main.roots.points[0]])
	var parents := PackedInt32Array([-1])
	for c: Vector2 in spots:
		var link := int(c.length() / 5.0)
		for k in range(1, link + 1):
			var q := c * (float(k) / link)
			pts.append(Vector3(q.x, 0, q.y))
			parents.append(pts.size() - 2 if k > 1 else 0)
	_main.roots.load_points(pts, parents)


func _steps(seconds: float) -> void:
	for i in int(ceil(seconds / DT)):
		_main.sim_time += DT
		_main.town_life.sim_step(DT)
		_main.caravans.sim_step(DT)


func _heard(part: String) -> bool:
	return _messages.any(func(m: String) -> bool: return m.contains(part))


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	_ok = _ok and ok
