extends RefCounted
## A simple player used by the headless tests: grows roots toward the richest nearby soil,
## spends skill points, and (when `explore` is on) chains offshoots down toward the village.

const SKILL_ORDER := ["long_roots", "offshoot", "deep_roots", "broad_leaves", "long_roots", "listening_roots",
	"sweet_fruit", "root_runners", "long_roots", "broad_leaves", "soothing_sap", "ironbark"]


static func maybe_grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var needy := tree.hydration < 0.95 or tree.water < tree.water_cap() * 0.4 \
		or tree.nutrients < tree.growth_cost_per_meter().y * 0.5 or tree.energy > tree.energy_cap() * 0.8
	if needy and tree.energy > 4.0:
		grow_root(main, tree, soil, roots)


static func grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var origins: Array = main.origins()
	var best := -1
	var best_score := -INF
	for i in soil.water.size():
		var c := soil.cell_center(i)
		if roots.cell_lengths.has(i):
			continue
		var inside := false
		for o in origins:
			if WorldLayout.flat_distance(c, o[0]) <= o[1]:
				inside = true
				break
		if not inside:
			continue
		var near := roots.nearest_point(c, 50.0)
		if near < 0:
			continue
		var d := Vector2(c.x - roots.points[near].x, c.z - roots.points[near].z).length()
		var score := soil.water[i] * 0.8 + soil.nutrients[i] * 1.2 - d * 0.6
		if score > best_score:
			best_score = score
			best = i
	if best >= 0:
		var c := soil.cell_center(best)
		main.try_grow_root(roots.nearest_point(c, 50.0), c)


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
