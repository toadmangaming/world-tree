extends SceneTree
## Headless check of second evolutions: when the choice opens, that the first path stays first, what
## each of the six blends does, both powers, and saving.
## Run: godot --headless --path . --script res://tests/blend_test.gd

const Bot := preload("res://tests/bot.gd")
const SAVE := "user://blend_test.json"

var _main: Node
var _ok := true
var _frame := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	if _frame > 3:  # A script error stopped the checks part way.
		print("RESULT: FAIL")
		quit(1)
		return true
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var tree: TreeState = _main.tree
	var sk: Skills = tree.skills
	var ev: Evolution = _main.evolution
	var village: Village = _main.village
	for i in 1500:
		_main.sim_step(0.1)
		if i % 40 == 0:
			Bot.maybe_grow_root(_main, tree, _main.soil, _main.roots)

	# 1. When the second choice opens.
	tree.height = 13.0
	tree.stage = 3
	sk.stage = 3
	sk.points = 60
	sk.buy("evo_sun")
	_check(not sk.buy("evo_death") and "Elder" in sk.blocker("evo_death"), "a Young Tree can't take a second path: %s" % sk.blocker("evo_death"))
	tree.height = 31.0
	tree.stage = 4
	sk.stage = 4
	_check(sk.second_open() and sk.buy("evo_death"), "an Elder Tree can")
	_check(sk.evolution() == "evo_sun" and sk.second() == "evo_death" and sk.title() == "Pale Sun", "Sun then Death is the Pale Sun, and Sun is still first")
	_check(not sk.buy("evo_storm") and "third" in sk.blocker("evo_storm"), "there is no third path")
	_check(TreeVisual.LOOKS.size() == 1 + 4 + 6 and Skills.BLENDS.keys().all(func(k): return TreeVisual.LOOKS.has(k)), "every blend has its own look")
	_check(sk.buy("sanctuary") and sk.buy("grave_call"), "both paths' skills can be learned")
	village.knows_tree = true

	# 2. Pale Sun: 7 is the first power, 0 the second, each with its own wait.
	_see()
	tree.energy = tree.energy_cap()
	ev.cooldown = 0.0
	_check("golden light" in ev.use_power(Vector3.ZERO), "7 is Sanctuary")
	_check("dead" in ev.use_power(Vector3.ZERO, true) and ev.thralls.size() == 3, "0 raises the dead right after")
	_check("gathering" in ev.use_power(Vector3.ZERO, true), "and then gathers on its own")
	_check(is_equal_approx(tree.effective_light(0.0), 0.3), "the Pale Sun drinks more light at night")
	var v: Villager = village.villagers.filter(func(x): return x.job != Villager.Job.CHILD)[0]
	_main.petitions.open.clear()
	_main.petitions.pending = {}
	for t in ev.thralls:
		t["pos"] = v.pos
	v.heard = true
	v.sick = true
	v.fear = 0.5
	ev._fear_tick = 0.0
	ev._step_thralls(0.001)
	_check(not v.sick and v.fear < 0.5, "its dead heal and calm people")

	# 3. Saving keeps which came first.
	SaveGame.save(_main, SAVE)
	sk.first_path = ""
	SaveGame.load_into(_main, SAVE)
	_check(sk.evolution() == "evo_sun" and sk.title() == "Pale Sun" and ev.cooldown_second > 0.0, "order and waits are saved")
	_main._last_evolution = ""
	_main._sight_signature = ""
	_main._on_skills_changed()
	_check(_main._last_evolution == "evo_death+evo_sun", "a blended save opens in a fresh game")
	sk.first_path = ""
	sk.levels = {"evo_death": 1}
	_check(sk.evolution() == "evo_death" and sk.title() == "Death Tree", "a save from before blends still knows its evolution")

	# 4. Blight Storm.
	_become("evo_death", "evo_storm")
	ev.thralls.clear()
	ev.strike(Vector3(30, 0, 30))
	ev.rot.flush()
	_check(ev.thralls.size() == 1 and ev.rot.at(Vector3(30, 0, 30)) > 0.5, "Blight Storm: a strike rots the ground and wakes the dead")
	for i in 10:
		ev.strike(Vector3(30, 0, 30))
	_check(ev.thralls.size() == Evolution.BLEND_DEAD, "but only %d of them" % Evolution.BLEND_DEAD)
	ev.refresh()
	_check(ev.rot.at(Vector3(30, 0, 30)) > 0.5, "and the scar stays")

	# 5. Grave Garden.
	_become("evo_spore", "evo_death")
	for t in ev.thralls:
		t["view"].queue_free()
	ev.thralls.clear()
	ev._grave_timer = 0.05
	_main.sim_step(0.1)
	_check(ev.thralls.size() == 1, "Grave Garden: the fungus raises the dead by itself")

	# 6. Sunstorm.
	_become("evo_storm", "evo_sun")
	_main.raining = false
	var dry: float = _main.daylight()
	_main.raining = true
	_check(is_equal_approx(_main.daylight(), dry), "Sunstorm: rain doesn't dim the sun")
	_see()
	v.heard = true
	v.sick = true
	v.fear = 0.5
	ev.strike(Vector3.ZERO)
	_check(not v.sick and v.fear < 0.5, "and a strike on the tree heals")

	# 7. Spore Rain.
	_become("evo_spore", "evo_storm")
	ev.spore_age = 0.0
	v.heard = true
	v.love = 0.2
	ev._spore_rain_timer = 0.0
	ev.sim_step(1.0, 0.0, true)
	_check(is_equal_approx(ev.spore_age, 4.0) and v.love > 0.2, "Spore Rain: rain spreads the fungus and wins hearts")
	ev.spore_age = 1.0e6
	_check(is_equal_approx(ev.fungus_radius(), 20.0), "and it reaches 6 m wider")

	# 8. Golden Garden.
	_become("evo_sun", "evo_spore")
	ev.sim_step(0.1, 0.0, false)
	_check(tree.garden_light > 1.0 and tree.garden_light <= 1.0 + Evolution.GARDEN_LIGHT, "Golden Garden: the fungus drinks light (x%.2f over %d cells)" % [tree.garden_light, ev.fungus_cells()])
	var plain := _harvest(false)
	var gold := _harvest(true)
	_check(gold > plain * 1.2, "and crops grow better on it (%.2f, %.2f without)" % [gold, plain])
	_become("evo_spore", "")
	_check(_harvest(true) < plain * 0.5, "where the Spore Mother alone kills them")

	# 9. The skill map shows what a second path would make.
	var panel: SkillPanel = _main.skill_panel
	_check(sk.second_open() and panel._seen("evo_death") == SkillPanel.Seen.REVEALED, "the skill map opens the other paths at Elder")
	sk.stage = 3
	_check(panel._seen("evo_death") == SkillPanel.Seen.LOCKED, "and keeps them locked before it")
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _become(first: String, other: String) -> void:
	var sk: Skills = _main.tree.skills
	sk.levels = {first: 1}
	sk.first_path = first
	sk.stage = 4
	sk.points = 20
	if other != "":
		sk.buy(other)
	else:
		_main._on_skills_changed()


func _see() -> void:
	_main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 70.0)
	_main.perception.flush()


## Food from one spell of growing, with every field under rot (or fungus) or none.
func _harvest(covered: bool) -> float:
	var village: Village = _main.village
	_main.evolution.rot.clear()
	if covered:
		_main.evolution.rot.add_circle(WorldLayout.VILLAGE_CENTER, 90.0)
	_main.evolution.rot.flush()
	for f in village.fields:
		for cell: int in f["cells"]:
			_main.soil.set_water(cell, 2.0)
	village.food = 0.0
	village._grow_crops(1.0)
	return village.food


func _check(good: bool, what: String) -> void:
	print("%s %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good
