class_name TreeState
extends RefCounted
## The world tree's body: size, stored resources and growth rules.

signal stage_changed(stage_index: int)

const STAGES := [
	{"name": "Seed", "height": 0.0},
	{"name": "Seedling", "height": 1.0},
	{"name": "Sapling", "height": 4.0},
	{"name": "Young Tree", "height": 12.0},
	{"name": "Elder Tree", "height": 30.0},
]
const GOAL_STAGE := 2  ## First goal shown to the player: reach Sapling.
## Tyler chose: root reach jumps with each growth stage (meters as a sapling, then kilometers, later
## whole countries). Multiplies reach and the length of one root drag, and divides the cost per meter.
## Tyler asked for slower root reach (2026-12-20): smaller jumps (were 4x and 20x) and 3 m of reach
## per meter of height instead of 4.
const STAGE_REACH := [1.0, 1.0, 1.0, 3.0, 10.0]
const REACH_PER_HEIGHT := 3.0
## How far the camera may pull back at each stage, so the view widens with the roots.
const STAGE_VIEW := [260.0, 260.0, 260.0, 700.0, 3000.0]

var height := 0.3
var energy := 12.0
var water := 4.0
var nutrients := 3.0
var broken := false  ## Health hit 0 this step; the game makes the tree die back.
var grace := 0.0  ## Seconds after dying back when nothing can hurt the tree.
var health := 100.0  ## Axes and thirst wear it down; rest, lightning (Storm Oak) and Sanctuary heal it.
var auto_grow := true
var seeking_roots := true  ## Seeking Roots grow on their own while this is on (R); only with the skill.
var hydration := 1.0  ## 0..1, how much of the last tick's water need was met.
## A share of every bit of sunlight goes straight to growing taller, so spending
## on roots can slow growth but never stop it.
var growth_bank := 0.0
const GROWTH_SHARE := 0.25
var stage := 0
var skills := Skills.new()
var toughness := 0.0  ## Share of all harm shrugged off (iron veins, set by Finds).
var old_reach := 0.0  ## Extra share of reach (pieces of the older tree, set by Finds).
var season_growth := 1.0  ## Season's multiplier on the cost of growing taller (set by Seasons).
var season_thirst := 1.0  ## And on how much water the leaves need.
## Multipliers from the gifts chosen at the end of each Age (set by Ages).
var gift_harm := 1.0
var gift_reach := 1.0
var gift_light := 1.0
var gift_growth := 1.0
var gift_regen := 1.0
var garden_light := 1.0  ## What a Golden Garden's fungus adds to the leaves (Evolution).
var offshoot_count := 0  ## Set by the game; Grafting turns offshoots into extra light.


func leaf_area() -> float:
	return 0.45 + height * height * 0.55


const HEALTH_CAP := 100.0
const HEALTH_REGEN := 0.12  ## Health per second while watered and fed.
const THIRST_HURT := 0.08  ## Health per second lost while badly thirsty.


## 0..1: how well the tree can grow at its current health. Full speed above 80%, none at 0.
func health_factor() -> float:
	return clampf(health / (HEALTH_CAP * 0.8), 0.0, 1.0)


const DIE_BACK_HEIGHT := 0.15  ## Share of height lost when health reaches 0 (never below the current stage).
const DIE_BACK_GRACE := 30.0  ## Seconds of safety after dying back.
const DIE_BACK_HEALTH := 35.0  ## Health the tree recovers with after dying back.


## Health hit 0: the tree dies back to living wood. Returns the meters of height lost.
func die_back() -> float:
	var floor_h: float = STAGES[stage]["height"]
	var share := DIE_BACK_HEIGHT * (0.5 if skills.has("root_memory") else 1.0)
	var new_h := maxf(height * (1.0 - share), floor_h)
	var lost := maxf(height - new_h, 0.0)
	height = minf(height, maxf(new_h, floor_h))
	growth_bank = 0.0
	health = DIE_BACK_HEALTH
	broken = false
	grace = DIE_BACK_GRACE
	return lost


func hurt(amount: float) -> void:
	if grace > 0.0:
		return
	health = maxf(health - amount * (1.0 - toughness) * gift_harm, 0.0)
	if health <= 0.0:
		broken = true


func heal(amount: float) -> void:
	health = minf(health + amount, HEALTH_CAP)


func energy_cap() -> float:
	return (30.0 + leaf_area() * 15.0) * (1.0 + 0.25 * skills.level("sunreach"))


func water_cap() -> float:
	return (6.0 + leaf_area() * 3.0) * (1.0 + 0.3 * skills.level("taproot"))


