extends SceneTree
## Headless check of seeds: when one ripens, what memories allow, planting a new world in each land,
## what traits and hardships do there, and going back to an old tree. Works in its own folder, away
## from the player's saves.
## Run: godot --headless --path . --script res://tests/legacy_test.gd

const DIR := "user://legacy_test/"

var _ok := true
var _step := 0
var _busy := false
var _old: Node
var _marks := {}


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + f)
	Legacy.folder = DIR
	change_scene_to_file("res://scenes/main.tscn")


func _process(_delta: float) -> bool:
	var main := current_scene
	if main == null or main == _old or main.get("tree") == null or main.seed_panel == null or not main.is_node_ready():
		return false
	if _busy:  # A script error stopped the last step part way.
		print("RESULT: FAIL")
		quit(1)
		return true
	_busy = true
	main.set_speed(0)
	match _step:
		0:
			_first_tree(main)
		1:
			_second_tree(main)
		2:
			_back_at_first(main)
		3, 4:
			_other_land(main)
		5:
			_other_land(main)
			print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
			quit(0 if _ok else 1)
			return true
	_step += 1
	_old = main
	_busy = false
	return false


func _first_tree(main) -> void:
	_check(Legacy.live and main.world_seed == 1337 and WorldHeight.home_biome == Biomes.TEMPERATE, "the first tree has the world it always had")
	main.hud.seeds_pressed.emit()
	_check(main.seed_panel.visible and main.speed == 0 and not Legacy.ripe(main), "the panel opens before a seed is ripe, and says so")
	_check(Legacy.plant(main, "north", [], []) != "", "but nothing can be planted")
	main.seed_panel.close()
	for i in 100:
		main.sim_step(0.1)
	main.tree.height = 13.0
	main.tree.stage = 3
	main.ages.age = 2
	main.ages.gifts = ["open_hands", "far_roots"] as Array[String]
	main.tree.skills.levels["evo_sun"] = 1
	Legacy.note(main)
	_check(Legacy.ripe(main), "a seed ripens after two Ages")
	_check(Legacy.memories() == 1 + 2 + 1 + 1, "two Ages, a first land and a first evolution are worth 5 memories (%d)" % Legacy.memories())
	_check(Legacy.left(["broad_leaves", "old_lessons"], []) == -1, "traits can cost too much")
	_check(Legacy.plant(main, "north", ["broad_leaves", "old_lessons"], []) != "" and Legacy.trees.size() == 1, "and then the seed isn't planted")
	_check(Legacy.left(["broad_leaves", "old_lessons"], ["poor_soil"]) == 1, "a hardship makes room")
	_marks["ground"] = main.terrain.height_at(60, 60)
	_marks["cap"] = main.terrain.heights.settlements.capital["name"]
	# Through the panel, as a player would.
	main.open_seeds()
	main.seed_panel.planted.emit("north", ["old_lessons", "early_shoot", "known_name"], ["poor_soil", "bold_enemies"])
	_check(FileAccess.file_exists(DIR + "save.json"), "the old tree is saved first")


func _second_tree(main) -> void:
	_check(Legacy.current == 1 and main.world_seed != 1337, "a new world grows from the seed")
	_check(main.terrain.heights.settlements.capital["name"] != _marks["cap"] or main.terrain.height_at(60, 60) != _marks["ground"], "with other ground and other towns")
	_check(main.biome_at(Vector3.ZERO) == Biomes.BOREAL, "in the Cold North")
	_check(main.tree.skills.points >= 3 and absf(main.tree.height - 1.0) < 0.05, "Old Lessons and Early Shoot are there from the start")
	_check(main.village.villagers.all(func(v): return v.love >= 0.25), "and Thornwick has heard good things")
	_check(is_equal_approx(main.ages.mult("absorb"), 0.85) and is_equal_approx(main.ages.mult("calm"), 0.5), "hardships bite")
	_check(main.ages.age == 0 and main.sim_time < 1.0 and main.tree.skills.evolution() == "", "everything else starts over")
	_check(Legacy.ripe(main), "a seed can always be planted again")
	for i in 100:
		main.sim_step(0.1)
	_check(main.tree.stage == 1, "and it grows")
	main.set_root_view(true)
	main.open_seeds()
	main.seed_panel.returned.emit(0)
	_check(FileAccess.file_exists(DIR + "save_2.json"), "the second tree has its own save")


func _back_at_first(main) -> void:
	_check(Legacy.current == 0 and main.world_seed == 1337 and main.terrain.height_at(60, 60) == _marks["ground"], "going back finds the old world")
	_check(absf(main.tree.height - 13.0) < 0.05 and main.ages.age == 2 and main.tree.skills.has("evo_sun"), "and the old tree as it was left")
	_check(is_equal_approx(main.ages.mult("absorb"), 1.0) and is_equal_approx(main.tree.gift_reach, 1.15), "with its own gifts and no hardships")
	Legacy.tree()["ages"] = 0
	_check(main.load_game() and Legacy.ripe(main), "a save from before seeds has its seed at once")
	# A game started without loading the save must not replace it.
	Legacy._saved_here = false
	main.sim_time = 1.0
	_check(Legacy.keep(main), "a short run started by accident")
	var kept = JSON.parse_string(FileAccess.get_file_as_string(DIR + "save.json"))
	_check(kept["sim_time"] > 5.0, "doesn't overwrite a longer save")
	main.sim_time = 5000.0
	_check(Legacy.keep(main) and FileAccess.file_exists(DIR + "save_before.json"), "and a longer run keeps the old save beside its own")
	# The file holds it all.
	var before := JSON.stringify(Legacy.trees)
	Legacy.forget_all()
	Legacy.read()
	_check(Legacy.trees.size() == 2 and JSON.stringify(Legacy.trees).to_lower().length() >= before.length() - 8, "trees are remembered between sessions")
	_check(Legacy.plant(main, "savanna", ["wide_roots", "quick_sap"], []) == "", "off to the Dry South")
	main._leave_world("")


func _other_land(main) -> void:
	var land: String = Legacy.tree()["land"]
	_check(main.biome_at(Vector3(100, 0, 0)) == Legacy.LANDS[land]["biome"], "%s: the valley is that land" % land)
	_check(not main.terrain.heights.settlements.near(0, 0, 15000.0).is_empty(), "%s: there are places to find" % land)
	for i in 300:
		main.sim_step(0.1)
	_check(is_finite(main.tree.energy) and main.tree.height > 0.3, "%s: a seed grows here" % land)
	if _step < 5:
		_check(Legacy.plant(main, "jungle" if _step == 3 else "woodland", [], []) == "", "%s: and can drop another" % land)
		main._leave_world("")


func _check(good: bool, what: String) -> void:
	print("%s %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good
