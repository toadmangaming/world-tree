class_name Settlements
extends RefCounted
## Where people live on the planet: hamlets, villages, walled towns and cities, plus the kingdom's
## capital. Like the terrain, every settlement comes from the world seed and its position, so any
## part of the planet can be asked about without generating the rest.
##
## Three lattices of cells, one per size: a village cell (3 km) may hold a hamlet or a village, a
## town cell (24 km) a market town, a city cell (192 km) a city. Each cell rolls once, weighted by
## how livable the land is (biome, height, a river nearby). Bigger places win: a village too close
## to a town is dropped, and so on up. The capital is placed once, 30 to 50 km from the spawn on
## the best land found there, and the land around it is settled more densely (the kingdom). Up to
## three neighbouring kingdoms have their capitals farther out (`crowns`); past those, every city
## rules the land around it (see Realms).
##
## Thornwick, the hand-built village by the tree, is not part of this; nothing is generated within
## HOME_CLEAR of the spawn so the starting valley and its wild patches stay as they are.

enum { HAMLET, VILLAGE, TOWN, CITY }

const TIER_NAMES := ["Hamlet", "Village", "Town", "City"]
const VILLAGE_CELL := 3000.0
const TOWN_CELL := 24000.0
const CITY_CELL := 192000.0
const HOME_CLEAR := 3600.0  ## Nothing generated this close to the spawn.
const CAPITAL_NEAR := 30000.0
const CAPITAL_FAR := 50000.0
const CAPITAL_PEOPLE := 20000
const CROWN_NEAR := 85000.0  ## The neighbouring kingdoms' capitals lie this far from the spawn...
const CROWN_FAR := 135000.0
const CROWN_TURNS := [1.75, PI, -1.75]  ## ...in these directions, turned from the way to the home capital.
const CROWN_PEOPLE := Vector2i(11000, 18000)
const KINGDOM_RADIUS := 60000.0  ## Around a capital, towns and villages are more common.
## Chance a cell holds a settlement on the best land; poorer land scales it down.
const VILLAGE_CHANCE := 0.55
const TOWN_CHANCE := 0.5
const CITY_CHANCE := 0.45
const PEOPLE := [Vector2i(20, 60), Vector2i(90, 320), Vector2i(900, 4000), Vector2i(9000, 30000)]

## How livable each biome is for medieval farmers (0 to 1).
const LIVABLE := {
	Biomes.SEA: 0.0, Biomes.TEMPERATE: 1.0, Biomes.BOREAL: 0.45, Biomes.TUNDRA: 0.07, Biomes.ICE: 0.0,
	Biomes.ALPINE: 0.12, Biomes.DESERT: 0.12, Biomes.SAVANNA: 0.65, Biomes.JUNGLE: 0.3, Biomes.SWAMP: 0.1,
	Biomes.STEPPE: 0.75,
}

const NAME_START := ["Ash", "Brad", "Wey", "Thorn", "Kings", "Mil", "Oak", "Ell", "Hal", "Stan", "Wen", "Ald",
	"Brom", "Cran", "Dun", "Fern", "Glen", "Har", "Lang", "Mar", "North", "Red", "Salt", "South", "Wal", "Bark",
	"Chal", "Holl", "Kirk", "Lyn", "Mere", "Ock", "Pen", "Rook", "Sedge", "Tam", "Whit", "Yar", "Elm", "Gos",
	"Hart", "Lud", "Bex", "Cor", "Dray", "Hen", "Wood", "Wych", "Fen", "Brig"]
const NAME_END := [
	["cote", "thorpe", "stead", "hope", "hurst", "end", "green"],  # Hamlets.
	["ley", "ton", "ham", "wick", "by", "field", "well", "worth", "combe", "dale", "den"],  # Villages.
	["ford", "bridge", "bury", "borough", "ton", "market", "mouth", "holme", "stow"],  # Towns.
	["chester", "minster", "bury", "caster", "wick", "port"],  # Cities.
]

