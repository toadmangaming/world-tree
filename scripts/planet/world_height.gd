class_name WorldHeight
extends RefCounted
## Ground height anywhere on the planet, from the world seed alone. Nothing is stored: the same
## (seed, x, z) always gives the same height, so any place can be rebuilt on demand.
##
## Positions are meters on the flat local map around the spawn (x east, z south), held in 64-bit
## GDScript floats. The tree's starting valley (inside VALLEY_KEEP) keeps the hand-tuned shape the
## pacing and village tests rely on; from VALLEY_KEEP to VALLEY_BLEND it fades into the open world.
## Safe to call from worker threads once setup() has run (the noise objects are only read).

const RADIUS := 6371000.0  ## Earth's radius in meters.
const VALLEY_KEEP := 200.0
const VALLEY_BLEND := 420.0
const CONTINENT_SCALE := 3000000.0  ## Meters per continental feature.
const OPEN_LAND := 14.0  ## How far the open world sits above the valley floor around the spawn.
## Spawn offsets to try: the one that puts the spawn this far above the median continent value wins,
## which leaves roughly half the planet under water and the valley well inland.
const SPAWN_LIFT := 0.16
const OFFSET_TRIES := 64
const OCEAN_SHARE := 0.5  ## Tyler chose half the planet under water.
const PROBE_SAMPLES := 2000
## Climate. The spawn sits at spawn_latitude north; north is -z on the local map. A planted seed can
## start in another land (set_land, before any world is made).
static var spawn_latitude := 45.0
static var spawn_moisture := 0.55
static var home_biome := Biomes.TEMPERATE  ## All dry land within HOME_RADIUS of the spawn.
const LAPSE := 0.012  ## Degrees C lost per meter of height (steeper than Earth's, for snowy peaks).

var water_level := -0.6
var _noise := FastNoiseLite.new()  ## The valley's rolling ground.
var _detail := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _swells := FastNoiseLite.new()
var _continent := FastNoiseLite.new()
var _moist_regional := FastNoiseLite.new()
var _moist_detail := FastNoiseLite.new()
var _temp_noise := FastNoiseLite.new()
var _moist_at_spawn := 0.0
var rivers := Rivers.new()
var settlements := Settlements.new()
var roads := Roads.new()
var _continent_offset := Vector3.ZERO
var _continent_cut := 0.0  ## Continent value at the coastline's base (T).
var _plains_slope := 230.0  ## Meters of land per unit of continent value near the coast (P).
var _plateau := 0.0


static func set_land(latitude_north: float, moisture: float, biome: int) -> void:
	spawn_latitude = latitude_north
	spawn_moisture = moisture
	home_biome = biome


func setup(world_seed: int) -> void:
	_noise.seed = world_seed
	_noise.frequency = 0.018
	_noise.fractal_octaves = 4
	_detail.seed = world_seed + 5
	_detail.frequency = 0.12
	_hills.seed = world_seed + 11
	_hills.frequency = 1.0 / 2600.0
	_hills.fractal_octaves = 5
	_hills.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_swells.seed = world_seed + 17
	_swells.frequency = 1.0 / 420.0
	_swells.fractal_octaves = 3
	_continent.seed = world_seed + 23
	_continent.frequency = 1.0
	_continent.fractal_octaves = 5
	_place_continents(world_seed)
	_place_patches(world_seed)
	_moist_regional.seed = world_seed + 31
	_moist_regional.frequency = 1.0 / 40000.0
	_moist_regional.fractal_octaves = 3
	_moist_detail.seed = world_seed + 37
	_moist_detail.frequency = 1.0 / 6000.0
	_moist_detail.fractal_octaves = 2
	_temp_noise.seed = world_seed + 41
	_temp_noise.frequency = 1.0 / 60000.0
	_moist_at_spawn = 0.0
	_moist_at_spawn = _raw_moisture(0.0, 0.0, Vector3.UP)
	rivers.setup(self, world_seed)
	settlements.setup(self, world_seed)
	roads.setup(self, settlements)
	_plateau = maxf(_valley_raw(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z), water_level + 0.9)


