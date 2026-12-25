extends SceneTree
## Renders the Blender animals (assets/models/animals) as the game loads them.
## Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/animals_preview.gd -- <out_dir>

const NAMES := ["deer", "boar", "sheep", "wolf", "ox"]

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
	for i in NAMES.size():
		var n := PeopleModels.animal(NAMES[i], VillagerView.shared_material())
		n.position = Vector3((i - (NAMES.size() - 1) / 2.0) * 1.9, 0, 0)
		n.rotation.y = 0.9
		world.add_child(n)
	var cam := Camera3D.new()
	cam.fov = 36.0
	world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 3.6, 9.0), Vector3(0, 0.6, 0))


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 6:
		root.get_texture().get_image().save_png("%s/animals.png" % _out)
		return true
	return false
