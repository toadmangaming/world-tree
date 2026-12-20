extends SceneTree
## Flies the camera fast across the capital and times each streaming system's main-thread work per
## frame, to find what makes the game stutter there. Prints the worst frames and which system took
## the time.
## Run: godot --headless --path . --script res://tests/hitch_bench.gd [-- <speed m/s> <distance m>]

const DT := 1.0 / 60.0

var _main: Node
var _frame := 0
var _systems := {}
var _worst := []  ## [total ms, frame, {system: ms}]
var _sum := {}
var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _speed := 300.0
var _distance := 400.0
var _frames := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _main.tree == null:
		return false
	if _systems.is_empty():
		var args := OS.get_cmdline_user_args()
		if args.size() >= 1:
			_speed = float(args[0])
		if args.size() >= 2:
			_distance = float(args[1])
		_systems = {"terrain": _main.terrain, "forest": _main.forest, "towns": _main.towns,
			"roads": _main.road_view, "crowds": _main.crowds, "main": _main}
		for k in _systems:
			_systems[k].process_mode = Node.PROCESS_MODE_DISABLED
			_sum[k] = 0.0
		var cap: Vector2 = _main.terrain.heights.settlements.capital["pos"]
		_from = Vector3(cap.x - 3000.0, 0, cap.y - 400.0)
		_to = Vector3(cap.x + 3000.0, 0, cap.y + 400.0)
		_main.perception.add_circle(Vector3(cap.x, 0, cap.y), 3500.0)
		_main.rig.target = _from
		_main.rig.distance = _distance
		_main.rig.set("_distance_goal", _distance)
		_main.set_speed(1)
		# Settle at the start before timing.
		for i in 3:
			_main.update_origin()
			var cam := FloatingOrigin.to_world(_main.rig.camera.global_position)
			_main.terrain.update_view(cam)
			_main.terrain.finish_now()
			_main.forest.finish_now(cam)
			_main.towns.finish_now(cam)
			_main.road_view.finish_now(cam)
		_frames = int(_from.distance_to(_to) / _speed / DT)
		print("flying %.0f m at %.0f m/s from %.0f m up: %d frames" % [_from.distance_to(_to), _speed, _distance, _frames])
		return false
	var f := _frame
	var t := float(f % 100000) / float(_frames)
	if t > 1.0 or _worst.size() > 0 and f > _frames + 50:
		_report()
		return true
	_main.rig.target = _from.lerp(_to, clampf(t, 0.0, 1.0))
	_main.rig._apply()
	var times := {}
	var total := 0.0
	for k in ["main", "terrain", "forest", "towns", "roads", "crowds"]:
		var t0 := Time.get_ticks_usec()
		_systems[k]._process(DT)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		times[k] = ms
		if k == "crowds" and ms > 5.0 and OS.get_environment("HITCH_DETAIL") != "":
			print("crowds %.1f ms: %s" % [ms, _main.crowds.stats])
		_sum[k] += ms
		total += ms
	_worst.append([total, f, times])
	return false


func _report() -> void:
	_worst.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var n := _worst.size()
	var over := 0
	for w in _worst:
		if w[0] > 12.0:
			over += 1
	print("frames over 12 ms of main-thread streaming work: %d of %d" % [over, n])
	var avg := PackedStringArray()
	for k in _sum:
		avg.append("%s %.2f" % [k, _sum[k] / n])
	print("average ms per frame: %s" % ", ".join(avg))
	for i in mini(12, n):
		var w: Array = _worst[i]
		var parts := PackedStringArray()
		for k in w[2]:
			if w[2][k] > 0.5:
				parts.append("%s %.1f" % [k, w[2][k]])
		print("frame %4d: %6.1f ms  (%s)" % [w[1], w[0], ", ".join(parts)])
