class_name SeekingRoots
extends RefCounted
## The Seeking Roots skill: roots slowly grow on their own toward nearby water and nutrients.
## Every few seconds it picks a goal (the richest unrooted soil a short way from some root, so new
## roots branch off old ones anywhere in the network), then creeps a root toward it a little at a
## time until it gets there. It only spends spare energy, keeps out of dangerous biomes and stays
## inside the trunks' reach. R turns it on and off.

const EVERY := [0.0, 8.0, 6.0, 4.0]  ## Seconds between steps, per level.
## Meters per step, per level, times the square root of the stage's reach jump (so an Elder Tree's
## roots creep about 3x faster, not 10x: still slow).
const STEP := [0.0, 1.0, 1.5, 2.0]
const SEARCH := [0.0, 10.0, 14.0, 18.0]  ## How far from a root it looks for soil, same scale.
const SAMPLES := 24  ## Spots tried when choosing a new goal.
const SPARE := 0.5  ## Never spends below this share of the energy store, so the player has plenty left.
const FULL := 0.95  ## Rests while water and nutrients are both above this share of their stores.

var grown := 0.0  ## Meters grown on its own, for the HUD and tests.
var _main
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _tip := -1  ## Root point the current goal grows from, or -1 for no goal.
var _goal := Vector3.ZERO
var _goal_cell := 0
var _points_seen := 0  ## Root points when the goal was set; fewer later means the roots died back.


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 4242


func level() -> int:
	return _main.tree.skills.level("seeking_roots")


func active() -> bool:
	return level() > 0 and _main.tree.seeking_roots


func sim_step(delta: float) -> void:
	if not active():
		_tip = -1
		return
	_clock += delta
	var every: float = EVERY[level()]
	if _clock < every:
		return
	_clock = fmod(_clock, every)
	var tree: TreeState = _main.tree
	if tree.water > tree.water_cap() * FULL and tree.nutrients > tree.nutrient_cap() * FULL:
		return
	var roots: RootNetwork = _main.roots
	if roots.points.size() < _points_seen or _tip >= roots.points.size():
		_tip = -1  # Died back or reloaded: the old goal may point at roots that are gone.
	if _tip < 0 or roots.cell_lengths.has(_goal_cell) or not _inside(_goal):
		if not _choose_goal():
			return
	var step: float = STEP[level()] * sqrt(tree.reach_scale())
	var start := roots.points[_tip]
	var flat := Vector2(_goal.x - start.x, _goal.z - start.z)
	var length := minf(flat.length(), step)
	var cost: float = length * _main.root_cost_per_m(_goal)
	if tree.energy - cost < tree.energy_cap() * SPARE:
		return
	var target := start + Vector3(flat.x, 0.0, flat.y).normalized() * length
	var before := roots.points.size()
	var added: float = _main.try_grow_root(_tip, target)
	if added <= 0.0:
		_tip = -1
		return
	grown += added
	_tip = roots.points.size() - 1 if roots.points.size() > before else -1
	_points_seen = roots.points.size()
	if flat.length() <= step:
		_tip = -1  # Arrived. Next time, look for somewhere new.


## Picks the best unrooted soil near a few random root points. False if nothing is worth it.
func _choose_goal() -> bool:
	var roots: RootNetwork = _main.roots
	var soil: Soil = _main.soil
	var tree: TreeState = _main.tree
	var n := roots.points.size()
	if n == 0:
		return false
	var spread: float = SEARCH[level()] * tree.reach_scale()
	# Want what the tree is short of: an empty water store makes wet soil worth more, and so on.
	var want_w := maxf(1.0 - tree.water / tree.water_cap(), 0.15)
	var want_n := maxf(1.0 - tree.nutrients / tree.nutrient_cap(), 0.15)
	var best := -INF
	var best_from := -1
	var best_cell := 0
	for k in SAMPLES:
		var from := _rng.randi_range(0, n - 1)
		var a := _rng.randf() * TAU
		var d := (0.35 + 0.65 * sqrt(_rng.randf())) * spread
		var c := roots.points[from] + Vector3(cos(a) * d, 0.0, sin(a) * d)
		var i := soil.index_at(c)
		if i < 0 or roots.cell_lengths.has(i) or not _inside(c):
			continue
		if Biomes.danger_of(_main.biome_at(c)) != "":
			continue
		var score := want_w * soil.water(i) / Soil.MAX_WATER + want_n * soil.nutrients(i) / Soil.MAX_NUTRIENTS \
			- 0.25 * d / spread
		if score > best:
			best = score
			best_from = from
			best_cell = i
	_points_seen = n
	if best_from < 0 or best < 0.05:
		_tip = -1
		return false
	_tip = best_from
	_goal_cell = best_cell
	_goal = soil.cell_center(best_cell)
	return true


## True if some trunk or offshoot can reach `p`.
func _inside(p: Vector3) -> bool:
	for o in _main.origins():
		if WorldLayout.flat_distance(p, o[0]) <= o[1]:
			return true
	return false
