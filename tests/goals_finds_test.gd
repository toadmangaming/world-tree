extends SceneTree
## Headless check of buried finds and the goal bar: roots dig finds up once each, every kind gives
## what it says, goals pay and are replaced, and both survive a save.
## Run: godot --headless --path . --script res://tests/goals_finds_test.gd

const SAVE := "user://goals_finds_test.json"

var _main: Node
var _ok := true
var _paid: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var f: Finds = _main.finds
	var g: Goals = _main.goals
	var tree: TreeState = _main.tree
	g.message.connect(func(t: String): _paid.append(t))
	var roots: RootNetwork = _main.roots

	# 1. How many there are, near and far.
	var near := 0
	for x in range(-7, 7):
		for y in range(-7, 7):
			near += 1 if f.kind_at(Vector2i(x, y)) != "" else 0
	var far := 0
	var kinds := {}
	for x in 200:
		for y in 200:
			var k := f.kind_at(Vector2i(1000 + x, y))
			if k != "":
				far += 1
				kinds[k] = true
	_check(near > 40 and near < 90, "about a third of the squares near home hold a find (%d of 196)" % near)
	_check(far > 900 and far < 1500, "finds are rare far out (%d of 40000)" % far)
	_check(kinds.size() == Finds.KINDS.size(), "every kind turns up")

	# 2. A drawn root digs up the first find, once.
	tree.height = 1.5
	tree.energy = tree.energy_cap()
	tree.nutrients = 0.0
	f.sim_step(0.1)
	var had := f.count
	var s := f.spot(Vector2i.ZERO)
	_main.try_grow_root(0, Vector3(s.x, 0, s.y))
	f.sim_step(0.1)
	_check(f.found.has(Vector2i.ZERO) and f.count > had, "a root through the bone pit digs it up")
	_check(tree.nutrients > 0.0, "bones feed the tree (%.1f)" % tree.nutrients)
	had = f.count
	roots.cut_area(Vector3(s.x, 0, s.y), 2.0, [])
	f.sim_step(0.1)
	tree.energy = tree.energy_cap()
	_main.try_grow_root(roots.nearest_point(Vector3(s.x, 0, s.y), 9.0), Vector3(s.x, 0, s.y))
	f.sim_step(0.1)
	_check(f.count == had, "a find pays only once, even if the root is cut and grown again")

	# 3. What each kind gives.
	var last := roots.points.size() - 1
	tree.energy = 0.0
	f._dig_up("amber", last)
	_check(tree.energy > 0.0, "amber gives energy")
	tree.water = 0.0
	f._dig_up("spring", last)
	_check(is_equal_approx(tree.water, tree.water_cap()), "a spring fills the tree with water")
	tree.water = 0.0
	f.sim_step(10.0)
	_check(is_equal_approx(tree.water, Finds.SPRING_FLOW * 10.0), "and keeps flowing (%.1f in 10 s)" % tree.water)
	var at := roots.points[last]
	roots.cut_area(at, 2.5, [])
	tree.water = 0.0
	f.sim_step(10.0)
	_check(tree.water == 0.0, "until its root is cut")
	last = roots.points.size() - 1
	f._dig_up("iron", last)
	tree.health = 100.0
	tree.hurt(10.0)
	_check(is_equal_approx(tree.health, 90.3), "iron softens harm (%.2f)" % tree.health)
	var reach := tree.root_reach()
	f._dig_up("old_root", last)
	_check(is_equal_approx(tree.root_reach(), reach * 1.02), "the older tree lends reach")
	var pts := tree.skills.points
	f._dig_up("shrine", last)
	_check(tree.skills.points == pts + 1, "a shrine stone gives a skill point")
	f._dig_up("spirit", last)
	tree.height = 13.0
	var b: Threats.Band = _main.threats.send("bandits")
	b.s = b.length()
	_main.threats._step_band(b, 0.1)
	_check(_main.threats.busy(), "bandits are here")
	g.slots.erase("quick")
	g.check()
	_check(g.slots["quick"]["id"] == "scare", "the quick goal turns to the threat")
	f.release_spirit()
	_check(b.routed and f.spirits == 0, "the spirit drives them off and is spent")
	_check(f.release_spirit().begins_with("No spirit"), "no second spirit")

	# 4. Goals pay and are replaced.
	tree.energy = 0.0
	g.check()
	_check(_paid.any(func(t: String): return "troubling you" in t) and tree.energy > 0.0, "driving them off pays the quick goal")
	_check(g.slots.size() == 3 and g.slots["quick"]["id"] != "scare", "a new quick goal takes its place")
	g._start("long", "finds", "Dig up 3 buried things", 3.0)
	f.count += 2
	_check(is_equal_approx(g.progress("long"), 2.0 / 3.0), "progress shows part way")
	f.count += 1
	pts = tree.skills.points
	g.check()
	_check(tree.skills.points == pts + 1 and g.slots["long"]["id"] != "finds", "a long goal gives a skill point, and isn't repeated")
	_main.threats.send("deer")
	_paid.clear()
	g._start("quick", "scare", "Test threat", 1.0)
	_main.threats.bands.clear()
	g.check()
	_check(not _paid.any(func(t: String): return "Test threat" in t) and g.slots["quick"]["id"] != "scare", "a threat that leaves by itself swaps the goal without paying")
	tree.stage = 0
	tree.height = 0.5
	g.slots.erase("big")
	g.check()
	_check(g.slots["big"]["id"] == "stage" and is_equal_approx(g.progress("big"), 0.5), "the big goal is the next stage")
	tree.stage = 4
	tree.height = 31.0
	g.slots.erase("big")
	g.check()
	_check(g.slots["big"]["id"] == "town", "then the towns")

	# 5. Saving.
	g._start("quick", "roots", "Grow 20 m of root", 20.0)
	g._grown += 5.0
	f.spirits = 2
	var was := [f.found.size(), f.count, tree.toughness, g.slots["long"]["text"]]
	SaveGame.save(_main, SAVE)
	f.found.clear()
	g.slots.clear()
	tree.toughness = 0.0
	SaveGame.load_into(_main, SAVE)
	_check([f.found.size(), f.count, tree.toughness, g.slots["long"]["text"]] == was and f.spirits == 2, "finds and goals are saved")
	_check(is_equal_approx(g.progress("quick"), 0.25), "root goals keep their progress (%.2f)" % g.progress("quick"))
	var c := f.count
	f.sim_step(0.1)
	_check(f.count == c, "loading pays nothing out again")
	f.from_dict({})
	f.sim_step(0.1)
	_check(f.count == 0, "nor does a save from before finds existed")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))

	var t0 := Time.get_ticks_usec()
	for i in 20:
		f.refresh_hints()
	print("refresh_hints: %.2f ms" % ((Time.get_ticks_usec() - t0) / 20000.0))
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
