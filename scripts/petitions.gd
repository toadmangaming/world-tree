class_name Petitions
extends Node3D
## People pray to the tree for help. Someone in Thornwick speaks up where the roots can hear them, or
## walks out to kneel at the trunk, and asks for something one of the tree's powers can do: heal a
## sick child, feed the village, bring rain, chase wolves off the sheep. Towns the roots have reached
## pray too. Each prayer waits only so long. Answering one earns love and offerings; letting it run
## out sours the place it came from.

signal message(text: String)

const EVERY := 0.5  ## Game seconds between checks.
const FIRST := 25.0  ## Seconds after a place knows the tree before its first prayer.
const GAP := Vector2(110.0, 200.0)  ## Seconds between one prayer ending and the next.
const TOWN_GAP := Vector2(200.0, 360.0)
const HOME := "thornwick"  ## Where a prayer is from: this, or a generated town's id.
const FOLD_REACH := 12.0  ## How near a root must be to the wolves for Writhe to reach them.
const WOLVES := 5
const WOLF_RUN := 6.0  ## Seconds they are seen running once they're chased off.
const SHEEP_FOOD := 20.0  ## Village food lost when the wolves are left to it.
const PAY := 0.08  ## Share of the energy, water and nutrient stores an answered prayer gives.

## need: what the status line says; time: seconds it waits; says: the prayer itself.
const KINDS := {
	"sick": {"need": "heal {who} (2)", "time": 340.0, "says": [
		"Please. {who} is burning up and the herbs do nothing. They say you can draw a sickness out.",
		"{who} hasn't eaten in two days. If you're listening, help us.",
		"I've brought nothing, I've nothing to bring. Only make {who} well."]},
	"hungry": {"need": "bear fruit (1)", "time": 320.0, "says": [
		"The barrels are nearly empty. Could you spare us some fruit?",
		"My lot went to bed on turnip water again. Anything you can drop, we'll eat.",
		"We're down to the seed corn. Please, before we have to eat that too."]},
	"wedding": {"need": "bear fruit (1) or bloom (6)", "time": 320.0, "says": [
		"There's a wedding and we've not a flower or a pie between us. Would you help?",
		"My sister marries this week. She wants your fruit on the table, and won't hear of anything else.",
		"Tomorrow's the harvest supper and the table's bare. A few of your fruit would do it.",
		"We've a new baby in the house. Would you flower for her, or drop her mother some fruit?"]},
	"rain": {"need": "call the rain (4)", "time": 320.0, "says": [
		"The barley's gone pale and the ground's like brick. Send us rain.",
		"I've carried buckets since Sunday and it's a drop on a hot stone. We need rain."]},
	"wolves": {"need": "writhe at the wolves (3)", "time": 260.0, "says": [
		"Wolves at the sheepfold! Your roots go down there, don't they? Scare them off!",
		"They're circling the sheep and the dog won't go out. Please, do something!"]},
}
const TOWN_KINDS := {
	"hungry": {"need": "bear fruit (1)", "text": "The bakers of {town} have run out of flour. The whole street is praying to you for fruit."},
	"wedding": {"need": "bear fruit (1) or bloom (6)", "text": "{town} is holding a fair, and its people pray for blossom or fruit to hang over the stalls."},
	"rain": {"need": "call the rain (4)", "text": "The fields outside {town} are cracking. Its farmers pray to you for rain."},
}
const TOWN_TIME := 400.0

var open: Array = []  ## [{place, kind, by, who, name, left}]; by and who are villager ids or -1.
var pending := {}  ## Someone walking to the tree to pray: {kind, by, who}.
var answered := 0
var ignored := 0
var next_at := -1.0  ## Game time of Thornwick's next prayer; below zero until it knows the tree.
var next_town_at := -1.0
var _last_kind := ""
var _clock := 0.0
var _main
var _rng := RandomNumberGenerator.new()
var _wolves: Array[MeshInstance3D] = []
var _running := 0.0  ## Seconds left of the wolves running away.


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 1313
	main.village.prayed.connect(_on_prayed)


