extends SceneTree
## Headless Phase 1 check: plays 30 simulated minutes with a bot (roots, fruit, healing, writhing)
## and reports when the caravan passes, when Thornwick is discovered, offerings, food and feelings.
## Also measures how long one simulation step takes, since 10x speed runs ten per frame.
## Run: godot --headless --path . --script res://tests/village_test.gd

const Bot := preload("res://tests/bot.gd")
const DT := 0.1
const MINUTES := 40.0

var _main: Node
var _messages: Array = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_run(_main)
	return true


func _run(main) -> void:
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var village: Village = main.village
	var tree: TreeState = main.tree
	main.petitions.message.connect(func(t: String): _messages.append([main.sim_time, t]))
	village.message.connect(func(t: String): _messages.append([main.sim_time, t]))
	var times := {}
	var offerings := 0
	var next_report := 0.0
	var next_root := 0.0
	var next_power := 0.0
	var steps := int(MINUTES * 60.0 / DT)
	var sim_usec := 0
	for s in steps:
		var t0 := Time.get_ticks_usec()
		main.sim_step(DT)
		sim_usec += Time.get_ticks_usec() - t0
		var t: float = main.sim_time
		if t >= next_root:
			next_root = t + 4.0
			Bot.maybe_grow_root(main, tree, main.soil, main.roots)
			Bot.buy_skills(tree)
			if tree.stage >= 2:
				Bot.explore(main, tree, main.roots)
		if t >= next_power:
			next_power = t + 7.0
			Bot.answer_prayers(main, tree)
			_bot_powers(main, village, tree)
		for key in ["discovered", "knows_tree"]:
			if village.get(key) and not times.has(key):
				times[key] = t
		var cs: String = "caravan_" + village.caravan_state
		if not times.has(cs):
			times[cs] = t
		if not times.has("stage%d" % tree.stage):
			times["stage%d" % tree.stage] = t
		if t >= next_report:
			next_report += 120.0
			var out := 0
			var home := 0
			for v in village.villagers:
				if v.inside:
					home += 1
			print("t=%4.0fs h=%5.2f E=%6.1f food=%5.1fd love=%.2f fear=%.2f hour=%5.1f inside=%d/%d fields=%s" % [
				t, tree.height, tree.energy, village.days_of_food(), village.average_love(),
				village.average_fear(), main.hour(), home, village.villagers.size(),
				",".join(village.fields.map(func(f): return "%.2f" % f["health"]))])
	for m in _messages:
		if "brought you" in m[1]:
			offerings += 1
	var seen := {}
	for m in _messages:
		var key: String = m[1].split(" ")[0] if "brought" in m[1] else m[1]
		if not seen.has(m[1]) and not "brought" in m[1]:
			print("  [%4.0fs] %s" % [m[0], m[1]])
		seen[m[1]] = true
	print("prayers answered: %d, ignored: %d" % [main.petitions.answered, main.petitions.ignored])
	print("offerings received: %d" % offerings)
	print("offshoots: %d   skills: %s   unspent points: %d" % [main.offshoots.size(), str(tree.skills.levels), tree.skills.points])
	print("perceived extent: %.0f m   villagers heard right now: %d" % [main.perception.extent,
		village.villagers.filter(func(v): return v.heard).size()])
	print("average sim step: %.3f ms (10x speed needs 10 per 16.7 ms frame)" % (sim_usec / 1000.0 / steps))
	for k in times:
		print("%s at %.0f s (%.1f min)" % [k, times[k], times[k] / 60.0])
	# A sample of what people are saying.
	for i in [0, 7, 15, 30, village.villagers.size() - 1]:
		var v: Villager = village.villagers[i]
		print("%s (%s): %s" % [v.full_name(), v.job_name(), " | ".join(v.transcript.slice(-3))])
	var ok: bool = times.has("caravan_traveling") and times.has("stage2") \
		and times["caravan_traveling"] >= times["stage2"] and times.has("caravan_arrived") \
		and times.has("discovered") and times["discovered"] > 12.0 * 60.0 and times["discovered"] < 38.0 * 60.0 \
		and offerings > 0
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


func _bot_powers(main, village: Village, tree: TreeState) -> void:
	for v in village.villagers:
		if v.activity == "chop":
			main.use_power("writhe")
			return
	if village.knows_tree:
		for v in village.villagers:
			if v.sick and tree.energy > main.HEAL_COST + 10.0:
				village.selected = v.id
				main.use_power("heal")
				return
		if (village.days_of_food() < 2.0 or village.average_love() < 0.5) and tree.energy > tree.energy_cap() * 0.6:
			main.use_power("fruit")
