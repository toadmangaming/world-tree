extends SceneTree
## Renders the Blender buildings (.glb) next to the ones the game draws now, to judge them before
## they go in. Old on the left, new on the right. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/buildings_preview.gd -- <glb_dir> <out_dir>

## name, camera distance, height looked at, gap between the pair.
var _shots := [
	["longhouse", 24.0, 1.8, 5.6],
	["cottage", 18.0, 1.6, 4.0],
	["smithy", 18.0, 1.6, 4.0],
	["well", 9.0, 1.2, 1.9],
	["church", 56.0, 4.0, 12.5],
]
var _old := {}
var _new := {}
var _cam := Camera3D.new()
var _sun := DirectionalLight3D.new()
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
	env.ambient_light_color = Color(0.5, 0.55, 0.62)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	_sun.rotation = Vector3(-0.75, 0.55, 0)
	_sun.light_energy = 0.9
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 110.0
	world.add_child(_sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.45, 0.22)
	ground.material_override = gm
	world.add_child(ground)
	world.add_child(_cam)
	_cam.fov = 34.0

	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var old := {"longhouse": VillageBuilder.house(rng, true), "cottage": VillageBuilder.house(rng, false),
		"smithy": VillageBuilder.smithy(rng), "well": VillageBuilder.well(), "church": VillageBuilder.church()}
	for name: String in old:
		var o: Node3D = old[name]
		for mi: MeshInstance3D in o.find_children("*", "MeshInstance3D", true, false):
			mi.material_override = VillagerView.shared_material()
		world.add_child(o)
		_old[name] = o
		var n := MeshInstance3D.new()
		n.mesh = _load_glb("%s/%s.glb" % [args[0], name])
		n.material_override = VillagerView.shared_material()
		world.add_child(n)
		_new[name] = n


## glTF stores vertex colours linear; the game's material expects sRGB ones.
func _load_glb(path: String) -> ArrayMesh:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	assert(err == OK, path)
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
		var shot: Array = _shots[0]
		var name: String = shot[0]
		for key: String in _old:
			_old[key].visible = key == name
			_new[key].visible = key == name
		var d: float = shot[1]
		var gap: float = shot[3]
		_old[name].position = Vector3(-gap, 0, 0)
		_new[name].position = Vector3(gap, 0, 0)
		_old[name].rotation.y = 0.55
		_new[name].rotation.y = 0.55
		var h: float = shot[2]
		_cam.look_at_from_position(Vector3(0, h + d * 0.42, d), Vector3(0, h, 0))
	elif phase == 7:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, _shots[0][0]])
		_shots.pop_front()
	return false
