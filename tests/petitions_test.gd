extends SceneTree
## Headless check of prayers: each kind is asked, answered by its power and paid for, ignored ones
## cost love, people walk out to the tree when no root can hear them, towns pray too, and open
## prayers survive a save.
## Run: godot --headless --path . --script res://tests/petitions_test.gd

const SAVE := "user://petitions_test.json"

var _main: Node
var _ok := true
var _said: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var pt: Petitions = _main.petitions
	var village: Village = _main.village
	var tree: TreeState = _main.tree
	pt.message.connect(func(t: String): _said.append(t))
	_main.sim_time = _main.DAY_LENGTH * 0.4  # Mid morning.

	# 1. Nobody prays to a tree they haven't heard of.
	pt.sim_step(1.0)
	_check(pt.open.is_empty() and pt.next_at < 0.0, "no prayers before the village knows the tree")

	# 2. Out of the roots' hearing, the petitioner walks to the trunk and prays there.
	village.knows_tree = true
	tree.height = 6.0
	_check(pt.pray("wedding") and pt.open.is_empty() and not pt.pending.is_empty(), "someone sets out to pray")
	var walker: Villager = village.villagers[pt.pending["by"]]
	_check(village._time == 0.0 or walker.errand == "pray", "they walk to the tree")
	var waited := 0.0
	while pt.open.is_empty() and waited < 300.0:
		village.sim_step(0.1, _main.sim_time, 11.0, false)
		waited += 0.1
	_check(not pt.open.is_empty() and WorldLayout.flat_distance(walker.pos, Vector3.ZERO) < 8.0,
		"they kneel at the trunk after %.0f s and pray" % waited)
	_check(walker.pose == "pray" and pt.status_lines().size() == 1, "the prayer is on screen: %s" % [pt.status_lines()])

	# 3. The wrong power does nothing. The right one answers it.
	_fill()
	_use("writhe")
	_check(pt.open.size() == 1, "writhing doesn't answer a wedding")
	tree.nutrients = 0.0
	var love := walker.love
	_use("fruit")
	_check(pt.open.is_empty() and pt.answered == 1, "fruit does")
	_check(walker.love > love + 0.2 and tree.nutrients > 0.0, "love and gifts follow")

	# 4. With roots through the village, prayers are heard where they're said.
	_main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 120.0)
	village.discovered = true
	_check(pt.pray("sick") and pt.open.size() == 1, "a sick person is prayed for")
	var who := int(pt.open[0]["who"])
	_check(village.villagers[who].sick and pt._kin(village.villagers[pt.open[0]["by"]], village.villagers[who]), "by their own family")
	village.selected = -1
	_use("heal")
	_check(not village.villagers[who].sick and pt.answered == 2, "healing finds them without a click")
	_check(pt.pray("sick"), "another falls sick")
	village.villagers[pt.open[0]["who"]].sick = false
	pt.sim_step(1.0)
	_check(pt.open.is_empty() and pt.answered == 2 and pt.ignored == 0, "one who mends alone is nobody's fault")

	_check(pt.pray("hungry"), "hunger is prayed about")
	_use("fruit")
	_check(pt.answered == 3, "fruit answers hunger")

	tree.skills.points = 99
	_check(pt.pray("rain"), "rain is prayed for")
	_main.raining = true
	pt.sim_step(1.0)
	_main.raining = false
	_check(pt.answered == 4, "rain from any sky answers it")

	# 5. Wolves need a root near the fold.
	_check(pt.pray("wolves"), "wolves come to the fold")
	pt._process(0.016)
	_check(pt._wolves.size() == Petitions.WOLVES and pt._wolves[0].visible, "and can be seen")
	_fill()
	_use("writhe")
	_check(pt.open.size() == 1, "writhing too far away doesn't move them")
	var f := pt.fold()
	_main.roots.load_points(PackedVector3Array([_main.roots.points[0], f + Vector3(4, 0, 0)]), PackedInt32Array([-1, 0]))
	_use("writhe")
	_check(pt.open.is_empty() and pt.answered == 5, "with a root by the fold they run")

	# 6. Left alone, a prayer runs out and the village sours.
	_check(pt.pray("hungry"), "hunger again")
	var by: Villager = village.villagers[pt.open[0]["by"]]
	by.love = 0.5
	pt.open[0]["left"] = 0.2
	pt.sim_step(1.0)
	_check(pt.ignored == 1 and by.love < 0.4 and pt.open.is_empty(), "an ignored prayer costs love")

	# 7. What gets asked can always be done.
	var kinds := {}
	for i in 300:
		pt._last_kind = ""
		kinds[pt._pick_kind()] = true
	_check(not kinds.has("rain") and kinds.has("sick") and kinds.has("wolves"), "no one asks for rain before you can call it (%s)" % [kinds.keys()])

	# 8. Generated towns.
	var s: Dictionary = _main.terrain.heights.settlements.in_rect(Rect2(-60000, -60000, 120000, 120000))[0]
	var rec: Dictionary = _main.town_life._new_record(s)
	rec["cells"] = {1: true}
	_main.town_life.towns[s["id"]] = rec
	pt.town_pray(s["id"], "hungry")
	_check(pt.open.size() == 1 and s["name"] in _said[-1], "a town prays: %s" % _said[-1])
	var before: float = rec["love"]
	_use("fruit")
	_check(pt.open.is_empty() and rec["love"] > before + 0.12, "and is glad of the answer")

	# 9. Goals and saving.
	_check(pt.pray("wedding"), "one more prayer")
	_main.goals.slots.erase("quick")
	_main.threats.bands.clear()
	_main.goals.check()
	_check(_main.goals.slots["quick"]["id"] == "prayer", "the quick goal is to answer it: %s" % _main.goals.slots["quick"]["text"])
	var was := pt.open.duplicate(true)
	SaveGame.save(_main, SAVE)
	pt.open = []
	pt.answered = 0
	SaveGame.load_into(_main, SAVE)
	_check(pt.open == was and pt.answered == 6, "open prayers survive a save (%d answered)" % pt.answered)

	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _fill() -> void:
	_main.tree.energy = _main.tree.energy_cap()
	_main.tree.water = _main.tree.water_cap()


func _use(power: String) -> void:
	_fill()
	_main._power_cooldown = 0.0
	_main.use_power(power)


func _check(good: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good
