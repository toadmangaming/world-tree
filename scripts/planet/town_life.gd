class_name TownLife
extends Node
## What the generated towns think of the tree, kept as a few numbers per town (tier T3: no people
## simulated, just totals). A town gets a record the first time the tree's roots reach its land;
## towns the roots never touch cost nothing and aren't saved.
##
## Each town has:
##   love   0..1  how fond it is of the tree (fruit, bloom and rain on its fields raise it)
##   fear   0..1  how afraid it is (Writhe, lightning, the Death Tree's rot)
##   faith  0..1  how closely it follows the church (fear pushes folk toward it, love away)
##   food   0..1  its stores; roots spreading through its fields drink the water its crops need
## Fond towns leave offerings that feed the tree each day. Once the church has turned on the tree,
## frightened and devout towns send men and money to its crusades.
##
## A town can become the tree's. With roots through its streets and fields (HOLD_ROOTS), a town
## that loves the tree and has drifted from the church swears itself to it after a few days; one
## that is terrified gives in. Sworn towns send a tithe each morning and turn from the church, which
## sends preachers to win them back once it is at war. Taken towns pay tribute but go hungry, and
## rise up, burning the roots in their streets, when they stop being afraid.

signal message(text: String)

const CHECK_EVERY := 2.0  ## Game seconds between updates.
const NOTICE := 300.0  ## Meters past a town's edge where its folk find roots in their fields.
const AREA := 128.0  ## Grid used to remember which town a root cell belongs to.
const FIELD_ROOTS := 8.0  ## Meters of root per meter of town radius that drink its fields dry.
const LOVE_REST := 0.25  ## Where feelings settle with nothing happening.
const FEAR_REST := 0.05
const SEASON_FOOD := [0.0, 0.0, 0.1, -0.12]  ## Added to a town's resting food in each season.
const FOOD_REST := 0.7
const OFFER_LOVE := 0.6  ## Fond enough to leave offerings.
const OFFER_WATER := 6.0  ## Per offering, times the town's size factor (1 + log10 people).
const OFFER_NUTRIENTS := 4.0
const OFFER_ENERGY := 5.0
const CALL_FEAR := 0.55  ## Afraid enough, with faith above CALL_FAITH, to back the church's crusades.
const CALL_FAITH := 0.5
const HOLD_ROOTS := 2.0  ## Meters of root inside a town per meter of its radius to hold it.
const SWEAR_LOVE := 0.8  ## Loving enough, with faith under SWEAR_FAITH, to swear itself to the tree.
const SWEAR_FAITH := 0.45
const SWEAR_DAYS := 3.0  ## Days it takes, all the while loving and held.
const TAKE_FEAR := 0.8  ## Afraid enough to give in, after TAKE_DAYS held.
const TAKE_DAYS := 2.0
const RENOUNCE_FAITH := 0.6  ## A sworn town back in the church's grip leaves the tree...
const RENOUNCE_LOVE := 0.35  ## ...and so does one that stops loving it (starved, frightened).
const REVOLT_FEAR := 0.35  ## A taken town less afraid than this rises up.
const GUARD_FEAR := 0.12  ## Per day: fear a band of wardens standing in a taken town adds.
const PREACH := 0.04  ## Per day: how far the church's preachers pull a sworn town's faith back up.
const TITHE := 2.5  ## A sworn town's tithe, in offerings of a fond town its size.
const TRIBUTE := 2.0  ## A taken town's tribute, likewise.
const LEVY_LOVE := 0.6  ## A sworn town this fond, and fed, musters a levy each morning it has none out.
const LEVY_FOOD := 0.3
const LEVY_DAYS := 2.0  ## Days a town grieves a levy cut down before it raises another.
const REVOLT_BURN := 150.0  ## Meters round the town's centre whose roots the rebels burn (at most its radius).

var towns := {}  ## Settlement id -> record (Dictionary, see _new_record).

var _main
var _settlements: Settlements
var _clock := 0.0
var _log := 0
var _resets := -1
var _rescan := true
var _reloads := -1
var _area := {}  ## Vector2i grid key -> settlement id, or "" for land no town covers.
var _day := -1
var guarded := {}  ## Town ids with a band of the tree's wardens standing in them (Wardens sets it).
var preached := {}  ## Sworn town ids the church has already named heretic (said once).


func setup(main) -> void:
	_main = main
	_settlements = main.terrain.heights.settlements
	_day = int(main.sim_time / main.DAY_LENGTH)


