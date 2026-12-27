extends SceneTree
## Renders the Blender buildings as the game builds them, full next to light.
## Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/buildings_preview.gd -- <out_dir>

var _frame := 0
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
	env.ambient_light_color = Color(0.5, 0.55, 0.62)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.75, 0.55, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	ground.mesh = plane
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.45, 0.22)
	ground.material_override = gm
	world.add_child(ground)

	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	# Full models in the back row, their light versions in front of them.
	var makers := [func() -> Node3D: return VillageBuilder.house(rng, true),
		func() -> Node3D: return VillageBuilder.house(rng, false),
		func() -> Node3D: return VillageBuilder.smithy(rng),
		func() -> Node3D: return VillageBuilder.well(),
		func() -> Node3D: return VillageBuilder.church(),
		func() -> Node3D: return VillageBuilder.manor(),
		func() -> Node3D: return VillageBuilder.barn(rng),
		func() -> Node3D: return VillageBuilder.alehouse(rng)]
	var spots := [-22.0, -12.0, -4.0, 2.5, 18.0, -18.0, 0.0, 15.0]
	for i in makers.size():
		var state := rng.state
		for light: bool in [false, true]:
			rng.state = state
			var node: Node3D = (makers[i] as Callable).call()
			var near: MeshInstance3D = node.get_child(0)
			var far: MeshInstance3D = near.get_child(0)
			# The preview shows both levels at one distance, so take the ranges off.
			near.visibility_range_end = 0.0
			far.visibility_range_begin = 0.0
			far.visible = false
			if light:
				near.mesh = far.mesh
			for mi: MeshInstance3D in [near, far]:
				mi.material_override = VillagerView.shared_material()
			var back := 0.0 if i < 5 else 34.0  # The big three get their own rows behind.
			node.position = Vector3(spots[i], 0, (9.0 if light else -9.0) - back)
			node.rotation.y = 0.45
			world.add_child(node)
	var cam := Camera3D.new()
	cam.fov = 40.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 52.0, 64.0), Vector3(0, 0, -14.0))


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 6:
		root.get_texture().get_image().save_png("%s/buildings.png" % _out)
		return true
	return false
