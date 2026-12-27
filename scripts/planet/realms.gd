class_name Realms
extends Node3D
## The kingdoms. The home capital rules the land around the tree; three neighbouring crowns sit 85 to
## 135 km out, and beyond them every city rules what lies near it. A place belongs to the crown whose
## capital is nearest, with stronger crowns reaching a little farther, so borders move when wars are
## won and lost.
##
## A crown has a temper (devout, warlike, trading, or of the old ways), and an attitude to the tree
## from -1 to 1 that drifts toward how its people fare and jumps with what the tree does.
##   friend  sends tribute, asks the archbishop to hold off his crusades, and warms its lords to you.
##   foe     sends knights to the church's crusades and turns its lords against you.
## Crowns also have dealings with each other. When two fall out they go to war: soldiers march through
## the towns the tree knows, traders stop crossing between them, barns empty, and after a few days the
## border moves. The tree can feed one side's army, or break a column marching over its roots.
##
## The tree hears of its own king with the first lord it meets, and of the neighbours one by one after.

signal message(text: String)
signal banner(text: String)

const CHECK_EVERY := 2.0  ## Game seconds between updates.
const FAR := 170000.0  ## Land farther than this from any crown's capital is nobody's.
const NEAR_HOME := 120000.0  ## Within this of one of the first four capitals, no other city is considered.
const NEWS_TOWNS := 2  ## Towns the roots must have reached before word comes from abroad...
const NEWS_DAYS := 1.5  ## ...one kingdom at a time, this many days apart.
const DRIFT := 0.06  ## Per day: attitude toward where it settles.
const FRIEND := 0.45
const FRIEND_ENDS := 0.25
const FOE := -0.4
const FOE_ENDS := -0.2
const LORDS := 0.25  ## How far a friendly or hostile crown leans its lords.
const TRIBUTE_DAYS := 4.0
const TRIBUTE := 4.0  ## In offerings of a fond town the size of the capital.
const PLEAD := 120.0  ## Game seconds a friendly crown talks the archbishop into waiting, per tribute.
const KNIGHT_DAYS := 3.0
const GIFT_COST := 0.25  ## Share of the tree's energy and nutrient stores a gift takes.
const GIFT_WORTH := 0.14
const GIFT_DAYS := 2.0
const AID_COST := 0.3
const AID_FRONT := 0.22  ## How far feeding an army pushes the front.
const AID_DAYS := 1.0
const DEED_SHARE := 0.4  ## What a crown makes of a deed, next to what the town's lord does.
const WAR_FIRST := 3.0  ## Days from the second kingdom heard of to the first war.
const WAR_GAP := Vector2(6.0, 10.0)  ## Days of peace between wars.
const WAR_DAYS := 8.0  ## A war nobody has won by now ends.
const WAR_HUNGER := 0.05  ## Food a day that armies eat in each town the tree knows in a kingdom at war.
const STAKE := 0.07  ## How much of its strength the loser gives up and the winner gains.
const REACH := Vector2(0.78, 1.28)
const MARCH_DAYS := 0.8  ## Days between columns.
const MARCH_MEN := 16
const MARCH_PUSH := 0.05  ## A column that gets through, for its side.
const MARCH_BROKEN := 0.15  ## One that doesn't, against it.
const MEMORY := 5

enum { DEVOUT, WARLIKE, TRADING, OLD_WAYS }
const TEMPERS := ["devout", "warlike", "a trading people", "of the old ways"]
const ABOUT := ["They do as the church tells them.", "They respect strength, and little else.",
	"They like full barns and safe roads.", "They still leave gifts for trees, when the priests aren't looking."]
## Which kind of noble house weighs the tree's deeds the way each temper does (Houses.DEEDS columns).
const LIKE_HOUSE := [Houses.FAITH, Houses.CROWN, Houses.HARVEST, Houses.PEACE]
const START := [-0.2, 0.0, 0.05, 0.2]
const CATHEDRAL := [-0.5, 0.2, -0.05, 0.4]  ## What each makes of the cathedral's fall.
## How crowns of two tempers get on to begin with.
const KINSHIP := [
	[0.3, -0.2, 0.1, -0.4],
	[-0.2, -0.3, -0.1, -0.1],
	[0.1, -0.1, 0.4, 0.2],
	[-0.4, -0.1, 0.2, 0.4],
]
const LAND_END := ["mark", "wold", "mere", "gard", "land", "moor", "reach"]
const COLORS := [Color(0.62, 0.42, 0.85), Color(0.90, 0.45, 0.30), Color(0.35, 0.70, 0.90), Color(0.95, 0.80, 0.35),
	Color(0.45, 0.80, 0.55), Color(0.90, 0.55, 0.75), Color(0.70, 0.75, 0.80), Color(0.65, 0.55, 0.35)]