var capital := {}
var crowns: Array = []  ## Capitals of the neighbouring kingdoms, like `capital` but marked "crown".
var _heights_ref: WeakRef  ## WorldHeight owns this object, so only a weak link back.
var _seed := 0
var _cells := {}  ## Vector3i(cell x, cell z, tier) -> Dictionary (empty: no settlement).
var _mutex := Mutex.new()


func setup(heights: WorldHeight, world_seed: int) -> void:
	_heights_ref = weakref(heights)
	_seed = world_seed
	_cells.clear()
	crowns = []
	capital = _place_capital()
	crowns = _place_crowns()


func _heights() -> WorldHeight:
	return _heights_ref.get_ref()


# --- Asking about a place -----------------------------------------------------------------------

## Every settlement whose land (houses and fields) reaches into `rect` (world x, z in meters).
func in_rect(rect: Rect2) -> Array:
	var found := []
	var grown := rect.grow(_reach(CITY))
	for c in capitals():
		if grown.has_point(c["pos"]):
			_add_if_touching(found, c, rect)
	for tier in [CITY, TOWN, VILLAGE]:
		var size := _cell_size(tier)
		var g := rect.grow(_reach(tier))
		for cx in range(floori(g.position.x / size), floori(g.end.x / size) + 1):
			for cz in range(floori(g.position.y / size), floori(g.end.y / size) + 1):
				var s := cell(Vector2i(cx, cz), tier)
				if not s.is_empty():
					_add_if_touching(found, s, rect)
	return found


## The settlement whose land covers (x, z), or an empty dictionary.
func at(x: float, z: float) -> Dictionary:
	for s in in_rect(Rect2(x, z, 0.0, 0.0)):
		if Vector2(x, z).distance_to(s["pos"]) < s["radius"]:
			return s
	return {}


## Settlements within `radius` of (x, z), nearest first.
func near(x: float, z: float, radius: float) -> Array:
	var p := Vector2(x, z)
	var found := in_rect(Rect2(x - radius, z - radius, radius * 2.0, radius * 2.0)).filter(
		func(s: Dictionary) -> bool: return p.distance_to(s["pos"]) < radius)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return p.distance_squared_to(a["pos"]) < p.distance_squared_to(b["pos"]))
	return found


## The home capital and its neighbours' (placed once, not on a lattice).
func capitals() -> Array:
	return [capital] + crowns if not capital.is_empty() else []


func _add_if_touching(found: Array, s: Dictionary, rect: Rect2) -> void:
	var p: Vector2 = s["pos"]
	var r: float = s["radius"]
	var dx := maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.0)
	var dz := maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.0)
	if dx * dx + dz * dz <= r * r:
		found.append(s)


static func _cell_size(tier: int) -> float:
	return CITY_CELL if tier == CITY else (TOWN_CELL if tier == TOWN else VILLAGE_CELL)


## The most land any settlement of this lattice can cover (for searching neighbouring cells).
static func _reach(tier: int) -> float:
	return [400.0, 700.0, 1500.0, 2800.0][tier]


## How far a settlement's houses and fields reach, from its number of people.
static func radius_for(tier: int, people: int) -> float:
	match tier:
		HAMLET:
			return 160.0 + people * 1.2
		VILLAGE:
			return 260.0 + people * 1.0
		TOWN:
			return 420.0 + sqrt(people) * 9.0
	return 900.0 + sqrt(people) * 10.0


## Radius of the walls (towns and cities) or of the built-up core (hamlets, villages).
static func core_radius(tier: int, people: int) -> float:
	match tier:
		HAMLET:
			return 30.0 + people * 0.6
		VILLAGE:
			return 60.0 + people * 0.35
	# Walled towns hold about 140 people a hectare.
	return sqrt(people / 140.0 * 10000.0 / PI)


# --- The lattices ---------------------------------------------------------------------------------

## The settlement in one lattice cell, or an empty dictionary. For VILLAGE this also covers hamlets.
func cell(c: Vector2i, tier: int) -> Dictionary:
	var key := Vector3i(c.x, c.y, tier)
	_mutex.lock()
	var have := _cells.has(key)
	var s: Dictionary = _cells.get(key, {})
	_mutex.unlock()
	if have:
		return s
	s = _roll(c, tier)
	_mutex.lock()
	if _cells.has(key):
		s = _cells[key]
	else:
		_cells[key] = s
	_mutex.unlock()
	return s


