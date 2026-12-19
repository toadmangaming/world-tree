extends SceneTree
## Renders a few screenshots after a bot has played for a while. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/screenshot.gd -- <seconds> <out_dir>

const Bot := preload("res://tests/bot.gd")

var _main: Node
var _frame := 0
var _shots := []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 2:
		var args := OS.get_cmdline_user_args()
		var seconds := float(args[0]) if args.size() > 0 else 300.0
		var t := 0.0
		var next_root := 0.0
		while t < seconds:
			_main.sim_step(0.1)
			t += 0.1
			if t >= next_root:
				next_root = t + 4.0
				Bot.maybe_grow_root(_main, _main.tree, _main.soil, _main.roots)
				Bot.buy_skills(_main.tree)
				if _main.tree.stage >= 2:
					Bot.explore(_main, _main.tree, _main.roots)
			if int(t * 10) % 300 == 0 and _main.village.knows_tree:
				_main.use_power("fruit")
		if args.size() > 2 and args[2] == "reveal":
			# Preview only: let the tree perceive the whole village, to check how it looks.
			_main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 75.0)
		_main.process_mode = Node.PROCESS_MODE_DISABLED
		_main.process_mode = Node.PROCESS_MODE_INHERIT
		var h: float = _main.tree.height
		var vil: Village = _main.village
		var pick := -1
		for v in vil.villagers:
			if not v.inside and WorldLayout.village_distance(v.pos) < 12.0 and not v.transcript.is_empty():
				pick = v.id
				break
		vil.selected = pick
		var road_near := WorldLayout.road_point(WorldLayout.road_closest_s(Vector3.ZERO))
		_shots = [
			["caravan", false, 30.0, -45.0, road_near * 0.6],
			["wide", false, 120.0, -55.0, road_near],
			["village", false, 70.0, -55.0, WorldLayout.VILLAGE_CENTER],
			["village_street", false, 30.0, -38.0, WorldLayout.village_point(-12.0, 4.0)],
			["village_church", false, 34.0, -45.0, WorldLayout.village_point(0.0, 20.0)],
			["village_close", false, 14.0, -40.0, vil.villagers[maxi(pick, 0)].pos],
			["surface_close", false, h * 2.2 + 5.0, -40.0, Vector3.ZERO],
			["surface_wide", false, h * 6.0 + 30.0, -55.0, Vector3.ZERO],
			["roots", true, h * 3.5 + 14.0, -70.0, Vector3.ZERO],
		]
	if _frame >= 4 and not _shots.is_empty():
		var phase := (_frame - 4) % 30
		var shot: Array = _shots[0]
		if phase == 0:
			_main.set_root_view(shot[1])
			_main.rig.zoom_to(shot[2])
			_main.rig.distance = shot[2]
			_main.rig.pitch = deg_to_rad(shot[3])
			_main.rig.target = shot[4]
		elif phase == 29:
			var args := OS.get_cmdline_user_args()
			var out := args[1] if args.size() > 1 else "user://"
			var img := root.get_texture().get_image()
			img.save_png("%s/%s.png" % [out, shot[0]])
			print("saved ", shot[0])
			_shots.pop_front()
			if _shots.is_empty():
				return true
	return false
