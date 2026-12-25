extends SceneTree
## Times redrawing the roots of a big late-game network (about 12,000 pieces).
## Run: godot --headless --path . --script res://tests/roots_bench.gd

var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	var roots: RootNetwork = _main.roots
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	while roots.points.size() < 12000:
		var from := rng.randi_range(0, roots.points.size() - 1)
		var p := roots.points[from]
		var out := Vector2(p.x + rng.randf_range(-20, 20), p.z + rng.randf_range(-20, 20))
		roots.add_stroke(from, Vector3(out.x, 0, out.y), rng.randf_range(2.0, 8.0))
	roots._all_dirty = true
	roots.flush_mesh()  # The first pass also fills the caches.
	var t0 := Time.get_ticks_usec()
	roots._all_dirty = true
	roots.flush_mesh()
	var total := (Time.get_ticks_usec() - t0) / 1000.0
	var worst := 0.0
	var pieces := 0
	for key: Vector2i in roots._tile_pieces:
		t0 = Time.get_ticks_usec()
		roots._build_tile(key)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		if ms > worst:
			worst = ms
			pieces = roots._tile_pieces[key].size()
	var tris := 0
	for mi: MeshInstance3D in roots._tiles.values():
		var a := mi.mesh.surface_get_arrays(0)
		var index = a[Mesh.ARRAY_INDEX]
		tris += (index.size() if index != null and index.size() > 0 else a[Mesh.ARRAY_VERTEX].size()) / 3
	# Redrawing one square off the main thread, with the roots growing meanwhile.
	var key: Vector2i = roots._tile_pieces.keys()[0]
	t0 = Time.get_ticks_usec()
	roots._start_job(key)
	var start_ms := (Time.get_ticks_usec() - t0) / 1000.0
	for i in 200:
		var from := rng.randi_range(0, roots.points.size() - 1)
		roots.add_stroke(from, roots.points[from] + Vector3(3, 0, 2), 3.0)
	roots._finish_job()
	roots.flush_mesh()
	print("threaded redraw: %.1f ms on the main thread to start" % start_ms)
	print("points %d: full redraw %.0f ms, worst square %.0f ms (%d pieces), %d triangles" % [
		roots.points.size(), total, worst, pieces, tris])
	return true
