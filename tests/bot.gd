extends RefCounted
## A simple player used by the headless tests: grows roots toward the richest nearby soil.


static func maybe_grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var needy := tree.hydration < 0.95 or tree.water < tree.water_cap() * 0.4 \
		or tree.nutrients < tree.growth_cost_per_meter().y * 0.5 or tree.energy > tree.energy_cap() * 0.8
	if needy and tree.energy > 4.0:
		grow_root(main, tree, soil, roots)


static func grow_root(main, tree: TreeState, soil: Soil, roots: RootNetwork) -> void:
	var reach := tree.root_reach()
	var best := -1
	var best_score := -INF
	for i in soil.water.size():
		var c := soil.cell_center(i)
		if Vector2(c.x, c.z).length() > reach or roots.cell_lengths.has(i):
			continue
		var near := roots.nearest_point(c, 50.0)
		var d := Vector2(c.x - roots.points[near].x, c.z - roots.points[near].z).length()
		var score := soil.water[i] * 0.8 + soil.nutrients[i] * 1.2 - d * 0.6
		if score > best_score:
			best_score = score
			best = i
	if best >= 0:
		var c := soil.cell_center(best)
		main.try_grow_root(roots.nearest_point(c, 50.0), c)