# --- Simulation -------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	_running = maxf(_running - delta, 0.0)
	_clock += delta
	if _clock < EVERY:
		return
	var dt := _clock
	_clock = 0.0
	var now: float = _main.sim_time
	for p: Dictionary in open.duplicate():
		p["left"] = float(p["left"]) - dt
		if p["place"] != HOME and not _town_rooted(p["place"]):
			_close(p)  # The roots there are gone, so nobody expects an answer.
		elif p["kind"] == "sick" and not _main.village.villagers[p["who"]].sick:
			message.emit("%s is well again, without your help." % _first(p["who"]))
			_close(p)
		elif p["kind"] == "rain" and _main.raining:
			_answer(p)
		elif p["left"] <= 0.0:
			_ignore(p)
	_step_home(now)
	_step_towns(now)


func _step_home(now: float) -> void:
	var village: Village = _main.village
	if not village.knows_tree:
		return
	if next_at < 0.0:
		next_at = now + FIRST
	if not pending.is_empty():
		var v := village.villagers[pending["by"]]
		if v.errand != "pray" or v.activity not in ["to_tree", "at_tree"]:
			pending = {}  # Something frightened them off on the way.
			next_at = now + 30.0
		return
	if now < next_at or not _open_at(HOME).is_empty():
		return
	next_at = now + 10.0  # If nobody can come right now, look again shortly.
	var kind := _pick_kind()
	if kind != "":
		pray(kind)


func _step_towns(now: float) -> void:
	if next_town_at >= 0.0 and now < next_town_at:
		return
	var ids := []
	for id: String in _main.town_life.towns:
		if _town_rooted(id) and _open_at(id).is_empty():
			ids.append(id)
	if ids.is_empty():
		return
	if next_town_at < 0.0:
		next_town_at = now + FIRST
		return
	for p in open:
		if p["place"] != HOME:
			return  # One town at a time.
	town_pray(ids[_rng.randi() % ids.size()])


func _town_rooted(id: String) -> bool:
	var towns: Dictionary = _main.town_life.towns
	return towns.has(id) and not towns[id]["cells"].is_empty()


func _open_at(place: String) -> Dictionary:
	for p: Dictionary in open:
		if p["place"] == place:
			return p
	return {}


## What Thornwick has reason to pray for now. Only things the tree is able to do.
func _pick_kind() -> String:
	var village: Village = _main.village
	var sk = _main.tree.skills
	var odds := {"sick": 1.0, "wedding": 0.8}
	if village.villagers.any(func(v: Villager) -> bool: return v.sick and _here(v)):
		odds["sick"] = 3.0
	if village.days_of_food() < 4.0:
		odds["hungry"] = 3.0
	if sk.has("call_rain") and not _main.raining and village.season() != Seasons.WINTER:
		odds["rain"] = 0.5 + 3.0 * village.field_dryness(village.driest_field())
	if village.discovered and not village.sheep_spots.is_empty():
		odds["wolves"] = 1.5
	odds.erase(_last_kind)
	var total := 0.0
	for k in odds:
		total += odds[k]
	var roll := _rng.randf() * total
	for k: String in odds:
		roll -= odds[k]
		if roll <= 0.0:
			return k
	return ""


func _here(v: Villager) -> bool:
	return v.activity not in ["away", "caravan", "chop", "flee"]


## Finds someone in Thornwick to pray for `kind`. They're heard at once if they are near a root,
## and otherwise walk out to the tree by day. Returns false when nobody can.
func pray(kind: String) -> bool:
	var village: Village = _main.village
	var who := -1
	if kind == "sick":
		who = _patient()
		if who < 0:
			return false
	var near: Array[Villager] = []
	var can_walk: Array[Villager] = []
	for v in village.villagers:
		if v.id == who or v.sick or v.job == Villager.Job.CHILD or not _here(v):
			continue
		if kind == "sick" and not _kin(v, village.villagers[who]):
			continue
		if _main.perception.sees(v.pos):
			near.append(v)
		elif v.activity not in ["to_tree", "at_tree"]:
			can_walk.append(v)
	var by: Villager = null
	if not near.is_empty():
		by = near[_rng.randi() % near.size()]
	elif not can_walk.is_empty() and _main.hour() > 6.5 and _main.hour() < 17.0:
		by = can_walk[_rng.randi() % can_walk.size()]
	if by == null:
		return false
	if who >= 0:
		village.villagers[who].sick = true
	if by in near:
		village.kneel(by)
		_open(kind, by.id, who)
	else:
		pending = {"kind": kind, "by": by.id, "who": who}
		village.send_to_pray(by)
		message.emit("Someone has left Thornwick on foot. They're coming to kneel at your trunk.")
	return true


