extends SceneTree
## Headless check of the Ages: what ends each one, what its card says, every gift, the card's keys and
## the pause, and saving (old saves included).
## Run: godot --headless --path . --script res://tests/ages_test.gd

const SAVE := "user://ages_test.json"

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
	var a: Ages = _main.ages
	var tree: TreeState = _main.tree
	var village: Village = _main.village
	_step(a)
	_check(a.age == 0 and a.cards.is_empty(), "the run starts in the Age of the Seed")

	# 1. The first Age ends at Sapling and waits for a gift.
	_main.sim_time += _main.DAY_LENGTH * 2.0
	_main.finds.count += 3
	_main.threats.driven_off += 2
	tree.height = 4.1
	tree.stage = 2
	_step(a)
	var card := a.pending()
	_check(not card.is_empty() and absf(card["days"] - 2.0) < 0.1, "reaching Sapling ends it, after 2 days")
	_check(card["rows"].has(["Buried things dug up", "3"]) and card["rows"].has(["Threats driven off", "2"]), "the card counts what was done")
	_check(not card["rows"].any(func(r): return r[0] == "Prayers answered"), "and leaves out what wasn't")
	_check(card["loves"] == "" and card["teller"].begins_with("Tobin"), "nobody in Thornwick has met the tree yet")
	_step(a)
	_check(a.cards.size() == 1 and a.age == 0, "the next Age waits for the choice")

	# 2. The card pauses the game. Picking a gift starts it again.
	_main.set_speed(4)
	_main._age_wait = 0.0
	_main._show_age_card(0.1)
	_check(_main.age_card.visible and _main.speed == 0, "the game stops while the card is open")
	_main.age_card.key(KEY_ESCAPE)
	_check(_main.age_card.visible, "and it can't be closed without choosing")
	_main.age_card.key(KEY_2)
	_check(not _main.age_card.visible and _main.speed == 4 and a.age == 1 and a.gifts == ["thorned_bark"], "key 2 takes the second gift")
	tree.health = 100.0
	tree.toughness = 0.0
	tree.hurt(10.0)
	_check(absf(tree.health - 92.0) < 0.01, "Thorned Bark turns 10 harm into 8")
	_main._open_ages(false)
	_main.age_card.key(KEY_C)
	_check(not _main.age_card.visible and _main.speed == 4, "C reads the old card and closes it again")

	# 3. The valley.
	tree.height = 12.1
	tree.stage = 3
	_step(a)
	_check(a.pending().is_empty(), "a Young Tree that hasn't reached Thornwick is still in the Age of the Valley")
	village.discovered = true
	village.knows_tree = true
	var friend: Villager = village.villagers.filter(func(v): return v.job != Villager.Job.CHILD)[4]
	for v: Villager in village.villagers:
		v.love = 0.5
		v.fear = 0.0
	friend.love = 0.95
	_main.petitions.answered += 2
	_step(a)
	card = a.pending()
	_check(card.get("loves", "") == "%s loves you most (95%%)" % friend.full_name() and card["fears"] == "", "the card names who loves it most")
	_check(card["teller"].begins_with(friend.full_name()) and card["story"].contains("prayed"), "and they tell the story: %s" % card["story"])
	_check(not a.choose("skyward"), "gifts of other Ages can't be taken")
	var reach: float = tree.root_reach()
	a.choose("far_roots")
	_check(absf(tree.root_reach() / reach - 1.15) < 0.001, "Far Roots reaches 15% farther")

	# 4. The kingdom and the realm.
	_main.town_life.towns["test"] = {"rule": "taken", "s": {"name": "Testham"}}
	for v: Villager in village.villagers:
		v.love = 0.0
		v.fear = 0.6
	_step(a)
	_check(a.pending().get("story", "").contains("Testham"), "taking a town ends the Age of the Kingdom: %s" % a.pending().get("story", ""))
	var grow: float = _main.offshoot_grow_time(Vector3(100, 0, 0))
	a.choose("root_roads")
	_check(absf(_main.offshoot_grow_time(Vector3(100, 0, 0)) / grow - 0.5) < 0.001, "Root Roads halves the wait for offshoots")
	_main.town_life.towns.erase("test")
	_main.church.fallen = true
	_step(a)
	_check(a.pending().get("teller", "").contains("bell-ringer"), "the cathedral's fall ends the Age of the Realm")

	# 5. Saving, with the card still waiting.
	SaveGame.save(_main, SAVE)
	a.from_dict({"age": 0, "gifts": [], "cards": [], "from": a.totals(), "grown": 0.0})
	_check(tree.gift_reach == 1.0, "a new run has no gifts")
	SaveGame.load_into(_main, SAVE)
	_check(a.age == 3 and a.gifts.size() == 3 and a.cards.size() == 4 and not a.pending().is_empty()
		and is_equal_approx(tree.gift_reach, 1.15), "Ages, gifts and the waiting card are saved")
	a.choose("even_seasons")
	_step(a)
	_check(a.title() == "Age of the World" and a.pending().is_empty(), "the last Age doesn't end")
	_main.seasons.jump_to(Seasons.WINTER)
	_check(is_equal_approx(_main.seasons.effect("light"), lerpf(1.0, Seasons.EFFECTS[Seasons.WINTER]["light"], 0.5)), "Even Seasons halves the dark of winter")

	# 6. A save from before Ages starts in the Age it has reached, with no cards to sit through.
	a.from_dict({})
	_check(a.age == 2 or a.age == 1, "an old save skips ahead (Age %d)" % a.age)
	_check(a.cards.is_empty() and a.gifts.is_empty(), "without old cards")

	# 7. Every gift does something, and every Age but the last offers three.
	var used := []
	for i in Ages.AGES.size() - 1:
		used.append_array(Ages.AGES[i]["gifts"])
	used.sort()
	var all := Ages.GIFTS.keys()
	all.sort()
	_check(used == all and used.size() == 12, "each gift is offered once")
	for g in all:
		a.gifts = [g] as Array[String]
		a._apply()
		_check(a._mults.size() == 1 and _felt(a._mults.keys()[0]), "%s is wired in" % g)
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


## Whether the gift's number is read by the game: on the tree, or asked for by a script.
func _felt(what: String) -> bool:
	if "gift_" + what in _main.tree:
		return _main.tree.get("gift_" + what) != 1.0
	for path in ["main", "seasons", "planet/town_life", "village/village"]:
		if FileAccess.get_file_as_string("res://scripts/%s.gd" % path).contains("ages.mult(\"%s\")" % what):
			return true
	return false


func _step(a: Ages) -> void:
	a.sim_step(Ages.EVERY)


func _check(good: bool, what: String) -> void:
	print("%s %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good
