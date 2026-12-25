extends SceneTree
## Renders every villager model as the game colours it, under the game's lighting: all of them
## close up, then their light versions. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/people_preview.gd -- <out_dir>

var _cam := Camera3D.new()
var _rows := {false: [], true: []}
var _frame := 0
var _shots := [["people_all", false], ["people_light", true]]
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
	_cam.fov = 36.0
	_cam.look_at_from_position(Vector3(0, 6.2, 9.6), Vector3(0, 0.45, 0))

	var i := 0
	for job in Villager.JOB_NAMES.size():
		for female: bool in [false, true]:
			var v := Villager.new()
			v.id = job * 2 + int(female)
			v.job = job
			v.first_name = Names.FEMALE[0] if female else Names.MALE[0]
			for light: bool in [false, true]:
				var rng := RandomNumberGenerator.new()
				rng.seed = v.id * 7919 + 13
				var mi := MeshInstance3D.new()
				mi.mesh = VillagerView.build_body(v, rng, light)
				mi.material_override = VillagerView.shared_material()
				mi.position = Vector3((i % 6 - 2.5) * 0.85, 0, (i / 6 - 1) * 1.45)
				mi.rotation.y = 0.3
				if job == Villager.Job.CHILD:
					mi.scale = Vector3.ONE * 0.68
				world.add_child(mi)
				_rows[light].append(mi)
			i += 1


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