# --- Simulation ------------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	var dt := _clock
	_clock = 0.0
	_find_roots()
	var day_len: float = _main.DAY_LENGTH
	var per_day := dt / day_len
	var tree: TreeState = _main.tree
	var sk := tree.skills
	var raining: bool = _main.raining
	for id in towns:
		var t: Dictionary = towns[id]
		var m := _meters(t)
		var meters := m.x
		t["roots"] = meters
		t["fields"] = m.y
		# Roots through the fields drink the crops' water (a root passing straight through takes
		# about a quarter); rain gives it back.
		var thirst := clampf(m.y / (float(t["s"]["radius"]) * FIELD_ROOTS), 0.0, 1.0)
		var food_goal: float = SEASON_FOOD[_main.seasons.index()] + FOOD_REST - 0.45 * thirst + (0.2 if raining else 0.0) - (0.2 if t["rule"] == "taken" else 0.0)
		t["food"] = move_toward(t["food"], clampf(food_goal, 0.0, 1.0), per_day * 0.25)
		t["love"] = move_toward(t["love"], 0.7 if t["rule"] == "sworn" else LOVE_REST, per_day * 0.03)
		t["fear"] = move_toward(t["fear"], FEAR_REST, per_day * 0.06)
		if t["food"] < 0.35 and thirst > 0.2:
			t["love"] = maxf(t["love"] - per_day * 0.1, 0.0)  # They blame the roots in their fields.
		if meters > 0.0:
			if sk.has("evo_sun"):
				t["love"] = minf(t["love"] + per_day * 0.05, 1.0)  # The golden glow reaches them.
			if (sk.has("evo_death") and not sk.is_blend("Pale Sun")) or sk.has("dread_presence"):
				t["fear"] = minf(t["fear"] + per_day * 0.05, 1.0)
		# Fear sends people to church; love for the tree draws them away from it.
		var faith_goal: float = t["faith_base"] + 0.3 * t["fear"] - 0.5 * maxf(t["love"] - 0.4, 0.0)
		t["faith"] = move_toward(t["faith"], clampf(faith_goal, 0.0, 1.0), per_day * 0.08)
		_rule_step(id, t, per_day)
	var day := int(_main.sim_time / day_len)
	if day != _day:
		_day = day
		_new_day()


## Whether a town is coming round to the tree, giving in to it, or (once it's the tree's) leaving.
func _rule_step(id: String, t: Dictionary, per_day: float) -> void:
	var name: String = t["s"]["name"]
	var hold := held(t)
	var houses: Houses = _main.houses
	var follows := houses != null and houses.follows(id) and float(t["fear"]) < TAKE_FEAR
	var church: Church = _main.church
	var at_war: bool = church != null and church.active
	match t["rule"]:
		"":
			if hold and (follows or (t["love"] >= SWEAR_LOVE and t["faith"] < SWEAR_FAITH)):
				var pace := houses.sway_mult(id) if houses != null else 1.0
				t["sway"] = minf(float(t["sway"]) + per_day * pace / SWEAR_DAYS, 1.0)
			else:
				t["sway"] = maxf(float(t["sway"]) - per_day / (SWEAR_DAYS * 2.0), 0.0)
			if hold and t["fear"] >= TAKE_FEAR:
				t["grip"] = minf(float(t["grip"]) + per_day / TAKE_DAYS, 1.0)
			else:
				t["grip"] = maxf(float(t["grip"]) - per_day / (TAKE_DAYS * 2.0), 0.0)
			if t["sway"] >= 1.0:
				t["rule"] = "sworn"
				t["since"] = _main.sim_time
				t["faith_base"] = 0.15
				if follows:  # On their lord's word; they need a little time to mean it.
					t["love"] = maxf(float(t["love"]), 0.5)
					t["faith"] = minf(float(t["faith"]), 0.5)
				_tell_lord(id, "sworn")
				message.emit("%s swears itself to you. Its people will tithe to you each morning." % name)
			elif t["grip"] >= 1.0:
				t["rule"] = "taken"
				t["since"] = _main.sim_time
				_tell_lord(id, "taken")
				message.emit("%s gives in to you. It will pay tribute, for as long as it fears you." % name)
		"sworn":
			if at_war and not guarded.has(id):  # Wardens in the streets keep the preachers out.
				t["faith_base"] = minf(float(t["faith_base"]) + per_day * PREACH, 1.0)
				if not preached.has(id):
					preached[id] = true
					message.emit("The archbishop names %s heretic and sends preachers to win it back." % name)
			if t["faith"] >= RENOUNCE_FAITH or t["love"] < RENOUNCE_LOVE:
				_free(t)
				message.emit("%s turns away from you and goes back to the church." % name)
		"taken":
			if guarded.has(id):  # Wardens in the streets: nobody dares.
				t["fear"] = minf(float(t["fear"]) + per_day * GUARD_FEAR, 1.0)
			elif t["fear"] < REVOLT_FEAR:
				_free(t)
				t["love"] = maxf(float(t["love"]) - 0.2, 0.0)
				t["fear"] = FEAR_REST
				var lost := 0.0
				var c: Vector2 = t["s"]["pos"]
				if _main.roots != null:
					lost = _main.roots.cut_area(Vector3(c.x, 0.0, c.y), minf(REVOLT_BURN, float(t["s"]["radius"])), _main.offshoots)
				if at_war:
					church.recruits = mini(church.recruits + 2, 6)
				message.emit("%s rises up against you and burns %.0f m of your roots in its streets." % [name, lost])