## Ground height at (x, z). `detail` is the caller's sample spacing in meters: rivers narrower than
## it are left out (far terrain chunks); 0 means full detail.
func height_at(x: float, z: float, detail: float = 0.0) -> float:
	var d := sqrt(x * x + z * z)
	if d >= VALLEY_BLEND:
		return rivers.carve(x, z, open_height(x, z), detail)
	return land_height(x, z)


## Ground height without rivers (rivers never come near the valley, where this differs).
func land_height(x: float, z: float) -> float:
	var d := sqrt(x * x + z * z)
	if d >= VALLEY_BLEND:
		return open_height(x, z)
	var h := _valley_height(x, z)
	if d > VALLEY_KEEP:
		h = lerpf(h, open_height(x, z), smoothstep(VALLEY_KEEP, VALLEY_BLEND, d))
	return h


## The open world: continents and oceans, ridged hills, gentle swells and the valley's small bumps.
func open_height(x: float, z: float) -> float:
	var hills := (_hills.get_noise_2d(x, z) + 0.35) * 55.0
	var swells := _swells.get_noise_2d(x, z) * 7.0
	var bumps := _noise.get_noise_2d(x, z) * 3.2 + _detail.get_noise_2d(x, z) * 0.35
	var inv := 1.0 / sqrt(x * x + RADIUS * RADIUS + z * z)  # _direction, inlined: this runs per vertex.
	var h := continent_height(Vector3(x * inv, RADIUS * inv, z * inv)) + hills + swells + bumps
	var d2 := x * x + z * z
	if d2 > PATCH_NEAR * PATCH_NEAR and d2 < PATCH_FAR * PATCH_FAR:
		var pw := patch_at(x, z)
		if pw.y > 0.0:
			match int(pw.x):
				Biomes.SWAMP:  # Sinks to the water's edge, so pools open between the hummocks.
					h = lerpf(h, water_level + 0.7 + bumps * 0.8, pw.y)
				Biomes.ALPINE:  # A rocky crag rising out of the woods.
					h += pw.y * (110.0 + (_hills.get_noise_2d(x * 3.0, z * 3.0) + 0.35) * 70.0)
	return h


# --- Wild patches near home -----------------------------------------------------------------------
# The planet's climate only changes over hundreds of km, so the home woodland goes on for a long
# way. Tyler chose to have a few wild patches within an Elder Tree's reach so the biome dangers turn
# up early: a swamp (rot), a dry heath (wildfire) and a rocky upland (rockslides).

const PATCH_NEAR := 1900.0  ## Patch ground never reaches closer to the spawn than this.
const PATCH_FAR := 4200.0
const PATCH_BIOMES := [Biomes.SWAMP, Biomes.STEPPE, Biomes.ALPINE]
const PATCH_COLORS := {
	Biomes.SWAMP: Color(0.27, 0.31, 0.19),
	Biomes.STEPPE: Color(0.63, 0.56, 0.31),
	Biomes.ALPINE: Color(0.52, 0.50, 0.46),
}
var _patches: Array = []  ## [centre Vector2, radius, biome]


func _place_patches(world_seed: int) -> void:
	_patches.clear()
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 13 + 5
	var start := rng.randf() * TAU
	for i in PATCH_BIOMES.size():
		var r := rng.randf_range(480.0, 650.0)
		var a := start + TAU * i / PATCH_BIOMES.size() + rng.randf_range(-0.4, 0.4)
		var dist := rng.randf_range(2500.0, 3100.0)
		var c := Vector2(cos(a), sin(a)) * dist
		# Keep the patch on dry land; swing round until it is.
		for tries in 12:
			if open_height(c.x, c.y) > water_level + 2.0:
				break
			a += 0.5
			c = Vector2(cos(a), sin(a)) * dist
		_patches.append([c, r, PATCH_BIOMES[i]])


## (biome, strength 0..1) of the wild patch at a point; strength 0 outside every patch.
func patch_at(x: float, z: float) -> Vector2:
	for p in _patches:
		var c: Vector2 = p[0]
		var r: float = p[1]
		var dx := x - c.x
		var dz := z - c.y
		var d2 := dx * dx + dz * dz
		if d2 < r * r:
			# A ragged edge, so patches do not look like circles.
			var edge := r * (0.75 + _swells.get_noise_2d(x * 2.0, z * 2.0) * 0.35)
			return Vector2(p[2], 1.0 - smoothstep(edge * 0.6, edge, sqrt(d2)))
	return Vector2(-1, 0)