func nutrient_cap() -> float:
	return (6.0 + height * 5.0) * (1.0 + 0.4 * skills.level("root_cellar"))


func root_reach() -> float:
	return (4.0 + height * REACH_PER_HEIGHT) * (1.0 + 0.25 * skills.level("long_roots")) * (1.0 + old_reach) * gift_reach * reach_scale()


## The current stage's reach multiplier (STAGE_REACH).
func reach_scale() -> float:
	return STAGE_REACH[stage]


## How far an offshoot's own roots reach.
func offshoot_reach() -> float:
	return (root_reach() * 0.5 + 4.0) * (1.0 + 0.3 * skills.level("root_web"))


## How far the trunk itself can see. Everything else comes from the roots.
func trunk_sight() -> float:
	return (6.0 + height * 1.5) * (1.0 + 0.25 * skills.level("watchers_eye")) * (1.3 if skills.has("solar_crown") else 1.0)


## How far around each root point the tree sees and hears.
func root_sight() -> float:
	var sight := 6.0 + 3.0 * skills.level("listening_roots") + 2.0 * skills.level("tremor_sense")
	if skills.has("evo_spore"):
		sight += 2.0 + 4.0 * skills.level("mycelium")
	return sight


func water_need_per_sec() -> float:
	return leaf_area() * 0.15 * (1.0 - 0.15 * skills.level("waxy_leaves")) * season_thirst


## Energy and nutrients to grow one meter taller, as (energy, nutrients).
func growth_cost_per_meter() -> Vector2:
	# Gets steeper as the tree grows, so later stages take longer.
	# Tyler asked for a slightly slower pace again, so the base cost is 25% higher.
	var steep := 1.25 * (1.0 + 0.15 * height) * (1.0 - 0.08 * skills.level("tall_crown")) * season_growth * gift_growth
	return Vector2((25.0 + 25.0 * height) * steep, (3.0 + 3.0 * height) * steep)


## Energy that auto-growth leaves untouched so the player can still grow roots.
func energy_reserve() -> float:
	return energy_cap() * 0.2


func stage_name(index: int = stage) -> String:
	return STAGES[index]["name"]


func next_stage_height() -> float:
	if stage + 1 < STAGES.size():
		return STAGES[stage + 1]["height"]
	return INF


## Light the leaves actually use, after Evergreen and Dawnlight.
func effective_light(light: float) -> float:
	light += (1.0 - light) * 0.15 * skills.level("evergreen")
	if skills.has("evo_sun"):
		# The Sun Tree drinks a little light even at night: moon, stars, its own glow.
		light = maxf(light, (0.3 if skills.has("dawnlight") else 0.15) + (0.15 if skills.is_blend("Pale Sun") else 0.0))
	return light


func step(delta: float, light: float) -> void:
	var need := water_need_per_sec() * delta * maxf(light, 0.25)
	var used := minf(need, water)
	water -= used
	hydration = used / need if need > 0.0 else 1.0
	light = effective_light(light)
	var sun := (1.25 if skills.has("evo_sun") else 1.0) * gift_light * garden_light
	if skills.has("solar_crown"):
		sun *= 1.2
	sun *= 1.0 + 0.04 * skills.level("grafting") * offshoot_count
	var income := leaf_area() * 0.6 * (1.0 + 0.15 * skills.level("broad_leaves")) * sun * light * hydration * delta
	growth_bank = minf(growth_bank + income * GROWTH_SHARE, growth_cost_per_meter().x * 0.5)
	energy = minf(energy + income * (1.0 - GROWTH_SHARE), energy_cap())
	grace = maxf(grace - delta, 0.0)
	if hydration < 0.25:
		hurt(THIRST_HURT * (1.0 - 0.4 * skills.level("drought_roots")) * delta)
	elif hydration > 0.6 and energy > energy_reserve():
		heal(HEALTH_REGEN * (1.0 + 0.5 * skills.level("heartwood")) * gift_regen * delta)
	if auto_grow:
		_grow(delta)


func _grow(delta: float) -> void:
	var cost := growth_cost_per_meter()
	var spare := maxf(energy - energy_reserve(), 0.0)
	var by_energy := (growth_bank + spare) / cost.x
	var by_nutrients := nutrients / cost.y
	var max_rate := (0.012 + height * 0.0028) * health_factor()
	var dh := minf(max_rate * delta, minf(by_energy, by_nutrients))
	if dh <= 0.0:
		return
	height += dh
	var spend := dh * cost.x
	var from_bank := minf(spend, growth_bank)
	growth_bank -= from_bank
	energy -= spend - from_bank
	nutrients -= dh * cost.y
	while height >= next_stage_height():
		stage += 1
		stage_changed.emit(stage)