## The sickest person with family to pray for them, or a child who comes down with a fever.
func _patient() -> int:
	var village: Village = _main.village
	var best := -1
	var children := []
	for v in village.villagers:
		if not _here(v) or not village.villagers.any(func(o: Villager) -> bool:
				return o != v and not o.sick and _here(o) and o.job != Villager.Job.CHILD and _kin(o, v)):
			continue
		if v.sick and (best < 0 or v.health < village.villagers[best].health):
			best = v.id
		if v.job == Villager.Job.CHILD:
			children.append(v.id)
	if best < 0 and not children.is_empty():
		best = children[_rng.randi() % children.size()]
	return best


## Whether the tree has been asked to heal `id`. The herbalist's cures don't work on them meanwhile.
func prayed_for(id: int) -> bool:
	if pending.get("kind", "") == "sick" and int(pending["who"]) == id:
		return true
	return open.any(func(p: Dictionary) -> bool: return p["kind"] == "sick" and p["who"] == id)


func _kin(a: Villager, b: Villager) -> bool:
	return a.spouse == b.id or b.id in a.children or b.id in a.parents


func _on_prayed(id: int) -> void:
	if pending.is_empty() or int(pending["by"]) != id:
		return
	var p := pending
	pending = {}
	if p["kind"] == "sick" and not _main.village.villagers[p["who"]].sick:
		next_at = _main.sim_time + GAP.x  # Mended while they were on the road.
		return
	_open(p["kind"], id, p["who"])


func _open(kind: String, by: int, who: int) -> void:
	_last_kind = kind
	var v: Villager = _main.village.villagers[by]
	var says: Array = KINDS[kind]["says"]
	var words: String = says[_rng.randi() % says.size()].format({"who": _first(who)})
	open.append({"place": HOME, "kind": kind, "by": by, "who": who, "name": v.first_name, "left": KINDS[kind]["time"]})
	v.heard = true
	v.say(words)
	v.bubble_time = 9.0
	message.emit("%s prays to you: \"%s\"" % [v.full_name(), words])


## A generated town prays for something it needs.
func town_pray(id: String, kind := "") -> void:
	var t: Dictionary = _main.town_life.towns[id]
	if kind == "":
		var can := ["wedding"]
		if t["food"] < 0.5:
			can.append("hungry")
		if _main.tree.skills.has("call_rain") and not _main.raining and _main.seasons.index() != Seasons.WINTER:
			can.append("rain")
		kind = can[_rng.randi() % can.size()]
	var name: String = t["s"]["name"]
	open.append({"place": id, "kind": kind, "by": -1, "who": -1, "name": name, "left": TOWN_TIME})
	message.emit(TOWN_KINDS[kind]["text"].format({"town": name}))


# --- Answers ----------------------------------------------------------------------------------

## Call after the tree uses a power: answers every open prayer that asked for it.
func power_used(power: String) -> void:
	for p: Dictionary in open.duplicate():
		var helped := false
		match p["kind"]:
			"sick":
				helped = not _main.village.villagers[p["who"]].sick
			"hungry":
				helped = power == "fruit"
			"wedding":
				helped = power in ["fruit", "bloom"]
			"rain":
				helped = power == "rain"
			"wolves":
				helped = power == "writhe" and _root_near_fold()
				if power == "writhe" and not helped:
					message.emit("The wolves are too far from your roots to feel it. Grow one to within %d m of the sheep." % _fold_reach())
		if helped:
			_answer(p)


