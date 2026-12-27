class_name Legacy
extends RefCounted
## What outlives a tree. A tree that has finished the Age of the Valley (or was broken and grew back)
## drops a seed, and the seed starts a new world: another planet, one of four lands, and whatever its
## memories allow. Memories come from every Age any tree has finished. They are never used up: each
## new tree may carry as many traits as they cover, and hardships make room for more.
##
## Every tree keeps its own save, so an old one can always be gone back to. Everything here is static
## because it has to survive the scene being loaded again.

const LANDS := {
	"woodland": {"name": "Woodland", "text": "Mild and green, with rain most days.", "latitude": 45.0, "moisture": 0.55, "biome": Biomes.TEMPERATE},
	"savanna": {"name": "Dry South", "text": "Leaves take 5% more from the sun. The soil holds 40% less water.", "does": {"light": 1.05}, "latitude": 20.0, "moisture": 0.42, "biome": Biomes.SAVANNA},
	"north": {"name": "Cold North", "text": "Pines on poor, hard ground. Roots cost 30% more and find fewer nutrients.", "latitude": 62.0, "moisture": 0.55, "biome": Biomes.BOREAL},
	"jungle": {"name": "Deep Jungle", "text": "Rich, wet soil and gentle seasons. Roots cost 40% more.", "does": {"weather": 0.5}, "latitude": 4.0, "moisture": 0.72, "biome": Biomes.JUNGLE},
}
## Each covers `cost` memories. `does` multiplies one of the game's numbers, like the gifts in Ages.
const TRAITS := {
	"old_lessons": {"name": "Old Lessons", "cost": 2, "text": "Start with 3 skill points."},
	"early_shoot": {"name": "Early Shoot", "cost": 3, "text": "Start as a Seedling, 1 m tall."},
	"known_name": {"name": "Known by Name", "cost": 2, "text": "Thornwick starts out 25% fond of you."},
	"dreamer": {"name": "Dreamer", "cost": 2, "text": "A spirit wakes with you (9)."},
	"wide_roots": {"name": "Wide Roots", "cost": 3, "text": "Roots reach 10% farther.", "does": {"reach": 1.1}},
	"quick_sap": {"name": "Quick Sap", "cost": 1, "text": "Wounds close 50% faster.", "does": {"regen": 1.5}},
	"broad_leaves": {"name": "Broad Leaves", "cost": 4, "text": "Leaves take 10% more from the sun.", "does": {"light": 1.1}},
}
## Hardships give `gives` memories to spend on traits.
const HARDSHIPS := {
	"harsh_years": {"name": "Harsh Years", "gives": 1, "text": "Dry summers and dark winters bite half again as hard.", "does": {"weather": 1.5}},
	"poor_soil": {"name": "Poor Soil", "gives": 2, "text": "Roots draw 15% less water and nutrients.", "does": {"absorb": 0.85}},
	"bold_enemies": {"name": "Bold Enemies", "gives": 2, "text": "Threats come twice as often.", "does": {"calm": 0.5}},
	"cold_welcome": {"name": "Cold Welcome", "gives": 1, "text": "Gifts and offerings are worth 30% less.", "does": {"gifts": 0.7}},
}
## Memories for finishing each Age.
const AGE_MEMORIES := [1, 2, 3, 5]
const RIPE_AGE := 2  ## Ages finished before a seed ripens.
const FIRST_SEED := 1337

static var folder := "user://"
static var live := false  ## Off in tests, so they never touch the player's trees.
## Every tree so far: {seed, land, traits, hardships, ages, evolution, height, days}.
static var trees: Array = [_new_tree(FIRST_SEED, "woodland", [], [])]
static var current := 0
static var _resume := false  ## Load the current tree's save once its world is up.
static var _saved_here := false  ## This session's game and the current tree's save are the same run.


static func _new_tree(world_seed: int, land: String, traits: Array, hardships: Array) -> Dictionary:
	return {"seed": world_seed, "land": land, "traits": traits.duplicate(), "hardships": hardships.duplicate(),
		"ages": 0, "evolution": "", "height": 0.3, "days": 0.0}


static func tree() -> Dictionary:
	return trees[current]


static func forget_all() -> void:
	trees = [_new_tree(FIRST_SEED, "woodland", [], [])]
	current = 0
	_resume = false
	_saved_here = false


# --- Memories ------------------------------------------------------------------------------------

## Every tree's finished Ages, plus one for the first tree to finish two of them in each land, and
## one for each evolution and each blend of two tried.
static func memories() -> int:
	var sum := 0
	var firsts := {}
	for t: Dictionary in trees:
		for i in mini(t["ages"], AGE_MEMORIES.size()):
			sum += AGE_MEMORIES[i]
		if t["ages"] >= RIPE_AGE:
			firsts[t["land"]] = true
		if t["evolution"] != "":
			firsts[t["evolution"]] = true
		if t.get("blend", "") != "":
			firsts[t["blend"]] = true
	return sum + firsts.size()


## Memories left over after these choices (negative: too many traits).
static func left(traits: Array, hardships: Array) -> int:
	var n := memories()
	for t in traits:
		n -= int(TRAITS[t]["cost"])
	for h in hardships:
		n += int(HARDSHIPS[h]["gives"])
	return n


