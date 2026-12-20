extends SceneTree
## Headless check of the Seeking Roots skill: roots grow on their own toward soil the tree needs,
## branch off roots other than the newest tip, keep half the energy for the player, stay in reach,
## stop when switched off, and grow faster with more levels.
## Run: godot --headless --path . --script res://tests/seeking_roots_test.gd

const DT := 0.1

var _main: Node
var _fails := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	tree.auto_grow = false  # Keep the trunk from spending the energy, so only the roots use it.
	tree.height = 6.0
	tree.stage = 2
	var reach := tree.root_reach()
	print("reach at 6 m: %.1f m (was %.1f before the change)" % [reach, (4.0 + 6.0 * 4.0)])

	# Without the skill nothing grows.
	var r0 := _run(0, 120.0)
	_check(r0[0] < 0.01, "no growth without the skill (%.2f m)" % r0[0])

	tree.skills.levels["seeking_roots"] = 1
	var start_points := roots.points.size()
	var r1 := _run(1, 600.0)
	print("level 1: %.1f m in 10 min, lowest energy %.0f%% of the store" % [r1[0], r1[1] * 100.0])
	_check(r1[0] > 5.0, "level 1 grows roots on its own")
	_check(r1[1] >= SeekingRoots.SPARE - 0.02, "keeps at least half the energy")
	var branched := false
	var outside := 0
	for i in range(start_points, roots.points.size()):
		var parent := roots.parents[i]
		if parent != i - 1 and parent != 0:  # A new stroke that starts partway along an older root.
			branched = true
		if not _main._clamp_to_reach(roots.points[i], roots.points[i]).is_equal_approx(roots.points[i]):
			outside += 1
	_check(branched, "new roots branch off older roots, not only the trunk")
	_check(outside == 0, "every new root is inside reach (%d outside)" % outside)

	# Short of energy: it stops at half the store and leaves the rest to the player.
	tree.energy = tree.energy_cap() * 0.53
	var poor := _run(1, 120.0, false, false)
	_check(tree.energy >= tree.energy_cap() * (SeekingRoots.SPARE - 0.001),
		"never spends below half the energy store (%.0f%% left)" % (tree.energy / tree.energy_cap() * 100.0))

	tree.seeking_roots = false
	var off := _run(1, 120.0)
	_check(off[0] < 0.01, "R off stops it (%.2f m)" % off[0])
	tree.seeking_roots = true

	tree.skills.levels["seeking_roots"] = 3
	var r3 := _run(3, 600.0)
	print("level 3: %.1f m in 10 min" % r3[0])
	_check(r3[0] > r1[0] * 1.5, "level 3 grows faster than level 1")

	# Stores full: it rests.
	var rest := _run(3, 60.0, true)
	_check(rest[0] < 0.01, "rests while water and nutrients are full (%.2f m)" % rest[0])

	_mesh_cost(roots)
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	return true


## Plays `seconds` of game time with plenty of energy and half-empty stores. Returns
## [meters grown by Seeking Roots, lowest energy as a share of the store].
func _run(_level: int, seconds: float, full := false, refill := true) -> Array:
	var tree: TreeState = _main.tree
	var before: float = _main.seeking.grown
	var lowest := 1.0
	for s in int(seconds / DT):
		if refill and s % 50 == 0:
			tree.energy = maxf(tree.energy, tree.energy_cap() * 0.9)
		if full:
			tree.water = tree.water_cap()
			tree.nutrients = tree.nutrient_cap()
		else:
			tree.water = minf(tree.water, tree.water_cap() * 0.5)
			tree.nutrients = minf(tree.nutrients, tree.nutrient_cap() * 0.5)
		var before_e := tree.energy
		_main.seeking.sim_step(DT)
		if tree.energy < before_e:
			lowest = minf(lowest, tree.energy / tree.energy_cap())
	return [_main.seeking.grown - before, lowest]


## Growing one more root into a big network must stay cheap: it redraws a square or two, and only
## when the roots are on screen. Afterwards the drawing must match a full redraw.
func _mesh_cost(roots: RootNetwork) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	while roots.points.size() < 4500:
		var from := rng.randi_range(0, roots.points.size() - 1)
		var a := rng.randf() * TAU
		roots.add_stroke(from, roots.points[from] + Vector3(cos(a), 0, sin(a)) * 6.0, 6.0)
	roots.visible = true
	roots.flush_mesh()
	var t0 := Time.get_ticks_usec()
	var worst := 0
	for k in 40:
		var from := rng.randi_range(0, roots.points.size() - 1)
		var a := rng.randf() * TAU
		var t := Time.get_ticks_usec()
		roots.add_stroke(from, roots.points[from] + Vector3(cos(a), 0, sin(a)) * 2.0, 2.0)
		roots._process(0.1)  # One frame in root view.
		worst = maxi(worst, Time.get_ticks_usec() - t)
	var avg := (Time.get_ticks_usec() - t0) / 40.0 / 1000.0
	print("one root into %d points, drawn: %.1f ms on average, %.1f ms at worst" % [roots.points.size(), avg, worst / 1000.0])
	_check(avg < 6.0 and worst < 25000, "growing a root into a big network stays cheap")
	roots.flush_mesh()
	var verts_now := _vertex_count(roots)
	roots.load_points(roots.points, roots.parents, roots.leftovers)
	roots.flush_mesh()
	_check(verts_now == _vertex_count(roots), "drawing matches a full redraw (%d vs %d vertices)" % [verts_now, _vertex_count(roots)])


func _vertex_count(roots: RootNetwork) -> int:
	var n := 0
	for c in roots.get_children():
		if c is MeshInstance3D and c.mesh != null and not c.is_queued_for_deletion():
			n += c.mesh.surface_get_array_len(0)
	return n
