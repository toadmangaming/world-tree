class_name Districts
extends RefCounted
## The quarters of a generated town or city and the households living in them.
##
## A town is split into named districts: the market place, the cathedral close (capital only),
## wards between the main roads (wealthy ones near the market, trades further out, one round the
## castle) and the suburbs strung along each road outside the walls. Villages and hamlets are one
## district. Each district keeps totals (people, food, mood toward the tree, faith, trade) worked
## out from the town's record in TownLife plus what kind of district it is, so a far district
## costs nothing.
##
## Every house has a household, and nobody is stored: a household's members come from the town's
## seed and the house's index, so the same people live there every time the town is built. A
## walker on a street lives in a house near a spot on that street picked by their seed, so
## clicking the same walker always finds the same person.

enum { MARKET, CLOSE, WEALTHY, CRAFT, CASTLE, SUBURB, VILLAGE }

const KIND_NAMES := ["market", "close", "wealthy", "craft", "castle", "suburb", "village"]
const GRID := 32.0  ## Cells for finding the house nearest a point.
const CITY_INNER := 4  ## Wedges in a city's inner ring, and out to its walls.
const CITY_OUTER := 10
const HOME_REACH := 45.0  ## A walker's home is the nearest house this close to their spot on the street.

## Trade names, with the craft most of their people follow.
const CRAFTS := [["Tanners' Row", "tanner"], ["Weavers' Lane", "weaver"], ["Coopers' End", "cooper"],
	["Smiths' Ward", "smith"], ["Dyers' Walk", "dyer"], ["Chandlers' Row", "chandler"],
	["Masons' Yard", "mason"], ["Potters' Row", "potter"], ["Bakers' Row", "baker"],
	["Fullers' Lane", "fuller"], ["Cordwainers' Street", "cordwainer"], ["Saddlers' Row", "saddler"]]
const WEALTHY_NAMES := ["Goldhill", "Silver Street", "Merchants' Rise", "Lantern Hill", "Guildhall Ward",
	"Vintry", "Mercers' Row", "Crown Street"]
const SUBURB_NAMES := ["Moorfields", "Spital End", "Mill End", "Ditchside", "Rag Fair", "Mud End",
	"Tenter Fields", "Hog Lane", "Gallows Hill", "Ropewalk", "Brickfields", "Bridge End"]

const JOBS := {
	MARKET: ["baker", "butcher", "cheesemonger", "spicer", "fishwife", "alewife", "pieman", "stallholder"],
	CLOSE: ["canon", "verger", "chorister", "scribe", "almoner"],
	WEALTHY: ["merchant", "goldsmith", "notary", "physician", "clothier", "vintner", "mercer", "moneylender"],
	CRAFT: ["carpenter", "chandler", "cooper", "weaver", "mason", "brewer", "tailor", "watchman"],
	CASTLE: ["man-at-arms", "armourer", "groom", "fletcher", "cook", "farrier"],
	SUBURB: ["carter", "labourer", "drover", "brickmaker", "washerwoman", "ropemaker", "swineherd", "ragpicker"],
	VILLAGE: ["ploughman", "shepherd", "miller", "thatcher", "beekeeper", "dairymaid", "hedger", "swineherd"],
}

