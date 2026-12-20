extends SceneTree
## What the GPU is asked to draw in typical views: objects, draw calls and triangles per frame,
## with shadows counted in. Run with a real renderer, e.g.
## xvfb-run godot --path . --script res://tests/render_stats.gd [-- <screenshot dir>]

var _main: Node
var _frame := 0
var _wait := 0
var _shots: Array = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	if _frame == 3:
		_main.process_mode = Node.PROCESS_MODE_DISABLED
		_main.sim_time = _main.DAY_LENGTH * 0.23
		_main.sim_step(0.01)
		_main._process(0.016)
		_main.rig.bounds = INF
		for n in [_main.terrain, _main.rig, _main.forest, _main.towns]:
			n.process_mode = Node.PROCESS_MODE_ALWAYS
		var cap: Vector2 = _main.terrain.heights.settlements.capital["pos"]
		_shots = [
			["home close", Vector3(0, 0, 0), 20.0],
			["home valley", Vector3(0, 0, 0), 120.0],
			["Thornwick", WorldLayout.VILLAGE_CENTER, 60.0],
			["wild forest 400 m up", Vector3(2000, 0, 2000), 400.0],
			["capital 300 m up", Vector3(cap.x, 0, cap.y), 300.0],
			["capital 80 m up", Vector3(cap.x, 0, cap.y), 80.0],
			["high above 6 km", Vector3(0, 0, 0), 6000.0],
		]
		RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
		print("%-22s %8s %8s %10s %8s %8s" % ["view", "objects", "draws", "triangles", "cpu ms", "gpu ms"])
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	if _wait == 0:
		_main.rig.target = shot[1]
		_main.rig.distance = shot[2]
		_main.rig.set("_distance_goal", shot[2])
		_main.rig._apply()
		_main.update_origin()
		var cam_world := FloatingOrigin.to_world(_main.rig.camera.global_position)
		_main.terrain.update_view(cam_world)
		_main.terrain.finish_now()
		if _main.perception.follow(shot[1], Perception.level_for(shot[2])):
			FogShading.set_window(_main.perception.window_origin, _main.perception.window_size())
		_main.forest.finish_now(cam_world)
		_main.towns.finish_now(cam_world)
	_wait += 1
	if _wait < 10:
		return false
	_wait = 0
	var vp := root.get_viewport_rid()
	print("%-22s %8d %8d %10d %8.2f %8.2f" % [shot[0],
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(vp)])
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [args[0], shot[0].replace(" ", "_")])
	if "breakdown" in OS.get_cmdline_user_args() and not shot.has("done"):
		_breakdown(shot)
	_shots.pop_front()
	return false


var _hidden: Array = []
var _step := -1


## Re-renders the view with one group hidden at a time, to see which draws the most.
func _breakdown(shot: Array) -> void:
	var groups := {"decor": [], "forest": [_main.forest], "towns": [_main.towns], "village": [_main.village],
		"terrain": [_main.terrain], "tree": [_main.tree_visual], "shadows": []}
	for c in _main.get_children():
		if c is Decor:
			groups["decor"].append(c)
	var base := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	for g in groups:
		for n in groups[g]:
			n.visible = false
		if g == "shadows":
			_main._sun.shadow_enabled = false
		for i in 3:
			RenderingServer.force_draw()
		print("    without %-10s triangles %10d (%d less), objects %d" % [g,
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			base - Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
		for n in groups[g]:
			n.visible = true
		_main._sun.shadow_enabled = true