## Whether the roots through a town's streets and fields are enough to hold it.
static func held(t: Dictionary) -> bool:
	return float(t["fields"]) >= float(t["s"]["radius"]) * HOLD_ROOTS


func _tell_lord(id: String, kind: String) -> void:
	if _main.houses != null:
		_main.houses.deed(id, kind)


func _free(t: Dictionary) -> void:
	t["rule"] = ""
	t["sway"] = 0.0
	t["grip"] = 0.0
	t["faith_base"] = 0.8 if t["s"].get("capital", false) else 0.55
	preached.erase(t["s"]["id"])


## The cathedral has fallen to the tree: the church's hold weakens everywhere, and the capital
## is badly frightened.
func seat_fell() -> void:
	for id in towns:
		var t: Dictionary = towns[id]
		t["faith_base"] = maxf(float(t["faith_base"]) - 0.3, 0.05)
		t["faith"] = maxf(float(t["faith"]) - 0.2, 0.0)
		if t["s"].get("capital", false):
			t["fear"] = minf(float(t["fear"]) + 0.4, 1.0)
	if _main.houses != null:
		_main.houses.seat_fell(_settlements.capital.get("name", "the capital"))


## The towns that are the tree's: {id: "sworn" or "taken"}.
func rules() -> Dictionary:
	var out := {}
	for id in towns:
		if towns[id]["rule"] != "":
			out[id] = towns[id]["rule"]
	return out


## How many towns are the tree's: {sworn, taken}.
func ruled() -> Vector2i:
	var n := Vector2i.ZERO
	for id in towns:
		match towns[id]["rule"]:
			"sworn":
				n.x += 1
			"taken":
				n.y += 1
	return n


## Each morning: fond towns leave offerings; once the church is at war, frightened devout towns
## back its next crusade.
func _new_day() -> void:
	var tree: TreeState = _main.tree
	var mult: float = _main.village.offering_mult()
	var givers := PackedStringArray()
	var got := Vector3.ZERO  # water, nutrients, energy
	var backers := PackedStringArray()
	for id in towns:
		var t: Dictionary = towns[id]
		var size := 1.0 + log(maxf(float(t["s"]["people"]), 1.0)) / log(10.0)
		var k := 0.0
		match t["rule"]:
			"sworn":
				if t["food"] >= 0.2:
					k = size * TITHE * mult
			"taken":
				if t["food"] >= 0.1:
					k = size * TRIBUTE
					t["food"] = maxf(float(t["food"]) - 0.05, 0.0)
			_:
				if t["love"] >= OFFER_LOVE and t["food"] >= 0.3:
					k = size * float(t["love"]) * mult
		if k > 0.0:
			got += Vector3(OFFER_WATER, OFFER_NUTRIENTS, OFFER_ENERGY) * k
			t["offerings"] += 1
			givers.append(t["s"]["name"])
		var lord_forbids: bool = _main.houses != null and _main.houses.forbids_crusade(id)
		if t["rule"] != "sworn" and not lord_forbids and t["fear"] >= CALL_FEAR and t["faith"] >= CALL_FAITH:
			backers.append(t["s"]["name"])
		if t["rule"] == "sworn":
			_maybe_muster(id, t)
	if not givers.is_empty():
		tree.water = minf(tree.water + got.x, tree.water_cap())
		tree.nutrients = minf(tree.nutrients + got.y, tree.nutrient_cap())
		tree.energy = minf(tree.energy + got.z, tree.energy_cap())
		message.emit("Offerings from %s: %.0f water, %.0f nutrients, %.0f energy." % [_names(givers), got.x, got.y, got.z])
	var church: Church = _main.church
	if not backers.is_empty() and church != null and church.active:
		church.recruits = mini(church.recruits + backers.size(), 6)
		church.next_crusade = maxf(church.next_crusade - 60.0 * backers.size(), _main.sim_time)
		message.emit("%s %s men and money to the church's crusade." % [_names(backers), "sends" if backers.size() == 1 else "send"])


