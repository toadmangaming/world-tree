class_name Chores
extends RefCounted
## Plans the day's work for each villager. A chore is a short list of steps: walk somewhere, do
## something there for a while (with a pose the body acts out), and maybe carry something to the
## next place. Villagers pick chores by need: farmers water the driest field first, herbalists go to
## whoever is sick, and everyone heads for the church on Sunday morning.

const FIELD_NAMES := ["the long field", "the brook field", "the far field"]
const FIELD_CROPS := ["barley", "wheat", "oats"]

## What the listen-in panel says someone is doing.
const WORDS := {
	"water_crops": "watering the %s", "hoe": "hoeing the %s", "weed": "weeding the %s",
	"sow": "sowing %s", "harvest": "cutting %s", "scare_birds": "scaring crows off the %s",
	"fell": "felling timber", "split": "splitting firewood", "charcoal": "hauling wood to the forge",
	"gather_herbs": "gathering herbs", "tend_sick": "tending to %s", "dry_herbs": "hanging herbs to dry",
	"hammer": "hammering at the anvil", "bellows": "working the bellows", "quench": "fetching water for the forge",
	"mend_tools": "mending tools", "sit": "resting by the well", "stories": "telling the children stories",
	"pray": "praying at the church", "stroll": "taking a slow walk", "play": "playing", "help_water": "helping fetch water",
	"chase_sheep": "chasing the sheep", "draw_water": "drawing water", "tend_garden": "tending the croft garden",
	"sweep": "sweeping the doorstep", "sell": "selling wares on the green", "patrol": "keeping watch on the street",
	"mass": "at Sunday mass", "pray_tree": "praying to you", "shelter": "sheltering from the rain",
}


static func describe(v: Villager) -> String:
	var words: String = WORDS.get(v.task, "working")
	if not "%s" in words:
		return words
	if v.task == "tend_sick":
		return words % v.task_subject
	return words % v.task_subject if v.task_subject != "" else (words % "crops")


