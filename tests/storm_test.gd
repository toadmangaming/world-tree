extends SceneTree
## Headless check of storming the cathedral: once the church is roused, templars hold the close;
## one band of wardens can't break them, three can; when the close falls the crusades stop, the
## bands out turn home, faith drops, and a save remembers it.
## Run: godot --headless --path . --script res://tests/storm_test.gd

const DT := 0.1

var _main: Node
var _ok := true
var _messages: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var church: Church = _main.church
	var w: Wardens = _main.wardens
	church.message.connect(func(t: String): _messages.append(t))
	church.active = true
	church.next_crusade = 1e9
	church.sim_step(DT)
	var guard: Church.Band = null
	for b: Church.Band in church.bands:
		if b.kind == "guard":
			guard = b
	_check(guard != null and guard.size() == Church.GUARD_SIZE, "templars hold the close once the church is roused")
	if guard == null:
		return _finish()
	var pos := church.zealot_positions(guard)
	var mid := Vector3.ZERO
	for p in pos:
		mid += p / pos.size()
	print("templars around %s (%.0f m from the cathedral)" % [mid, Vector2(mid.x, mid.z).distance_to(church._seat)])

	# 1. One band alone is burned.
	_add_band(w, mid + Vector3(0, 0, 30))
	var t := _fight(church, w, 120.0)
	print("one band: %d bands left after %.0f s, church fallen %s" % [w.bands.size(), t, church.fallen])
	_check(not church.fallen and w.bands.is_empty(), "one band of wardens can't take the close")
	# Templars calm down again.
	for i in 600:
		church.sim_step(1.0)
	var calm := 0.0
	for f in guard.fear:
		calm += f
	_check(calm / guard.size() < 0.1, "the templars steady themselves afterwards")

	# 2. Three bands take it.
	for k in 3:
		_add_band(w, mid + Vector3(-20 + k * 20, 0, 30))
	church.bands.append(_crusade_far(church))
	t = _fight(church, w, 120.0)
	var left := 0.0
	for b: Wardens.Band in w.bands:
		left += b.count
	print("three bands: fallen %s after %.0f s, %.1f wardens left in %d bands" % [church.fallen, t, left, w.bands.size()])
	_check(church.fallen, "three bands take the close")
	_check(_heard("no more crusades"), "the fall is reported")
	var going_home := true
	for b: Church.Band in church.bands:
		going_home = going_home and b.state == "home" and b.kind != "guard"
	_check(going_home, "the crusade out on the road turns home, and the templars are gone")
	church.next_crusade = 0.0
	for i in 50:
		church.sim_step(1.0)
	var crusading := false
	for b: Church.Band in church.bands:
		crusading = crusading or b.state == "go"
	_check(not crusading, "no new crusade sets out")
	_check(_main.towns.seat_fallen, "the tree's banner goes up over the cathedral")
	# 3. Saved.
	var d := JSON.parse_string(JSON.stringify(church.to_dict())) as Dictionary
	church.fallen = false
	church.from_dict(d)
	_check(church.fallen, "a save remembers the fall")
	# 4. Talk.
	var lines := 0
	for seed in 100:
		for line in StrangerTalk.overheard(seed, StrangerTalk.who(seed, false), {"town": "x", "fallen": true}, 5000.0, 12.0):
			if StrangerTalk.LINES["fallen"].has(line):
				lines += 1
	_check(lines > 10, "folk talk about the fall (%d lines)" % lines)
	return _finish()


func _add_band(w: Wardens, at: Vector3) -> void:
	var b := Wardens.Band.new()
	b.pos = w._ground(Vector2(at.x, at.z))
	w.bands.append(b)


func _crusade_far(church: Church) -> Church.Band:
	var z := Church.Band.new()
	z.kind = "crusade"
	z.route = PackedVector2Array([Vector2(5000, 0), Vector2(0, 0)])
	z.cum = Crowds._running(z.route)
	z.s = 3000.0
	z.fear.resize(6)
	return z


## Steps the church and the wardens until the close falls, the wardens are gone, or `limit` s.
func _fight(church: Church, w: Wardens, limit: float) -> float:
	var t := 0.0
	var said := -1
	while t < limit and not church.fallen and not w.bands.is_empty():
		church.sim_step(DT)
		w.sim_step(DT)
		t += DT
		if int(t / 3.0) != said:
			said = int(t / 3.0)
			var avg := 0.0
			for b: Church.Band in church.bands:
				if b.kind == "guard":
					for f in b.fear:
						avg += f / b.size()
			var left := 0.0
			for b: Wardens.Band in w.bands:
				left += b.count
			print("  %4.0f s: templars' fear %.2f, wardens %.1f" % [t, avg, left])
	return t


func _heard(part: String) -> bool:
	for m in _messages:
		if part in m:
			return true
	return false


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false


func _finish() -> bool:
	for m in _messages:
		print("  msg: " + m)
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true