func _roll(c: Vector2i, tier: int) -> Dictionary:
	var size := _cell_size(tier)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, "settle", tier, c.x, c.y])
	# Towns and cities look around their cell for the best spot (river crossings, flat land);
	# villages take what they get.
	# Candidates are compared on the land alone (cheap); only the winner is checked for rivers,
	# which would otherwise build river tiles hundreds of km around.
	var tries: int = [1, 1, 6, 10][tier]
	var best := Vector2.INF
	var best_land := 0.0
	for i in tries:
		var p := Vector2((c.x + rng.randf_range(0.15, 0.85)) * size, (c.y + rng.randf_range(0.15, 0.85)) * size)
		var land := land_score(p.x, p.y)
		if land > best_land:
			best_land = land
			best = p
	var best_live := livable(best.x, best.y) if best != Vector2.INF else 0.0
	var roll := rng.randf()
	if best == Vector2.INF or best.length() < HOME_CLEAR:
		return {}
	var chance: float = [VILLAGE_CHANCE, VILLAGE_CHANCE, TOWN_CHANCE, CITY_CHANCE][tier]
	var to_capital := INF
	for o in capitals():
		to_capital = minf(to_capital, best.distance_to(o["pos"]))
	var kingdom: float = 1.0 - smoothstep(KINGDOM_RADIUS * 0.5, KINGDOM_RADIUS, to_capital)
	if tier != CITY:
		chance = minf(chance * (1.0 + kingdom * 0.6), 0.95)
	if roll > chance * best_live:
		return {}
	var t := tier
	if tier == VILLAGE and rng.randf() < 0.4 + (1.0 - best_live) * 0.4:
		t = HAMLET  # Poorer land holds smaller places.
	var span: Vector2i = PEOPLE[t]
	var people := int(lerpf(span.x, span.y, pow(rng.randf(), 1.6) * (0.5 + best_live * 0.5)))
	var s := {"id": "%d:%d:%d" % [tier, c.x, c.y], "tier": t, "pos": best.round(), "people": people,
		"radius": radius_for(t, people), "core": core_radius(t, people), "seed": hash([_seed, "plan", tier, c.x, c.y]),
		"capital": false}
	s["name"] = _name(s["seed"], t)
	return s if not _crowded(s) else {}


## True if a bigger settlement (or the capital, or another city) is too close to this one.
func _crowded(s: Dictionary) -> bool:
	var p: Vector2 = s["pos"]
	var tier: int = s["tier"]
	for o in capitals():
		var room := 150000.0 if tier == CITY else float(o["radius"]) + float(s["radius"]) + 1500.0
		if p.distance_to(o["pos"]) < room:
			return true
	var lattice_tier := VILLAGE if tier == HAMLET else tier
	for bigger in range(lattice_tier + 1, CITY + 1):
		var size := _cell_size(bigger)
		# Only cells whose settlement could reach this one (most of the time just its own cell).
		var room := _reach(bigger) + float(s["radius"]) + 1200.0
		var c0 := Vector2i(floori((p.x - room) / size), floori((p.y - room) / size))
		var c1 := Vector2i(floori((p.x + room) / size), floori((p.y + room) / size))
		for cx in range(c0.x, c1.x + 1):
			for cz in range(c0.y, c1.y + 1):
				var o := cell(Vector2i(cx, cz), bigger)
				if not o.is_empty() and p.distance_to(o["pos"]) < float(o["radius"]) + float(s["radius"]) + 1200.0:
					return true
	return false


## How livable a spot is for farmers, 0 to 1: biome, height, slope and fresh water nearby.
func livable(x: float, z: float) -> float:
	var heights := _heights()
	var live := land_score(x, z)
	if live <= 0.0:
		return 0.0
	var biome := _biome(heights, x, z, heights.land_height(x, z))
	# A flowing river close by is worth a lot, most of all in dry land.
	var river := heights.rivers.nearest(x, z)
	if river.x < INF and int(river.w) == Rivers.FLOW:
		var gap := maxf(river.x - river.z * 0.5, 0.0)
		if gap < 40.0:
			return 0.0  # In the river itself.
		var near := 1.0 - smoothstep(150.0, 2500.0, gap)
		live = minf(live + near * (0.25 + (0.5 if biome == Biomes.DESERT else 0.0)), 1.0)
	return live