## What each job is about in working hours, for the panel.
const AT_WORK := {
	"tanner": "carrying hides down to the pits", "weaver": "taking a bolt of cloth to the fuller",
	"cooper": "rolling a new barrel to the brewhouse", "smith": "fetching charcoal for the forge",
	"dyer": "hauling a vat of woad", "chandler": "selling candles door to door", "mason": "on the way to a wall that needs mending",
	"potter": "carrying a crate of pots", "baker": "taking bread round the streets", "fuller": "treading cloth by the stream",
	"cordwainer": "delivering a pair of boots", "saddler": "taking a saddle to the stables",
	"butcher": "dragging a side of pork", "cheesemonger": "minding a cheese stall", "spicer": "weighing out pepper",
	"fishwife": "crying fresh herring", "alewife": "rolling a cask to the alehouse", "pieman": "selling pies from a tray",
	"stallholder": "setting out a stall", "canon": "walking to the cathedral for the hours", "verger": "running an errand for the dean",
	"chorister": "late for choir practice", "scribe": "carrying a bundle of letters", "almoner": "handing out the cathedral's bread",
	"merchant": "on the way to the counting house", "goldsmith": "taking a ring to a customer", "notary": "carrying a deed to be sealed",
	"physician": "visiting a patient", "clothier": "checking on the weavers", "vintner": "tasting a new cask",
	"mercer": "showing silks to a buyer", "moneylender": "calling in a debt", "carpenter": "carrying planks",
	"brewer": "buying barley", "tailor": "fitting a coat", "watchman": "walking the watch",
	"man-at-arms": "walking a patrol", "armourer": "taking mail to be scoured", "groom": "leading a horse",
	"fletcher": "buying goose feathers", "cook": "buying for the castle kitchen", "farrier": "going to shoe a horse",
	"carter": "looking for a load to carry", "labourer": "looking for a day's work", "drover": "driving pigs to market",
	"brickmaker": "carrying clay from the pits", "washerwoman": "carrying a basket of washing", "ropemaker": "walking a rope out",
	"swineherd": "chasing a pig that got loose", "ragpicker": "picking through the gutters", "ploughman": "going out to the fields",
	"shepherd": "going up to the flock", "miller": "carrying a sack of flour", "thatcher": "carrying a bundle of reed",
	"beekeeper": "checking the hives", "dairymaid": "carrying the milk pails", "hedger": "off to lay a hedge",
	"innkeeper": "buying ale", "servant": "running an errand for the house", "apprentice": "running an errand for the master",
	"castellan": "inspecting the walls", "lord": "riding out to look at the fields", "priest": "visiting the sick",
	"archbishop": "being carried to the cathedral", "steward": "checking the accounts", "child": "running about",
	"elder": "sitting in the sun", "clerk": "carrying the parish book",
}

## Building kinds people live in, and how many each houses compared with a town house.
const HOMES := {TownKit.COTTAGE: 0.8, TownKit.LONGHOUSE: 1.2, TownKit.TOWNHOUSE: 1.0, TownKit.MERCHANT: 1.6,
	TownKit.ALEHOUSE: 1.2, TownKit.SMITHY: 1.0, TownKit.MANOR: 2.5, TownKit.CLOISTER: 4.0, TownKit.PALACE: 3.0,
	TownKit.CASTLE: 5.0, TownKit.CHURCH: 0.4}
const HOME_WORDS := {TownKit.COTTAGE: "a cottage", TownKit.LONGHOUSE: "a longhouse", TownKit.TOWNHOUSE: "a town house",
	TownKit.MERCHANT: "a merchant's house", TownKit.ALEHOUSE: "the alehouse", TownKit.SMITHY: "the smithy",
	TownKit.MANOR: "the manor", TownKit.CLOISTER: "the cloister", TownKit.PALACE: "the archbishop's palace",
	TownKit.CASTLE: "the castle", TownKit.CHURCH: "the priest's house"}

## Per kind: food, faith, fear added to the town's; trade level; how strongly it feels the tree.
const LEAN := {
	MARKET: [0.05, 0.0, 0.0, 0.85, 1.0], CLOSE: [0.15, 0.35, 0.15, 0.2, 0.8],
	WEALTHY: [0.2, 0.05, 0.0, 0.65, 0.8], CRAFT: [0.0, 0.0, 0.0, 0.55, 1.0],
	CASTLE: [0.1, 0.0, 0.05, 0.35, 0.9], SUBURB: [-0.15, -0.1, 0.0, 0.4, 1.3], VILLAGE: [0.0, 0.0, 0.0, 0.3, 1.0],
}

static var _cache := {}  ## Settlement id -> Districts (a handful, most recently used).
static var _cache_order: Array = []

var town_id := ""
var town_name := ""
var tier := 0
var list: Array = []  ## {name, kind, craft, where, people, houses (PackedInt32Array), food, faith, trade}
var home_of := PackedInt32Array()  ## Per building: its district, or -1 if nobody lives there.
var size_of := PackedByteArray()  ## Per building: how many live there.

var _plan: TownPlan
var _seed := 0
var _grid := {}  ## Vector2i -> PackedInt32Array of home buildings.
var _roads := PackedFloat32Array()  ## Main road angles out from the market, sorted.
var _inner := PackedInt32Array()  ## City only: the inner ring's wedges (districts).
var _outer := PackedInt32Array()  ## The wedges out to the walls.
var _off := 0.0  ## Where the first wedge starts (angle).
var _suburb := PackedInt32Array()  ## Per road: its suburb district.
var _close := -1
var _market_r := 0.0
var _inner_r := 0.0
var _outer_r := 0.0


