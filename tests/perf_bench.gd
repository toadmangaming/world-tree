extends SceneTree
## Frame-cost benchmark. Times each system's per-frame work on the main thread (the part that makes
## the game stutter), in a few typical situations: a fresh seed, a grown tree at 10x speed beside
## Thornwick, panning fast over the wild, and flying over the capital.
## Run: godot --headless --path . --script res://tests/perf_bench.gd
## Prints one table per scenario: average and worst ms per frame for each system.

const Bot := preload("res://tests/bot.gd")
const FRAME := 1.0 / 60.0
const PHYS := 1.0 / 60.0

var _main: Node
var _times := {}  ## system -> [total_us, worst_us]
var _frame_worst := 0
var _frame_total := 0
var _frames := 0


func _initialize() -> void:
	var t0 := Time.get_ticks_usec()
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	print("startup (_ready): %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_run()
	return true


func _timed(name: String, c: Callable) -> int:
	var t := Time.get_ticks_usec()
	c.call()
	var us := Time.get_ticks_usec() - t
	var e: Array = _times.get(name, [0, 0])
	e[0] += us
	e[1] = maxi(e[1], us)
	_times[name] = e
	return us


## One whole frame: physics ticks at the game speed, then every node's _process, in tree order.
func _frame() -> void:
	var m = _main
	var total := 0
	total += _timed("sim_step x speed", func(): m._physics_process(PHYS))
	total += _timed("camera", func(): m.rig._process(FRAME))
	total += _timed("terrain stream", func(): m.terrain._process(FRAME))
	total += _timed("forest stream", func(): m.forest._process(FRAME))
	total += _timed("town stream", func(): m.towns._process(FRAME))
	total += _timed("road stream", func(): m.road_view._process(FRAME))
	total += _timed("crowds", func(): m.crowds._process(FRAME))
	total += _timed("root mesh", func(): m.roots._process(FRAME))
	total += _timed("evolution fx", func(): m.evolution._process(FRAME))
	total += _timed("hud", func(): m.hud._process(FRAME))
	total += _timed("main _process", func(): m._process(FRAME))
	_frames += 1
	_frame_total += total
	_frame_worst = maxi(_frame_worst, total)


func _report(title: String) -> void:
	print("\n== %s (%d frames) ==" % [title, _frames])
	print("  %-18s %8s %8s" % ["system", "avg ms", "worst"])
	var names := _times.keys()
	names.sort_custom(func(a, b): return _times[a][0] > _times[b][0])
	for n in names:
		print("  %-18s %8.3f %8.2f" % [n, _times[n][0] / 1000.0 / _frames, _times[n][1] / 1000.0])
	print("  %-18s %8.3f %8.2f" % ["FRAME", _frame_total / 1000.0 / _frames, _frame_worst / 1000.0])
	_times.clear()
	_frames = 0
	_frame_total = 0
	_frame_worst = 0


func _place(target: Vector3, distance: float) -> void:
	var rig = _main.rig
	rig.target = target
	rig.distance = distance
	rig.set("_distance_goal", distance)
	rig._apply()


## Lets the streamers settle at the current camera spot, outside the timing.
func _settle() -> void:
	_main.update_origin()
	var cam_world := FloatingOrigin.to_world(_main.rig.camera.global_position)
	_main.terrain.update_view(cam_world)
	_main.terrain.finish_now()
	_main.forest.finish_now(cam_world)
	_main.towns.finish_now(cam_world)


func _run() -> void:
	var m = _main
	m.process_mode = Node.PROCESS_MODE_DISABLED  # We call every system ourselves, timed.
	m.rig.bounds = INF

	# 1. A fresh seed at home.
	_place(Vector3.ZERO, 20.0)
	_settle()
	for i in 300:
		_frame()
	_report("fresh seed, home, 1x")

	# 2. Grow the tree with the bot (not timed), then watch Thornwick at 10x.
	var tree: TreeState = m.tree
	var next_root := 0.0
	# PERF_GROW_MIN sets how long the bot grows the tree (game minutes); PERF_SEEK=1 gives it
	# Seeking Roots too, the way a long game's root network ends up.
	var grow_min := float(OS.get_environment("PERF_GROW_MIN")) if OS.get_environment("PERF_GROW_MIN") != "" else 45.0
	if OS.get_environment("PERF_SEEK") == "1":
		tree.skills.levels["seeking_roots"] = 3
		tree.seeking_roots = true
	for s in int(grow_min * 60.0 / 0.1):
		m.sim_step(0.1)
		if m.sim_time >= next_root:
			next_root = m.sim_time + 3.0
			Bot.maybe_grow_root(m, tree, m.soil, m.roots)
	m.village.knows_tree = true
	print("\ngrown: %.1f m tall, %d root points, %.0f m roots, stage %d, %d villagers, %d soil chunks, %d sight chunks" % [tree.height,
		m.roots.points.size(), m.roots.total_length, tree.stage, m.village.villagers.size(), m.soil.chunks.size() if "chunks" in m.soil else -1, m.perception.chunks.size()])
	if OS.get_environment("PERF_LATE_ONLY") == "1":
		_place(WorldLayout.VILLAGE_CENTER, 60.0)
		_settle()
		_sim_breakdown()
		m.set_speed(10)
		for i in 300:
			_frame()
		_report("grown tree, Thornwick, 10x")
		return
	m.perception.add_circle(WorldLayout.VILLAGE_CENTER, 80.0)  # Let the tree see the village.
	m.rebuild_perception()
	m.perception.add_circle(WorldLayout.VILLAGE_CENTER, 80.0)
	_place(WorldLayout.VILLAGE_CENTER, 60.0)
	_settle()
	m.set_speed(1)
	for i in 300:
		_frame()
	_report("grown tree, Thornwick, 1x")
	_sim_breakdown()
	m.set_speed(10)
	for i in 300:
		_frame()
	_report("grown tree, Thornwick, 10x")
	m.set_root_view(true)
	for i in 300:
		_frame()
	_report("grown tree, root view, 10x")
	m.set_root_view(false)
	m.set_speed(1)

	# 3. Panning fast over the wild, zoomed out (streaming load).
	var start := Vector3(2000, 0, 2000)
	_place(start, 400.0)
	_settle()
	for i in 600:
		_place(start + Vector3(i * 6.0, 0, i * 2.0), 400.0)
		_frame()
	_report("panning 360 m/s, 400 m up")

	# 4. Over the capital.
	var cap: Vector2 = m.terrain.heights.settlements.capital["pos"]
	var cp := Vector3(cap.x, 0, cap.y)
	_place(cp, 300.0)
	_settle()
	for i in 300:
		_place(cp + Vector3(i * 1.5, 0, 0), 300.0)
		_frame()
	_report("over the capital, 90 m/s, 300 m up")
	print("\nscene nodes: %d" % root.get_tree().get_node_count())


## Where one simulation tick's time goes, piece by piece (same calls as main.sim_step).
func _sim_breakdown() -> void:
	var m = _main
	var dt := PHYS
	for i in 300:
		var deep := 1.0
		_timed("  soil.absorb", func(): m.soil.absorb(m.roots.cell_lengths, 0.06, 0.03, dt,
			m.tree.water_cap() - m.tree.water, m.tree.nutrient_cap() - m.tree.nutrients, m.roots.version))
		_timed("  evolution.sim", func(): m.evolution.sim_step(dt, 0.0, false))
		_timed("  soil.regen", func(): m.soil.regen(dt, false))
		_timed("  village.sim", func(): m.village.sim_step(dt, m.sim_time, m.hour(), false))
		_timed("    village crops", func(): m.village._grow_crops(dt))
		_timed("    village eat", func(): m.village._eat(dt))
		_timed("    village caravan", func(): m.village._update_caravan(dt))
		_timed("  hazards.sim", func(): m.hazards.sim_step(dt, m.daylight(), false))
		_timed("  tree.step", func(): m.tree.step(dt, m.daylight()))
		_timed("  seeking.sim", func(): m.seeking.sim_step(dt))
		_timed("  skills.award", func(): m.tree.skills.award(m.tree.height, m.village.offerings_made))
		_timed("  village.views", func(): m.village.refresh_views(FRAME))
		_timed("  perception.flush", func(): m.perception.flush())
		_timed("  hud.refresh", func(): m.hud.refresh(m.tree, m.root_view, 1.0, false, m.roots.total_length))
		_timed("  hud.village", func(): m.hud.refresh_village(m.village, m.hour()))
		_timed("  hud.villager", func(): m.hud.show_villager(m.village, m.village.selected))
		_frames += 1
	_report("sim and _process breakdown, grown tree (soil.regen normally every 0.5 s)")
