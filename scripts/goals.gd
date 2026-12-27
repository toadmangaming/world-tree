class_name Goals
extends RefCounted
## Three goals always on screen: a quick one (a couple of minutes), a longer one (about ten) and a
## big one (the next growth stage, then the towns and the church). Finishing one pays out and the
## next takes its place at once.

signal message(text: String)

const EVERY := 0.5  ## Game seconds between checks.
const SLOTS := ["quick", "long", "big"]
const QUICK_PAY := 0.08  ## Share of the energy and nutrient stores a quick goal gives.
const LONG_POINTS := 1  ## Skill points.
const BIG_POINTS := 3  ## For the big goals after the last growth stage (stages pay their own points).

var slots := {}  ## Slot -> {id, text, from, need}.
var done := 0  ## Goals finished this game.
var _grown := 0.0  ## Meters of root ever grown (cuts don't take it back).
var _last_length := 0.0
var _last_id := {"quick": "", "long": "", "big": ""}
var _clock := EVERY
var _main
var _rng := RandomNumberGenerator.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 909
	_last_length = main.roots.total_length


func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < EVERY:
		return
	_clock = 0.0
	check()


func check() -> void:
	var length: float = _main.roots.total_length
	_grown += maxf(length - _last_length, 0.0)
	_last_length = length
	for slot: String in SLOTS:
		if slots.has(slot) and progress(slot) >= 1.0:
			_pay(slot)
			slots.erase(slot)
		elif slots.has(slot) and _pointless(slots[slot]["id"]):
			slots.erase(slot)
		if not slots.has(slot):
			_choose(slot)


## 0..1.
func progress(slot: String) -> float:
	var g: Dictionary = slots[slot]
	return clampf((_value(g["id"]) - float(g["from"])) / float(g["need"]), 0.0, 1.0)


## [text, progress, reward] per goal, for the HUD.
func lines() -> Array:
	var out := []
	for slot: String in SLOTS:
		if slots.has(slot):
			out.append([slots[slot]["text"], progress(slot), _reward_words(slot)])
	return out


## The running total each kind of goal is measured by.
func _value(id: String) -> float:
	var tree: TreeState = _main.tree
	match id:
		"roots":
			return _grown
		"find", "finds":
			return _main.finds.count
		"scare", "scares":
			return _main.threats.driven_off
		"prayer", "prayers":
			return _main.petitions.answered
		"fire":
			return _main.seasons.fires_out
		"height", "stage":
			return tree.height
		"learn":
			var n := 0
			for k in tree.skills.levels:
				n += int(tree.skills.levels[k])
			return n
		"offerings":
			return _main.village.offerings_made
		"offshoot":
			return _main.offshoots.size()
		"thornwick":
			return 1.0 if _main.village.discovered else 0.0
		"town":
			var r: Vector2i = _main.town_life.ruled()
			return r.x + r.y
		"capital":
			return 1.0 if _main.church.active else 0.0
		"cathedral":
			return 1.0 if _main.church.fallen else 0.0
	return 0.0


## A goal that can't be finished any more is swapped for another without paying.
func _pointless(id: String) -> bool:
	return id == "fire" and _main.seasons.fire.is_empty() or id == "scare" and not _main.threats.busy() or id == "prayer" and _main.petitions.open.is_empty()


func _start(slot: String, id: String, text: String, need: float) -> void:
	slots[slot] = {"id": id, "text": text, "from": _value(id), "need": need}
	_last_id[slot] = id