## Another world's towns have the same ids.
static func forget() -> void:
	_cache.clear()
	_cache_order.clear()


## The districts of a loaded town, made once and kept while it's in use.
static func of(info: Dictionary, plan: TownPlan) -> Districts:
	var id: String = info["id"]
	var d: Districts = _cache.get(id)
	if d == null or d._plan != plan:
		d = make(info, plan)
		_cache[id] = d
	_cache_order.erase(id)
	_cache_order.append(id)
	while _cache_order.size() > 6:
		_cache.erase(_cache_order.pop_front())
	return d


static func make(info: Dictionary, plan: TownPlan) -> Districts:
	var d := Districts.new()
	d._build(info, plan)
	return d


func _build(info: Dictionary, plan: TownPlan) -> void:
	_plan = plan
	town_id = info["id"]
	town_name = info["name"]
	tier = info["tier"]
	_seed = int(info["seed"])
	var rng := RandomNumberGenerator.new()
	rng.seed = Crowds._mix(_seed + 0x5D15)
	rng.randi()
	if tier < Settlements.TOWN or plan.squares.is_empty() or plan.squares[0][2] != 1:
		_add(town_name, VILLAGE, "", "in the village", rng)
	else:
		_split(plan, rng)
	# Who lives where. Sizes are scaled so the town adds up to its people.
	var n := plan.ids.size()
	home_of.resize(n)
	size_of.resize(n)
	var weight := 0.0
	for i in n:
		var w: float = HOMES.get(TownKit.kinds[plan.ids[i]], 0.0)
		home_of[i] = -1 if w <= 0.0 else 0
		weight += w
	var scale := float(maxi(plan.people, 1)) / maxf(weight, 1.0)
	var houses: Array = []
	for di in list.size():
		houses.append([])
	var grid := {}
	for i in n:
		if home_of[i] < 0:
			continue
		var kind: int = TownKit.kinds[plan.ids[i]]
		var p := Vector2(plan.spots[i].x, plan.spots[i].z)
		var di := at(p)
		home_of[i] = di
		var h := Crowds._mix(_seed + i * 0x9E3779B1)
		size_of[i] = clampi(roundi(HOMES[kind] * scale * (0.7 + float(h & 255) / 255.0 * 0.6)), 1, 40)
		houses[di].append(i)
		list[di]["people"] += size_of[i]
		var cell := Vector2i(floori(p.x / GRID), floori(p.y / GRID))
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(i)
	# Packed arrays are values, so they're filled as plain arrays above and packed here.
	for di in list.size():
		list[di]["houses"] = PackedInt32Array(houses[di])
	for cell: Vector2i in grid:
		_grid[cell] = PackedInt32Array(grid[cell])
	_drop_empty()


## Wards nobody lives in (a hillside or river took that side of town) go to their neighbours.
func _drop_empty() -> void:
	var keep := PackedInt32Array()
	var remap := PackedInt32Array()
	remap.resize(list.size())
	for di in list.size():
		var kind: int = list[di]["kind"]
		if int(list[di]["people"]) > 0 or kind == MARKET or kind == CLOSE or kind == VILLAGE:
			remap[di] = keep.size()
			keep.append(di)
		else:
			remap[di] = -1
	if keep.size() == list.size():
		return
	for wedges: PackedInt32Array in [_inner, _outer]:
		var n := wedges.size()
		var fixed := wedges.duplicate()
		for g in n:
			for step in n:  # The next wedge round that has people.
				var other := remap[wedges[(g + step) % n]]
				if other >= 0:
					fixed[g] = other
					break
			if remap[wedges[g]] < 0 and fixed[g] == wedges[g]:
				fixed[g] = 0
		if wedges == _inner:
			_inner = fixed
		else:
			_outer = fixed
	for r in _suburb.size():
		var best := 0
		var best_d := INF
		for r2 in _suburb.size():
			var d := absf(angle_difference(_roads[r], _roads[r2]))
			if remap[_suburb[r2]] >= 0 and d < best_d:
				best_d = d
				best = remap[_suburb[r2]]
		_suburb[r] = best
	var kept: Array = []
	for di in keep:
		kept.append(list[di])
	list = kept
	for i in home_of.size():
		if home_of[i] >= 0:
			home_of[i] = remap[home_of[i]]
	if _close >= 0:
		_close = remap[_close]