var realms := {}  ## Capital id -> record (see _new_realm). The first four exist from the start.
var ties := {}  ## "a|b" (a < b) -> how two crowns the tree has heard of get on, -1..1.
var war := {}  ## {a, b, start, front (-1 b wins .. 1 a wins), luck (today's push)}, or empty.
var next_war := -1.0
var next_news := -1.0
var march := {}  ## Soldiers on the road: a caravan-like trip (see Caravans.meters_at) plus "realm".
var next_march := 0.0

var _main
var _settlements: Settlements
var _clock := 0.0
var _day := -1
var _far := {}  ## Place id -> capital id, for places outside the first four kingdoms.
var _task := -1
var _asked := {}
var _found := {}
var _men: Array[MeshInstance3D] = []
var _men_realm := ""
var _looks := []  ## Two soldiers, each [full, light] sets of walking poses.
var _rng := RandomNumberGenerator.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_settlements = main.terrain.heights.settlements
	_rng.seed = world_seed + 909
	var tempers := [WARLIKE, TRADING, OLD_WAYS]
	var roll := RandomNumberGenerator.new()
	roll.seed = world_seed + 31
	roll.randi()
	for i in range(2, 0, -1):  # Array.shuffle would use the global dice.
		var j := roll.randi_range(0, i)
		var t: int = tempers[i]
		tempers[i] = tempers[j]
		tempers[j] = t
	for c in _settlements.capitals():
		var home: bool = c.get("capital", false)
		_new_realm(c, DEVOUT if home else tempers.pop_back())


## Adds the realm ruled from `capital`.
func _new_realm(capital: Dictionary, temper: int) -> Dictionary:
	var who := Houses.identity(capital)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(capital["seed"]), "realm"])
	rng.randi()
	var start: String = Settlements.NAME_START[rng.randi() % Settlements.NAME_START.size()]
	var end: String = LAND_END[rng.randi() % LAND_END.size()]
	var name := start + (end.substr(1) if start.right(1) == end.left(1) else end)
	var r := {"id": capital["id"], "name": name, "temper": temper, "crown": who["lord"], "house": who["name"],
		"field": who["field"], "charge": who["charge"], "color": COLORS[realms.size() % COLORS.size()],
		"capital": {"id": capital["id"], "name": capital["name"], "pos": capital["pos"], "people": capital["people"],
			"seed": capital["seed"], "capital": capital.get("capital", false), "crown": capital.get("crown", false)},
		"attitude": START[temper], "stance": "", "met": false, "strength": 1.0, "next_act": 0.0, "gift_at": 0.0,
		"aid_at": 0.0, "deeds": []}
	realms[capital["id"]] = r
	return r


# --- Whose land ------------------------------------------------------------------------------------

## The realm (its capital's id) that holds `p`, among the kingdoms known to this game, or "".
func at(p: Vector2) -> String:
	var best := ""
	var best_d := FAR
	for id in realms:
		var d: float = p.distance_to(realms[id]["capital"]["pos"]) / float(realms[id]["strength"])
		if d < best_d:
			best_d = d
			best = id
	return best


## The realm that place `id` (a town the roots reached, or Thornwick) is in, or {}.
func of_place(id: String) -> Dictionary:
	var t: Dictionary = _main.town_life.place(id)
	return realms.get(at(t["s"]["pos"]), {}) if not t.is_empty() else {}


## Ids of the places the tree knows in realm `id`.
func lands(id: String) -> PackedStringArray:
	var out := PackedStringArray()
	for pid: String in _main.town_life.places():
		if at(_main.town_life.place(pid)["s"]["pos"]) == id:
			out.append(pid)
	return out


