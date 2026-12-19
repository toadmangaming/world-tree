class_name Skills
extends RefCounted
## The tree's skill tree. Points come from growing taller (1 per meter) and from offerings
## (1 per 4). Three branches: Roots, Canopy and Spirit. Some skills unlock new powers.

signal changed

const BRANCHES := ["Roots", "Canopy", "Spirit"]
const DEFS := {
	"deep_roots": {"branch": "Roots", "name": "Deep Roots", "max": 3, "cost": 1, "needs": "",
		"desc": "Roots draw 25% more water and nutrients per level."},
	"long_roots": {"branch": "Roots", "name": "Long Roots", "max": 3, "cost": 1, "needs": "",
		"desc": "Roots reach 25% farther from the trunk per level."},
	"listening_roots": {"branch": "Roots", "name": "Listening Roots", "max": 3, "cost": 1, "needs": "",
		"desc": "See and hear 3 m farther around every root per level."},
	"root_runners": {"branch": "Roots", "name": "Root Runners", "max": 3, "cost": 1, "needs": "deep_roots",
		"desc": "Roots cost 20% less energy and grow 3 m farther per drag, per level."},
	"offshoot": {"branch": "Roots", "name": "Offshoot", "max": 1, "cost": 2, "needs": "long_roots",
		"desc": "NEW POWER. In root view, press O to sprout a new trunk at the root nearest the mouse. Offshoots see around them and grow roots of their own."},
	"broad_leaves": {"branch": "Canopy", "name": "Broad Leaves", "max": 3, "cost": 1, "needs": "",
		"desc": "15% more energy from sunlight per level."},
	"sweet_fruit": {"branch": "Canopy", "name": "Sweet Fruit", "max": 2, "cost": 1, "needs": "",
		"desc": "Fruit (1) feeds 50% more and wins more love per level."},
	"call_rain": {"branch": "Canopy", "name": "Call the Rain", "max": 1, "cost": 2, "needs": "broad_leaves",
		"desc": "NEW POWER. Press 4 to draw a rain shower out of a clear sky."},
	"bloom": {"branch": "Canopy", "name": "Bloom", "max": 1, "cost": 2, "needs": "sweet_fruit",
		"desc": "NEW POWER. Press 6 to burst into blossom. Everyone who can see you feels awe: more love, less fear."},
	"soothing_sap": {"branch": "Spirit", "name": "Soothing Sap", "max": 2, "cost": 1, "needs": "",
		"desc": "Healing (2) costs 30% less per level. Level 2 also heals everyone near the person."},
	"ironbark": {"branch": "Spirit", "name": "Ironbark", "max": 2, "cost": 1, "needs": "",
		"desc": "Axes take 40% less energy from you per level."},
	"strangling_roots": {"branch": "Spirit", "name": "Strangling Roots", "max": 2, "cost": 1, "needs": "ironbark",
		"desc": "Writhing (3) reaches twice as far per level and drives choppers off for good."},
	"whisper": {"branch": "Spirit", "name": "Whisper", "max": 1, "cost": 2, "needs": "soothing_sap",
		"desc": "NEW POWER. Select a person and press 5 to whisper to them through the roots. They will come to you."},
}

var levels := {}
var points := 0
var _height_awarded := 0  ## Whole meters of height already turned into points.
var _offerings_awarded := 0


func level(id: String) -> int:
	return int(levels.get(id, 0))


func has(id: String) -> bool:
	return level(id) > 0


## Why a skill can't be bought right now, or "" if it can.
func blocker(id: String) -> String:
	var d: Dictionary = DEFS[id]
	if level(id) >= int(d["max"]):
		return "Fully grown"
	var needs: String = d["needs"]
	if needs != "" and not has(needs):
		return "Needs %s first" % DEFS[needs]["name"]
	if points < int(d["cost"]):
		return "Needs %d point%s" % [d["cost"], "" if int(d["cost"]) == 1 else "s"]
	return ""


func buy(id: String) -> bool:
	if blocker(id) != "":
		return false
	points -= int(DEFS[id]["cost"])
	levels[id] = level(id) + 1
	changed.emit()
	return true


## Hands out points for new height and offerings. Returns how many were just earned.
func award(height: float, offerings: int) -> int:
	var gained := 0
	while _height_awarded + 1 <= int(floor(height)):
		_height_awarded += 1
		gained += 1
	while _offerings_awarded + 4 <= offerings:
		_offerings_awarded += 4
		gained += 1
	points += gained
	if gained > 0:
		changed.emit()
	return gained


func to_dict() -> Dictionary:
	return {"levels": levels, "points": points, "height_awarded": _height_awarded,
		"offerings_awarded": _offerings_awarded}


func from_dict(d: Dictionary) -> void:
	levels = {}
	var l: Dictionary = d.get("levels", {})
	for k in l:
		if DEFS.has(k):
			levels[k] = int(l[k])
	points = int(d.get("points", 0))
	_height_awarded = int(d.get("height_awarded", 0))
	_offerings_awarded = int(d.get("offerings_awarded", 0))
	changed.emit()
