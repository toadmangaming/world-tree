extends SceneTree
const Bot := preload("res://tests/bot.gd")
## How long a steady player takes to get roots into the capital (where the church wakes up).
## A bot grows the tree like the pacing test until it is an Elder Tree, then marches a chain of
## roots and offshoots straight at the capital, spending only what it earns. Prints the game time
## of each stage, the march, and what held it back. Takes a few minutes.
## Run: godot --headless --path . --script res://tests/capital_reach_test.gd [-- max_hours]

const DT := 0.2

var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var m = _main
	var tree: TreeState = m.tree
	var roots: RootNetwork = m.roots
	var args := OS.get_cmdline_user_args()
	var max_hours := float(args[0]) if args.size() > 0 else 6.0
	var cap: Dictionary = m.terrain.heights.settlements.capital
	var goal := Vector3(cap["pos"].x, 0, cap["pos"].y)
	var city_r: float = cap["radius"]
	print("capital %s at %.1f km (radius %.0f m)" % [cap["name"], goal.length() / 1000.0, city_r])
	var stage_at := {}
	var next_root := 0.0
	var next_skill := 0.0
	var next_report := 0.0
	var march_start := -1.0
	var energy_spent_march := 0.0
	var waits := {"energy": 0.0, "nutrients": 0.0}
	var t_real := Time.get_ticks_msec()
	var income := Vector2.ZERO  # Energy, nutrients earned while marching.
	while m.sim_time < max_hours * 3600.0:
		var before := Vector2(tree.energy, tree.nutrients)
		m.sim_step(DT)
		if march_start >= 0.0:
			income += (Vector2(tree.energy, tree.nutrients) - before).max(Vector2.ZERO)
		var t: float = m.sim_time
		if not stage_at.has(tree.stage):
			stage_at[tree.stage] = t
			print("%-10s at %5.1f min (%.1f m tall, reach %.0f m, offshoot reach %.0f m)" % [tree.stage_name(), t / 60.0,
				tree.height, tree.root_reach(), tree.offshoot_reach()])
		if t >= next_skill:
			next_skill = t + 10.0
			Bot.buy_skills(tree)
		if tree.stage < 4:
			if t >= next_root:
				next_root = t + 3.0
				Bot.maybe_grow_root(m, tree, m.soil, roots)
			continue
		# Elder Tree: march on the capital. Keep feeding the tree too, now and then.
		if march_start < 0.0:
			march_start = t
			tree.auto_grow = false  # Save nutrients for offshoots instead of height, as a player would.
		if t >= next_root:
			next_root = t + 3.0
			if tree.water < tree.water_cap() * 0.3 or tree.nutrients < 10.0:
				Bot.maybe_grow_root(m, tree, m.soil, roots)
			var e0: float = tree.energy
			var tip := roots.nearest_point(goal, 1e9)
			var p := roots.points[tip]
			if WorldLayout.flat_distance(p, goal) < city_r:
				print("\nroots reach %s at %.1f h (%.1f min after Elder; march took %.1f h)" % [cap["name"], t / 3600.0,
					(t - stage_at[4]) / 60.0, (t - march_start) / 3600.0])
				break
			var far := true
			for o in m.origins():
				if WorldLayout.flat_distance(p, o[0]) < float(o[1]) - 2.0:
					far = false
			if far:
				var why: String = m.plant_offshoot(p)
				if "Too close" in why:
					waits["rooting"] = waits.get("rooting", 0.0) + 3.0  # The newest offshoot is still taking root.
				elif why != "":
					waits["nutrients" if "nutrients" in why and tree.energy >= m.offshoot_cost(p).x else "energy"] += 3.0
			else:
				var dir := goal - p
				dir.y = 0.0
				var added: float = m.try_grow_root(tip, p + dir.normalized() * m.max_stroke())
				if added < 1.0:
					waits["energy"] += 3.0
			energy_spent_march += maxf(e0 - tree.energy, 0.0)
		if t >= next_report:
			next_report = t + 1800.0
			if march_start >= 0.0:
				var tipd := WorldLayout.flat_distance(roots.points[roots.nearest_point(goal, 1e9)], goal)
				print("t=%4.1f h  %.1f km to go, %d offshoots, E %.0f/%.0f N %.0f/%.0f, waited for energy %.0f min, nutrients %.0f min, offshoots to take root %.0f min (%.0f s real)" % [
					t / 3600.0, tipd / 1000.0, m.offshoots.size(), tree.energy, tree.energy_cap(), tree.nutrients,
					tree.nutrient_cap(), waits["energy"] / 60.0, waits["nutrients"] / 60.0, waits.get("rooting", 0.0) / 60.0, (Time.get_ticks_msec() - t_real) / 1000.0])
	var reached := WorldLayout.flat_distance(roots.points[roots.nearest_point(goal, 1e9)], goal) < city_r
	if not reached:
		print("\nnot there after %.1f h" % (m.sim_time / 3600.0))
	var hours := maxf((m.sim_time - march_start) / 3600.0, 0.01)
	print("earned while marching: %.0f energy/h, %.0f nutrients/h" % [income.x / hours, income.y / hours])
	print("march energy %.0f, %d offshoots, %.0f km of roots" % [energy_spent_march, m.offshoots.size(), roots.total_length / 1000.0])
	# Tyler chose about 3 game hours to reach the capital.
	var ok: bool = reached and m.sim_time > 2.0 * 3600.0 and m.sim_time < 4.0 * 3600.0
	print("RESULT: %s" % ("PASS capital reached in 2-4 game hours" if ok else "FAIL capital not reached in 2-4 game hours"))
	return true
