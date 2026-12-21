extends SceneTree
## Headless check of levies: a fond sworn town musters a levy in its market each morning it has
## none out, sized by the town; levies don't count against the wardens' cap and don't guard towns;
## the roots carry them; they fight zealots (worse than wardens); a levy cut down makes its town
## grieve and wait LEVY_DAYS for another; a town that leaves the tree calls its levy home; saves
## keep them.
## Run: godot --headless --path . --script res://tests/levy_test.gd

const DT := 0.1

var _main: Node
var _ok := true
var _said: Array = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var w: Wardens = _main.wardens
	var life: TownLife = _main.town_life
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	w.message.connect(func(t: String): _said.append(t))
	life.message.connect(func(t: String): _said.append(t))
	tree.height = 13.0
	tree.stage = 3
	tree.energy = 5000.0
	tree.nutrients = 5000.0

	# 1. Roots to the nearest town, which swears itself to the tree.
	var st: Settlements = _main.terrain.heights.settlements
	var town := {}
	for s in st.near(0, 0, 9000.0):
		if not s.get("capital", false):
			town = s
			break
	var id: String = town["id"]
	var c: Vector2 = town["pos"]
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 100.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	roots.load_points(pts, parents)
	_steps_life(TownLife.CHECK_EVERY + 0.5)
	var rec: Dictionary = life.towns.get(id, {})
	_check(not rec.is_empty(), "roots reach %s (%d people)" % [town["name"], town["people"]])
	if rec.is_empty():
		return _done()
	rec["rule"] = "sworn"
	rec["love"] = 0.85
	rec["faith"] = 0.2
	rec["faith_base"] = 0.15
	rec["food"] = 0.8
	_check(w.levy_of(id) < 0, "no levy before the morning")
	_to_morning()
	var li := w.levy_of(id)
	_check(li >= 0, "the next morning %s musters a levy" % town["name"])
	if li < 0:
		return _done()
	var levy: Wardens.Band = w.bands[li]
	var want := Wardens.levy_size(int(town["people"]))
	print("levy of %d (size for %d people: %d); said: %s" % [levy.alive(), town["people"], want, _said.back()])
	_check(levy.alive() == want and want >= Wardens.LEVY_MIN and want <= Wardens.LEVY_MAX, "sized by the town")
	_check(WorldLayout.flat_distance(levy.pos, Vector3(c.x, 0, c.y)) < 10.0, "in the middle of the town")
	_check(_said.any(func(x: String): return x.contains("musters a levy")), "the player is told")
	_to_morning()
	_check(w.bands.size() == 1, "only one levy out at a time")
	tree.energy = 5000.0
	tree.nutrients = 5000.0
	var grew := w.grow()
	_check(grew == "" and w.warden_count() == 1, "levies don't count against the wardens' cap (%s)" % grew)
	if grew == "":
		w.bands.remove_at(w.bands.size() - 1)  # Back to just the levy.
	w.sim_step(1.0)
	_check(not life.guarded.has(id), "a levy doesn't guard its town")

	# 2. The roots carry them toward the trunk.
	w.selected = w.levy_of(id)
	var dir := c.normalized()
	var spot := dir * 200.0 + Vector2(-dir.y, dir.x) * 3.0
	var why := w.order(Vector3(spot.x, 0, spot.y))
	_check(why == "" and levy.state == "travel", "ordered, they go down into the roots (%s)" % why)
	var t := 0.0
	while levy.state != "up" and t < 600.0:
		w.sim_step(DT)
		t += DT
	print("levy came up after %.0f s, %.0f m from the trunk" % [t, Vector2(levy.pos.x, levy.pos.z).length()])
	_check(levy.state == "up" and Vector2(levy.pos.x, levy.pos.z).distance_to(spot) < 1.0, "and come up where sent")

	# 3. Six zealots march past: the levy fights them, but worse than wardens would.
	var church: Church = _main.church
	church.active = true
	church.next_crusade = 1e9
	var z := _zealots(6, dir * 600.0)
	t = 0.0
	var start := levy.count
	while t < 400.0 and z.state == "go" and w.levy_of(id) >= 0:
		w.sim_step(DT)
		church.sim_step(DT)
		t += DT
	print("six zealots vs levy of %.0f: zealots %s after %.0f s; levy left %.2f" % [start, z.state, t,
		levy.count if w.levy_of(id) >= 0 else 0.0])
	_check(z.state == "home", "the levy routs six zealots")
	_check(Wardens.LEVY_FEAR < Wardens.FEAR_PER_WARDEN and Wardens.LEVY_LOSS > Wardens.LOSS_PER_ZEALOT, "levies are weaker than wardens")

	# 4. A big crusade cuts them down: the town grieves and must wait.
	church.bands.clear()
	var big := _zealots(14, dir * 400.0)
	var love := float(rec["love"])
	t = 0.0
	while t < 400.0 and w.levy_of(id) >= 0:
		w.sim_step(DT)
		church.sim_step(DT)
		t += DT
	_check(w.levy_of(id) < 0, "fourteen zealots cut the levy down (after %.0f s)" % t)
	_check(_said.back().contains("cut down"), "the player is told: %s" % _said.back())
	_check(float(rec["love"]) < love, "%s mourns them (love %.2f -> %.2f)" % [town["name"], love, rec["love"]])
	church.bands.clear()
	church.active = false
	rec["love"] = 0.85
	_to_morning()
	_check(w.levy_of(id) < 0, "no new levy the next morning")
	_steps_life(_main.DAY_LENGTH * TownLife.LEVY_DAYS)
	_to_morning()
	_check(w.levy_of(id) >= 0, "a new levy after %d days" % roundi(TownLife.LEVY_DAYS))

	# 5. Saving keeps a levy a levy.
	var copy := JSON.parse_string(JSON.stringify(w.to_dict())) as Array
	w.from_dict(copy)
	li = w.levy_of(id)
	_check(li >= 0 and w.bands[li].town_name == town["name"], "a save keeps the levy and its town")
	var lcopy := JSON.parse_string(JSON.stringify(life.to_dict())) as Dictionary
	_check(float(lcopy[id].get("levy_at", -1.0)) >= 0.0, "the town's wait is saved")

	# 6. Townsfolk talk of it.
	var lines: Array = StrangerTalk.LINES["levy"]
	_check(lines.size() >= 4, "levy talk lines")

	# 7. A town that leaves the tree calls its levy home.
	rec["rule"] = ""
	w.sim_step(1.0)
	_check(w.levy_of(id) < 0, "when %s leaves the tree its levy goes home" % town["name"])
	_check(_said.back().contains("goes home"), "the player is told")
	return _done()


func _zealots(n: int, from: Vector2) -> Church.Band:
	var z := Church.Band.new()
	z.kind = "crusade"
	z.route = PackedVector2Array([from, Vector2(0, 0)])
	z.cum = Crowds._running(z.route)
	z.fear.resize(n)
	_main.church.bands.append(z)
	return z


func _to_morning() -> void:
	var day_len: float = _main.DAY_LENGTH
	var next := (floorf(_main.sim_time / day_len) + 1.0) * day_len
	_steps_life(next - _main.sim_time + TownLife.CHECK_EVERY + 0.5)


func _steps_life(seconds: float) -> void:
	for i in int(round(seconds / 0.5)):
		_main.town_life.sim_step(0.5)
		_main.sim_time += 0.5


func _done() -> bool:
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