## Large-scale ground height for a direction from the planet's center (unit vector, spawn at +Y):
## oceans below zero, coastal plains, mountains deep inland. At the spawn it is OPEN_LAND.
## The raw continent noise for a direction: water runs from high values to low ones.
func continent_field(dir: Vector3) -> float:
	return _continent_at(dir)


func continent_height(dir: Vector3) -> float:
	var e := _continent.get_noise_3dv(dir * (RADIUS / CONTINENT_SCALE) + _continent_offset) - _continent_cut
	var h := _plains_slope * e
	if e < -0.08:  # Past the shelf the sea floor drops away.
		h -= 5000.0 * (-e - 0.08)
	if e > 0.12:  # Inland the ground rises into uplands, then mountain ranges.
		h += 700.0 * smoothstep(0.12, 0.45, e)
		if e > 0.25:
			h += 6000.0 * pow(e - 0.25, 1.4)
	return h


## Share of the planet under water, from evenly spread sample directions (hills included).
func ocean_fraction(samples: int = 4000) -> float:
	var wet := 0
	for i in samples:
		var h := continent_height(_fibonacci(i, samples))
		h += (_hills.get_noise_2d(i * 7919.0, i * 3881.0) + 0.35) * 55.0
		if h < water_level:
			wet += 1
	return float(wet) / samples


