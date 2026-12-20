extends SceneTree
## Headless check of the root wardens: grown at the trunk only once the tree is big enough and
## within the band limit, sent through the roots (along them, at their speed) to come up near a
## root, refused far from roots, beating a band of zealots that marches on the trunk, keeping a
## taken town from rising, and kept in a save.
## Run: godot --headless --path . --script res://tests/wardens_test.gd

const DT := 0.1

var _main: Node
var _ok := true


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var w: Wardens = _main.wardens
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	# 1. Too small at first.
	_check(w.grow() != "" and w.bands.is_empty(), "a seed can't grow wardens")
	tree.height = 13.0
	tree.stage = 3
	tree.energy = 5000.0
	tree.nutrients = 5000.0
	var why := w.grow()
	_check(why == "" and w.bands.size() == 1, "a young tree grows a band (%s)" % why)
	_check(w.bands[0].alive() == Wardens.SIZE, "with %d wardens" % Wardens.SIZE)
	_check(w.grow() != "" and w.bands.size() == 1, "only one band until a town is the tree's")
	_check(tree.energy < 5000.0 and tree.nutrients < 5000.0, "growing them costs energy and nutrients")

	# 2. Roots: east 2 km, with a branch going north from 1 km out.
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	for k in range(1, 21):
		pts.append(Vector3(k * 100.0, 0.0, 0.0))
		parents.append(k - 1)
	var fork := 10
	for k in range(1, 11):
		pts.append(Vector3(1000.0, 0.0, -k * 100.0))
		parents.append(fork if k == 1 else pts.size() - 2)
	roots.load_points(pts, parents)
	# Send them to the tip of the north branch.
	w.selected = 0
	var goal := Vector3(1010.0, 0.0, -1000.0)
	why = w.order(goal)
	_check(why == "", "ordered to a spot by the roots (%s)" % why)
	var b: Wardens.Band = w.bands[0]
	_check(b.state == "travel", "they sink into the roots")
	var t := 0.0
	var max_off := 0.0
	while b.state != "up" and t < 300.0:
		w.sim_step(DT)
		t += DT
		if b.state == "travel":
			# Underground they stay on the roots: x = 0..1000 along z = 0, then x = 1000.
			var off := minf(absf(b.pos.z), absf(b.pos.x - 1000.0))
			max_off = maxf(max_off, off)
	var along := 2000.0 + 10.0
	print("arrived after %.1f s (path ~%.0f m through the roots, %.0f m straight); off the roots by %.1f m" % [t, along,
		Vector2(goal.x, goal.z).length(), max_off])
	_check(b.state == "up" and WorldLayout.flat_distance(b.pos, goal) < 1.0, "they come up at the spot")
	_check(max_off < 1.0, "underground they follow the roots")
	_check(absf(t - along / Wardens.TRAVEL) < 8.0, "at about %.0f m/s" % Wardens.TRAVEL)
	_check(w.order(Vector3(5000.0, 0, 5000.0)) != "", "they can't come up far from the roots")

	# 3. Zealots march on the trunk from 400 m east; the band waits at 150 m.
	var church: Church = _main.church
	church.active = true
	church.next_crusade = 1e9
	var z := Church.Band.new()
	z.kind = "crusade"
	z.route = PackedVector2Array([Vector2(400, 0), Vector2(0, 0)])
	z.cum = Crowds._running(z.route)
	z.fear.resize(6)
	church.bands.append(z)
	w.selected = 0
	w.order(Vector3(150.0, 0, 3.0))
	t = 0.0
	while t < 400.0 and z.state == "go":
		w.sim_step(DT)
		church.sim_step(DT)
		t += DT
	print("zealots: %s at %.0f m from the trunk after %.0f s; wardens left %.2f" % [z.state, z.route[0].lerp(z.route[1],
		z.s / z.length()).length(), t, b.count if w.bands.size() > 0 else 0.0])
	_check(z.state == "home", "the wardens rout the zealots before they reach the trunk")
	_check(w.bands.size() == 1 and b.count < Wardens.SIZE and b.count > 1.0, "the band loses some wardens doing it")
	church.active = false

	# 4. A taken town doesn't rise while wardens stand in it.
	var life: TownLife = _main.town_life
	var st: Settlements = _main.terrain.heights.settlements
	var town := {}
	for s in st.near(0, 0, 9000.0):
		if not s.get("capital", false):
			town = s
			break
	var c: Vector2 = town["pos"]
	pts = PackedVector3Array([roots.points[0]])
	parents = PackedInt32Array([-1])
	var link := int(c.length() / 100.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	roots.load_points(pts, parents)
	_steps_life(TownLife.CHECK_EVERY + 0.5)
	var rec: Dictionary = life.towns.get(town["id"], {})
	_check(not rec.is_empty(), "roots reach %s" % town["name"])
	if not rec.is_empty():
		rec["rule"] = "taken"
		rec["fear"] = 0.4
		w.selected = 0
		w.order(Vector3(c.x + 5.0, 0, c.y + 5.0))
		for i in 2000:
			w.sim_step(DT)
			if b.state == "up":
				break
		w.sim_step(1.0)  # Tell the town.
		_check(life.guarded.has(town["id"]), "the band stands guard in %s" % town["name"])
		_steps_life(_main.DAY_LENGTH * 3.0)
		print("guarded taken town after 3 days: rule %s, fear %.2f" % [rec["rule"], rec["fear"]])
		_check(rec["rule"] == "taken" and rec["fear"] > 0.4, "a guarded taken town stays afraid and doesn't rise")

	# 5. Saving.
	var copy := JSON.parse_string(JSON.stringify(w.to_dict())) as Array
	var count := b.count
	w.from_dict(copy)
	_check(w.bands.size() == 1 and absf(w.bands[0].count - count) < 0.01, "a save keeps the band and its strength")
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _steps_life(seconds: float) -> void:
	for i in int(round(seconds / 0.5)):
		_main.town_life.sim_step(0.5)
		_main.sim_time += 0.5


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
