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

var water_level := -0.6
var _noise := FastNoiseLite.new()  ## The valley's rolling ground.
var _detail := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _swells := FastNoiseLite.new()
var _continent := FastNoiseLite.new()
var _continent_offset := Vector3.ZERO
var _continent_cut := 0.0  ## Continent value at the coastline's base (T).
var _plains_slope := 230.0  ## Meters of land per unit of continent value near the coast (P).
var _plateau := 0.0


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
	_plateau = maxf(_valley_raw(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z), water_level + 0.9)


func height_at(x: float, z: float) -> float:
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
	return continent_height(_direction(x, z)) + hills + swells + bumps


## Large-scale ground height for a direction from the planet's center (unit vector, spawn at +Y):
## oceans below zero, coastal plains, mountains deep inland. At the spawn it is OPEN_LAND.
func continent_height(dir: Vector3) -> float:
	var e := _continent_at(dir) - _continent_cut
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


## Ground colour at a point, from its height and slope (normal.y).
func color_at(x: float, z: float, h: float, normal_y: float) -> Color:
	var grass_a := Color(0.32, 0.45, 0.20)
	var grass_b := Color(0.46, 0.52, 0.24)
	var slope := 1.0 - normal_y
	var c := grass_a.lerp(grass_b, clampf(_detail.get_noise_2d(x * 0.7, z * 0.7) * 0.5 + 0.5, 0.0, 1.0))
	c = c.lerp(Color(0.42, 0.33, 0.22), smoothstep(0.08, 0.25, slope))
	c = c.lerp(Color(0.48, 0.46, 0.43), smoothstep(0.25, 0.45, slope))
	c = c.lerp(Color(0.62, 0.56, 0.40), 1.0 - smoothstep(water_level, water_level + 0.5, h))
	if h > 420.0:  # High ground turns to bare rock, then snow.
		c = c.lerp(Color(0.5, 0.49, 0.47), smoothstep(420.0, 650.0, h))
		c = c.lerp(Color(0.92, 0.93, 0.95), smoothstep(800.0, 950.0, h) * smoothstep(0.35, 0.0, slope))
	if absf(x - WorldLayout.VILLAGE_CENTER.x) < 30.0 and absf(z - WorldLayout.VILLAGE_CENTER.z) < 30.0:
		# Thornwick's green: short, grazed, brighter grass.
		var green := WorldLayout.flat_distance(Vector3(x, 0, z), WorldLayout.village_point(0.0, 11.0))
		c = c.lerp(Color(0.44, 0.56, 0.26), (1.0 - smoothstep(4.0, 8.0, green)) * 0.7)
	return c