## A fond, fed sworn town with no levy out (and not still mourning one) raises a new one.
func _maybe_muster(id: String, t: Dictionary) -> void:
	var wardens: Wardens = _main.wardens
	if wardens == null or wardens.levy_of(id) >= 0:
		return
	if t["love"] < LEVY_LOVE or t["food"] < LEVY_FOOD or _main.sim_time < float(t["levy_at"]):
		return
	var n := wardens.muster(t["s"])
	message.emit("%s musters a levy of %d for you in its market. Click them to send them through your roots." % [t["s"]["name"], n])


## A town's levy was cut down: it grieves, and can't raise another for a while. Returns the days.
func levy_lost(id: String) -> float:
	if not towns.has(id):
		return LEVY_DAYS
	var t: Dictionary = towns[id]
	t["love"] = maxf(float(t["love"]) - 0.1, 0.0)
	t["fear"] = minf(float(t["fear"]) + 0.05, 1.0)
	t["levy_at"] = _main.sim_time + LEVY_DAYS * float(_main.DAY_LENGTH)
	return LEVY_DAYS


static func _names(list: PackedStringArray) -> String:
	if list.size() == 1:
		return list[0]
	if list.size() == 2:
		return "%s and %s" % [list[0], list[1]]
	return "%s and %d other towns" % [list[0], list.size() - 1]


## Looks at the root cells grown since the last update (or all of them after the roots were
## reloaded or cut) and gives a record to any town they reach.
func _find_roots() -> void:
	var roots: RootNetwork = _main.roots
	var soil: Soil = _main.soil
	var cells: Array = []
	if _rescan or roots.reloads != _reloads:
		# First look, or the roots were loaded from a save: match every root cell.
		_rescan = false
		_reloads = roots.reloads
		_resets = roots.resets
		cells = roots.cell_lengths.keys()
		for id in towns:
			towns[id]["cells"] = {}
	elif roots.resets != _resets or roots.grow_log.size() < _log:
		# The roots were cut or died back: cells can only have gone (_meters drops them), so
		# only what grew since then is new.
		_resets = roots.resets
		cells = Array(roots.grow_log)
	else:
		cells = Array(roots.grow_log.slice(_log))
	_log = roots.grow_log.size()
	for c: int in cells:
		var p := soil.cell_center(c)
		var id := _town_at(p.x, p.z)
		if id == "":
			continue
		if not towns.has(id):
			var s := _settlements.at(p.x, p.z)
			if s.is_empty() or s["id"] != id:
				s = _find(id, p.x, p.z)
			if s.is_empty():
				continue
			towns[id] = _new_record(s)
			var heard: String = _main.caravans.meet(towns[id]) if _main.caravans != null else ""
			message.emit(("Folk in %s have found your roots in their fields. %s" % [s["name"], heard]).strip_edges())
		var t: Dictionary = towns[id]
		t["cells"][c] = Vector2(p.x, p.z).distance_to(t["s"]["pos"]) < float(t["s"]["radius"])  # In its fields?


## The town whose streets and fields (its radius, plus a little) hold (x, z), or "".
func town_inside(x: float, z: float) -> String:
	var id := _town_at(x, z)
	if not towns.has(id):
		return ""
	var s: Dictionary = towns[id]["s"]
	return id if Vector2(x, z).distance_to(s["pos"]) < float(s["radius"]) + 50.0 else ""


## Which town's land (out to NOTICE past its edge) holds (x, z), cached on a 128 m grid.
func _town_at(x: float, z: float) -> String:
	var key := Vector2i(floori(x / AREA), floori(z / AREA))
	var have: Variant = _area.get(key)
	if have != null:
		return have
	var c := (Vector2(key) + Vector2(0.5, 0.5)) * AREA
	var id := ""
	var best := INF
	var r := NOTICE + AREA
	for s in _settlements.in_rect(Rect2(c.x - r, c.y - r, r * 2.0, r * 2.0)):
		var d := c.distance_to(s["pos"]) - float(s["radius"])
		if d < NOTICE and d < best:
			best = d
			id = s["id"]
	_area[key] = id
	return id


