extends SceneTree
## Headless check of the four evolutions: each can be chosen at Sapling, its skills bought, and its
## power (key 7) works on the village. Also checks that only one evolution can be chosen.
## Run: godot --headless --path . --script res://tests/evolution_test.gd

const Bot := preload("res://tests/bot.gd")

var _main: Node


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
	var tree: TreeState = main.tree
	var village: Village = main.village
	var ev: Evolution = main.evolution
	var ok := true
	for i in 3000:
		main.sim_step(0.1)
		if i % 40 == 0:
			Bot.maybe_grow_root(main, tree, main.soil, main.roots)
	# Before Sapling, evolving is refused.
	tree.skills.points = 10
	if tree.stage < 2 and tree.skills.buy("evo_death"):
		print("FAIL: evolved before Sapling")
		ok = false
	tree.height = 5.0
	tree.stage = 2
	main.sim_step(0.1)
	# Let the tree see the whole village and the village know the tree, as late game would.
	main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 70.0)
	village.knows_tree = true
	var target := village.ground(WorldLayout.village_point(-10.0, 0.0))
	var plans := {
		"evo_death": ["grave_call", "rot_bloom", "legion"],
		"evo_storm": ["lightning", "thunderhead", "static_roots"],
		"evo_sun": ["sanctuary", "dawnlight", "pilgrims"],
		"evo_spore": ["spore_cloud", "mycelium", "fruiting_bodies"],
	}
	for evo in plans:
		tree.skills.levels = {}
		tree.skills.points = 30
		main._on_skills_changed()
		var bought := tree.skills.buy(evo)
		for id in plans[evo]:
			bought = tree.skills.buy(id) and bought
		var other := "evo_sun" if evo != "evo_sun" else "evo_death"
		if tree.skills.buy(other):
			print("FAIL: chose two evolutions")
			ok = false
		# Daytime, with everyone out and about.
		while main.hour() < 9.0 or main.hour() > 15.0:
			main.sim_step(0.5)
		main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 70.0)  # Buying skills redoes sight.
		for v in village.villagers:
			v.sick = v.id % 7 == 0
		main.sim_step(0.1)
		var sick_before := village.villagers.filter(func(v): return v.sick).size()
		var fear_before := village.average_fear()
		tree.energy = tree.energy_cap()
		tree.health = 50.0
		ev.cooldown = 0.0
		var msg: String = ev.use_power(target)
		var health_after_power := tree.health
		var to_tree := village.villagers.filter(func(v): return v.activity == "to_tree").size()
		var sick := village.villagers.filter(func(v): return v.sick).size()
		var nutrients_before := tree.nutrients
		for i in 900:
			main.sim_step(0.1)
		var line := "%s: bought=%s  power: %s" % [Skills.DEFS[evo]["name"], bought, msg]
		match evo:
			"evo_death":
				line += "  | dead=%d rot_extent=%.0f m fear %.2f->%.2f" % [ev.thralls.size(), ev.rot.extent,
					fear_before, village.average_fear()]
				ok = ok and ev.thralls.size() == 3 and ev.rot.extent > 5.0
			"evo_storm":
				line += "  | rain every %.0f s, strikes that fed the tree %d, fear %.2f->%.2f" % [ev.rain_every(100.0),
					ev.strikes_absorbed, fear_before, village.average_fear()]
				line += ", health 50->%.0f" % tree.health
				ok = ok and ev.rain_every(100.0) < 100.0 and "Lightning" in msg and ev.strikes_absorbed > 0 and tree.health > 80.0
			"evo_sun":
				line += "  | sick left %d (of %d), light at night %.2f" % [
					sick, sick_before, tree.effective_light(0.0)]
				line += ", health 50->%.0f" % health_after_power
				ok = ok and "healed" in msg and is_equal_approx(tree.effective_light(0.0), 0.3) and sick < sick_before and health_after_power >= 90.0
			"evo_spore":
				line += "  | walking to tree right after: %d, root sight %.0f m, fungus %.1f m wide over %d cells" % [
					to_tree, tree.root_sight(), ev.fungus_radius(), ev.fungus_cells()]
				ok = ok and "breathe" in msg and ev.fungus_cells() > 50
		print(line)
		ok = ok and bought
		for t in ev.thralls:
			t["view"].queue_free()
		ev.thralls.clear()
	print("skills in the tree: %d" % Skills.DEFS.size())
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
