extends RefCounted
## A simple player used by the headless tests: grows roots toward the richest nearby soil,
## spends skill points, and (when `explore` is on) chains offshoots down toward the village.

const SKILL_ORDER := ["long_roots", "offshoot", "deep_roots", "broad_leaves", "long_roots", "listening_roots",
	"sweet_fruit", "root_runners", "long_roots", "broad_leaves", "soothing_sap", "ironbark"]


## Trunk reach (m) above which grow_root samples spots instead of checking every soil cell.
## Above what the pacing test reaches before Young Tree, so its timings stay exact.
const SAMPLE_ABOVE := 150.0
const SAMPLES := 400
const SAMPLE_SPREAD := 24.0


static func maybe_grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var needy := tree.hydration < 0.95 or tree.water < tree.water_cap() * 0.4 \
		or tree.nutrients < tree.growth_cost_per_meter().y * 0.5 or tree.energy > tree.energy_cap() * 0.8
	if needy and tree.energy > 4.0:
		grow_root(main, tree, soil, roots)


## Like a player who sees a shimmer in the root view: grow a root to the nearest one in reach.
## Returns true if it did.
static func chase_finds(main, tree: TreeState, roots: RootNetwork) -> bool:
	if not main.stars.star.is_empty():
		var at: Vector3 = main.stars.star["at"]
		if main.try_grow_root(roots.nearest_point(at, 50.0), at) > 0.0:
			return true
	var reach := tree.root_reach()
	var best := Vector3.INF
	var best_d := minf(main.max_stroke(), tree.energy / main.root_cost_per_m())
	for s: Vector2 in main.finds.sensed(Vector3.ZERO, minf(reach, 40.0)):
		if s.length() > reach:
			continue
		var p := Vector3(s.x, 0.0, s.y)
		var near := roots.nearest_point(p, best_d)
		if near >= 0:
			best = p
			best_d = Vector2(roots.points[near].x - p.x, roots.points[near].z - p.z).length()
	if best == Vector3.INF:
		return false
	return main.try_grow_root(roots.nearest_point(best, 50.0), best) > 0.0


## Like a player who notices trouble: Writhe at any threat that has reached the tree, if there's
## the energy for it.
static func fight_threats(main, tree: TreeState) -> void:
	if main.threats == null or tree.energy < main.writhe_cost():
		return
	if not main.seasons.fire.is_empty():
		main.use_power("writhe")
		return
	for b in main.threats.bands:
		if b.state == "work":
			main.use_power("writhe")
			return


## Picks the wildest gift (the third) as soon as an Age ends.
static func take_gift(main) -> void:
	if not main.ages.pending().is_empty():
		main.ages.choose(Ages.AGES[main.ages.age]["gifts"][2])


## Uses whatever power the open prayers ask for, as long as the tree can afford it.
static func answer_prayers(main, tree: TreeState) -> void:
	for p: Dictionary in main.petitions.open:
		match p["kind"]:
			"sick":
				if tree.energy > main.heal_cost() + 5.0 and main.petitions.patient() >= 0 and main.use_power("heal"):
					return
			"hungry", "wedding":
				if tree.energy > main.fruit_cost().x * 1.1 and tree.height >= 2.0 and main.use_power("fruit"):
					return
			"rain":
				if not main.raining and tree.energy > main.rain_call_cost() and main.use_power("rain"):
					return
			"wolves":
				if tree.energy > main.writhe_cost() and main.petitions._root_near_fold() and main.use_power("writhe"):
					return


static func grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var origins: Array = main.origins()
	if origins[0][1] > SAMPLE_ABOVE:
		_grow_root_sampled(main, soil, roots, origins)
		return
	var best := -1
	var best_score := -INF
	var candidates := {}
	for o in origins:
		for i in soil.cells_near(o[0], o[1]):
			candidates[i] = true
	for i: int in candidates:
		var c := soil.cell_center(i)
		if roots.cell_lengths.has(i):
			continue
		var near := roots.nearest_point(c, 50.0)
		if near < 0:
			continue
		var d := Vector2(c.x - roots.points[near].x, c.z - roots.points[near].z).length()
		var score := soil.water(i) * 0.8 + soil.nutrients(i) * 1.2 - d * 0.6
		if score > best_score:
			best_score = score
			best = i
	if best >= 0:
		var c := soil.cell_center(best)
		main.try_grow_root(roots.nearest_point(c, 50.0), c)


## Once reach is large (it jumps with each growth stage), checking every soil cell gets slow.
## Instead try random spots a short way from random root points, the same ones each run.
static func _grow_root_sampled(main, soil: Soil, roots: RootNetwork, origins: Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(main.sim_time * 10.0)
	var best_score := -INF
	var best_from := -1
	var best_cell := 0
	for k in SAMPLES:
		var from := rng.randi_range(0, roots.points.size() - 1)
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * SAMPLE_SPREAD
		var c := roots.points[from] + Vector3(cos(a) * d, 0.0, sin(a) * d)
		var inside := false
		for o in origins:
			if WorldLayout.flat_distance(c, o[0]) <= o[1]:
				inside = true
				break
		var i := soil.index_at(c)
		if not inside or roots.cell_lengths.has(i):
			continue
		var score := soil.water(i) * 0.8 + soil.nutrients(i) * 1.2 - d * 0.6
		if score > best_score:
			best_score = score
			best_from = from
			best_cell = i
	if best_from >= 0:
		main.try_grow_root(best_from, soil.cell_center(best_cell))


static func buy_skills(tree: TreeState) -> void:
	for id in SKILL_ORDER:
		if tree.skills.buy(id):
			return


## Pushes a root from the point nearest the village toward it, sprouting an offshoot when the
## tip reaches the edge of what its trunk can feed.
static func explore(main, tree: TreeState, roots: RootNetwork) -> void:
	var goal := WorldLayout.VILLAGE_CENTER
	var tip := roots.nearest_point(goal, 1000.0)
	if tip < 0:
		return
	var p := roots.points[tip]
	if tree.skills.has("offshoot") and tree.energy > main.OFFSHOOT_COST.x + 10.0:
		var far := true
		for o in main.origins():
			if WorldLayout.flat_distance(p, o[0]) < o[1] - 2.0:
				far = false
		if far:
			main.plant_offshoot(p)
			return
	if tree.energy > tree.energy_cap() * 0.35:
		var dir := (goal - p)
		dir.y = 0.0
		main.try_grow_root(tip, p + dir.normalized() * 10.0)