func _find(id: String, x: float, z: float) -> Dictionary:
	var r := NOTICE + AREA * 2.0 + 3000.0
	for s in _settlements.in_rect(Rect2(x - r, z - r, r * 2.0, r * 2.0)):
		if s["id"] == id:
			return s
	return {}


func _new_record(s: Dictionary) -> Dictionary:
	var base := 0.8 if s.get("capital", false) else 0.55
	return {"s": s, "love": 0.2, "fear": 0.1, "faith": base, "faith_base": base, "food": FOOD_REST,
		"roots": 0.0, "fields": 0.0, "offerings": 0, "met": _main.sim_time, "cells": {},
		"rule": "", "sway": 0.0, "grip": 0.0, "since": 0.0, "levy_at": 0.0}


## Meters of root in the town's land: x all of it, y only inside the town's own fields.
func _meters(t: Dictionary) -> Vector2:
	var lengths: Dictionary = _main.roots.cell_lengths
	var m := Vector2.ZERO
	var gone := []
	var cells: Dictionary = t["cells"]
	for c in cells:
		var l: float = lengths.get(c, 0.0)
		if l <= 0.0:
			gone.append(c)
		m.x += l
		if cells[c]:
			m.y += l
	for c in gone:
		cells.erase(c)
	return m


# --- What the tree does --------------------------------------------------------------------------

## The tree's powers reach every town its roots are in. `kind` is fruit, bloom, rain, writhe.
## Returns the names of the towns that felt it.
func felt(kind: String) -> PackedStringArray:
	var out := PackedStringArray()
	var sweet: float = (1.0 + 0.5 * _main.tree.skills.level("sweet_fruit")) * _main.ages.mult("fruit")
	var home := place(Roads.THORNWICK)
	if not home.is_empty() and kind != "writhe":  # The lord only hears of a Writhe someone saw (main).
		_tell_lord(Roads.THORNWICK, "fed" if kind == "fruit" and home["food"] < 0.3 else kind)
	for id in towns:
		var t: Dictionary = towns[id]
		if t["cells"].is_empty():
			continue
		match kind:
			"fruit":
				_tell_lord(id, "fed" if t["food"] < 0.5 else "fruit")
				t["food"] = minf(t["food"] + 0.15 * sweet, 1.0)
				t["love"] = minf(t["love"] + (0.1 if t["food"] < 0.5 else 0.05) * sweet, 1.0)
			"bloom":
				t["love"] = minf(t["love"] + 0.08, 1.0)
				t["fear"] = maxf(t["fear"] - 0.1, 0.0)
			"rain":
				t["love"] = minf(t["love"] + (0.08 if t["food"] < 0.5 else 0.03), 1.0)
				t["food"] = minf(t["food"] + 0.1, 1.0)
			"writhe":
				t["fear"] = minf(t["fear"] + 0.12 * _main.ages.mult("dread"), 1.0)
				t["love"] = maxf(t["love"] - 0.03, 0.0)
		if kind != "fruit":
			_tell_lord(id, kind)
		out.append(t["s"]["name"])
	return out


## Lightning at `at` frightens the town it falls in.
func lightning(at: Vector3) -> void:
	var id := _town_at(at.x, at.z)
	if towns.has(id):
		towns[id]["fear"] = minf(towns[id]["fear"] + 0.2, 1.0)
		_tell_lord(id, "lightning")


# --- Reading it -----------------------------------------------------------------------------------

## How town `id` feels, as its record, or an empty dictionary if the tree doesn't know it.
## Thornwick counts once the tree has found it: its people are simulated one by one, so its record
## is their average, made fresh each time (changing it does nothing).
func place(id: String) -> Dictionary:
	if id != Roads.THORNWICK:
		return towns.get(id, {})
	var village: Village = _main.village
	if village == null or not village.discovered:
		return {}
	var c := WorldLayout.VILLAGE_CENTER
	var s := {"id": id, "name": WorldLayout.VILLAGE_NAME, "tier": Settlements.HAMLET, "pos": Vector2(c.x, c.z),
		"people": village.villagers.size(), "radius": WorldLayout.VILLAGE_RADIUS, "seed": 0, "capital": false}
	return {"s": s, "love": village.average_love(), "fear": village.average_fear(), "faith": 0.5,
		"food": clampf(village.days_of_food() / 10.0, 0.0, 1.0), "rule": "", "fields": 0.0}


