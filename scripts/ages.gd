class_name Ages
extends RefCounted
## The run told in chapters. Each Age ends on something the tree has done. Then the game stops on a
## recap card (AgeCard): what happened, who loves and fears the tree, a few words from somebody who
## was there, and one lasting gift to choose out of three. Finished cards can be read again (C).

signal message(text: String)

const EVERY := 0.5
## ends: how the card says the Age came to its end; until: what ends it, shown as it begins.
const AGES := [
	{"name": "Age of the Seed", "ends": "You stand taller than any man.", "until": "Grow into a Sapling.",
		"gifts": ["open_hands", "thorned_bark", "deep_memory"]},
	{"name": "Age of the Valley", "ends": "Your roots have found Thornwick, and Thornwick has found you.",
		"until": "Become a Young Tree and reach Thornwick with your roots.",
		"gifts": ["harvest_bond", "quick_temper", "far_roots"]},
	{"name": "Age of the Kingdom", "ends": "A town has become yours.", "until": "Make a town yours, by love or by fear.",
		"gifts": ["crown_of_leaves", "old_fear", "root_roads"]},
	{"name": "Age of the Realm", "ends": "The cathedral belongs to you.", "until": "Take the cathedral.",
		"gifts": ["even_seasons", "undying", "skyward"]},
	{"name": "Age of the World", "ends": "", "until": "Everything the land holds is in reach.", "gifts": []},
]
## The first of each three suits a kind tree, the second a feared one, the third a wild one.
## `does` multiplies one of the game's numbers (see mult()).
const GIFTS := {
	"open_hands": {"name": "Open Hands", "text": "Gifts and offerings are worth 25% more.", "does": {"gifts": 1.25}},
	"thorned_bark": {"name": "Thorned Bark", "text": "Everything hurts you 20% less.", "does": {"harm": 0.8}},
	"deep_memory": {"name": "Deep Memory", "text": "Roots draw 10% more water and nutrients.", "does": {"absorb": 1.1}},
	"harvest_bond": {"name": "Harvest Bond", "text": "Your fruit feeds people 50% better.", "does": {"fruit": 1.5}},
	"quick_temper": {"name": "Quick Temper", "text": "Writhing costs half the energy.", "does": {"writhe": 0.5}},
	"far_roots": {"name": "Far Roots", "text": "Your roots reach 15% farther.", "does": {"reach": 1.15}},
	"crown_of_leaves": {"name": "Crown of Leaves", "text": "Your leaves take 15% more from the sun.", "does": {"light": 1.15}},
	"old_fear": {"name": "Old Fear", "text": "Towns fear your writhing twice as much.", "does": {"dread": 2.0}},
	"root_roads": {"name": "Root Roads", "text": "Offshoots take root in half the time.", "does": {"offshoot": 0.5}},
	"even_seasons": {"name": "Even Seasons", "text": "Dry summers and dark winters cost you half as much.", "does": {"weather": 0.5}},
	"undying": {"name": "Undying", "text": "Your wounds close twice as fast.", "does": {"regen": 2.0}},
	"skyward": {"name": "Skyward", "text": "Growing taller costs 15% less.", "does": {"growth": 0.85}},
}
## What a card counts, in order: total -> its label.
const COUNTS := [["roots", "Meters of root grown"], ["finds", "Buried things dug up"], ["scared", "Threats driven off"],
	["prayers", "Prayers answered"], ["ignored", "Prayers left unanswered"], ["gifts", "Gifts brought to you"],
	["fires", "Grass fires put out"], ["stars", "Fallen stars caught"], ["offshoots", "Offshoots sprouted"],
	["towns", "Towns your roots found"], ["diebacks", "Times you died back"]]

var age := 0
var gifts: Array[String] = []  ## Chosen so far.
var cards: Array = []  ## Finished Ages, oldest first: {age, days, rows, story, teller, loves, fears, gift}.
var _from := {}  ## The running totals when this Age began.
var _grown := 0.0
var _last_length := 0.0
var _mults := {}
var _clock := 0.0
var _main
var _rng := RandomNumberGenerator.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 2525
	_last_length = main.roots.total_length
	_from = totals()
	_apply()