## Where the planet sits on the continent noise: tries seeded offsets and keeps the one that puts the
## spawn about SPAWN_LIFT above the planet's median (well inland), then fits the plains slope so
## OCEAN_SHARE of the planet is sea while the spawn's open land stays exactly OPEN_LAND.
func _place_continents(world_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 7 + 3
	var best_gap := INF
	var best_offset := Vector3.ZERO
	for t in OFFSET_TRIES:
		_continent_offset = Vector3(rng.randf_range(-60, 60), rng.randf_range(-60, 60), rng.randf_range(-60, 60))
		var gap := absf(_continent_at(Vector3.UP) - _median_continent(PROBE_SAMPLES / 4) - SPAWN_LIFT)
		if gap < best_gap:
			best_gap = gap
			best_offset = _continent_offset
		if best_gap < 0.02:
			break
	_continent_offset = best_offset
	# The spawn's open land stays at OPEN_LAND; a gentler plains slope moves the coast farther out.
	# Search the slope that leaves OCEAN_SHARE of the planet under water.
	var lo := 30.0
	var hi := 900.0
	for step in 14:
		_set_slope(0.5 * (lo + hi))
		if ocean_fraction(PROBE_SAMPLES / 2) > OCEAN_SHARE:
			hi = _plains_slope
		else:
			lo = _plains_slope
	_set_slope(0.5 * (lo + hi))


## Sets the plains slope, then finds the coastline cut that puts the spawn's open land at OPEN_LAND.
func _set_slope(slope: float) -> void:
	_plains_slope = slope
	var spawn := _continent_at(Vector3.UP)
	var lo := spawn - 1.5  # Cut this low: the spawn is high ground.
	var hi := spawn + 0.5  # Cut this high: the spawn is sea floor.
	for step in 30:
		_continent_cut = 0.5 * (lo + hi)
		if continent_height(Vector3.UP) > OPEN_LAND:
			lo = _continent_cut
		else:
			hi = _continent_cut
	_continent_cut = 0.5 * (lo + hi)


func _median_continent(samples: int) -> float:
	var vals := PackedFloat32Array()
	vals.resize(samples)
	for i in samples:
		vals[i] = _continent_at(_fibonacci(i, samples))
	vals.sort()
	return vals[samples / 2]


static func _fibonacci(i: int, n: int) -> Vector3:
	var y := 1.0 - 2.0 * (i + 0.5) / n
	var r := sqrt(maxf(1.0 - y * y, 0.0))
	var a := i * 2.399963229728653
	return Vector3(cos(a) * r, y, sin(a) * r)


## Unit direction from the planet's center under a point of the flat local map.
## The spawn sits at the top of the planet; x runs east and z south along the surface.
static func _direction(x: float, z: float) -> Vector3:
	var inv := 1.0 / sqrt(x * x + RADIUS * RADIUS + z * z)
	return Vector3(x * inv, RADIUS * inv, z * inv)


## Continental noise on the sphere itself, so it wraps the whole planet with no seams. The noise
## sees a unit direction times a few units plus a small offset, well inside 32-bit precision.
func _continent_at(dir: Vector3) -> float:
	return _continent.get_noise_3dv(dir * (RADIUS / CONTINENT_SCALE) + _continent_offset)


func _valley_height(x: float, z: float) -> float:
	var h := _valley_raw(x, z)
	var dv := Vector2(x - WorldLayout.VILLAGE_CENTER.x, z - WorldLayout.VILLAGE_CENTER.z).length()
	if dv < WorldLayout.VILLAGE_RADIUS + 14.0:
		# Flatten a plateau for the village so houses sit level.
		h = lerpf(_plateau, h, smoothstep(WorldLayout.VILLAGE_RADIUS, WorldLayout.VILLAGE_RADIUS + 14.0, dv))
	if z > -105.0 and z < -10.0 and h < water_level + 0.5:
		# Raise a causeway so the road never runs underwater.
		var dr := WorldLayout.road_distance(Vector3(x, 0, z))
		if dr < 6.0:
			h = lerpf(water_level + 0.5, h, smoothstep(2.0, 6.0, dr))
	return h


func _valley_raw(x: float, z: float) -> float:
	var d := Vector2(x, z).length()
	var base := _noise.get_noise_2d(x, z) * 3.2 + _detail.get_noise_2d(x, z) * 0.35
	var flat := smoothstep(4.0, 18.0, d)  # A gentle clearing where the seed lands.
	var rim := smoothstep(150.0, 198.0, d) * 18.0  # The valley's wooded slopes, rising toward the open land.
	return lerpf(0.4, base + 0.4, flat) + rim


# --- Climate and biomes -------------------------------------------------------------------------

## Latitude in degrees (+ north) of a direction from the planet's center.
static func latitude(dir: Vector3) -> float:
	var axis := Vector3(0.0, sin(deg_to_rad(spawn_latitude)), -cos(deg_to_rad(spawn_latitude)))
	return rad_to_deg(asin(clampf(dir.dot(axis), -1.0, 1.0)))


## (temperature in deg C, moisture 0..1) at a point whose ground height is `h`.
## Warm at the equator and cold at the poles, colder with height; wet along the equator, near coasts
## and in the mid-latitudes, dry in the subtropics and deep inland. The spawn is pinned to its land's
## climate, whatever the seed.
func climate_at(x: float, z: float, h: float) -> Vector2:
	return climate_of(_direction(x, z), x, z, h)


## climate_at for any direction on the planet; (nx, nz) only place the small-scale noise.
func climate_of(dir: Vector3, nx: float, nz: float, h: float) -> Vector2:
	var lat := absf(latitude(dir))
	var temp := 28.0 - 55.0 * pow(lat / 90.0, 2.0) - LAPSE * maxf(h, 0.0) + _temp_noise.get_noise_2d(nx, nz) * 3.0
	var moist := clampf(spawn_moisture + _raw_moisture(nx, nz, dir) - _moist_at_spawn, 0.0, 1.0)
	return Vector2(temp, moist)


func _raw_moisture(x: float, z: float, dir: Vector3) -> float:
	var lat := absf(latitude(dir))
	var bands := 0.25 * exp(-pow(lat / 10.0, 2.0)) - 0.32 * exp(-pow((lat - 27.0) / 9.0, 2.0)) \
		+ 0.1 * exp(-pow((lat - 55.0) / 12.0, 2.0))
	var inland := _continent_at(dir) - _continent_cut  # Small near the coast, large deep inland.
	var coast := 0.18 * (1.0 - smoothstep(0.0, 0.25, inland))
	return bands + coast + _moist_regional.get_noise_2d(x, z) * 0.35 + _moist_detail.get_noise_2d(x, z) * 0.12


## Within this distance of the spawn all dry land is one biome (home_biome), so the valley and its
## surroundings play the same on every seed.
const HOME_RADIUS := 2000.0


func biome_at(x: float, z: float) -> int:
	var h := height_at(x, z)
	if x * x + z * z < HOME_RADIUS * HOME_RADIUS:
		return Biomes.SEA if h < water_level else home_biome
	var pw := patch_at(x, z)
	if pw.y > 0.5:
		return int(pw.x)
	var c := climate_at(x, z, h)
	return Biomes.classify(c.x, c.y, h, water_level)


## Ground colour at a point, from its height and slope (normal.y). Pass `climate` (climate_at's
## result) when it is already known; otherwise it is looked up.
func color_at(x: float, z: float, h: float, normal_y: float, climate := Vector2.INF) -> Color:
	var grass_a := Color(0.32, 0.45, 0.20)
	var grass_b := Color(0.46, 0.52, 0.24)
	var slope := 1.0 - normal_y
	var c := grass_a.lerp(grass_b, clampf(_detail.get_noise_2d(x * 0.7, z * 0.7) * 0.5 + 0.5, 0.0, 1.0))
	c = c.lerp(Color(0.42, 0.33, 0.22), smoothstep(0.08, 0.25, slope))
	c = c.lerp(Color(0.48, 0.46, 0.43), smoothstep(0.25, 0.45, slope))
	# The climate barely changes across the valley, and the woodland one leaves the colours alone.
	if x * x + z * z > VALLEY_KEEP * VALLEY_KEEP or home_biome != Biomes.TEMPERATE:
		if climate.x == INF:
			climate = climate_at(x, z, h)
		# Mild and moderately wet, like the valley: every climate blend would be zero.
		if climate.x < 9.0 or climate.x > 15.0 or climate.y < 0.42 or climate.y > 0.8:
			c = _climate_tint(c, climate, h, slope)
		var pw := patch_at(x, z)
		if pw.y > 0.0:
			c = c.lerp(PATCH_COLORS[int(pw.x)], pw.y * (0.85 if int(pw.x) != Biomes.ALPINE else 0.7 + 0.3 * smoothstep(0.05, 0.3, slope)))
	c = c.lerp(Color(0.62, 0.56, 0.40), 1.0 - smoothstep(water_level, water_level + 0.5, h))
	if absf(x - WorldLayout.VILLAGE_CENTER.x) < 30.0 and absf(z - WorldLayout.VILLAGE_CENTER.z) < 30.0:
		# Thornwick's green: short, grazed, brighter grass.
		var green := WorldLayout.flat_distance(Vector3(x, 0, z), WorldLayout.village_point(0.0, 11.0))
		c = c.lerp(Color(0.44, 0.56, 0.26), (1.0 - smoothstep(4.0, 8.0, green)) * 0.7)
	return c


## Shifts the temperate ground colour toward the local climate: sand and dry grass where it is dry,
## dark conifer floor and tundra where it is cold, lush green in the tropics, rock and snow up high.
## At the spawn's climate every blend is zero, so the valley keeps its colours.
func _climate_tint(c: Color, climate: Vector2, h: float, slope: float) -> Color:
	var temp := climate.x
	var moist := climate.y
	var warm := smoothstep(15.0, 22.0, temp)
	c = c.lerp(Color(0.24, 0.42, 0.14), warm * smoothstep(0.55, 0.8, moist))  # Jungle.
	c = c.lerp(Color(0.66, 0.60, 0.30), warm * smoothstep(0.56, 0.42, moist))  # Savanna grass.
	c = c.lerp(Color(0.62, 0.57, 0.30), smoothstep(0.42, 0.25, moist) * smoothstep(4.0, 10.0, temp))  # Dry grass.
	c = c.lerp(Color(0.82, 0.70, 0.46), smoothstep(0.26, 0.12, moist) * smoothstep(4.0, 10.0, temp))  # Sand.
	c = c.lerp(Color(0.27, 0.31, 0.20), smoothstep(0.8, 0.9, moist) * smoothstep(80.0, 20.0, h))  # Bog.
	c = c.lerp(Color(0.25, 0.36, 0.22), smoothstep(9.0, 5.0, temp))  # Conifer floor.
	c = c.lerp(Color(0.55, 0.52, 0.42), smoothstep(3.0, -1.0, temp))  # Tundra.
	c = c.lerp(Color(0.50, 0.49, 0.47), smoothstep(5.0, 1.0, temp) * smoothstep(500.0, 900.0, h))  # Bare rock.
	c = c.lerp(Color(0.92, 0.93, 0.95), smoothstep(-3.0, -7.0, temp) * smoothstep(0.45, 0.1, slope))  # Snow.
	return c