## The capital that people around `p` mean when they say "the capital".
func capital_name(p: Vector2) -> String:
	var r: Dictionary = realms.get(at(p), {})
	return r["capital"]["name"] if not r.is_empty() else String(_settlements.capital.get("name", "the capital"))


## The city ruling around `p` far from the first kingdoms, or {} (worker thread: it can be slow).
static func city_near(settlements: Settlements, p: Vector2) -> Dictionary:
	var best := {}
	var best_d := FAR
	var size := Settlements.CITY_CELL
	var c := Vector2i(floori(p.x / size), floori(p.y / size))
	for x in range(-1, 2):
		for z in range(-1, 2):
			var o := settlements.cell(c + Vector2i(x, z), Settlements.CITY)
			if not o.is_empty() and p.distance_to(o["pos"]) < best_d:
				best_d = p.distance_to(o["pos"])
				best = o
	return best


## Roots far from home: find out which city rules there, one place at a time.
func _look_far() -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		finish()
	for id: String in _main.town_life.towns:
		if _far.has(id):
			continue
		var p: Vector2 = _main.town_life.towns[id]["s"]["pos"]
		var near := INF
		for c in _settlements.capitals():
			near = minf(near, p.distance_to(c["pos"]))
		if near < NEAR_HOME:
			_far[id] = ""
			continue
		_asked = _main.town_life.towns[id]["s"]
		_task = WorkerThreadPool.add_task(func() -> void: _found = city_near(_settlements, p), false, "far kingdoms")
		return


## Waits for the running search and takes its answer.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_far[_asked["id"]] = _found.get("id", "")
	if not _found.is_empty() and not realms.has(_found["id"]):
		_new_realm(_found, posmod(hash([int(_found["seed"]), "temper"]), 4))


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


# --- Simulation -----------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	var per_day: float = _clock / _main.DAY_LENGTH
	_clock = 0.0
	_look_far()
	_hear_news()
	var own := {}  # Realm id -> its places the tree knows.
	for pid: String in _main.town_life.places():
		var rid := at(_main.town_life.place(pid)["s"]["pos"])
		if rid != "":
			own.get_or_add(rid, []).append(pid)
	for id in realms:
		if realms[id]["met"]:
			_step_realm(realms[id], own.get(id, []), per_day)
	if not war.is_empty():
		_step_war(own, per_day)
	_step_march()
	var day := int(_main.sim_time / _main.DAY_LENGTH)
	if day != _day:
		_day = day
		_new_day()


## Which kingdoms the tree has heard of: its own with its first town, any other its roots enter, and
## the rest by travellers' talk.
func _hear_news() -> void:
	var places: Array = _main.town_life.places()
	if places.is_empty():
		return
	for pid: String in places:
		var r := of_place(pid)
		if not r.is_empty() and not r["met"]:
			_meet(r, true)
	if _main.town_life.towns.size() < NEWS_TOWNS:
		return
	if next_news < 0.0:
		next_news = _main.sim_time + 0.5 * float(_main.DAY_LENGTH)
	if _main.sim_time < next_news:
		return
	next_news = _main.sim_time + NEWS_DAYS * float(_main.DAY_LENGTH)
	var best := {}
	for id in realms:
		var r: Dictionary = realms[id]
		if not r["met"] and (best.is_empty() or (r["capital"]["pos"] as Vector2).length() < (best["capital"]["pos"] as Vector2).length()):
			best = r
	if not best.is_empty():
		_meet(best, false)


func _meet(r: Dictionary, inside: bool) -> void:
	r["met"] = true
	r["next_act"] = _main.sim_time
	for id in realms:
		var o: Dictionary = realms[id]
		if o["met"] and id != r["id"] and not ties.has(key(id, r["id"])):
			ties[key(id, r["id"])] = clampf(KINSHIP[r["temper"]][o["temper"]] + _rng.randf_range(-0.2, 0.2), -1.0, 1.0)
	if inside:
		message.emit("This land is part of %s, ruled by %s. %s" % [r["name"], r["crown"], ABOUT[r["temper"]]])
	else:
		message.emit("Carters bring word of %s, a kingdom to the %s, ruled by %s. %s" % [r["name"],
			compass(r["capital"]["pos"]), r["crown"], ABOUT[r["temper"]]])
	if next_war < 0.0 and met().size() >= 2:
		next_war = _main.sim_time + WAR_FIRST * float(_main.DAY_LENGTH)


