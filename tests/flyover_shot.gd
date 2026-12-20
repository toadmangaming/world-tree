extends SceneTree
## Screenshots of the streamed ground at noon, from the valley out to 100 km away, and one from high above.
## Run: xvfb-run godot --path . --rendering-driver opengl3 --script res://tests/flyover_shot.gd -- <outdir>

var _main: Node
var _frame := 0
var _shots := [
	["valley", Vector3(0, 0, 0), 120.0],
	["valley_high", Vector3(0, 0, 0), 600.0],
	["near_20km", Vector3(20000, 0, 3000), 900.0],
	["far_100km", Vector3(100000, 0, 0), 2500.0],
	["coast_high", Vector3(0, 0, 0), 120000.0],
]
var _wait := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	if _frame == 3:
		_main.process_mode = Node.PROCESS_MODE_DISABLED
		_main.sim_time = _main.DAY_LENGTH * 0.23  # Late morning.
		_main.sim_step(0.01)
		_main.rig.bounds = INF
		_main.terrain.process_mode = Node.PROCESS_MODE_ALWAYS
		_main.rig.process_mode = Node.PROCESS_MODE_ALWAYS
		_main.forest.process_mode = Node.PROCESS_MODE_ALWAYS
		if "reveal" in OS.get_cmdline_user_args():
			# Preview only: show the land as if the tree could see it all.
			var white := Image.create(1, 1, false, Image.FORMAT_L8)
			white.fill(Color.WHITE)
			var tex := ImageTexture.create_from_image(white)
			for m in FogShading._made:
				m.set_shader_parameter("fog_map", tex)
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	if _wait == 0:
		_main.rig.target = shot[1]
		_main.rig.distance = shot[2]
		_main.rig.set("_distance_goal", shot[2])
		_main.rig._apply()
		_main.terrain.update_view(_main.rig.camera.global_position)
		_main.terrain.finish_now()
		if _main.perception.follow(shot[1], Perception.level_for(shot[2])):
			FogShading.set_window(_main.perception.window_origin, _main.perception.window_size())
		if "reveal" in OS.get_cmdline_user_args():
			FogShading.set_window(Vector2(-1e7, -1e7), 2e7)  # The white map covers the whole planet.
		_main.forest.finish_now(_main.rig.camera.global_position)
		print("trees around: %d" % _main.forest.tree_count())
		_main._env.fog_density = 0.0009 * minf(1.0, 150.0 / shot[2])
	_wait += 1
	if _wait < 8:
		return false
	_wait = 0
	var dir: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "/tmp"
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, shot[0]])
	print("saved %s: %d chunks" % [shot[0], _main.terrain.stats["chunks"]])
	_shots.pop_front()
	return _shots.is_empty()