## Ids of every place the tree knows: the towns its roots reached, and Thornwick once found.
func places() -> Array:
	var out: Array = towns.keys()
	if not place(Roads.THORNWICK).is_empty():
		out.push_front(Roads.THORNWICK)
	return out


## The root cells in place `id`'s land.
func cells_in(id: String) -> Array:
	if id != Roads.THORNWICK:
		return towns[id]["cells"].keys()
	var out := []
	var c := WorldLayout.VILLAGE_CENTER
	var r := int((WorldLayout.VILLAGE_RADIUS + 30.0) / Soil.CELL_SIZE)
	for x in range(-r, r + 1):
		for z in range(-r, r + 1):
			var i: int = _main.soil.index_at(c + Vector3(x, 0, z) * Soil.CELL_SIZE)
			if _main.roots.cell_lengths.has(i):
				out.append(i)
	return out


## The record of the town called `name`, or an empty dictionary if the roots never reached it.
func by_name(name: String) -> Dictionary:
	for id in towns:
		if towns[id]["s"]["name"] == name:
			return towns[id]
	return {}


## A few words on how a town feels about the tree, e.g. "fond of you, drifting from the church".
static func mood_words(t: Dictionary) -> String:
	var love: float = t["love"]
	var fear: float = t["fear"]
	var feel := "curious about you"
	var rule: String = t.get("rule", "")
	if rule == "sworn":
		feel = "sworn to you"
	elif rule == "taken":
		feel = "held by fear of you" if fear >= 0.5 else "held by you, and less afraid each day"
	elif float(t.get("sway", 0.0)) > 0.05:
		feel = "coming round to you"
	elif float(t.get("grip", 0.0)) > 0.05:
		feel = "close to giving in to you"
	elif fear >= 0.7:
		feel = "terrified of you"
	elif fear >= 0.45:
		feel = "afraid of you"
	elif love >= 0.75:
		feel = "devoted to you"
	elif love >= OFFER_LOVE:
		feel = "fond of you"
	elif love < 0.15:
		feel = "resentful"
	elif fear >= 0.25:
		feel = "wary of you"
	var faith: float = t["faith"]
	var church := "churchgoing"
	if faith >= 0.75:
		church = "devout"
	elif faith < 0.25:
		church = "turned from the church"
	elif faith < 0.45:
		church = "drifting from the church"
	var food := "" if t["food"] >= 0.35 else ", going hungry"
	return "%s, %s%s" % [feel, church, food]


## Which way a town's talk about the tree leans: fond, afraid, hungry or "" (no strong feeling).
static func talk_mood(t: Dictionary) -> String:
	if t.get("rule", "") != "":
		return t["rule"]
	if t["food"] < 0.35 and float(t.get("fields", 0.0)) > 0.0:
		return "hungry"
	if t["fear"] >= 0.45:
		return "afraid"
	if t["love"] >= OFFER_LOVE:
		return "fond"
	return "met"


# --- Saving ----------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var out := {}
	for id in towns:
		var t: Dictionary = towns[id]
		var p: Vector2 = t["s"]["pos"]
		out[id] = {"pos": [p.x, p.y], "love": t["love"], "fear": t["fear"], "faith": t["faith"], "food": t["food"],
			"offerings": t["offerings"], "met": t["met"], "rule": t["rule"], "sway": t["sway"], "grip": t["grip"],
			"faith_base": t["faith_base"], "since": t["since"], "levy_at": t["levy_at"]}
	return out


func from_dict(d: Dictionary) -> void:
	towns.clear()
	preached.clear()
	_rescan = true  # Root cells are matched to towns again on the next update.
	_day = int(_main.sim_time / _main.DAY_LENGTH)
	for id in d:
		var e: Dictionary = d[id]
		var s := _find(id, float(e["pos"][0]), float(e["pos"][1]))
		if s.is_empty():
			continue
		var t := _new_record(s)
		for k in ["love", "fear", "faith", "food", "met", "sway", "grip", "faith_base", "since", "levy_at"]:
			t[k] = float(e.get(k, t[k]))
		t["offerings"] = int(e.get("offerings", 0))
		t["rule"] = String(e.get("rule", ""))
		if t["rule"] == "sworn":
			preached[id] = true  # Not told again after loading.
		towns[id] = t