func met() -> Array:
	return realms.values().filter(func(r: Dictionary) -> bool: return r["met"])


static func key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


## "north", "south-east"... of the tree. -z is north.
static func compass(p: Vector2) -> String:
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	return names[posmod(roundi(p.angle() / (PI / 4.0)), 8)]


func _step_realm(r: Dictionary, own: Array, per_day: float) -> void:
	r["attitude"] = move_toward(float(r["attitude"]), _leaning(r, own), per_day * DRIFT)
	var a: float = r["attitude"]
	match r["stance"]:
		"":
			if a >= FRIEND:
				r["stance"] = "friend"
				r["next_act"] = _main.sim_time
				banner.emit("%s of %s calls you a friend" % [r["crown"], r["name"]])
			elif a <= FOE:
				r["stance"] = "foe"
				r["next_act"] = _main.sim_time + 0.5 * float(_main.DAY_LENGTH)
				banner.emit("%s of %s has turned against you" % [r["crown"], r["name"]])
		"friend":
			if a < FRIEND_ENDS:
				r["stance"] = ""
				message.emit("%s of %s sends no more gifts." % [r["crown"], r["name"]])
			elif _main.sim_time >= float(r["next_act"]):
				_tribute(r)
		"foe":
			if a > FOE_ENDS:
				r["stance"] = ""
				message.emit("%s of %s has other things to worry about than you, for now." % [r["crown"], r["name"]])
			elif _main.sim_time >= float(r["next_act"]):
				r["next_act"] = _main.sim_time + KNIGHT_DAYS * float(_main.DAY_LENGTH)
				var church: Church = _main.church
				if church.active and not church.fallen and church.recruits < 6:
					church.recruits = mini(church.recruits + 2, 6)
					message.emit("%s of %s sends knights to the church's next crusade." % [r["crown"], r["name"]])


## Where a crown's attitude settles with nothing happening.
func _leaning(r: Dictionary, own: Array) -> float:
	var church: Church = _main.church
	var out: float = START[r["temper"]]
	var life: TownLife = _main.town_life
	match r["temper"]:
		DEVOUT:
			out -= 0.2 if church.active and not church.fallen else 0.0
		WARLIKE:
			out += 0.05 * mini(life.ruled().y, 5) + (0.2 if church.fallen else 0.0)
		OLD_WAYS:
			out -= 0.08 * mini(life.ruled().y, 5)
	if not own.is_empty():
		var love := 0.0
		var fear := 0.0
		var food := 0.0
		for pid: String in own:
			var t: Dictionary = life.place(pid)
			love += float(t["love"]) / own.size()
			fear += float(t["fear"]) / own.size()
			food += float(t["food"]) / own.size()
		out += 0.8 * (love - 0.25) - 0.8 * maxf(fear - 0.1, 0.0)
		if r["temper"] == TRADING:
			out += 0.5 * (food - 0.6)
	return clampf(out, -1.0, 1.0)


func _tribute(r: Dictionary) -> void:
	r["next_act"] = _main.sim_time + TRIBUTE_DAYS * float(_main.DAY_LENGTH)
	var tree: TreeState = _main.tree
	var k := TRIBUTE * (1.0 + log(maxf(float(r["capital"]["people"]), 1.0)) / log(10.0))
	tree.water = minf(tree.water + TownLife.OFFER_WATER * k, tree.water_cap())
	tree.nutrients = minf(tree.nutrients + TownLife.OFFER_NUTRIENTS * k, tree.nutrient_cap())
	tree.energy = minf(tree.energy + TownLife.OFFER_ENERGY * k, tree.energy_cap())
	var text := "%s of %s sends tribute: %.0f water, %.0f nutrients, %.0f energy." % [r["crown"], r["name"],
		TownLife.OFFER_WATER * k, TownLife.OFFER_NUTRIENTS * k, TownLife.OFFER_ENERGY * k]
	var church: Church = _main.church
	if church.active and not church.fallen:
		church.next_crusade += PLEAD
		text += " Their envoy has talked the archbishop into waiting a while."
	message.emit(text)


## How far the crown over place `id` leans its lords toward or against the tree.
func lean_on_lords(id: String) -> float:
	var r := of_place(id)
	if r.is_empty() or not r["met"]:
		return 0.0
	return LORDS if r["stance"] == "friend" else (-LORDS if r["stance"] == "foe" else 0.0)


