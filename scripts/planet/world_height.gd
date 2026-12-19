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
const CONTINENT_SCALE := 1500000.0  ## Meters per continental feature.
const CONTINENT_HEIGHT := 900.0
const OPEN_LAND := 14.0  ## How far the open world sits above the valley floor around the spawn.

var water_level := -0.6
var _noise := FastNoiseLite.new()  ## The valley's rolling ground.
var _detail := FastNoiseLite.new()
var _hills := FastNoiseLite.new()
var _swells := FastNoiseLite.new()
var _continent := FastNoiseLite.new()
var _continent_at_spawn := 0.0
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
	_continent_at_spawn = _continent_raw(0.0, 0.0)
	_plateau = maxf(_valley_raw(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z), water_level + 0.9)


func height_at(x: float, z: float) -> float:
	var d := sqrt(x * x + z * z)
	if d >= VALLEY_BLEND:
		return open_height(x, z)
	var h := _valley_height(x, z)
	if d > VALLEY_KEEP:
		h = lerpf(h, open_height(x, z), smoothstep(VALLEY_KEEP, VALLEY_BLEND, d))
	return h


## The open world: continents, ridged hills, gentle swells and the valley's small bumps.
func open_height(x: float, z: float) -> float:
	var continent := (_continent_raw(x, z) - _continent_at_spawn) * CONTINENT_HEIGHT
	var hills := (_hills.get_noise_2d(x, z) + 0.35) * 55.0
	var swells := _swells.get_noise_2d(x, z) * 7.0
	var bumps := _noise.get_noise_2d(x, z) * 3.2 + _detail.get_noise_2d(x, z) * 0.35
	return OPEN_LAND + continent + hills + swells + bumps


## Continental shape, from noise on the sphere itself so it wraps the whole planet with no seams.
## The noise only ever sees a unit direction times a few units, well inside 32-bit precision.
func _continent_raw(x: float, z: float) -> float:
	# The spawn sits at the top of the planet; x runs east and z south along the surface.
	var px := x
	var py := RADIUS
	var pz := z
	var inv := 1.0 / sqrt(px * px + py * py + pz * pz)
	var k := RADIUS / CONTINENT_SCALE * inv
	return _continent.get_noise_3d(px * k, py * k, pz * k)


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