## The multiplier the chosen gifts (and the seed's traits and hardships) put on one of the game's numbers (1 when none touch it).
func mult(what: String) -> float:
	return _mults.get(what, 1.0)


func title() -> String:
	return AGES[age]["name"]


## The card waiting for its gift to be chosen, or an empty dictionary.
func pending() -> Dictionary:
	return {} if cards.is_empty() or cards[-1]["gift"] != "" else cards[-1]


func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < EVERY:
		return
	_clock = 0.0
	var length: float = _main.roots.total_length
	_grown += maxf(length - _last_length, 0.0)
	_last_length = length
	if pending().is_empty() and over():
		_finish()


## Whether what ends the current Age has happened.
func over() -> bool:
	var tree: TreeState = _main.tree
	match age:
		0:
			return tree.stage >= 2
		1:
			return tree.stage >= 3 and _main.village.discovered
		2:
			var r: Vector2i = _main.town_life.ruled()
			return r.x + r.y > 0
		3:
			return _main.church.fallen
	return false


func totals() -> Dictionary:
	return {"time": _main.sim_time, "height": _main.tree.height, "roots": _grown, "finds": _main.finds.count,
		"scared": _main.threats.driven_off, "prayers": _main.petitions.answered, "ignored": _main.petitions.ignored,
		"gifts": _main.village.offerings_made, "fires": _main.seasons.fires_out, "stars": _main.stars.caught,
		"offshoots": _main.offshoots.size(), "towns": _main.town_life.towns.size(), "diebacks": _main.dieback_count}


func _finish() -> void:
	var now := totals()
	var did := {}
	for k: String in now:
		did[k] = float(now[k]) - float(_from.get(k, 0.0))
	var rows := [["Height", "%.1f m to %.1f m" % [_from["height"], now["height"]]]]
	for c in COUNTS:
		if roundi(did[c[0]]) > 0:
			rows.append([c[1], str(roundi(did[c[0]]))])
	var card := {"age": age, "days": did["time"] / _main.DAY_LENGTH, "rows": rows, "gift": "", "loves": "", "fears": ""}
	if _main.village.knows_tree:
		var fond := _who("love")
		var afraid := _who("fear")
		card["loves"] = "%s loves you most (%d%%)" % [fond.full_name(), int(fond.love * 100.0)]
		if afraid.fear >= 0.15:
			card["fears"] = "%s fears you most (%d%%)" % [afraid.full_name(), int(afraid.fear * 100.0)]
	var told := _story(did)
	card["teller"] = told[0]
	card["story"] = told[1]
	cards.append(card)
	_from = now
	message.emit("The %s has ended." % title())


## Takes one of the waiting card's gifts, and the next Age begins.
func choose(gift: String) -> bool:
	var card := pending()
	if card.is_empty() or not AGES[age]["gifts"].has(gift):
		return false
	card["gift"] = gift
	gifts.append(gift)
	age += 1
	_apply()
	message.emit("%s is yours from now on." % GIFTS[gift]["name"])
	return true


func _apply() -> void:
	_mults = {}
	var all := Legacy.effects()
	for g in gifts:
		all.append(GIFTS[g]["does"])
	for does: Dictionary in all:
		for k: String in does:
			_mults[k] = mult(k) * float(does[k])
	var tree: TreeState = _main.tree
	tree.gift_harm = mult("harm")
	tree.gift_reach = mult("reach")
	tree.gift_light = mult("light")
	tree.gift_growth = mult("growth")
	tree.gift_regen = mult("regen")


# --- The story --------------------------------------------------------------------------------

func _who(feeling: String) -> Villager:
	var best: Villager = _main.village.villagers[0]
	for v: Villager in _main.village.villagers:
		if v.job != Villager.Job.CHILD and v.get(feeling) > best.get(feeling):
			best = v
	return best


