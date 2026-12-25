extends SceneTree
## Renders the Blender animals (.glb) next to the ones the game draws now, to judge them before
## they go in. Old on the left of each pair, new on the right. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/animals_preview.gd -- <glb_dir> <out_dir>

var _new := {}
var _old := {}
var _cam := Camera3D.new()
var _frame := 0
## One picture per animal (name, camera distance, height looked at), old left and new right.
var _shots := [
	["deer", 4.3, 0.75],
	["boar", 3.3, 0.4],
	["sheep", 3.3, 0.5],
	["wolf", 3.8, 0.45],
	["ox", 6.6, 0.9],
	["wagon", 9.0, 0.9],
]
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
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.75, 0.5, 0)
	sun.light_energy = 0.8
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
	_cam.fov = 36.0

	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var wagon: Node3D = VillageBuilder.wagon()
	var old := {"deer": Threats._mesh_for("deer"), "boar": Threats._mesh_for("boars"),
		"sheep": VillageBuilder.sheep([Vector3.ZERO], rng).mesh, "wolf": Petitions._wolf(0),
		"ox": _split((wagon.get_child(0) as MeshInstance3D).mesh, true)}
	for name: String in old:
		var n := MeshInstance3D.new()
		n.mesh = _load_glb("%s/%s.glb" % [args[0], name])
		n.material_override = VillagerView.shared_material()
		world.add_child(n)
		_new[name] = n
		var o := MeshInstance3D.new()
		o.mesh = old[name]
		o.material_override = VillagerView.shared_material()
		world.add_child(o)
		_old[name] = o
	var cart := MeshInstance3D.new()  # The wagon without its old ox, to show the new one hitched.
	cart.mesh = _split((wagon.get_child(0) as MeshInstance3D).mesh, false)
	cart.material_override = VillagerView.shared_material()
	world.add_child(cart)
	_old["wagon"] = cart


## The old ox is built into the wagon's mesh: `ox` takes just its triangles (moved to the
## origin), otherwise everything else.
func _split(mesh: Mesh, ox: bool) -> ArrayMesh:
	var a := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var index := PackedInt32Array()
	if a[Mesh.ARRAY_INDEX] != null:
		index = a[Mesh.ARRAY_INDEX]
	if index.is_empty():
		index = PackedInt32Array(range(verts.size()))
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	for t in range(0, index.size(), 3):
		var mid := (verts[index[t]] + verts[index[t + 1]] + verts[index[t + 2]]) / 3.0
		var pole := range(3).all(func(k: int) -> bool:
			var p := verts[index[t + k]]
			return absf(p.x) <= 0.051 and p.y >= 0.69 and p.y <= 0.81)
		if (mid.z > 2.35 and not pole) != ox:
			continue
		for k in 3:
			var i := index[t + k]
			v.append(verts[i] - Vector3(0, 0, 3.4 if ox else 0.0))
			n.append(normals[i])
			c.append(colors[i])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = v
	out[Mesh.ARRAY_NORMAL] = n
	out[Mesh.ARRAY_COLOR] = c
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return result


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
		for key: String in _new:
			_new[key].visible = key == name or (name == "wagon" and key == "ox")
		var d: float = shot[1]
		var apart := d * 0.23
		if name == "wagon":
			_old[name].position = Vector3.ZERO
			_old[name].rotation.y = 1.0
			_new["ox"].position = Vector3(0, 0, 3.4).rotated(Vector3.UP, 1.0)
			_new["ox"].rotation.y = 1.0
			# Centre the pair (wagon at z 0, ox at z 3.4) in the picture.
			var shift := Vector3(0, 0, 1.7).rotated(Vector3.UP, 1.0)
			_old[name].position -= shift
			_new["ox"].position -= shift
		else:
			# Turned three quarters, so the side and the face both show.
			_old[name].position = Vector3(-apart, 0, 0)
			_new[name].position = Vector3(apart, 0, 0)
			_old[name].rotation.y = 0.9
			_new[name].rotation.y = 0.9
		var h: float = shot[2]
		_cam.look_at_from_position(Vector3(0, h + d * 0.36, d), Vector3(0, h, 0))
	elif phase == 7:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, "animal_" + _shots[0][0]])
		_shots.pop_front()
	return false