## Cuts a town into wards: equal wedges round the market (two rings of them in a city, wealthy
## ones near the market and trades further out), and a suburb along each main road outside.
func _split(plan: TownPlan, rng: RandomNumberGenerator) -> void:
	var city := tier == Settlements.CITY
	var square_r: float = plan.squares[0][1]
	_market_r = square_r + 40.0
	_outer_r = plan.wall_radius + 8.0
	_inner_r = plan.wall_radius * 0.5 if city else 0.0
	# Main roads: the widest streets, starting at the market place.
	var angles: Array = []
	var main_w := 0.0
	for st in plan.streets:
		main_w = maxf(main_w, float(st[1]))
	for st in plan.streets:
		var line: PackedVector2Array = st[0]
		if float(st[1]) >= main_w - 0.01 and line[0].length() < square_r + 1.0 and line.size() >= 2:
			angles.append(fposmod(line[line.size() - 1].angle(), TAU))
	angles.sort()
	if angles.is_empty():
		angles.append(0.0)
	_roads = PackedFloat32Array(angles)
	var castle_at := Vector2.INF
	for i in plan.ids.size():
		if TownKit.kinds[plan.ids[i]] == TownKit.CASTLE:
			castle_at = Vector2(plan.spots[i].x, plan.spots[i].z)
	var crafts := CRAFTS.duplicate()
	var rich := WEALTHY_NAMES.duplicate()
	var poor := SUBURB_NAMES.duplicate()
	_shuffle(crafts, rng)
	_shuffle(rich, rng)
	_shuffle(poor, rng)
	_add("Great Market" if city else "Market Square", MARKET, "", "by the market", rng)
	if not plan.seat.is_empty():
		_close = _add("Cathedral Close", CLOSE, "", "in the cathedral close", rng)
	var inside := "inside the walls" if plan.walled else "inside the town"
	_off = rng.randf() * TAU
	if city:
		for g in CITY_INNER:
			if g % 2 == 0:
				_inner.append(_add(rich.pop_back(), WEALTHY, "", inside, rng))
			else:
				var cr: Array = crafts.pop_back()
				_inner.append(_add(cr[0], CRAFT, cr[1], inside, rng))
	var n_outer := CITY_OUTER if city else clampi(roundi(plan.wall_radius / 55.0), 3, 6)
	var castle_g := -1
	if castle_at != Vector2.INF and castle_at.length() >= _inner_r:
		castle_g = _wedge(castle_at.angle(), n_outer)
	for g in n_outer:
		if g == castle_g:
			_outer.append(_add("Castle Ward", CASTLE, "", "under the castle", rng))
		elif not city and g == 0:
			_outer.append(_add(rich.pop_back(), WEALTHY, "", inside, rng))
		else:
			var a := _off + (g + 0.5) * TAU / n_outer
			var cr2: Array = crafts.pop_back() if not crafts.is_empty() else ["%s Ward" % _compass(a).capitalize(), "carpenter"]
			_outer.append(_add(cr2[0], CRAFT, cr2[1], inside, rng))
	for r in _roads.size():
		var gate := _compass(_roads[r])
		_suburb.append(_add(poor.pop_back() if not poor.is_empty() else "%s End" % gate.capitalize(), SUBURB, "",
			"outside the walls to the %s" % gate if plan.walled else "on the %s road out of town" % gate, rng))


## Which of `n` equal wedges (from _off) an angle falls in.
func _wedge(a: float, n: int) -> int:
	return int(fposmod(a - _off, TAU) / (TAU / n)) % n


func _add(name: String, kind: int, craft: String, where: String, rng: RandomNumberGenerator) -> int:
	var lean: Array = LEAN[kind]
	list.append({"name": name, "kind": kind, "craft": craft, "where": where, "people": 0, "houses": PackedInt32Array(),
		"food": lean[0] + rng.randf_range(-0.08, 0.08), "faith": lean[1] + rng.randf_range(-0.08, 0.08),
		"fear": lean[2], "trade": lean[3] + rng.randf_range(-0.08, 0.08), "feel": lean[4]})
	return list.size() - 1


