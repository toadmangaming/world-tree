extends SceneTree
## Renders the figures from tools/blender/figures.py, new (front) beside the bodies the game still
## uses for them (behind). Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/figures_preview.gd -- <glb_dir> <out_dir>

const NAMES := ["zealot", "levy", "warden", "gatherer", "bandit", "surveyor", "woodsman", "witch_hunter"]

var _cam := Camera3D.new()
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
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.66, 0.72, 0.76)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.72)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.68, 0.42, 0)
	sun.light_energy = 1.2
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 30.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.45, 0.22)
	ground.material_override = gm
	world.add_child(ground)
	world.add_child(_cam)

	var old_meshes := {"zealot": Church._zealot_mesh(), "levy": Wardens._levy_soldier_mesh(),
		"warden": Wardens._warden_mesh(), "gatherer": Threats._mesh_for("gatherers"),
		"bandit": Threats._mesh_for("bandits"), "surveyor": Threats._mesh_for("surveyor"),
		"woodsman": Threats._mesh_for("woodsmen"), "witch_hunter": Threats._mesh_for("hunter")}
	for name: String in NAMES:
		var n := MeshInstance3D.new()
		n.mesh = _load_glb("%s/%s.glb" % [args[0], name])
		var o := MeshInstance3D.new()
		o.mesh = old_meshes[name]
		for mi: MeshInstance3D in [n, o]:
			mi.material_override = VillagerView.shared_material()
			world.add_child(mi)
		_new.append(n)
		_old.append(o)
	_shots = [["figures_church", [0, 1, 2]], ["figures_raiders", [3, 4, 5]], ["figures_raiders_2", [6, 7]]]


## glTF stores vertex colours linear; the game's material expects sRGB ones.
func _load_glb(path: String) -> ArrayMesh:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	assert(doc.append_from_file(path, state) == OK, path)
	var scene: Node = doc.generate_scene(state)
	var source: Mesh = (scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	var arrays := source.surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for k in colors.size():
		colors[k] = Color(colors[k].linear_to_srgb(), 1.0)
	arrays[Mesh.ARRAY_COLOR] = colors
	scene.free()
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func _process(_delta: float) -> bool:
	_frame += 1
	if _shots.is_empty():
		return true
	var phase := _frame % 8
	if phase == 1:
		var picks: Array = _shots[0][1]
		for i in NAMES.size():
			_new[i].visible = i in picks
			_old[i].visible = i in picks
		for k in picks.size():
			var x := (k - (picks.size() - 1) / 2.0) * 1.7
			_old[picks[k]].position = Vector3(x - 0.45, 0, -0.5)
			_new[picks[k]].position = Vector3(x + 0.35, 0, 0.1)
			_old[picks[k]].rotation.y = 0.35
			_new[picks[k]].rotation.y = 0.35
		var tall: bool = 2 in picks
		_cam.fov = 38.0
		_cam.look_at_from_position(Vector3(0, 2.3, 6.6 if tall else 5.4), Vector3(0, 1.05 if tall else 0.85, 0))
	elif phase == 7:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, _shots[0][0]])
		_shots.pop_front()
	return false
