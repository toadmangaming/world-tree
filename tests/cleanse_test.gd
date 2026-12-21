extends SceneTree
## Headless check of wardens against the church's cleansers in the capital: cleansers keep away
## from roots a band stands over (and don't come at all if every city root is guarded), a band at
## the spot they're heading for routs them before they burn anything, and the close then waits
## CLEANSE_SHAKEN longer before sending more.
## Run: godot --headless --path . --script res://tests/cleanse_test.gd

const DT := 0.1

var _main: Node
var _ok := true
var _said: Array = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var church: Church = _main.church
	var w: Wardens = _main.wardens
	var roots: RootNetwork = _main.roots
	church.message.connect(func(t: String): _said.append(t))
	var cap: Dictionary = _main.terrain.heights.settlements.capital
	var seat: Vector2 = church._seat
	var toward: Vector2 = (cap["pos"] - seat).normalized()
	# Roots into the city: a patch 110 m from the cathedral (out of the templars' way), and a
	# second patch 150 m further in.
	var near := seat + toward * 110.0
	var far := seat + toward * 260.0
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(far.length() / 100.0)
	for k in range(1, link + 1):
		var q := far * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	var hub_far := pts.size() - 1
	for i in 10:
		var q := far + Vector2(cos(i * 0.9), sin(i * 0.9)) * (2.0 + i)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(hub_far)
	var to_near := pts.size()
	for k in range(1, 16):  # A branch from the far patch to the near one.
		var q := far.lerp(near, k / 15.0)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(hub_far if k == 1 else pts.size() - 2)
	roots.load_points(pts, parents)
	church.rouse()
	church.next_crusade = 1e9

	# 1. Wardens over every root in the city: no cleansers come.
	var c: Vector2 = cap["pos"]
	var r: float = cap["radius"]
	for i in range(1, pts.size()):  # Bands along the long root where it runs through the city.
		var q := Vector2(pts[i].x, pts[i].z)
		if q.distance_to(c) < r and i < link:
			_band_at(w, q)
	_band_at(w, near)
	_band_at(w, far.lerp(near, 0.5))
	_band_at(w, far)
	var lost := [0.0]
	church.roots_lost.connect(func(m: float): lost[0] += m)
	# (Checked without running: bands that close to the cathedral would go after the templars.)
	_check(church._city_root() == Vector2.INF, "with every city root guarded, cleansers have nowhere to go")

	# 2. Only the far patch guarded: they go for the near one instead.
	w.bands.clear()
	_band_at(w, far)
	var seen := Vector2.INF
	for i in int(Church.CLEANSE_EVERY * 2.5 / DT):
		church.sim_step(DT)
		w.sim_step(DT)
		for b: Church.Band in church.bands:
			if b.kind == "cleanse":
				seen = b.route[b.route.size() - 1]
		if seen != Vector2.INF:
			break
	_check(seen != Vector2.INF and seen.distance_to(far) > Church.CLEANSE_SHY, "they go for unguarded roots (%.0f m from the guarded ones)" % (seen.distance_to(far) if seen != Vector2.INF else -1.0))

	# 3. A band stands where they're going: they break before burning anything.
	church.bands = church.bands.filter(func(b): return b.kind != "cleanse")
	lost[0] = 0.0
	w.bands.clear()
	roots.load_points(pts, parents)
	church._cleanse_clock = Church.CLEANSE_EVERY
	church.sim_step(DT)
	var cl: Church.Band = null
	for b: Church.Band in church.bands:
		if b.kind == "cleanse":
			cl = b
	_check(cl != null, "cleansers set out")
	if cl == null:
		return _done()
	_band_at(w, cl.route[cl.route.size() - 1])  # Wardens come up just after they leave.
	var t := 0.0
	while cl.state == "go" and t < 120.0:
		church.sim_step(DT)
		w.sim_step(DT)
		t += DT
	print("cleansers %s after %.0f s; roots lost %.0f m; wardens left %.2f; said: %s" % [cl.state, t, lost[0], w.bands[0].count, _said.back()])
	_check(cl.state == "home" and lost[0] == 0.0, "the wardens rout them before they burn anything")
	_check(_said.back().contains("cleansers broke"), "the player is told")
	_check(church._cleanse_clock < 0.0, "the close waits longer before sending more")
	return _done()


func _band_at(w: Wardens, at: Vector2) -> void:
	var b := Wardens.Band.new()
	b.pos = w._ground(at)
	w.bands.append(b)


func _steps(church: Church, w: Wardens, seconds: float) -> void:
	for i in int(seconds / DT):
		church.sim_step(DT)
		w.sim_step(DT)


func _done() -> bool:
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
