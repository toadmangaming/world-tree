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

signal message(text: String)

const CHECK_EVERY := 2.0  ## Game seconds between updates.
const NOTICE := 300.0  ## Meters past a town's edge where its folk find roots in their fields.
const AREA := 128.0  ## Grid used to remember which town a root cell belongs to.
const FIELD_ROOTS := 8.0  ## Meters of root per meter of town radius that drink its fields dry.
const LOVE_REST := 0.25  ## Where feelings settle with nothing happening.
const FEAR_REST := 0.05
const FOOD_REST := 0.7
const OFFER_LOVE := 0.6  ## Fond enough to leave offerings.
const OFFER_WATER := 6.0  ## Per offering, times the town's size factor (1 + log10 people).
const OFFER_NUTRIENTS := 4.0
const OFFER_ENERGY := 5.0
const CALL_FEAR := 0.55  ## Afraid enough, with faith above CALL_FAITH, to back the church's crusades.
const CALL_FAITH := 0.5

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
		var food_goal := FOOD_REST - 0.45 * thirst + (0.2 if raining else 0.0)
		t["food"] = move_toward(t["food"], clampf(food_goal, 0.0, 1.0), per_day * 0.25)
		t["love"] = move_toward(t["love"], LOVE_REST, per_day * 0.03)
		t["fear"] = move_toward(t["fear"], FEAR_REST, per_day * 0.06)
		if t["food"] < 0.35 and thirst > 0.2:
			t["love"] = maxf(t["love"] - per_day * 0.1, 0.0)  # They blame the roots in their fields.
		if meters > 0.0:
			if sk.has("evo_sun"):
				t["love"] = minf(t["love"] + per_day * 0.05, 1.0)  # The golden glow reaches them.
			if sk.has("evo_death") or sk.has("dread_presence"):
				t["fear"] = minf(t["fear"] + per_day * 0.05, 1.0)
		# Fear sends people to church; love for the tree draws them away from it.
		var faith_goal: float = t["faith_base"] + 0.3 * t["fear"] - 0.5 * maxf(t["love"] - 0.4, 0.0)
		t["faith"] = move_toward(t["faith"], clampf(faith_goal, 0.0, 1.0), per_day * 0.08)
	var day := int(_main.sim_time / day_len)
	if day != _day:
		_day = day
		_new_day()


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
		if t["love"] >= OFFER_LOVE and t["food"] >= 0.3:
			var size := 1.0 + log(maxf(float(t["s"]["people"]), 1.0)) / log(10.0)
			var k: float = size * t["love"] * mult
			got += Vector3(OFFER_WATER, OFFER_NUTRIENTS, OFFER_ENERGY) * k
			t["offerings"] += 1
			givers.append(t["s"]["name"])
		if t["fear"] >= CALL_FEAR and t["faith"] >= CALL_FAITH:
			backers.append(t["s"]["name"])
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
			message.emit("Folk in %s have found your roots in their fields." % s["name"])
		var t: Dictionary = towns[id]
		t["cells"][c] = Vector2(p.x, p.z).distance_to(t["s"]["pos"]) < float(t["s"]["radius"])  # In its fields?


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
		"roots": 0.0, "fields": 0.0, "offerings": 0, "met": _main.sim_time, "cells": {}}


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
	var sweet: float = 1.0 + 0.5 * _main.tree.skills.level("sweet_fruit")
	for id in towns:
		var t: Dictionary = towns[id]
		if t["cells"].is_empty():
			continue
		match kind:
			"fruit":
				t["food"] = minf(t["food"] + 0.15 * sweet, 1.0)
				t["love"] = minf(t["love"] + (0.1 if t["food"] < 0.5 else 0.05) * sweet, 1.0)
			"bloom":
				t["love"] = minf(t["love"] + 0.08, 1.0)
				t["fear"] = maxf(t["fear"] - 0.1, 0.0)
			"rain":
				t["love"] = minf(t["love"] + (0.08 if t["food"] < 0.5 else 0.03), 1.0)
				t["food"] = minf(t["food"] + 0.1, 1.0)
			"writhe":
				t["fear"] = minf(t["fear"] + 0.12, 1.0)
				t["love"] = maxf(t["love"] - 0.03, 0.0)
		out.append(t["s"]["name"])
	return out


## Lightning at `at` frightens the town it falls in.
func lightning(at: Vector3) -> void:
	var id := _town_at(at.x, at.z)
	if towns.has(id):
		towns[id]["fear"] = minf(towns[id]["fear"] + 0.2, 1.0)


# --- Reading it -----------------------------------------------------------------------------------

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
	if fear >= 0.7:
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
			"offerings": t["offerings"], "met": t["met"]}
	return out


func from_dict(d: Dictionary) -> void:
	towns.clear()
	_rescan = true  # Root cells are matched to towns again on the next update.
	_day = int(_main.sim_time / _main.DAY_LENGTH)
	for id in d:
		var e: Dictionary = d[id]
		var s := _find(id, float(e["pos"][0]), float(e["pos"][1]))
		if s.is_empty():
			continue
		var t := _new_record(s)
		for k in ["love", "fear", "faith", "food", "met"]:
			t[k] = float(e.get(k, t[k]))
		t["offerings"] = int(e.get("offerings", 0))
		towns[id] = t