## What the current tree's land, traits and hardships do, as multipliers for Ages.
static func effects() -> Array:
	var out := [LANDS[tree()["land"]].get("does", {})]
	for t in tree()["traits"]:
		out.append(TRAITS[t].get("does", {}))
	for h in tree()["hardships"]:
		out.append(HARDSHIPS[h]["does"])
	return out


# --- Starting worlds -------------------------------------------------------------------------------

## Called before anything of the world is made.
static func prepare(main) -> void:
	live = live or main.get_tree().current_scene == main
	if live:
		read()
	var land: Dictionary = LANDS[tree()["land"]]
	WorldHeight.set_land(land["latitude"], land["moisture"], land["biome"])


## Called once the world is up: loads the tree gone back to, or gives a new one what it carries.
static func arrive(main) -> void:
	if _resume:
		_resume = false
		if main.load_game():
			return
	var t: TreeState = main.tree
	for trait_id in tree()["traits"]:
		match trait_id:
			"old_lessons":
				t.skills.points += 3
			"early_shoot":
				t.height = 1.0
			"known_name":
				for v: Villager in main.village.villagers:
					v.love = maxf(v.love, 0.25)
			"dreamer":
				main.finds.spirits += 1


## Whether the current tree has dropped a seed.
static func ripe(main) -> bool:
	return trees.size() > 1 or int(tree()["ages"]) >= RIPE_AGE or (main.dieback_count > 0 and main.tree.stage >= 2)


## Notes how far the current tree has come.
static func note(main) -> void:
	var t := tree()
	t["ages"] = maxi(t["ages"], main.ages.age)
	if main.tree.skills.evolution() != "":
		t["evolution"] = main.tree.skills.evolution()
		t["blend"] = main.tree.skills.blend()
	t["height"] = maxf(t["height"], main.tree.height)
	t["days"] = maxf(t["days"], main.sim_time / main.DAY_LENGTH)
	write()


## A world whose soil isn't barren around the trunk, so the first minutes aren't spent waiting.
static func _fair_seed() -> int:
	var s := 0
	for tries in 40:
		s = randi() % 1000000 + 1
		var soil := Soil.new(WorldLayout.WORLD_SIZE, s)
		var water := 0.0
		var food := 0.0
		var cells := 0
		for x in range(-10, 11, 2):
			for z in range(-10, 11, 2):
				var i := soil.index_at(Vector3(x, 0, z))
				water += soil.water(i)
				food += soil.nutrients(i)
				cells += 1
		if water / cells >= 1.4 and food / cells >= 1.0:
			break
	return s


## Saves this tree and starts a new one. Returns why it can't, or "".
static func plant(main, land: String, traits: Array, hardships: Array) -> String:
	if not ripe(main):
		return "No seed has ripened yet."
	note(main)
	if left(traits, hardships) < 0:
		return "Your memories don't stretch that far."
	if not keep(main):
		return "This tree could not be saved, so the seed stays where it is."
	trees.append(_new_tree(_fair_seed(), land, traits, hardships))
	current = trees.size() - 1
	_leave(false)
	return ""


## Saves this tree and goes back to another. Returns why it can't, or "".
static func go_back(main, i: int) -> String:
	if i == current:
		return "You are this tree."
	note(main)
	if not keep(main):
		return "This tree could not be saved, so you stay here."
	current = i
	_leave(true)
	return ""


static func _leave(resume: bool) -> void:
	_resume = resume
	_saved_here = false
	write()


## Saves the current tree before leaving it. If its save is of another run (the game was started and
## that save never loaded), the longer run wins and the other is kept beside it.
static func keep(main) -> bool:
	var path := save_path()
	if not _saved_here and FileAccess.file_exists(path):
		var old = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(old) == TYPE_DICTIONARY and float(old.get("sim_time", 0.0)) >= main.sim_time:
			return true
		if DirAccess.copy_absolute(path, path.replace(".json", "_before.json")) != OK:
			return false
	return SaveGame.save(main)


# --- Files -----------------------------------------------------------------------------------------

## The first tree keeps the name saves always had.
static func save_path(i: int = current) -> String:
	return folder + ("save.json" if i == 0 else "save_%d.json" % (i + 1))


## The current tree's save was just written or read by this session.
static func linked(path: String) -> void:
	if path == save_path():
		_saved_here = true


static func write() -> void:
	if not live:
		return
	var f := FileAccess.open(folder + "legacy.json", FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"trees": trees, "current": current}))


static func read() -> void:
	var path := folder + "legacy.json"
	if not FileAccess.file_exists(path):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY or d.get("trees", []).is_empty():
		return
	trees = d["trees"]
	for t: Dictionary in trees:
		t["seed"] = int(t["seed"])
		t["ages"] = int(t["ages"])
		t["traits"] = t["traits"].filter(func(k): return TRAITS.has(k))
		t["hardships"] = t["hardships"].filter(func(k): return HARDSHIPS.has(k))
		if not LANDS.has(t["land"]):
			t["land"] = "woodland"
	current = clampi(int(d.get("current", 0)), 0, trees.size() - 1)
