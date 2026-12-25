extends SceneTree
## Renders the Blender-built people (.glb) under the game's lighting, on their own and next to the
## old in-game bodies, to judge them before they go into the game. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/people_preview.gd -- <glb_dir> <out_dir>

const NAMES := ["farmer", "farmer_woman", "woodcutter", "smith", "guard", "herbalist", "elder", "child", "merchant"]
## The old body each new one replaces: [job, female].
const OLD := [[0, false], [0, true], [1, false], [3, false], [8, false], [2, true], [4, false], [5, false], [7, false]]

var _cam := Camera3D.new()
var _sun := DirectionalLight3D.new()
var _new: Array[Node3D] = []
var _old: Array[Node3D] = []
var _shots := []
var _frame := 0
var _out := ""


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	_out = args[1]
	root.msaa_3d = Viewport.MSAA_4X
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
	var sun := _sun
	sun.rotation = Vector3(-0.68, 0.42, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.0
	sun.directional_shadow_max_distance = 30.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.45, 0.22)
	gm.roughness = 1.0
	ground.material_override = gm
	world.add_child(ground)
	world.add_child(_cam)

	var mat := VillagerView.shared_material()  # The same material the game draws people with.
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in NAMES.size():
		var n := _load_glb("%s/%s.glb" % [args[0], NAMES[i]], mat)
		if NAMES[i] == "child":
			n.scale = Vector3.ONE * 0.68
		world.add_child(n)
		_new.append(n)
		var v := Villager.new()
		v.id = i
		v.job = OLD[i][0]
		v.first_name = Names.FEMALE[0] if OLD[i][1] else Names.MALE[0]
		var view := VillagerView.new()
		world.add_child(view)
		view.setup(v, rng)
		_old.append(view)

	# [name, camera, look at, lens fov, layout]
	_shots = [
		["lineup", Vector3(0, 2.0, 7.4), Vector3(0, 0.72, 0), 42.0, "line"],
		["close_1", Vector3(0.0, 1.45, 3.1), Vector3(0, 0.78, 0), 40.0, "three:0"],
		["close_2", Vector3(0.0, 1.45, 3.1), Vector3(0, 0.78, 0), 40.0, "three:3"],
		["close_3", Vector3(0.0, 1.45, 3.1), Vector3(0, 0.78, 0), 40.0, "three:6"],
		["faces", Vector3(0.0, 1.38, 1.5), Vector3(0, 1.22, 0), 34.0, "three_face"],
		["before_after", Vector3(0, 1.9, 5.2), Vector3(0, 0.72, 0), 40.0, "compare"],
		["from_above", Vector3(0, 9.0, 8.5), Vector3(0, 0.4, 0), 36.0, "group"],
	]


func _load_glb(path: String, mat: Material) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	assert(err == OK, path)
	var scene: Node3D = doc.generate_scene(state)
	for c in scene.find_children("*", "MeshInstance3D", true, false):
		c.mesh = _game_mesh(c.mesh)
		c.material_override = mat
	return scene


## glTF stores vertex colours linear; the game's material expects sRGB ones.
func _game_mesh(m: Mesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	for i in m.get_surface_count():
		var arrays: Array = m.surface_get_arrays(i)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for k in colors.size():
			colors[k] = colors[k].linear_to_srgb()
		arrays[Mesh.ARRAY_COLOR] = colors
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func _lay_out(layout: String) -> void:
	for n in _new + _old:
		n.visible = false
		n.rotation = Vector3.ZERO
	if layout == "line":
		for i in NAMES.size():
			_put(_new[i], Vector3((i - 4) * 0.66, 0, 0), 0.25)
	elif layout.begins_with("three:"):
		var first := int(layout.split(":")[1])
		for k in 3:
			_put(_new[first + k], Vector3((k - 1) * 0.78, 0, 0), 0.38)
	elif layout == "three_face":
		for k in 3:
			_put(_new[[1, 3, 5][k]], Vector3((k - 1) * 0.42, 0, 0), 0.3)
	elif layout == "compare":  # Old on the left of each pair, new on the right.
		var picks := [0, 1, 4, 5]
		for k in 4:
			var x := (k - 1.5) * 1.45
			_put(_old[picks[k]], Vector3(x - 0.3, 0, 0), 0.3)
			_put(_new[picks[k]], Vector3(x + 0.3, 0, 0), 0.3)
	else:
		for i in NAMES.size() * 3:
			var j := i % NAMES.size()
			var n: Node3D = _new[j].duplicate() if i >= NAMES.size() else _new[j]
			if i >= NAMES.size():
				root.get_child(0).add_child(n)
			_put(n, Vector3((i % 7 - 3) * 0.95 + (i % 3) * 0.2, 0, (i / 7 - 1.5) * 1.1 + (i % 2) * 0.3), i * 2.4)


func _put(n: Node3D, at: Vector3, turn: float) -> void:
	n.visible = true
	n.position = at
	n.rotation.y = turn


func _process(_delta: float) -> bool:
	_frame += 1
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	var phase := _frame % 8
	if phase == 1:
		_lay_out(shot[4])
		_cam.position = shot[1]
		_cam.fov = shot[3]
		_cam.look_at(shot[2])
		_sun.shadow_enabled = shot[0] != "faces"  # Shadow maps are too coarse for a face this close.
	elif phase == 7:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, shot[0]])
		_shots.pop_front()
	return false
