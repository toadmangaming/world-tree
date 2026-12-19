extends SceneTree
## Lays every model out in daylight on a flat field and saves close-up shots, to check how they look.
## Also prints triangle counts. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/model_gallery.gd -- <out_dir>

var _frame := 0
var _cam := Camera3D.new()
var _shots := []
var _out := "user://"
var _tris := {}
var _trees: Array[TreeVisual] = []


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_out = args[0]
	var img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	FogShading.fog_texture = ImageTexture.create_from_image(img)
	FogShading.set_window(Vector2(-512, -512), 1024.0)

	var world := Node3D.new()
	root.add_child(world)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.5, 0.75)
	sky_mat.sky_horizon_color = Color(0.72, 0.75, 0.72)
	sky_mat.ground_horizon_color = Color(0.5, 0.5, 0.45)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.95, 0.9, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	world.add_child(sun)

	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	ground.mesh = plane
	ground.material_override = FogShading.make(Color(0.36, 0.5, 0.22), 1.0)
	world.add_child(ground)
	world.add_child(_cam)

	# The world tree at a few heights.
	var heights := [0.5, 1.5, 4.0, 8.0, 14.0]
	var x := -20.0
	for h: float in heights:
		var tv := TreeVisual.new()
		world.add_child(tv)
		tv.position = Vector3(x, 0, -40)
		tv.set_meta("h", h)
		_trees.append(tv)
		x += maxf(h * 1.3, 4.0) + 4.0

	# Forest, rocks and grass from Decor's own meshes.
	var decor := Decor.new()
	world.add_child(decor)
	decor.gallery(Vector3(0, 0, 0))
	for c in decor.get_children():
		if c is MultiMeshInstance3D:
			_tris[c.name] = _mesh_tris(c.multimesh.mesh)

	# Buildings.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var row := [
		["longhouse", VillageBuilder.house(rng, true)],
		["cot", VillageBuilder.house(rng, false)],
		["alehouse", VillageBuilder.alehouse(rng)],
		["smithy", VillageBuilder.smithy(rng)],
		["well", VillageBuilder.well()],
		["wagon", VillageBuilder.wagon()],
	]
	x = -14.0
	for item in row:
		var n: Node3D = item[1]
		world.add_child(n)
		n.position = Vector3(x, 0, 40)
		_count(item[0], n)
		x += 11.0
	var big := [["church", VillageBuilder.church()], ["manor", VillageBuilder.manor()], ["barn", VillageBuilder.barn(rng)]]
	x = -20.0
	for item in big:
		var n: Node3D = item[1]
		world.add_child(n)
		n.position = Vector3(x, 0, 65)
		_count(item[0], n)
		x += 24.0
	var pts := [Vector3(40, 0, 60), Vector3(42, 0, 62), Vector3(39, 0, 64)]
	var sheep := VillageBuilder.sheep(pts, rng)
	world.add_child(sheep)
	_count("sheep x3", sheep)
	var stacks := VillageBuilder.haystacks([Vector3(46, 0, 58)])
	world.add_child(stacks)
	_count("haystack", stacks)

	# One villager of each job.
	for k in Villager.Job.size() * 2:
		var j := k % Villager.Job.size()
		var v := Villager.new()
		v.job = j
		v.first_name = Names.FEMALE[0] if k >= Villager.Job.size() else Names.MALE[0]
		v.pos = Vector3(-6.0 + j * 1.5, 0, 52.0 + 2.0 * (k / Villager.Job.size()))
		var view := VillagerView.new()
		world.add_child(view)
		view.setup(v, rng)
		view.position = v.pos
		_count("villager_%s_%d" % [Villager.JOB_NAMES[j], k], view)


	_shots = [
		["g_trees", Vector3(-2, 7, -18), Vector3(-2, 4, -40)],
		["g_forest", Vector3(0, 16, 26), Vector3(0, 3, 0)],
		["g_houses", Vector3(8, 10, 53), Vector3(4, 1.5, 40)],
		["g_house_close", Vector3(-6, 5, 50), Vector3(-10, 1.8, 40)],
		["g_big", Vector3(10, 22, 92), Vector3(4, 3, 65)],
		["g_church", Vector3(-8, 10, 84), Vector3(-19, 4, 65)],
		["g_people", Vector3(0, 2.6, 58.5), Vector3(0, 0.8, 53)],
		["g_people_close", Vector3(-3.5, 1.6, 56.2), Vector3(-3.5, 1.0, 53)],
		["g_wagon", Vector3(46, 4, 47), Vector3(41, 1, 40)],
	]


func _mesh_tris(m: Mesh) -> int:
	if m == null:
		return 0
	var t := 0
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var idx = a[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx != null and idx.size() > 0 else a[Mesh.ARRAY_VERTEX].size()) / 3
	return t


func _count(label: String, n: Node) -> void:
	var t := 0
	var calls := 0
	var stack := [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D and c.mesh != null:
			t += _mesh_tris(c.mesh)
			calls += c.mesh.get_surface_count()
		stack.append_array(c.get_children())
	_tris[label + " (%d draw)" % calls] = t


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 1:
		for tv in _trees:
			var h: float = tv.get_meta("h")
			tv.show_height(h, 100.0)
			_count("world_tree_%.1fm" % h, tv)
		for k in _tris:
			print("TRIS %-30s %d" % [k, _tris[k]])
	if _shots.is_empty():
		return true
	var phase := _frame % 12
	var shot: Array = _shots[0]
	if phase == 1:
		_cam.position = shot[1]
		_cam.look_at(shot[2])
	elif phase == 11:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, shot[0]])
		_shots.pop_front()
	return false