# --- Between crowns -------------------------------------------------------------------------------

func at_war(a: String, b: String) -> bool:
	return not war.is_empty() and a != b and [war["a"], war["b"]].has(a) and [war["a"], war["b"]].has(b)


## Whether a war lies across the road from `p` to `q`.
func road_closed(p: Vector2, q: Vector2) -> bool:
	return not war.is_empty() and at_war(at(p), at(q))


func _new_day() -> void:
	for k in ties:
		ties[k] = clampf(float(ties[k]) + _rng.randf_range(-0.09, 0.07), -1.0, 1.0)
	if not war.is_empty():
		war["luck"] = _rng.randf_range(-0.2, 0.2)
	if war.is_empty() and next_war >= 0.0 and _main.sim_time >= next_war and not ties.is_empty():
		var worst := ""
		var worst_v := INF
		for k in ties:
			var v: float = float(ties[k]) + _rng.randf_range(-0.25, 0.25)
			if v < worst_v:
				worst_v = v
				worst = k
		var pair := worst.split("|")
		declare(pair[0], pair[1])


func declare(a: String, b: String) -> void:
	war = {"a": a, "b": b, "start": _main.sim_time, "front": 0.0, "luck": 0.0}
	next_march = _main.sim_time + 0.3 * float(_main.DAY_LENGTH)
	ties[key(a, b)] = -1.0
	banner.emit("%s and %s are at war" % [realms[a]["name"], realms[b]["name"]])
	message.emit("%s has crossed the border into %s. You can feed either army from the lords panel (H)." % [
		realms[a]["crown"], realms[b]["name"]])


func _step_war(own: Dictionary, per_day: float) -> void:
	var a: Dictionary = realms[war["a"]]
	var b: Dictionary = realms[war["b"]]
	var might := _might(a) - _might(b)
	war["front"] = clampf(float(war["front"]) + (might * 0.25 + float(war["luck"])) * per_day, -1.0, 1.0)
	for id in [war["a"], war["b"]]:
		for pid: String in own.get(id, []):
			if _main.town_life.towns.has(pid):  # Thornwick is too small and too far off to be billeted on.
				var t: Dictionary = _main.town_life.towns[pid]
				t["food"] = maxf(float(t["food"]) - WAR_HUNGER * per_day, 0.0)
	var front: float = war["front"]
	if absf(front) >= 1.0 or _main.sim_time - float(war["start"]) > WAR_DAYS * float(_main.DAY_LENGTH):
		_peace()


func _might(r: Dictionary) -> float:
	return float(r["strength"]) * (1.3 if r["temper"] == WARLIKE else 1.0)


## The war ends: the side ahead takes land, unless it was close.
func _peace() -> void:
	var front: float = war["front"]
	var a: Dictionary = realms[war["a"]]
	var b: Dictionary = realms[war["b"]]
	ties[key(a["id"], b["id"])] = -0.15
	war = {}
	march = {}
	next_war = _main.sim_time + _rng.randf_range(WAR_GAP.x, WAR_GAP.y) * float(_main.DAY_LENGTH)
	if absf(front) < 0.25:
		banner.emit("%s and %s make peace" % [a["name"], b["name"]])
		message.emit("Neither side won anything. The border stays where it was.")
		return
	var win := a if front > 0.0 else b
	var lose := b if front > 0.0 else a
	var before := {}
	for pid: String in _main.town_life.places():
		before[pid] = at(_main.town_life.place(pid)["s"]["pos"])
	win["strength"] = clampf(float(win["strength"]) + STAKE * absf(front), REACH.x, REACH.y)
	lose["strength"] = clampf(float(lose["strength"]) - STAKE * absf(front), REACH.x, REACH.y)
	banner.emit("%s has beaten %s" % [win["name"], lose["name"]])
	var changed := PackedStringArray()
	for pid: String in before:
		if before[pid] != at(_main.town_life.place(pid)["s"]["pos"]):
			changed.append(_main.town_life.place(pid)["s"]["name"])
	message.emit("%s takes land from %s, and the border moves.%s" % [win["crown"], lose["name"],
		"" if changed.is_empty() else " %s has a new crown over it." % TownLife._names(changed)])