## Livability from the land alone (biome, height, slope), without looking for rivers.
func land_score(x: float, z: float) -> float:
	var heights := _heights()
	var h := heights.land_height(x, z)
	if h < heights.water_level + 1.0:
		return 0.0
	var live: float = LIVABLE[_biome(heights, x, z, h)]
	if live <= 0.0:
		return 0.0
	# High, broken ground is poor farmland.
	live *= 1.0 - smoothstep(600.0, 1400.0, h)
	var e := 12.0
	var slope := absf(heights.land_height(x + e, z) - heights.land_height(x - e, z)) + \
		absf(heights.land_height(x, z + e) - heights.land_height(x, z - e))
	live *= 1.0 - smoothstep(2.0, 9.0, slope)
	return live


## The biome at a spot, like WorldHeight.biome_at but from the ground without rivers carved in
## (asking about rivers would build their tiles).
static func _biome(heights: WorldHeight, x: float, z: float, h: float) -> int:
	if x * x + z * z < WorldHeight.HOME_RADIUS * WorldHeight.HOME_RADIUS:
		return Biomes.SEA if h < heights.water_level else WorldHeight.home_biome
	var pw := heights.patch_at(x, z)
	if pw.y > 0.5:
		return int(pw.x)
	var c := heights.climate_at(x, z, h)
	return Biomes.classify(c.x, c.y, h, heights.water_level)


# --- The capital ----------------------------------------------------------------------------------

func _place_capital() -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_seed, "capital"])
	var best := Vector2.ZERO
	var best_live := -1.0
	for i in 72:
		var a := rng.randf() * TAU
		var d := rng.randf_range(CAPITAL_NEAR, CAPITAL_FAR)
		var p := Vector2(cos(a), sin(a)) * d
		var live := livable(p.x, p.y)
		# Prefer a river crossing: real capitals grew where roads met water.
		if live > best_live:
			best_live = live
			best = p
	var s := {"id": "capital", "tier": CITY, "pos": best.round(), "people": CAPITAL_PEOPLE,
		"radius": radius_for(CITY, CAPITAL_PEOPLE), "core": core_radius(CITY, CAPITAL_PEOPLE),
		"seed": hash([_seed, "plan", "capital"]), "capital": true}
	s["name"] = _name(s["seed"], CITY)
	return s


## The neighbouring kingdoms' capitals: one in each of CROWN_TURNS, on the best land there. Any that
## would stand in the sea or on bare rock is left out.
func _place_crowns() -> Array:
	var out := []
	var toward: float = (capital["pos"] as Vector2).angle()
	for i in CROWN_TURNS.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed, "crown", i])
		rng.randi()
		var spots := []
		for k in 40:
			var a: float = toward + CROWN_TURNS[i] + rng.randf_range(-0.45, 0.45)
			var p := Vector2.from_angle(a) * rng.randf_range(CROWN_NEAR, CROWN_FAR)
			spots.append([land_score(p.x, p.y), p.round()])
		spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		if spots[0][0] < 0.2:
			continue
		var people := rng.randi_range(CROWN_PEOPLE.x, CROWN_PEOPLE.y)
		var s := {"id": "crown:%d" % i, "tier": CITY, "pos": spots[0][1], "people": people,
			"radius": radius_for(CITY, people), "core": core_radius(CITY, people),
			"seed": hash([_seed, "plan", "crown", i]), "capital": false, "crown": true}
		s["name"] = _name(s["seed"], CITY)
		out.append(s)
	return out


static func _name(seed_value: int, tier: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var start: String = NAME_START[rng.randi() % NAME_START.size()]
	var ends: Array = NAME_END[tier]
	var end: String = ends[rng.randi() % ends.size()]
	if start.right(1) == end.left(1):
		end = end.substr(1)
	return start + end
