extends SceneTree
## Grows a root system with the bot and renders the root view close up and wide, then times how long
## the root meshes take to build. Needs a display (or xvfb-run).
## Run: godot --path . --rendering-driver opengl3 --script res://tests/roots_preview.gd -- <out_dir> [seconds]

const Bot := preload("res://tests/bot.gd")

var _main: Node
var _frame := 0
var _shots := []
var _out := ""


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	root.msaa_3d = Viewport.MSAA_4X


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame == 2:
		var args := OS.get_cmdline_user_args()
		_out = args[0]
		var seconds := float(args[1]) if args.size() > 1 else 900.0
		var t := 0.0
		var next := 0.0
		while t < seconds:
			_main.sim_step(0.1)
			t += 0.1
			if t >= next:
				next = t + 4.0
				Bot.maybe_grow_root(_main, _main.tree, _main.soil, _main.roots)
				Bot.buy_skills(_main.tree)
				if _main.tree.stage >= 2:
					Bot.explore(_main, _main.tree, _main.roots)
		# A few side roots, so there is something to look at close up.
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var roots: RootNetwork = _main.roots
		for i in 70:
			var from := rng.randi_range(0, roots.points.size() - 1)
			var p := roots.points[from]
			if Vector2(p.x, p.z).length() < 16.0:
				var out := Vector2(p.x, p.z).normalized().rotated(rng.randf_range(-1.2, 1.2))
				roots.add_stroke(from, p + Vector3(out.x, 0, out.y) * 6.0, rng.randf_range(1.5, 5.0))
		_main._perceive_new_roots()
		print("root points ", roots.points.size())
		_main.hud.visible = false
		_shots = [["wide", 46.0, -70.0, Vector3.ZERO], ["mid", 22.0, -68.0, Vector3(2, 0, 3)],
			["close", 9.0, -62.0, Vector3(1.5, 0, 2.5)]]
	if _frame >= 4 and not _shots.is_empty():
		var phase := (_frame - 4) % 30
		var shot: Array = _shots[0]
		if phase == 0:
			_main.set_root_view(true)
			_main.rig.zoom_to(shot[1])
			_main.rig.distance = shot[1]
			_main.rig.pitch = deg_to_rad(shot[2])
			_main.rig.target = shot[3]
		elif phase == 29:
			_main.roots.flush_mesh()
			root.get_texture().get_image().save_png("%s/%s.png" % [_out, shot[0]])
			_shots.pop_front()
			if _shots.is_empty():
				var roots: RootNetwork = _main.roots
				var t0 := Time.get_ticks_usec()
				for i in 5:
					roots._all_dirty = true
					roots.flush_mesh()
				print("full root redraw: %.1f ms" % ((Time.get_ticks_usec() - t0) / 5000.0))
				return true
	return false
