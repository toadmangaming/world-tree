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
		if args.size() > 3:
			# Preview an evolution: choose it, buy its skills, and use its power on the village.
			var evo: String = args[3]
			var sk: Skills = _main.tree.skills
			sk.points += 12
			sk.buy(evo)
			var base_only := args.size() > 4 and args[4] == "base"  # Just the evolution, none of its skills.
			for id in Skills.DEFS:
				if not base_only and Skills.DEFS[id]["needs"] == evo:
					sk.buy(id)
			for id in Skills.DEFS:
				if not base_only and Skills.DEFS[id]["branch"] == "Evolution" and sk.has(Skills.DEFS[id]["needs"]):
					sk.buy(id)
			if args.size() > 4 and args[4] == "all":  # Learn every skill, to check the full map.
				sk.points += 500
				for pass_i in 4:
					for id in Skills.DEFS:
						while sk.buy(id):
							pass
			if args.size() > 2 and args[2] == "reveal":
				_main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 75.0)
			_main.tree.energy = _main.tree.energy_cap()
			print(_main.evolution.use_power(_main.village.ground(WorldLayout.village_point(-10.0, 0.0))))
			for i in 200:
				_main.sim_step(0.1)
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
			["skill_tree", false, h * 2.2 + 5.0, -40.0, Vector3.ZERO, true],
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
			var cmd := OS.get_cmdline_user_args()
			if cmd.size() > 2 and cmd[2] == "reveal":
				_main.perception.add_circle(WorldLayout.VILLAGE_CENTER, 75.0)
			if shot.size() > 6:
				match shot[6]:
					"views":
						for v in _main.village.views:
							v.process_mode = Node.PROCESS_MODE_DISABLED
							v.visible = false
					"village":
						_main.village.visible = false
					"decor":
						for c in _main.get_children():
							if c is Decor:
								c.visible = false
					"hud":
						_main.hud.visible = false
					"terrain":
						_main.terrain.visible = false
			elif shot.size() > 5 and shot[5]:
				_main.skill_panel.visible = true
				_main.skill_panel.refresh()
				var evo: String = _main.tree.skills.evolution()
				_main.skill_panel._hover = OS.get_environment("HOVER") if OS.get_environment("HOVER") != "" else (evo if evo != "" else "broad_leaves")
		elif phase == 29:
			var args := OS.get_cmdline_user_args()
			var out := args[1] if args.size() > 1 else "user://"
			print("PERF %s draws %d prims %d objects %d" % [shot[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])
			var img := root.get_texture().get_image()
			img.save_png("%s/%s.png" % [out, shot[0]])
			print("saved ", shot[0], " target ", _main.rig.target, " cam ", _main.rig.camera.global_position, " dist ", _main.rig.distance, " bounds ", _main.rig.bounds, " ground_under_cam ", _main.terrain.height_at(_main.rig.camera.global_position.x, _main.rig.camera.global_position.z), " raining ", _main.raining, " pitch ", _main.rig.pitch, " yaw ", _main.rig.yaw)
			_shots.pop_front()
			if _shots.is_empty():
				return true
	return false