## [who tells it, what they say]: an opening for the Age, up to two things that really happened in
## it, and a parting line that depends on whether people love or fear the tree.
func _story(did: Dictionary) -> Array:
	var village: Village = _main.village
	var kind: bool = village.average_love() >= village.average_fear() + 0.1
	var lines := PackedStringArray()
	var teller := ""
	var happened: Array[String] = []
	match age:
		0:
			teller = "Tobin Millward, on the west road"
			lines.append("There was nothing at that bend the last time I drove it. Now there's a tree taller than two men.")
			if did["diebacks"] > 0:
				happened.append("The top had split once and grown back crooked.")
			if did["stars"] > 0:
				happened.append("A few nights before, we'd watched a star come down on that side of the hill.")
			if did["scared"] > 0:
				happened.append("The ground was torn up all round it, and every track led away from it.")
			if did["finds"] > 0:
				happened.append("Old things were lying in the turned earth, pushed up by the roots.")
		1, 2, 3:
			var v := _who("love" if kind else "fear")
			teller = "%s, %s of Thornwick" % [v.full_name(), v.job_name()]
			if did["ignored"] > did["prayers"]:
				happened.append("People prayed to it and it let them pray.")
			elif did["prayers"] > 0:
				happened.append("A neighbor went out there and prayed, and got what was asked for. I was the one who'd called it foolish.")
			if did["fires"] > 0:
				happened.append("When the grass caught fire, the ground rolled over and put it out.")
			if did["scared"] > 0:
				happened.append("Men came to do it harm. I watched them run back past my gate.")
			if did["gifts"] >= 3:
				happened.append("There's a path worn from our well to the trunk now, and nobody laid it.")
			if did["diebacks"] > 0:
				happened.append("It split one night with a noise like a barn falling. By morning it was growing again.")
	match age:
		1:
			lines.append("We used to say good morning to the sun. Half the street says it to the tree now." if kind
				else "We don't walk the west road after dark any more.")
		2:
			var town := _ruled_town()
			if town.get("rule", "") == "taken":
				lines.append("They pay it tribute in %s now. My cousin says the roots come up through the wells." % town["s"]["name"])
			else:
				lines.append("They swore to it in %s, in the market, with their hats off. My cousin was there." % town["s"]["name"])
		3:
			teller = "A bell-ringer of the cathedral"
			lines.append("I rang that bell for nineteen years. There's a branch through the window now and I can't swing the rope.")
	while happened.size() > 2:
		happened.remove_at(_rng.randi() % happened.size())
	lines.append_array(happened)
	match age:
		0:
			lines.append("I told them about it in Thornwick. They laughed, mostly.")
		1:
			lines.append("My youngest has given it a name. She won't tell us what." if kind
				else "Last night I felt the floor lift under my bed, and settle again.")
		2:
			lines.append("I asked if we'd be next. Nobody at the table minded the question." if kind
				else "We've started leaving a chair empty by the door, in case it wants something.")
		3:
			lines.append("People still come in on Sundays. They sit and look up at the leaves." if kind
				else "Nobody comes in on Sundays. You can hear it growing if you stand still.")
	return [teller, " ".join(lines)]


func _ruled_town() -> Dictionary:
	for id in _main.town_life.towns:
		if _main.town_life.towns[id]["rule"] != "":
			return _main.town_life.towns[id]
	return {"rule": "", "s": {"name": "the next town"}}


# --- Saving -----------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"age": age, "gifts": gifts, "cards": cards, "from": _from, "grown": _grown}


## Call last when loading. A save from before Ages goes straight to the Age it has reached.
func from_dict(d: Dictionary) -> void:
	gifts.clear()
	for g in d.get("gifts", []):
		gifts.append(String(g))
	cards = d.get("cards", []).duplicate(true)
	for c: Dictionary in cards:
		c["age"] = int(c["age"])
	age = int(d.get("age", 0))
	_grown = float(d.get("grown", 0.0))
	_last_length = _main.roots.total_length
	_apply()
	if d.is_empty():
		while over():
			age += 1
		_from = totals()
	else:
		_from = d["from"]