## Which district a point (local to the town centre) is in.
func at(p: Vector2) -> int:
	if _outer.is_empty():
		return 0
	if _close >= 0:
		var c: Vector2 = _plan.seat["centre"]
		var f: Vector2 = _plan.seat["front"]
		var h: Vector2 = _plan.seat["size"] * 0.5
		var u := Vector2(f.y, -f.x)
		var q := p - c
		if absf(q.dot(u)) <= h.x + 2.0 and absf(q.dot(f)) <= h.y + 2.0:
			return _close
	var r := p.length()
	if r < _market_r:
		return 0
	if r > _outer_r:
		return _suburb[_nearest_road(p.angle())]
	if r < _inner_r and not _inner.is_empty():
		return _inner[_wedge(p.angle(), _inner.size())]
	return _outer[_wedge(p.angle(), _outer.size())]


func _nearest_road(a: float) -> int:
	var best := 0
	var best_d := INF
	for i in _roads.size():
		var d := absf(angle_difference(a, _roads[i]))
		if d < best_d:
			best_d = d
			best = i
	return best


## North is -z.
static func _compass(a: float) -> String:
	var dir := Vector2.from_angle(a)
	var bearing := fposmod(atan2(dir.x, -dir.y), TAU)
	return ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][int(round(bearing / (TAU / 8.0))) % 8]


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t


## The house nearest a local point, within `reach`, or -1.
func house_near(p: Vector2, reach := HOME_REACH) -> int:
	var best := -1
	var best_d := reach * reach
	var c := Vector2i(floori(p.x / GRID), floori(p.y / GRID))
	var span := ceili(reach / GRID)
	for dx in range(-span, span + 1):
		for dz in range(-span, span + 1):
			var cell: Variant = _grid.get(c + Vector2i(dx, dz))
			if cell == null:
				continue
			for i: int in cell:
				var d := p.distance_squared_to(Vector2(_plan.spots[i].x, _plan.spots[i].z))
				if d < best_d:
					best_d = d
					best = i
	return best


## The person a street walker is: they live near a spot on street `si` picked by their seed.
func walker(si: int, seed: int) -> Dictionary:
	var h := Crowds._mix(seed + 0x40E5)
	var house := -1
	if si >= 0 and si < _plan.streets.size():
		var line: PackedVector2Array = _plan.streets[si][0]
		var cum := Crowds._running(line)
		var s := float(h & 0xFFFF) / 65535.0 * cum[cum.size() - 1]
		var spot: Vector2 = Crowds._at(line, cum, s)[0]
		house = house_near(spot)
		if house < 0:
			var d: Dictionary = list[at(spot)]
			var houses: PackedInt32Array = d["houses"]
			if not houses.is_empty():
				house = houses[(h >> 16) % houses.size()]
	if house < 0:
		for d: Dictionary in list:
			if not (d["houses"] as PackedInt32Array).is_empty():
				house = d["houses"][(h >> 16) % (d["houses"] as PackedInt32Array).size()]
				break
	if house < 0:
		return {}
	var members := household(house)
	# Mostly the grown-ups are out in the streets; children and the rest of the house now and then.
	var roll := (h >> 24) & 255
	if roll < 150 or members.size() <= 2:
		return members[roll % mini(members.size(), 2)]
	return members[roll % members.size()]


