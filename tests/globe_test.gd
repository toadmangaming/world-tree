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

	# Only places the roots have reached are shown: none yet.
	var cap: Dictionary = _main.terrain.heights.settlements.capital
	g.open_now()
	var labels: Array = g._labels.map(func(l: Label3D): return l.text)
	_check(labels == ["Your tree"] and g._dots.size() == 1, "with roots only at home, the globe shows just the tree (%s)" % [labels])
	_check(int(g._planet_mat.get_shader_parameter("light_count")) == 0, "and no lights")
	g.close()
	for i in 100:
		g._process(0.02)
	# Roots out to the capital: now it shows, named, with its lights.
	var roots: RootNetwork = _main.roots
	var c: Vector2 = cap["pos"]
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 100.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	roots.load_points(pts, parents)
	_main.town_life.sim_step(TownLife.CHECK_EVERY + 0.1)
	var reached: int = _main.town_life.towns.size()
	print("places reached on the way: %d" % reached)
	_check(_main.town_life.towns.has(cap["id"]), "roots reach %s" % cap["name"])

	# Opening with M, closing again.
	var rig: CameraRig = _main.rig
	_key(KEY_M)
	_check(g.is_open and rig.frozen, "M opens the globe and freezes the ground camera")
	for i in 100:
		g._process(0.02)
	_check(g._rect.modulate.a > 0.99 and absf(g._dist - GlobeView.HOME_DIST) < 50.0, "it pulls back to the whole planet (%.0f km out)" % (g._dist - GlobeView.R))
	labels = g._labels.map(func(l: Label3D): return l.text)
	print("labels: %s" % [labels])
	_check(labels.has("Your tree") and labels.has(cap["name"]), "the tree and %s are marked" % cap["name"])
	_check(g._dots.size() == reached + 1, "a marker for each place the roots reached, nothing else")
	_check(int(g._planet_mat.get_shader_parameter("light_count")) == mini(reached, GlobeView.MAX_LIGHTS), "lights only there")
	# Clicking the capital's marker dives down to it.
	var cp3 := GlobeView.to_globe(c.x, c.y, 2.0)
	g._dist = GlobeView.R * 1.2
	g._goal_dist = g._dist
	g._place_camera()
	var where := g.pick(g._cam.unproject_position(cp3) + Vector2(3, -2))
	_check(where.distance_to(c) < 1.0, "a click on %s's marker picks it" % cap["name"])
	_check(g.pick(Vector2(5, 5)) == Vector2.INF, "a click on empty land picks nothing")
	g.dive(where)
	for i in 100:
		g._process(0.02)
	_check(not g.is_open and Vector2(rig.target_x, rig.target_z).distance_to(c) < 1.0, "and the camera lands there")
	# Roots only at the city's edge: diving to it lands on the nearest root, not the dark middle.
	var short_pts := PackedVector3Array()
	var short_parents := PackedInt32Array()
	for k in pts.size():
		if Vector2(pts[k].x, pts[k].z).distance_to(c) > 1500.0:
			short_pts.append(pts[k])
			short_parents.append(parents[k])
	roots.load_points(short_pts, short_parents)
	var edge := Vector2(short_pts[short_pts.size() - 1].x, short_pts[short_pts.size() - 1].z)
	g.open_now()
	g.dive(c)
	for i in 100:
		g._process(0.02)
	var landed := Vector2(rig.target_x, rig.target_z)
	_check(landed.distance_to(edge) < 1.0, "with roots only at its edge, a dive to %s lands on the last root (%.0f m from the middle)" % [cap["name"], landed.distance_to(c)])
	roots.load_points(pts, parents)
	g.dive(Vector2(6, 4))  # (Closed already: just puts the camera home.)
	_key(KEY_M)
	for i in 100:
		g._process(0.02)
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
