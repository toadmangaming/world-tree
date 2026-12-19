class_name Skills
extends RefCounted
## The tree's skill tree. Points come from growing taller (1 per meter) and from offerings
## (1 per 4). Core branches: Roots, Canopy and Spirit. At Sapling (4 m) the tree may choose one
## evolution, which opens that evolution's own skills. The choice is permanent for the playthrough.
## "at" is each node's place on the skill map, in a 1600 x 900 design space.

signal changed

const EVOLVE_STAGE := 2  ## Sapling.
const BRANCHES := ["Roots", "Canopy", "Spirit", "Evolution"]
const EVOLUTIONS := ["evo_death", "evo_storm", "evo_sun", "evo_spore"]
const DEFS := {
	# --- Roots ---------------------------------------------------------------------------------
	"deep_roots": {"branch": "Roots", "name": "Deep Roots", "max": 3, "cost": 1, "needs": "", "at": Vector2(660, 700),
		"desc": "Roots draw 25% more water and nutrients per level."},
	"root_runners": {"branch": "Roots", "name": "Root Runners", "max": 3, "cost": 1, "needs": "deep_roots", "at": Vector2(520, 770),
		"desc": "Roots cost 20% less energy and grow 3 m farther per drag, per level."},
	"taproot": {"branch": "Roots", "name": "Taproot", "max": 2, "cost": 1, "needs": "deep_roots", "at": Vector2(650, 835),
		"desc": "Store 30% more water per level."},
	"listening_roots": {"branch": "Roots", "name": "Listening Roots", "max": 3, "cost": 1, "needs": "", "at": Vector2(800, 790),
		"desc": "See and hear 3 m farther around every root per level."},
	"long_roots": {"branch": "Roots", "name": "Long Roots", "max": 3, "cost": 1, "needs": "", "at": Vector2(940, 700),
		"desc": "Roots reach 25% farther from the trunk per level."},
	"offshoot": {"branch": "Roots", "name": "Offshoot", "max": 1, "cost": 2, "needs": "long_roots", "at": Vector2(1080, 770),
		"desc": "NEW POWER. In root view, press O to sprout a new trunk at the root under the mouse. Offshoots see around them and grow roots of their own."},
	"root_web": {"branch": "Roots", "name": "Root Web", "max": 2, "cost": 1, "needs": "offshoot", "at": Vector2(950, 845),
		"desc": "Offshoots reach 30% farther and cost 20% less per level."},
	# --- Canopy --------------------------------------------------------------------------------
	"broad_leaves": {"branch": "Canopy", "name": "Broad Leaves", "max": 3, "cost": 1, "needs": "", "at": Vector2(620, 545),
		"desc": "15% more energy from sunlight per level."},
	"call_rain": {"branch": "Canopy", "name": "Call the Rain", "max": 1, "cost": 2, "needs": "broad_leaves", "at": Vector2(470, 515),
		"desc": "NEW POWER. Press 4 to draw a rain shower out of a clear sky."},
	"dew_catcher": {"branch": "Canopy", "name": "Dew Catcher", "max": 2, "cost": 1, "needs": "call_rain", "at": Vector2(315, 475),
		"desc": "Your leaves drink the rain directly while it falls, per level."},
	"tall_crown": {"branch": "Canopy", "name": "Tall Crown", "max": 3, "cost": 1, "needs": "broad_leaves", "at": Vector2(470, 640),
		"desc": "Growing taller costs 8% less per level."},
	"evergreen": {"branch": "Canopy", "name": "Evergreen", "max": 2, "cost": 1, "needs": "tall_crown", "at": Vector2(315, 615),
		"desc": "Keep making energy at night and in rain: 15% of full light per level."},
	"sweet_fruit": {"branch": "Canopy", "name": "Sweet Fruit", "max": 2, "cost": 1, "needs": "", "at": Vector2(620, 420),
		"desc": "Fruit (1) feeds 50% more and wins more love per level."},
	"heavy_boughs": {"branch": "Canopy", "name": "Heavy Boughs", "max": 2, "cost": 1, "needs": "sweet_fruit", "at": Vector2(470, 390),
		"desc": "Bearing fruit costs 30% less per level."},
	"bloom": {"branch": "Canopy", "name": "Bloom", "max": 1, "cost": 2, "needs": "heavy_boughs", "at": Vector2(315, 345),
		"desc": "NEW POWER. Press 6 to burst into blossom. Everyone who can see you feels awe: more love, less fear."},
	# --- Spirit --------------------------------------------------------------------------------
	"soothing_sap": {"branch": "Spirit", "name": "Soothing Sap", "max": 2, "cost": 1, "needs": "", "at": Vector2(980, 545),
		"desc": "Healing (2) costs 30% less per level. Level 2 also heals everyone near the person."},
	"whisper": {"branch": "Spirit", "name": "Whisper", "max": 1, "cost": 2, "needs": "soothing_sap", "at": Vector2(1130, 515),
		"desc": "NEW POWER. Select a person and press 5 to whisper to them through the roots. They will come to you."},
	"kindly_shade": {"branch": "Spirit", "name": "Kindly Shade", "max": 2, "cost": 1, "needs": "whisper", "at": Vector2(1285, 475),
		"desc": "People who stand near you slowly come to love you, per level."},
	"watchers_eye": {"branch": "Spirit", "name": "Watcher's Eye", "max": 3, "cost": 1, "needs": "soothing_sap", "at": Vector2(1130, 640),
		"desc": "Your trunk sees 25% farther per level."},
	"patience": {"branch": "Spirit", "name": "Patience", "max": 2, "cost": 1, "needs": "watchers_eye", "at": Vector2(1285, 615),
		"desc": "Powers recover 25% faster per level."},
	"ironbark": {"branch": "Spirit", "name": "Ironbark", "max": 2, "cost": 1, "needs": "", "at": Vector2(980, 420),
		"desc": "Axes do 40% less harm to you per level."},
	"strangling_roots": {"branch": "Spirit", "name": "Strangling Roots", "max": 2, "cost": 1, "needs": "ironbark", "at": Vector2(1130, 390),
		"desc": "Writhing (3) reaches twice as far per level and drives choppers off for good."},
	"dread_presence": {"branch": "Spirit", "name": "Dread Presence", "max": 2, "cost": 1, "needs": "strangling_roots", "at": Vector2(1285, 345),
		"desc": "People who stand near you slowly come to fear you, per level."},
	# --- Evolutions (choose one) ---------------------------------------------------------------
	"evo_death": {"branch": "Evolution", "name": "Death Tree", "max": 1, "cost": 2, "needs": "", "at": Vector2(380, 230),
		"desc": "EVOLVE. Your roots rot the land around them: grass and trees wither, crops fail, and the rot feeds you 50% more nutrients and extra energy. People near the rot grow afraid. Black bark, ashen leaves."},
	"grave_call": {"branch": "Evolution", "name": "Raise the Dead", "max": 1, "cost": 2, "needs": "evo_death", "at": Vector2(295, 140),
		"desc": "NEW POWER. Press 7 to raise the dead from the rotting ground (from the churchyard if your roots reach it). They serve you: wandering your roots and dragging nutrients back to your trunk. Up to 3."},
	"rot_bloom": {"branch": "Evolution", "name": "Rot Bloom", "max": 1, "cost": 2, "needs": "evo_death", "at": Vector2(380, 70),
		"desc": "The rot spreads twice as wide, and decay feeds you energy as well as nutrients."},
	"legion": {"branch": "Evolution", "name": "Legion", "max": 1, "cost": 3, "needs": "grave_call", "at": Vector2(465, 140),
		"desc": "Raise up to 8 dead. They hunt down anyone who brings an axe to you."},
	"evo_storm": {"branch": "Evolution", "name": "Storm Oak", "max": 1, "cost": 2, "needs": "", "at": Vector2(650, 230),
		"desc": "EVOLVE. Storms gather around you: rain comes much more often and lasts longer, and your roots drink 30% more. In the rain, lightning strikes on its own, often on you: every strike on your trunk or roots heals your wounds and feeds you energy, nutrients and water."},
	"lightning": {"branch": "Evolution", "name": "Lightning", "max": 1, "cost": 2, "needs": "evo_storm", "at": Vector2(565, 140),
		"desc": "NEW POWER. Press 7 to strike lightning where the mouse points. It terrifies anyone nearby and the ash enriches the soil."},
	"thunderhead": {"branch": "Evolution", "name": "Thunderhead", "max": 1, "cost": 2, "needs": "evo_storm", "at": Vector2(650, 70),
		"desc": "Rain comes even more often, lightning falls more often in it, and Call the Rain costs half."},
	"static_roots": {"branch": "Evolution", "name": "Static Roots", "max": 1, "cost": 2, "needs": "lightning", "at": Vector2(735, 140),
		"desc": "Your roots drink twice as fast while it rains, and lightning recharges twice as quickly."},
	"evo_sun": {"branch": "Evolution", "name": "Sun Tree", "max": 1, "cost": 2, "needs": "", "at": Vector2(950, 230),
		"desc": "EVOLVE. Your leaves turn gold and glow. 25% more energy from sunlight, and you still drink a little light at night (15%). People who see you slowly come to love you."},
	"sanctuary": {"branch": "Evolution", "name": "Sanctuary", "max": 1, "cost": 2, "needs": "evo_sun", "at": Vector2(865, 140),
		"desc": "NEW POWER. Press 7 to shine: everyone you can see is healed, comforted and blessed, and your own wounds close."},
	"dawnlight": {"branch": "Evolution", "name": "Dawnlight", "max": 1, "cost": 2, "needs": "evo_sun", "at": Vector2(950, 70),
		"desc": "Your glow feeds you more at night: never less than 30% light."},
	"pilgrims": {"branch": "Evolution", "name": "Pilgrims", "max": 1, "cost": 2, "needs": "sanctuary", "at": Vector2(1035, 140),
		"desc": "Offerings are worth twice as much and people bring them far more often."},
	"evo_spore": {"branch": "Evolution", "name": "Spore Mother", "max": 1, "cost": 2, "needs": "", "at": Vector2(1220, 230),
		"desc": "EVOLVE. Fungus spreads out from every root and keeps creeping wider (up to 14 m). It eats everything it covers: grass and crops wither violet, and the nutrients flow to you. Roots cost 30% less and sense 2 m farther."},
	"spore_cloud": {"branch": "Evolution", "name": "Spore Cloud", "max": 1, "cost": 2, "needs": "evo_spore", "at": Vector2(1135, 140),
		"desc": "NEW POWER. Press 7 to burst a cloud of spores where the mouse points. Everyone inside falls into a dreamy devotion and walks to you with gifts."},
	"mycelium": {"branch": "Evolution", "name": "Mycelium", "max": 1, "cost": 2, "needs": "evo_spore", "at": Vector2(1220, 70),
		"desc": "The fungus spreads up to 20 m from your roots. Sense 4 m farther around every root, and offshoots cost half."},
	"fruiting_bodies": {"branch": "Evolution", "name": "Fruiting Bodies", "max": 1, "cost": 2, "needs": "spore_cloud", "at": Vector2(1305, 140),
		"desc": "Mushrooms sprout along your roots. They feed you nutrients, and the village gathers them for food."},
}

var levels := {}
var points := 0
var stage := 0  ## The tree's stage, kept here so evolutions can check it.
var _height_awarded := 0  ## Whole meters of height already turned into points.
var _offerings_awarded := 0


func level(id: String) -> int:
	return int(levels.get(id, 0))


func has(id: String) -> bool:
	return level(id) > 0


## The chosen evolution ("evo_death", ...) or "".
func evolution() -> String:
	for e in EVOLUTIONS:
		if has(e):
			return e
	return ""


## Why a skill can't be bought right now, or "" if it can.
func blocker(id: String) -> String:
	var d: Dictionary = DEFS[id]
	if level(id) >= int(d["max"]):
		return "Fully grown"
	if id in EVOLUTIONS:
		var chosen := evolution()
		if chosen != "":
			return "You became a %s. Only one evolution per life." % DEFS[chosen]["name"]
		if stage < EVOLVE_STAGE:
			return "Grow into a Sapling (4 m) to evolve"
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