## Everyone living in building `i`, the same every time: [{name, first, job, age, role, female, house}].
## The first is the head of the household.
func household(i: int) -> Array:
	var kind: int = TownKit.kinds[_plan.ids[i]]
	var di := home_of[i]
	var d: Dictionary = list[maxi(di, 0)]
	var size := maxi(int(size_of[i]), 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = Crowds._mix(_seed + i * 0x9E3779B1 + 0x40D5E)
	rng.randi()
	var family: String = Names.FAMILIES[rng.randi() % Names.FAMILIES.size()]
	var out := []
	var head_female := rng.randf() < 0.25
	for m in size:
		var female := head_female if m == 0 else (not head_female if m == 1 else rng.randf() < 0.5)
		var names: Array = Names.FEMALE if female else Names.MALE
		var first: String = names[rng.randi() % names.size()]
		var role := "head" if m == 0 else ("spouse" if m == 1 else "child")
		var job := ""
		var age := rng.randi_range(24, 58) if m < 2 else rng.randi_range(2, 17)
		var title := "%s %s" % [first, family]
		match kind:
			TownKit.CLOISTER:
				role = "member"
				job = "canon" if rng.randf() < 0.7 else ["chorister", "scribe", "almoner"][rng.randi() % 3]
				female = false
				first = Names.MALE[rng.randi() % Names.MALE.size()]
				title = ("Brother %s" if job == "canon" else "%s of the cathedral") % first
				age = rng.randi_range(12, 18) if job == "chorister" else rng.randi_range(22, 70)
			TownKit.PALACE:
				role = "head" if m == 0 else "member"
				female = false if m == 0 else female
				job = "archbishop" if m == 0 else ["servant", "steward", "clerk", "cook"][rng.randi() % 4]
				first = Names.MALE[rng.randi() % Names.MALE.size()] if m == 0 else first
				title = "Archbishop %s" % first if m == 0 else "%s %s" % [first, family]
				age = rng.randi_range(55, 75) if m == 0 else rng.randi_range(16, 60)
			TownKit.CASTLE:
				role = "head" if m == 0 else "member"
				job = "castellan" if m == 0 else ["man-at-arms", "man-at-arms", "groom", "cook", "armourer", "servant"][rng.randi() % 6]
				age = rng.randi_range(35, 60) if m == 0 else rng.randi_range(16, 50)
			TownKit.CHURCH:
				role = "head" if m == 0 else "member"
				female = false if m == 0 else female
				job = "priest" if m == 0 else "clerk"
				first = Names.MALE[rng.randi() % Names.MALE.size()] if m == 0 else first
				title = "Father %s" % first if m == 0 else "%s %s" % [first, family]
			_:
				if m == 0:
					job = _head_job(kind, d, rng)
				elif m == 1:
					job = _pool_job(d, rng)
				elif age >= 14:
					var big: bool = kind == TownKit.MERCHANT or kind == TownKit.MANOR or d["kind"] == WEALTHY
					if big and rng.randf() < 0.6:
						role = "servant"
						job = "servant"
						title = "%s %s" % [first, Names.FAMILIES[rng.randi() % Names.FAMILIES.size()]]
						age = rng.randi_range(14, 45)
					else:
						job = "apprentice"
				else:
					job = "child"
				if m >= 2 and rng.randf() < 0.06:
					role = "elder"
					job = "elder"
					age = rng.randi_range(62, 80)
		out.append({"name": title, "first": first, "job": job, "age": age, "role": role, "female": female,
			"house": i, "family": family})
	return out


func _head_job(kind: int, d: Dictionary, rng: RandomNumberGenerator) -> String:
	match kind:
		TownKit.SMITHY:
			return "smith"
		TownKit.ALEHOUSE:
			return "innkeeper"
		TownKit.MERCHANT:
			return "merchant"
		TownKit.MANOR:
			return "lord"
	if d["craft"] != "" and rng.randf() < 0.6:
		return d["craft"]
	return _pool_job(d, rng)


func _pool_job(d: Dictionary, rng: RandomNumberGenerator) -> String:
	if d["craft"] != "" and rng.randf() < 0.35:
		return d["craft"]
	var pool: Array = JOBS[d["kind"]]
	return pool[rng.randi() % pool.size()]


## Who else lives with person `p`, in a few words: "with her husband and 3 children".
func home_line(p: Dictionary) -> String:
	var i: int = p["house"]
	var kind: int = TownKit.kinds[_plan.ids[i]]
	var d: Dictionary = list[maxi(home_of[i], 0)]
	var place: String = HOME_WORDS.get(kind, "a house")
	var where := "in %s" % d["name"] if d["kind"] != VILLAGE else "in %s" % town_name
	var members := household(i)
	if kind == TownKit.CLOISTER:
		return "Lives in the cloister with %d other brothers." % (members.size() - 1)
	if kind == TownKit.CASTLE or kind == TownKit.PALACE:
		return "Lives in %s, one of a household of %d." % [place, members.size()]
	var others := PackedStringArray()
	var kids := 0
	var servants := 0
	var spouse := {}
	for m: Dictionary in members:
		if m["name"] == p["name"] and m["age"] == p["age"]:
			continue
		match m["role"]:
			"spouse":
				spouse = m
			"child":
				kids += 1
			"servant":
				servants += 1
			"head":
				if p["role"] == "spouse":
					spouse = m
	if p["role"] == "head" or p["role"] == "spouse":
		if not spouse.is_empty():
			others.append("her husband" if not spouse["female"] else "his wife")
		if kids > 0:
			others.append("%d %s" % [kids, "child" if kids == 1 else "children"] if others.is_empty() else ("their child" if kids == 1 else "their %d children" % kids))
	elif p["role"] == "child" or p["role"] == "elder":
		others.append("the rest of the %s family" % p["family"] if members.size() > 1 else "an old aunt")
	elif p["role"] == "servant":
		return "Lives in, as a servant to the %s family, %s." % [members[0]["family"], where]
	if servants > 0 and p["role"] != "servant":
		others.append("%d %s" % [servants, "servant" if servants == 1 else "servants"])
	if others.is_empty():
		return "Lives alone in %s %s." % [place, where]
	var with := others[0] if others.size() == 1 else ", ".join(others.slice(0, others.size() - 1)) + " and " + others[others.size() - 1]
	return "Lives in %s %s with %s." % [place, where, with]


## What they're doing at this hour, from their job.
static func doing(p: Dictionary, hour: float, here: String, seed: int) -> String:
	var job: String = p["job"]
	var what := ""
	if job == "child":
		what = "running about"
	elif hour < 8.0:
		what = "on the way to work"
	elif hour >= 12.0 and hour < 13.0:
		what = "going home for dinner"
	elif hour >= 17.0:
		what = "heading to the alehouse" if (Crowds._mix(seed + int(hour)) & 3) == 0 else "heading home"
	else:
		what = AT_WORK.get(job, "out on an errand")
	return "%s, in %s" % [what, here]


## A district's totals right now: {people, food, feel, faith, trade} (0-1 each, feel as words).
## `town` is the town's TownLife record (or empty if roots haven't reached it).
func totals(di: int, town: Dictionary, church_active: bool, day: int) -> Dictionary:
	var d: Dictionary = list[di]
	var food := 0.7
	var faith := 0.8 if town_id == "capital" else 0.55
	var love := -1.0
	var fear := 0.0
	if not town.is_empty():
		food = town["food"]
		faith = town["faith"]
		love = town["love"]
		fear = town["fear"]
	var feel: float = d["feel"]
	var out := {"people": d["people"], "food": clampf(food + float(d["food"]), 0.0, 1.0),
		"faith": clampf(faith + float(d["faith"]), 0.0, 1.0),
		"trade": clampf(float(d["trade"]) + (0.15 if posmod(day + hash(d["name"]), 7) == 0 else 0.0), 0.0, 1.0)}
	out["rule"] = town.get("rule", "")
	out["sway"] = town.get("sway", 0.0)
	out["grip"] = town.get("grip", 0.0)
	if love < 0.0:
		out["love"] = -1.0
		out["fear"] = 0.0
	else:
		out["love"] = clampf(0.25 + (love - 0.25) * feel, 0.0, 1.0)
		out["fear"] = clampf(fear * feel + float(d["fear"]) * (1.0 if church_active else 0.4), 0.0, 1.0)
	return out


## One line about a district for the panel.
func summary(di: int, tot: Dictionary) -> String:
	var d: Dictionary = list[di]
	var food: float = tot["food"]
	var trade: float = tot["trade"]
	var faith: float = tot["faith"]
	var bits := PackedStringArray()
	bits.append("well fed" if food >= 0.75 else ("fed" if food >= 0.5 else ("short of bread" if food >= 0.35 else "going hungry")))
	bits.append("bustling" if trade >= 0.75 else ("busy" if trade >= 0.45 else "quiet"))
	bits.append("devout" if faith >= 0.75 else ("churchgoing" if faith >= 0.45 else "slack about church"))
	var love: float = tot["love"]
	var fear: float = tot["fear"]
	var feel := "has never heard of you"
	if love >= 0.0:
		feel = TownLife.mood_words({"love": love, "fear": fear, "faith": 0.5, "food": 1.0, "rule": tot.get("rule", ""),
			"sway": tot.get("sway", 0.0), "grip": tot.get("grip", 0.0)}).get_slice(",", 0)
	var name: String = d["name"]
	if d["kind"] == VILLAGE:
		return "%s: about %s people, %s. %s." % [name, _thousands(tot["people"]), ", ".join(bits), _cap(feel)]
	return "%s, %s: about %s people, %s. %s." % [name, d["where"], _thousands(tot["people"]), ", ".join(bits), _cap(feel)]


static func _cap(s: String) -> String:
	return s.substr(0, 1).to_upper() + s.substr(1)


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out