## Picks a chore for `v` and returns {task, subject, steps}. Each step is {at, pose, time, prop, effect}.
static func plan(v: Villager, village, hour: float, day: int, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	# Sunday morning: everyone who can walk goes to mass, once.
	if day % 7 == 6 and hour >= 7.5 and hour < 10.0 and v.last_mass_day != day \
			and v.job not in [Villager.Job.MERCHANT, Villager.Job.GUARD]:
		v.last_mass_day = day
		return _one("mass", "", village.around(village.church_pos, 1.0, 6.0), "pray", 26.0)
	# Morning chores around the house, before the real work starts.
	if hour < 8.5 and v.job not in [Villager.Job.CHILD, Villager.Job.MERCHANT, Villager.Job.GUARD] \
			and v.chores_day != day and rng.randf() < 0.5:
		v.chores_day = day
		return _house_chore(v, village, raining, rng)
	match v.job:
		Villager.Job.FARMER:
			return _farmer(v, village, hour, raining, rng)
		Villager.Job.WOODCUTTER:
			return _woodcutter(v, village, rng)
		Villager.Job.HERBALIST:
			return _herbalist(v, village, raining, rng)
		Villager.Job.SMITH:
			return _smith(v, village, rng)
		Villager.Job.ELDER:
			return _elder(v, village, raining, rng)
		Villager.Job.CHILD:
			return _child(v, village, raining, rng)
		Villager.Job.MERCHANT:
			return _one("sell", "", village.around(village.well_pos, 2.0, 4.0), "idle", rng.randf_range(20.0, 35.0))
		Villager.Job.GUARD:
			var steps := []
			for i in 3:
				steps.append(step(village.street_point(rng.randf_range(-40.0, 30.0)), "idle", rng.randf_range(3.0, 7.0)))
			return {"task": "patrol", "subject": "", "steps": steps}
	return _one("stroll", "", village.around(village.well_pos, 2.0, 9.0), "idle", 5.0)


static func step(at: Vector3, pose: String, time: float, prop: String = "", effect: String = "") -> Dictionary:
	return {"at": at, "pose": pose, "time": time, "prop": prop, "effect": effect}


static func _one(task: String, subject: String, at: Vector3, pose: String, time: float, prop: String = "") -> Dictionary:
	return {"task": task, "subject": subject, "steps": [step(at, pose, time, prop)]}


static func _house_chore(v: Villager, village, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	var home: Dictionary = village.houses[v.home]
	var r := rng.randf()
	if r < 0.4:
		return {"task": "draw_water", "subject": "", "steps": [
			step(village.water_spot(village.well_pos), "draw", 5.0, "bucket"),
			step(home["door"], "pour", 3.0, "bucket"),
		]}
	if r < 0.75 and not raining and home.has("garden"):
		var steps := []
		for i in 2:
			steps.append(step(village.around(home["garden"], 0.0, 2.2), "kneel", rng.randf_range(7.0, 11.0)))
		return {"task": "tend_garden", "subject": "", "steps": steps}
	return _one("sweep", "", village.around(home["door"], 0.4, 1.0), "sweep", 9.0, "broom")


static func _farmer(v: Villager, village, hour: float, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	if village.season() == Seasons.WINTER:  # Nothing to do in the fields; everyone needs wood.
		return _woodcutter(v, village, rng) if rng.randf() < 0.65 else _house_chore(v, village, true, rng)
	if raining:
		if rng.randf() < 0.6:
			return _one("shelter", "", village.around(village.barn_door, 0.5, 2.5), "idle", 18.0)
		return _one("hoe", FIELD_CROPS[v.id % village.fields.size()], village.field_point(v.id % village.fields.size(), rng), "hoe", 14.0, "hoe")
	# Look after their own strips, unless another field is clearly thirstier.
	var fi: int = v.id % village.fields.size()
	var driest: int = village.driest_field()
	if driest != fi and village.field_dryness(driest) > village.field_dryness(fi) + 0.2:
		fi = driest
	var crop: String = FIELD_CROPS[fi]
	var dry: float = village.field_dryness(fi)
	var choices := {"hoe": 2.0, "weed": 2.0, "scare_birds": 0.6}
	if dry > 0.25:
		choices["water_crops"] = 2.0 + dry * 8.0
	if hour < 10.0:
		choices["sow"] = 1.0
	if village.season() == Seasons.AUTUMN:
		choices["harvest"] = 5.0
	elif hour >= 13.0 and village.fields[fi]["health"] > 0.75:
		choices["harvest"] = 1.5
	var task := _weighted(choices, rng)
	var steps := []
	match task:
		"water_crops":
			for trip in 2:
				steps.append(step(village.water_spot(village.fields[fi]["center"]), "draw", 4.0, "bucket"))
				steps.append(step(village.dry_point_in_field(fi, rng), "pour", 5.0, "bucket", "water:%d" % fi))
		"hoe":
			for i in 2:
				steps.append(step(village.field_point(fi, rng), "hoe", rng.randf_range(9.0, 13.0), "hoe"))
		"weed", "sow":
			for i in 3:
				steps.append(step(village.field_point(fi, rng), "kneel", rng.randf_range(5.0, 8.0), "sack" if task == "sow" else ""))
		"harvest":
			steps.append(step(village.field_point(fi, rng), "hoe", 12.0, "sickle"))
			steps.append(step(village.field_point(fi, rng), "kneel", 6.0, "sheaf"))
			steps.append(step(village.around(village.barn_door, 0.5, 2.0), "idle", 3.0, "sheaf"))
		"scare_birds":
			for i in 3:
				steps.append(step(village.field_point(fi, rng), "wave", 4.0))
	return {"task": task, "subject": crop, "steps": steps}


static func _woodcutter(v: Villager, village, rng: RandomNumberGenerator) -> Dictionary:
	var home: Dictionary = village.houses[v.home]
	var r := rng.randf()
	if r < 0.55:
		var at: Vector3 = village.around(village.woods_pos, 0.0, 12.0)
		var drop: Vector3 = village.around(home["door"], 1.0, 2.0)
		return {"task": "fell", "subject": "", "steps": [
			step(at, "chop", rng.randf_range(14.0, 20.0)),
			step(drop, "idle", 2.5, "logs"),
		]}
	if r < 0.8:
		return _one("split", "", village.around(home["door"], 1.2, 2.0), "chop", rng.randf_range(12.0, 16.0))
	return {"task": "charcoal", "subject": "", "steps": [
		step(village.around(village.woods_pos, 0.0, 10.0), "kneel", 5.0),
		step(village.around(village.forge_pos, 1.4, 2.2), "idle", 3.0, "logs"),
	]}


static func _herbalist(v: Villager, village, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	var sick: Villager = village.sick_needing_care(v)
	if sick != null:
		var door: Vector3 = village.houses[sick.home]["door"]
		return {"task": "tend_sick", "subject": sick.first_name, "steps": [
			step(village.around(door, 0.5, 1.0), "kneel", 12.0, "basket", "tend:%d" % sick.id),
		]}
	if raining or rng.randf() < 0.3:
		var home: Dictionary = village.houses[v.home]
		return _one("dry_herbs", "", village.around(home["door"], 0.6, 1.4), "draw", 10.0, "basket")
	var steps := []
	for i in 3:
		steps.append(step(village.herb_point(rng), "kneel", rng.randf_range(5.0, 8.0), "basket"))
	steps.append(step(village.around(village.houses[v.home]["door"], 0.5, 1.2), "idle", 2.0, "basket", "herbs"))
	return {"task": "gather_herbs", "subject": "", "steps": steps}


static func _smith(_v: Villager, village, rng: RandomNumberGenerator) -> Dictionary:
	var anvil: Vector3 = village.around(village.forge_pos, 0.6, 1.2)
	var r := rng.randf()
	if r < 0.5:
		return _one("hammer", "", anvil, "hammer", rng.randf_range(14.0, 20.0))
	if r < 0.7:
		return _one("bellows", "", anvil, "pump", 9.0)
	if r < 0.85:
		return {"task": "quench", "subject": "", "steps": [
			step(village.water_spot(village.well_pos), "draw", 4.0, "bucket"),
			step(anvil, "pour", 3.0, "bucket"),
		]}
	var fi: int = rng.randi() % village.fields.size()
	return {"task": "mend_tools", "subject": "", "steps": [
		step(village.around(village.barn_door, 0.5, 2.0), "kneel", 8.0),
		step(village.field_point(fi, rng), "idle", 3.0, "hoe"),
		step(anvil, "hammer", 8.0),
	]}


static func _elder(_v: Villager, village, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	var r := rng.randf()
	if raining:
		return _one("pray", "", village.around(village.church_pos, 0.5, 4.0), "pray", 20.0)
	if r < 0.35 and village.children_on_green() >= 2:
		return _one("stories", "", village.around(village.well_pos, 1.5, 3.0), "sit", 25.0)
	if r < 0.6:
		return _one("sit", "", village.around(village.well_pos, 1.5, 3.5), "sit", rng.randf_range(18.0, 28.0))
	if r < 0.8:
		return _one("pray", "", village.around(village.church_pos, 0.5, 4.0), "pray", 16.0)
	var steps := []
	for i in 2:
		steps.append(step(village.street_point(rng.randf_range(-25.0, 20.0)), "idle", 4.0))
	return {"task": "stroll", "subject": "", "steps": steps}


static func _child(v: Villager, village, raining: bool, rng: RandomNumberGenerator) -> Dictionary:
	var r := rng.randf()
	if raining:
		return _one("shelter", "", village.houses[v.home]["door"], "idle", 10.0)
	if r < 0.2:
		var home: Dictionary = village.houses[v.home]
		return {"task": "help_water", "subject": "", "steps": [
			step(village.water_spot(village.well_pos), "draw", 4.0, "bucket"),
			step(home["door"], "pour", 2.0, "bucket"),
		]}
	if r < 0.32:
		var steps := []
		for i in 3:
			steps.append(step(village.sheep_point(rng), "play", 1.5))
		return {"task": "chase_sheep", "subject": "", "steps": steps}
	var steps := []
	for i in 4:
		steps.append(step(village.around(village.well_pos, 2.0, 10.0), "play", rng.randf_range(1.0, 3.0)))
	return {"task": "play", "subject": "", "steps": steps}


static func _weighted(choices: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in choices:
		total += float(choices[k])
	var r := rng.randf() * total
	for k in choices:
		r -= float(choices[k])
		if r <= 0.0:
			return k
	return choices.keys()[0]
