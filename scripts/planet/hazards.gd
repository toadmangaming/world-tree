class_name Hazards
extends RefCounted
## The biome dangers the tree's roots run into (Biomes.DANGERS describes them to the player):
##   frost      boreal, tundra, ice: roots there drink nothing on cold nights; in tundra and ice
##              the cold also hurts the tree.
##   heat       desert: by day the sand pulls water back out of the tree.
##   rot        jungle, swamp: waterlogged roots slowly rot, wearing down the tree's health.
##   wildfire   savanna, steppe: in dry weather fires break out and burn the roots they reach.
##   rockslide  mountains: now and then a slide cuts the roots across a slope.
##
## Strength scales with the share of the root network in that biome, so a few exploring roots
## cost little and a network living in the desert has to be managed. The home valley is temperate,
## so none of this happens until roots leave it.

const EVERY := 1.0  ## Seconds between event rolls.
const HEAT_RATE := 0.012  ## Share of water capacity lost per second with every root in the desert, at noon.
const ROT_RATE := 0.25  ## Health per second with every root rotting.
const FROSTBITE := 0.3  ## Health per second on a cold night with every root in tundra or ice.
const NIGHT := 0.15  ## Daylight below this counts as night.
const FIRE_CHANCE := 1.0 / 240.0  ## Per second, with plenty of roots in dry grassland.
const FIRE_RADIUS := 22.0
const SLIDE_CHANCE := 1.0 / 300.0
const SLIDE_RADIUS := 10.0

signal message(text: String)
signal roots_lost(meters: float)

var share := {}  ## Danger name -> share of root meters (0..1) in biomes with that danger.
var cells := {}  ## Danger name -> Array of root cell ids in those biomes (for placing events).
var _main
var _version := -1
var _biome_of_cell := {}
var _resets := -1  ## The roots' resets count and grow log length counted so far.
var _log := 0
var _meters := {}  ## Danger name -> meters of root in its biomes.
var _counted := {}  ## Cell id -> meters of root counted for it.
var _total := 0.0
var _timer := 0.0
var _rng := RandomNumberGenerator.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 61


## Called every simulation step, after the roots have drunk.
func sim_step(delta: float, light: float, raining: bool) -> void:
	_refresh()
	if share.is_empty():
		return
	var tree: TreeState = _main.tree
	var night := light < NIGHT
	if share.has("heat"):
		tree.water = maxf(tree.water - tree.water_cap() * HEAT_RATE * share["heat"] * light * delta, 0.0)
	if share.has("rot"):
		tree.health = maxf(tree.health - ROT_RATE * share["rot"] * delta, 0.0)
	if night and share.has("frostbite"):
		tree.health = maxf(tree.health - FROSTBITE * share["frostbite"] * delta, 0.0)
	_timer += delta
	if _timer < EVERY:
		return
	_timer = 0.0
	if share.has("wildfire") and not raining and _rng.randf() < FIRE_CHANCE * minf(share["wildfire"] * 4.0, 1.0):
		_strike("wildfire", FIRE_RADIUS, "A wildfire swept through the dry grass and burned %.0f m of your roots.")
	if share.has("rockslide") and _rng.randf() < SLIDE_CHANCE * minf(share["rockslide"] * 4.0, 1.0):
		_strike("rockslide", SLIDE_RADIUS, "A rockslide crashed down the mountainside and cut %.0f m of your roots.")


## Share of the water just drunk that is lost because roots in frozen ground could not drink.
func frozen_share(light: float) -> float:
	if light >= NIGHT:
		return 0.0
	return share.get("frost", 0.0)


func _strike(danger: String, radius: float, text: String) -> void:
	var list: Array = cells[danger]
	var at: Vector3 = _main.soil.cell_center(list[_rng.randi_range(0, list.size() - 1)])
	var lost: float = _main.roots.cut_area(at, radius, _main.offshoots)
	if lost > 0.5:
		message.emit(text % lost)
		roots_lost.emit(lost)


## Works out which biomes the roots sit in, whenever the network changes.
func _refresh() -> void:
	var roots: RootNetwork = _main.roots
	if roots.version == _version:
		return
	_version = roots.version
	if roots.resets != _resets or roots.grow_log.size() < _log:
		# Roots were taken away (or loaded): count everything again.
		_resets = roots.resets
		_log = roots.grow_log.size()
		cells.clear()
		_meters.clear()
		_counted.clear()
		_total = 0.0
		for id: int in roots.cell_lengths:
			_count_cell(id, roots.cell_lengths[id])
	else:
		# Only new roots since last time: catch up from the roots' grow log.
		var log := roots.grow_log
		for li in range(_log, log.size()):
			var id: int = log[li]
			_count_cell(id, roots.cell_lengths.get(id, 0.0))
		_log = log.size()
	share.clear()
	if _total <= 0.0:
		return
	for d: String in _meters:
		share[d] = _meters[d] / _total


## Brings one root cell's meters up to `m` in the totals (the first time, it's filed by danger).
func _count_cell(id: int, m: float) -> void:
	var before: float = _counted.get(id, 0.0)
	var dm := m - before
	if dm == 0.0 and _counted.has(id):
		return
	_counted[id] = m
	_total += dm
	var c: Vector3 = _main.soil.cell_center(id)
	var home := WorldHeight.HOME_RADIUS
	if c.x * c.x + c.z * c.z < home * home:
		return
	var biome: int = _biome_of_cell.get(id, -1)
	if biome < 0:
		biome = _main.biome_at(c)
		_biome_of_cell[id] = biome
	var dangers: Array = []
	match Biomes.danger_of(biome):
		"frost":
			dangers.append("frost")
			if biome != Biomes.BOREAL:
				dangers.append("frostbite")
		"heat":
			dangers.append("heat")
		"rot":
			dangers.append("rot")
		"wildfire":
			dangers.append("wildfire")
		"rockslide":
			dangers.append("rockslide")
	for d: String in dangers:
		_meters[d] = _meters.get(d, 0.0) + dm
		if before == 0.0:
			if not cells.has(d):
				cells[d] = []
			cells[d].append(id)