# --- Soldiers on the road -------------------------------------------------------------------------

## Columns march out of the towns the tree knows, one at a time, toward the war.
func _step_march() -> void:
	if not march.is_empty():
		if march["wreck"] >= 0.0:
			if _main.sim_time - float(march["wreck"]) > 20.0:
				march = {}
		elif _main.sim_time >= float(march["start"]) + float(march["days"]):
			if not war.is_empty():
				_push(march["realm"], MARCH_PUSH)
			march = {}
		return
	if war.is_empty() or _main.sim_time < next_march:
		return
	next_march = _main.sim_time + MARCH_DAYS * float(_main.DAY_LENGTH)
	var picks := []
	var trade: Caravans = _main.caravans
	for pid: String in trade._links:
		var r := of_place(pid)
		if r.is_empty() or not [war["a"], war["b"]].has(r["id"]):
			continue
		var enemy: String = war["b"] if r["id"] == war["a"] else war["a"]
		var goal: Vector2 = realms[enemy]["capital"]["pos"]
		for l in trade._links[pid]:
			var here: Vector2 = _main.town_life.place(pid)["s"]["pos"]
			if (l[0]["pos"] as Vector2).distance_to(goal) < here.distance_to(goal):
				picks.append([pid, l, r["id"]])
	if picks.is_empty():
		return
	var p: Array = picks[_rng.randi() % picks.size()]
	var from: Dictionary = trade._settlement(p[0])
	var l: Array = p[1]
	var cum: PackedFloat32Array = l[2]
	march = {"from": from, "to": l[0], "path": l[1], "cum": cum, "start": _main.sim_time, "wreck": -1.0, "at": 0.0,
		"near": Caravans.near_ends(from, l[0], cum[cum.size() - 1]), "realm": p[2]}
	march["days"] = Caravans.travel_time(march)
	message.emit("Soldiers of %s march out of %s toward the war. Writhe (3) as they cross your roots would scatter them." % [
		realms[p[2]]["name"], from["name"]])


## Moves the front toward the side of realm `id`.
func _push(id: String, by: float) -> void:
	war["front"] = clampf(float(war["front"]) + (by if id == war["a"] else -by), -1.0, 1.0)


## The tree writhes: a column over its roots scatters. Returns true if there was one.
func writhe() -> bool:
	if march.is_empty() or march["wreck"] >= 0.0 or not _main.caravans.over_roots(march):
		return false
	march["at"] = Caravans.meters_at(march, _main.sim_time)
	march["wreck"] = _main.sim_time
	var r: Dictionary = realms[march["realm"]]
	_judge(r, -0.18, "You scattered their soldiers outside %s." % march["from"]["name"])
	if not war.is_empty():
		_push(r["id"], -MARCH_BROKEN)
		var o: Dictionary = realms[war["b"] if r["id"] == war["a"] else war["a"]]
		_judge(o, 0.1, "You scattered %s's soldiers for them." % r["name"])
	message.emit("The road bucks under the soldiers of %s. They drop their packs and run for the hedges." % r["name"])
	return true


# --- What the tree does ---------------------------------------------------------------------------

func _judge(r: Dictionary, by: float, why: String) -> void:
	r["attitude"] = clampf(float(r["attitude"]) + by, -1.0, 1.0)
	r["deeds"].append([_main.sim_time, by >= 0.0, why])
	if r["deeds"].size() > MEMORY:
		r["deeds"].pop_front()


## The tree did something in place `id` that its lord took note of (Houses.deed): the crown hears too.
func deed(id: String, kind: String, place_name: String) -> void:
	var r := of_place(id)
	if r.is_empty() or not r["met"]:
		return
	var by: float = Houses.DEEDS[kind][0][LIKE_HOUSE[r["temper"]]] * DEED_SHARE
	_judge(r, by, Houses.DEEDS[kind][1] % place_name)


func seat_fell(capital: String) -> void:
	for r in met():
		_judge(r, CATHEDRAL[r["temper"]], Houses.DEEDS["cathedral"][1] % capital)


## What a gift or feeding an army costs now: [energy, nutrients].
func cost(share: float) -> Vector2:
	var tree: TreeState = _main.tree
	return Vector2(ceilf(tree.energy_cap() * share), ceilf(tree.nutrient_cap() * share))


