extends SceneTree
## Headless check of the planet view: the globe mesh is built (on a worker) from the same world,
## about half of it sea and the spawn on land; M opens and closes it, opening freezes the ground
## camera and closing gives it back; scrolling out at the farthest zoom opens it; markers show the
## tree and the capital with its name; dragging turns it.
## Run: godot --headless --path . --script res://tests/globe_test.gd

var _main: Node
var _ok := true


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var g: GlobeView = _main.globe
	var t0 := Time.get_ticks_msec()
	var faces := GlobeView.build_faces(_main.terrain.heights, 24)
	print("small globe built in %d ms (%d triangles)" % [Time.get_ticks_msec() - t0, faces.reduce(func(n, f): return n + (f[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3, 0)])
	t0 = Time.get_ticks_msec()
	g.finish_build()
	print("waited %d ms for the full globe" % [Time.get_ticks_msec() - t0])
	_check(g.ready_mesh and g._planet.mesh != null, "the globe mesh is built")
	if not g.ready_mesh:
		return _done()
	_check(g._planet.mesh.get_surface_count() == 6, "six cube faces, uploaded one at a time")
	var verts := PackedVector3Array()
	var hs := PackedVector2Array()
	for si in g._planet.mesh.get_surface_count():
		var a := g._planet.mesh.surface_get_arrays(si)
		verts.append_array(a[Mesh.ARRAY_VERTEX])
		hs.append_array(a[Mesh.ARRAY_TEX_UV])
	var land := 0
	var best := -1.0
	var top_land := 0.0
	for i in range(0, verts.size(), 3):
		if hs[i].x >= 0.0:
			land += 1
		var d := verts[i].normalized().dot(Vector3.UP)
		if d > best:
			best = d
			top_land = 1.0 if hs[i].x >= 0.0 else 0.0
	var share := float(land) / (verts.size() / 3)
	print("%d triangles, %.0f%% land" % [verts.size() / 3, share * 100.0])
	_check(verts.size() / 3 == 6 * GlobeView.GRID * GlobeView.GRID * 2, "every face is there")
	_check(share > 0.35 and share < 0.65, "about half land, half sea")
	_check(top_land > 0.5, "the tree's home is on land")
	var r_min := INF
	var r_max := 0.0
	for v in verts:
		r_min = minf(r_min, v.length())
		r_max = maxf(r_max, v.length())
	print("radius %.0f .. %.0f km" % [r_min, r_max])
	_check(absf(r_min - GlobeView.R) < 1.0 and r_max < GlobeView.R * 1.03, "a round planet with exaggerated ranges")

	# Cities round the spawn, found on a worker; their lights go to the shader.
	t0 = Time.get_ticks_msec()
	g.finish_cities()
	print("%d cities found in %d ms; nearest: %s" % [g.cities.size(), Time.get_ticks_msec() - t0,
		g.cities.slice(0, 3).map(func(c): return "%s (%d people, %.0f km)" % [c["name"], c["people"], (c["pos"] as Vector2).length() / 1000.0])])
	_check(g.cities.size() >= 10, "cities are found round the tree")
	var lc: int = g._planet_mat.get_shader_parameter("light_count")
	_check(lc >= mini(g.cities.size(), GlobeView.MAX_LIGHTS - 2) and lc <= GlobeView.MAX_LIGHTS, "their lights are set (%d)" % lc)

	# Opening with M, closing again.
	var rig: CameraRig = _main.rig
	_key(KEY_M)
	_check(g.is_open and rig.frozen, "M opens the globe and freezes the ground camera")
	for i in 100:
		g._process(0.02)
	_check(g._rect.modulate.a > 0.99 and absf(g._dist - GlobeView.HOME_DIST) < 50.0, "it pulls back to the whole planet (%.0f km out)" % (g._dist - GlobeView.R))
	var labels: Array = g._labels.map(func(l: Label3D): return l.text)
	print("labels: %s" % [labels])
	var cap: Dictionary = _main.terrain.heights.settlements.capital
	_check(labels.has("Your tree") and labels.has(cap["name"]), "the tree and %s are marked" % cap["name"])
	_check(g._dots.size() >= g.cities.size() + 2, "every city has a marker")
	g._goal_dist = GlobeView.R * 1.3
	g._dist = g._goal_dist
	g._refresh_marks()
	labels = g._labels.map(func(l: Label3D): return l.text)
	_check(labels.has(g.cities[0]["name"]), "zoomed in, cities are named (%s)" % g.cities[0]["name"])
	var d0: Vector3 = g._dir
	g.turn(Vector2(200, 0))
	_check(g._dir.angle_to(d0) > 0.05, "dragging turns it")
	_key(KEY_M)
	for i in 100:
		g._process(0.02)
	_check(not g.is_open and not g._rect.visible and not rig.frozen, "M again dives back and gives the camera back")
	_check(g._dir.angle_to(g._home) < 0.01, "back where it was looking")

	# Scrolling out at the farthest zoom.
	rig.zoom_to(rig.max_distance)
	rig.distance = rig.max_distance
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	g._input(wheel)
	_check(g.is_open, "scrolling out past the farthest zoom opens it")
	g.close()
	for i in 100:
		g._process(0.02)
	rig.zoom_to(20.0)
	rig.distance = 20.0
	g._input(wheel)
	_check(not g.is_open, "scrolling out nearer in doesn't")
	return _done()


func _key(k: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.pressed = true
	_main.globe._input(e)


func _done() -> bool:
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
