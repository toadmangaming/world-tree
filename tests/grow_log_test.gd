extends SceneTree
## Checks that the soil's drinking groups and the dangers' shares, kept up to date from the roots'
## grow log as roots are added, match what a full count from scratch gives, including after roots
## are taken away.
## Run: godot --headless --path . --script res://tests/grow_log_test.gd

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
	var roots: RootNetwork = _main.roots
	var soil: Soil = _main.soil
	var hz: Hazards = _main.hazards
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	# Long roots out in every direction (past the wild patches 2.5-3 km out), then branches.
	for k in 16:
		var a := TAU * k / 16.0
		roots.add_stroke(0, Vector3(cos(a), 0, sin(a)) * 3200.0, 3200.0)
	for step in 6:
		for j in 40:
			var from := rng.randi() % roots.points.size()
			var p := roots.points[from] + Vector3(rng.randf_range(-60, 60), 0, rng.randf_range(-60, 60))
			roots.add_stroke(from, p, 60.0)
		soil.absorb_roots(roots, 0.06, 0.03, 0.1, 1e9, 1e9)
		hz.sim_step(0.01, 1.0, true)
		_compare(soil, roots, hz, "after growth round %d" % step)
	# Fire takes some away: everything is counted again.
	roots.cut_area(roots.points[roots.points.size() / 2], 200.0, [])
	soil.absorb_roots(roots, 0.06, 0.03, 0.1, 1e9, 1e9)
	hz.sim_step(0.01, 1.0, true)
	_compare(soil, roots, hz, "after roots were cut")
	print("%d root points, %d cells, dangers %s" % [roots.points.size(), roots.cell_lengths.size(), hz.share])
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	return true


func _compare(soil: Soil, roots: RootNetwork, hz: Hazards, when: String) -> void:
	var cells := 0
	var meters := 0.0
	var bad := 0
	for g: Array in soil._ab_groups:
		var slots: PackedInt32Array = g[0]
		var m: PackedFloat32Array = g[1]
		cells += slots.size()
		for x in m:
			meters += x
	var want := 0.0
	for id in roots.cell_lengths:
		want += roots.cell_lengths[id]
	_check(cells == roots.cell_lengths.size() and absf(meters - want) < 0.01 * want, "soil groups match the roots %s (%d/%d cells, %.1f/%.1f m)" % [when, cells, roots.cell_lengths.size(), meters, want])
	var inc := hz.share.duplicate()
	hz._resets = -1
	hz._version = -1
	hz._refresh()
	for d in hz.share:
		if absf(float(inc.get(d, 0.0)) - float(hz.share[d])) > 1e-4:
			bad += 1
	_check(bad == 0 and inc.size() == hz.share.size(), "danger shares match a full count %s" % when)