func _pay(share: float) -> bool:
	var c := cost(share)
	var tree: TreeState = _main.tree
	if tree.energy < c.x or tree.nutrients < c.y:
		return false
	tree.energy -= c.x
	tree.nutrients -= c.y
	return true


## Sends the crown of realm `id` a gift. Returns why it couldn't, or "".
func gift(id: String) -> String:
	var r: Dictionary = realms.get(id, {})
	if r.is_empty() or not r["met"]:
		return "You don't know that kingdom"
	if _main.sim_time < float(r["gift_at"]):
		return "%s's last gift is still on the road" % r["name"]
	if not _pay(GIFT_COST):
		return "A gift needs %d energy and %d nutrients" % [cost(GIFT_COST).x, cost(GIFT_COST).y]
	r["gift_at"] = _main.sim_time + GIFT_DAYS * float(_main.DAY_LENGTH)
	_judge(r, GIFT_WORTH * (0.6 if r["temper"] == DEVOUT else 1.0), "You sent them wagons of fruit.")
	message.emit("Wagons of your fruit go to %s in %s." % [r["crown"], r["name"]])
	return ""


## Feeds the army of realm `id` in the war it's fighting. Returns why it couldn't, or "".
func aid(id: String) -> String:
	if war.is_empty() or not [war["a"], war["b"]].has(id):
		return "They aren't at war"
	var r: Dictionary = realms[id]
	if _main.sim_time < float(r["aid_at"]):
		return "%s's army is still eating the last of it" % r["name"]
	if not _pay(AID_COST):
		return "Feeding an army needs %d energy and %d nutrients" % [cost(AID_COST).x, cost(AID_COST).y]
	r["aid_at"] = _main.sim_time + AID_DAYS * float(_main.DAY_LENGTH)
	_push(id, AID_FRONT)
	_judge(r, 0.2, "You fed their army.")
	var o: Dictionary = realms[war["b"] if id == war["a"] else war["a"]]
	_judge(o, -0.25, "You fed the army of %s." % r["name"])
	message.emit("The soldiers of %s eat well tonight. %s will hear who fed them." % [r["name"], o["crown"]])
	return ""


## What folk in place `id` need to talk about their crown: {realm, crown, enemy, at_war}. The
## "enemy" in peacetime is just the neighbour they get on with worst.
func talk(id: String) -> Dictionary:
	var r := of_place(id)
	if r.is_empty() or not r["met"]:
		return {}
	var out := {"realm": r["name"], "crown": r["crown"], "at_war": false}
	if not war.is_empty() and [war["a"], war["b"]].has(r["id"]):
		out["at_war"] = true
		out["enemy"] = realms[war["b"] if r["id"] == war["a"] else war["a"]]["name"]
		return out
	var worst := INF
	for o in met():
		var v: float = ties.get(key(r["id"], o["id"]), INF)
		if v < worst:
			worst = v
			out["enemy"] = o["name"]
	return out


static func feeling(r: Dictionary) -> String:
	if r["stance"] == "friend":
		return "your friend"
	if r["stance"] == "foe":
		return "your enemy"
	var a: float = r["attitude"]
	return "warming to you" if a > 0.2 else ("wary of you" if a < -0.15 else "undecided about you")


## A line on how the war goes, or "".
func war_line() -> String:
	if war.is_empty():
		return ""
	var a: Dictionary = realms[war["a"]]
	var b: Dictionary = realms[war["b"]]
	var f: float = war["front"]
	if absf(f) < 0.15:
		return "%s and %s are at war, and neither is winning." % [a["name"], b["name"]]
	return "%s and %s are at war. %s is %s." % [a["name"], b["name"], (a if f > 0.0 else b)["name"],
		"close to winning" if absf(f) > 0.65 else "ahead"]


