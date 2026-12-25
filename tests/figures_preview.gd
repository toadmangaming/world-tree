extends SceneTree
## Renders the story's figures (tools/blender/figures.py) as the game loads them: all of them, then
## their light versions. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/figures_preview.gd -- <out_dir>

const NAMES := ["zealot", "levy", "warden", "gatherer", "bandit", "surveyor", "woodsman", "witch_hunter"]

var _rows := {false: [], true: []}
var _frame := 0
var _shots := [["figures_all", false], ["figures_light", true]]
var _out := ""


func _initialize() -> void:
	_out = OS.get_cmdline_user_args()[0]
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
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 36.0
	cam.look_at_from_position(Vector3(0, 5.0, 8.6), Vector3(0, 0.8, 0))

	for i in NAMES.size():
		for light: bool in [false, true]:
			var mi := MeshInstance3D.new()
			mi.mesh = PeopleModels.figure_mesh(NAMES[i], light)
			mi.material_override = VillagerView.shared_material()
			mi.position = Vector3((i % 4 - 1.5) * 1.3, 0, (i / 4 - 0.5) * 1.9)
			mi.rotation.y = 0.3
			world.add_child(mi)
			_rows[light].append(mi)
			if NAMES[i] == "zealot":  # With the flame the game puts on the torch.
				var flame := MeshInstance3D.new()
				flame.mesh = Church._flame()
				flame.material_override = Church._flame_material()
				flame.position = Church.ZEALOT_FLAME
				flame.scale = Vector3.ONE * 1.15
				mi.add_child(flame)


func _process(_delta: float) -> bool:
	_frame += 1
	if _shots.is_empty():
		return true
	var phase := _frame % 8
	if phase == 1:
		for light: bool in _rows:
			for mi: MeshInstance3D in _rows[light]:
				mi.visible = light == _shots[0][1]
	elif phase == 7:
		root.get_texture().get_image().save_png("%s/%s.png" % [_out, _shots[0][0]])
		_shots.pop_front()
	return false