## Lightning anywhere near the fold sends the wolves running too.
func lightning(at: Vector3) -> void:
	for p: Dictionary in open.duplicate():
		if p["kind"] == "wolves" and WorldLayout.flat_distance(at, fold()) < FOLD_REACH:
			_answer(p)


## Who a healing goes to when nobody but the petitioner is picked: whoever was prayed for, or -1.
func patient() -> int:
	for p: Dictionary in open:
		if p["kind"] == "sick" and _main.village.selected in [-1, int(p["by"])]:
			return p["who"]
	return -1


## Where the sheep graze, and so where the wolves are.
func fold() -> Vector3:
	var spots: Array = _main.village.sheep_spots
	var sum := Vector3.ZERO
	for s: Vector3 in spots:
		sum += s
	return _main.village.ground(sum / maxf(spots.size(), 1.0))


func _fold_reach() -> float:
	return FOLD_REACH * (1.0 + _main.tree.skills.level("strangling_roots"))


func _root_near_fold() -> bool:
	return _main.roots.nearest_point(fold(), _fold_reach()) >= 0


func _answer(p: Dictionary) -> void:
	_close(p)
	answered += 1
	var tree: TreeState = _main.tree
	tree.energy = minf(tree.energy + tree.energy_cap() * PAY, tree.energy_cap())
	tree.water = minf(tree.water + tree.water_cap() * PAY, tree.water_cap())
	tree.nutrients = minf(tree.nutrients + tree.nutrient_cap() * PAY, tree.nutrient_cap())
	if p["place"] != HOME:
		var t: Dictionary = _main.town_life.towns[p["place"]]
		t["love"] = minf(float(t["love"]) + 0.12, 1.0)
		t["faith"] = maxf(float(t["faith"]) - 0.04, 0.0)
		message.emit("You answered %s. Its people leave gifts on your roots." % p["name"])
		_main.feedback.bell()
		return
	var village: Village = _main.village
	village.prayer_answered(p["by"], 0.08 if p["kind"] == "wolves" else 0.04)
	if p["kind"] == "wolves":
		_running = WOLF_RUN
		message.emit("The wolves bolt for the trees. %s counts the sheep, and they're all there." % p["name"])
	else:
		message.emit("You answered %s's prayer. Thornwick will hear of it." % p["name"])
	var v := village.villagers[p["by"]]
	_main.feedback.reward("Prayer answered", v.pos if village.is_visible_to_player(v) else Vector3.ZERO, Color(1.0, 0.88, 0.5))


func _ignore(p: Dictionary) -> void:
	_close(p)
	ignored += 1
	if p["place"] != HOME:
		var t: Dictionary = _main.town_life.towns[p["place"]]
		t["love"] = maxf(float(t["love"]) - 0.08, 0.0)
		message.emit("%s prayed to you and nothing came. Its people go back to the church." % p["name"])
		return
	var village: Village = _main.village
	village.prayer_ignored(p["by"])
	if p["kind"] == "wolves":
		village.food = maxf(village.food - SHEEP_FOOD, 0.0)
		message.emit("The wolves drag off a sheep while your roots lie still. %s says you let them." % p["name"])
	else:
		message.emit("%s has stopped waiting for you to answer." % p["name"])


func _close(p: Dictionary) -> void:
	open.erase(p)
	if p["place"] == HOME:
		next_at = _main.sim_time + _rng.randf_range(GAP.x, GAP.y)
	else:
		next_town_at = _main.sim_time + _rng.randf_range(TOWN_GAP.x, TOWN_GAP.y)


# --- On screen --------------------------------------------------------------------------------

func _first(id: int) -> String:
	return _main.village.villagers[id].first_name if id >= 0 else ""


## A line per open prayer: who asks, for what, and how long they'll wait.
func status_lines() -> PackedStringArray:
	var out := PackedStringArray()
	for p: Dictionary in open:
		var need: String = (KINDS if p["place"] == HOME else TOWN_KINDS)[p["kind"]]["need"]
		if p["kind"] == "wolves" and not _root_near_fold():
			need = "grow a root by the sheep, then writhe (3)"
		var left := maxi(ceili(p["left"]), 0)
		out.append("%s prays: %s   ·   %d:%02d left" % [p["name"], need.format({"who": _first(p["who"])}), left / 60, left % 60])
	return out