# --- Drawing --------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _main == null or (march.is_empty() and _men.is_empty()):
		return
	var on: bool = not march.is_empty() and not _main.root_view and _main.caravans.close_by(march)
	if not on:
		for mi in _men:
			mi.visible = false
		return
	if _men_realm != march["realm"]:
		_men_realm = march["realm"]
		var r: Dictionary = realms[_men_realm]
		# The kingdom's own colour, as on the planet view and in the panel.
		var color: Color = r["color"]
		_looks = [PeopleModels.soldier("guard_m", color.darkened(0.12), color.lightened(0.6)),
			PeopleModels.soldier("guard_m2", color.darkened(0.12), color.lightened(0.6))]
		while _men.size() < MARCH_MEN:
			var mi := MeshInstance3D.new()
			mi.material_override = VillagerView.shared_material()
			add_child(mi)
			_men.append(mi)
	var broken: bool = march["wreck"] >= 0.0
	var ran: float = (_main.sim_time - float(march["wreck"])) * 3.4 if broken else 0.0
	var s := float(march["at"]) if broken else Caravans.meters_at(march, _main.sim_time)
	var light := int(_main.rig.distance > PeopleModels.FULL_DETAIL_RANGE)
	for i in MARCH_MEN:
		@warning_ignore("integer_division")
		var back := float(i / 2) * 1.7
		var at_road := Crowds._at(march["path"], march["cum"], maxf(s - back, 0.0))
		var dir: Vector2 = at_road[1]
		var side := Vector2(-dir.y, dir.x) * (0.7 if i % 2 == 0 else -0.7)
		var p: Vector2 = at_road[0] + side
		if broken:  # Every man for himself, off the road.
			dir = (side.normalized() + dir * sin(i * 2.4)).normalized()
			p += dir * ran
		var pos := Vector3(p.x, 0.0, p.y)
		var mi := _men[i]
		mi.visible = s >= back and _main.perception.sees(pos)
		if mi.visible:
			pos.y = _main.road_surface.height(march, s - back, 0.7 if i % 2 == 0 else -0.7)
			if broken:
				pos.y = lerpf(pos.y, _main.terrain.height_at(p.x, p.y), clampf(ran / 4.0, 0.0, 1.0))
			var gone := s + ran  # Marching nearly in step, a pair at a time.
			var beat := i * 0.04
			@warning_ignore("integer_division")
			mi.mesh = _looks[(i / 3 + i) % 2][light][PeopleModels.step(gone, beat)]
			mi.position = pos + Vector3(0, PeopleModels.bob(gone, beat), 0)
			mi.rotation.y = atan2(dir.x, dir.y)


# --- Saving ---------------------------------------------------------------------------------------

## The column on the road isn't saved; the next one marches soon enough.
func to_dict() -> Dictionary:
	var out := {}
	for id in realms:
		var r: Dictionary = realms[id]
		var c: Dictionary = r["capital"]
		out[id] = {"temper": r["temper"], "attitude": r["attitude"], "stance": r["stance"], "met": r["met"],
			"strength": r["strength"], "act": r["next_act"], "gift": r["gift_at"], "aid": r["aid_at"], "deeds": r["deeds"],
			"capital": {"id": id, "name": c["name"], "pos": [c["pos"].x, c["pos"].y], "people": c["people"],
				"seed": str(c["seed"]), "capital": c["capital"], "crown": c["crown"]}}
	return {"realms": out, "ties": ties, "war": war, "next_war": next_war, "next_news": next_news}


func from_dict(d: Dictionary) -> void:
	finish()
	march = {}
	_far.clear()
	if d.is_empty():  # A save from before there were kingdoms.
		for r in realms.values():
			r["met"] = false
		ties = {}
		war = {}
		next_war = -1.0
		next_news = -1.0
		return
	realms.clear()
	var saved: Dictionary = d["realms"]
	for id in saved:
		var e: Dictionary = saved[id]
		var c: Dictionary = e["capital"]
		var r := _new_realm({"id": id, "name": c["name"], "pos": Vector2(c["pos"][0], c["pos"][1]), "people": int(c["people"]),
			"seed": int(String(c["seed"])), "capital": bool(c["capital"]), "crown": bool(c["crown"])}, int(e["temper"]))
		r["attitude"] = float(e["attitude"])
		r["stance"] = String(e["stance"])
		r["met"] = bool(e["met"])
		r["strength"] = float(e["strength"])
		r["next_act"] = float(e["act"])
		r["gift_at"] = float(e["gift"])
		r["aid_at"] = float(e["aid"])
		r["deeds"] = e["deeds"]
	ties = d["ties"]
	war = d["war"]
	next_war = float(d["next_war"])
	next_news = float(d["next_news"])
	next_march = _main.sim_time