func _choose(slot: String) -> void:
	var tree: TreeState = _main.tree
	if slot == "big":
		_choose_big()
		return
	var open := []  # [id, text, need]
	if slot == "quick":
		if not _main.seasons.fire.is_empty():
			_start(slot, "fire", "Put out the grass fire", 1.0)
			return
		if _main.threats.busy():
			_start(slot, "scare", "Drive off what's troubling you", 1.0)
			return
		if not _main.petitions.open.is_empty():
			var p: Dictionary = _main.petitions.open[0]
			_start(slot, "prayer", "Answer %s's prayer" % p["name"], 1.0)
			return
		var m := float(clampi(roundi(_main.roots.total_length * 0.12), 8, 400))
		open.append(["roots", "Grow %d m of root" % m, m])
		open.append(["find", "Dig up something buried (it shimmers in root view)", 1.0])
	else:
		open.append(["finds", "Dig up 3 buried things", 3.0])
		var up := maxf(1.0, roundf(tree.height * 0.2))
		open.append(["height", "Grow %d m taller" % up, up])
		if tree.height >= Threats.KINDS["deer"]["min_h"]:
			open.append(["scares", "Drive off 2 threats", 2.0])
		if tree.skills.points > 0:
			open.append(["learn", "Learn a skill (K)", 1.0])
		if _main.village.knows_tree and _main.village.discovered:
			open.append(["offerings", "Receive 3 offerings", 3.0])
		if _main.village.knows_tree:
			open.append(["prayers", "Answer 2 prayers", 2.0])
		if tree.skills.has("offshoot"):
			open.append(["offshoot", "Sprout an offshoot (O in root view)", 1.0])
		if tree.stage >= 3 and not _main.village.discovered:
			open.append(["thornwick", "Reach %s with your roots" % WorldLayout.VILLAGE_NAME, 1.0])
	open = open.filter(func(g: Array) -> bool: return g[0] != _last_id[slot])
	var g: Array = open[_rng.randi() % open.size()]
	_start(slot, g[0], g[1], g[2])


func _choose_big() -> void:
	var tree: TreeState = _main.tree
	if tree.next_stage_height() < INF:
		var h := tree.next_stage_height()
		slots["big"] = {"id": "stage", "text": "Become %s %s (%d m)" % ["an" if tree.stage == 3 else "a", tree.stage_name(tree.stage + 1), h],
			"from": TreeState.STAGES[tree.stage]["height"], "need": h - float(TreeState.STAGES[tree.stage]["height"])}
	elif _value("town") < 1.0:
		_start("big", "town", "Make a town yours, by love or by fear", 1.0)
	elif _value("capital") < 1.0:
		_start("big", "capital", "Reach the capital with your roots", 1.0)
	elif _value("cathedral") < 1.0:
		_start("big", "cathedral", "Take the cathedral with your wardens", 1.0)
	else:
		_start("big", "town", "Make another town yours", 1.0)


func _reward_words(slot: String) -> String:
	match slot:
		"quick":
			return "energy and nutrients"
		"long":
			return "%d skill point" % LONG_POINTS
	return "%d skill points" % (Skills.STAGE_POINTS if slots[slot]["id"] == "stage" else BIG_POINTS)


func _pay(slot: String) -> void:
	var tree: TreeState = _main.tree
	done += 1
	match slot:
		"quick":
			tree.energy = minf(tree.energy + tree.energy_cap() * QUICK_PAY, tree.energy_cap())
			tree.nutrients = minf(tree.nutrients + tree.nutrient_cap() * QUICK_PAY, tree.nutrient_cap())
		"long":
			tree.skills.points += LONG_POINTS
			tree.skills.changed.emit()
		"big":
			if slots[slot]["id"] != "stage":
				tree.skills.points += BIG_POINTS
				tree.skills.changed.emit()
	message.emit("Goal done: %s. You gain %s." % [slots[slot]["text"], _reward_words(slot)])
	if _main.feedback != null:
		_main.feedback.bell()


func to_dict() -> Dictionary:
	var out := {}
	for s in slots:  # How far along, since the root total starts again from what's loaded.
		out[s] = slots[s].merged({"at": _value(slots[s]["id"])})
	return {"slots": out, "done": done}


## Call last when loading: the totals come from the other systems.
func from_dict(d: Dictionary) -> void:
	slots = {}
	done = int(d.get("done", 0))
	_grown = 0.0
	_last_length = _main.roots.total_length
	var saved: Dictionary = d.get("slots", {})
	for s: String in saved:
		var g: Dictionary = saved[s]
		var from := float(g["from"])
		if g["id"] == "roots":
			from -= float(g["at"])
		slots[s] = {"id": String(g["id"]), "text": String(g["text"]), "from": from, "need": float(g["need"])}
		_last_id[s] = slots[s]["id"]