## The wolves circle the fold, and run for the woods when they're chased off.
func _process(_delta: float) -> void:
	var about := open.any(func(p: Dictionary) -> bool: return p["kind"] == "wolves")
	if not about and _running <= 0.0:
		for w in _wolves:
			w.visible = false
		return
	while _wolves.size() < WOLVES:
		var m := MeshInstance3D.new()
		m.mesh = _wolf(_wolves.size())
		m.material_override = VillagerView.shared_material()
		add_child(m)
		_wolves.append(m)
	var c := fold()
	var t: float = _main.sim_time
	for i in WOLVES:
		var a := TAU * i / WOLVES + t * 0.12 + sin(t * 0.4 + i * 2.0) * 0.25
		var r := 7.0 + sin(t * 0.3 + i * 1.7) * 1.2
		var out := Vector3(cos(a), 0, sin(a))
		var facing := Vector3(-out.z, 0, out.x)
		if not about:
			r += (WOLF_RUN - _running) * 7.0
			facing = out
		var w := _wolves[i]
		w.position = _main.village.ground(c + out * r)
		w.rotation.y = atan2(facing.x, facing.z)
		w.visible = _main.perception.sees(w.position)


## A lean grey wolf facing +Z, in the game's flat-shaded style.
static func _wolf(i: int) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.jitter = 0.03
	var rng := RandomNumberGenerator.new()
	rng.seed = 21 + i
	var coat := Color(0.4, 0.4, 0.43).darkened(rng.randf() * 0.35)
	var body_y := 0.52
	for x: float in [-0.09, 0.09]:
		for z: float in [-0.32, 0.3]:
			kit.tube(Vector3(x, body_y - 0.03, z), Vector3(x, 0.0, z), 0.045, 0.028, coat.darkened(0.25), 5)
	kit.ico(Vector3(0, body_y, 0), Vector3(0.15, 0.17, 0.48), coat, rng, 0.05)
	var head := Vector3(0, body_y + 0.14, 0.58)
	kit.tube(Vector3(0, body_y + 0.03, 0.34), head, 0.12, 0.09, coat, 6)
	kit.ico(head, Vector3(0.1, 0.1, 0.13), coat.lightened(0.06), rng, 0.03)
	kit.tube(head + Vector3(0, -0.02, 0.08), head + Vector3(0, -0.04, 0.24), 0.05, 0.025, coat.darkened(0.3), 5)
	for x: float in [-0.055, 0.055]:
		kit.tube(head + Vector3(x, 0.06, -0.03), head + Vector3(x * 1.2, 0.17, -0.04), 0.03, 0.004, coat.darkened(0.3), 4)
	kit.tube(Vector3(0, body_y + 0.03, -0.42), Vector3(0, body_y - 0.2, -0.78), 0.055, 0.02, coat.darkened(0.15), 5)
	return kit.commit()


# --- Saving -----------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"open": open, "pending": pending, "answered": answered, "ignored": ignored, "next": next_at,
		"next_town": next_town_at, "last": _last_kind}


## Call after the village and the towns are loaded.
func from_dict(d: Dictionary) -> void:
	open = []
	for p: Dictionary in d.get("open", []):
		open.append({"place": String(p["place"]), "kind": String(p["kind"]), "by": int(p["by"]), "who": int(p["who"]),
			"name": String(p["name"]), "left": float(p["left"])})
	pending = {}
	var w: Dictionary = d.get("pending", {})
	if not w.is_empty():
		pending = {"kind": String(w["kind"]), "by": int(w["by"]), "who": int(w["who"])}
	answered = int(d.get("answered", 0))
	ignored = int(d.get("ignored", 0))
	next_at = float(d.get("next", -1.0))
	next_town_at = float(d.get("next_town", -1.0))
	_last_kind = String(d.get("last", ""))
	_running = 0.0
