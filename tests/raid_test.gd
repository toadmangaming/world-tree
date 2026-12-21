extends SceneTree
## Headless check of the church's raids on sworn towns: once the church is at war and a town is
## sworn to the tree, a raid sets out by road after RAID_FIRST; it arrives unseen most of the way,
## then burns roots in the town and pulls its faith back up until it leaves; a levy at home routs
## the next raid; rain turns raiders back on the road; the timer is saved; townsfolk talk of it.
## Run: godot --headless --path . --script res://tests/raid_test.gd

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
	var w: Wardens = _main.wardens
	var life: TownLife = _main.town_life
	var church: Church = _main.church
	var roots: RootNetwork = _main.roots
	church.message.connect(func(t: String): _said.append(t))
	w.message.connect(func(t: String): _said.append(t))
	_main.raining = false

	# 1. Roots through the nearest town, which is sworn to the tree; the church is at war.
	var st: Settlements = _main.terrain.heights.settlements
	var town := {}
	for s in st.near(0, 0, 9000.0):
		if not s.get("capital", false):
			town = s
			break
	var id: String = town["id"]
	var c: Vector2 = town["pos"]
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 20.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	# A ring of roots round the market for the raiders to find.
	var ring0 := pts.size()
	for k in 24:
		var a := TAU * k / 24.0
		var q := c + Vector2(cos(a), sin(a)) * float(town["radius"]) * 0.35
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(link if k == 0 else ring0 + k - 1)
	roots.load_points(pts, parents)
	_steps_life(TownLife.CHECK_EVERY + 0.5)
	var rec: Dictionary = life.towns.get(id, {})
	_check(not rec.is_empty(), "roots reach %s" % town["name"])
	if rec.is_empty():
		return _done()
	rec["rule"] = "sworn"
	rec["love"] = 0.85
	rec["faith"] = 0.2
	rec["faith_base"] = 0.15
	church.active = true
	church.next_crusade = 1e9
	church.sim_step(DT)
	_check(church.next_raid > _main.sim_time, "a sworn town puts a raid on the church's list (in %.0f s)" % (church.next_raid - _main.sim_time))
	_main.sim_time = church.next_raid + 1.0
	church.sim_step(DT)
	church.finish_raid_route()
	var raid: Church.Band = _band(church, "raid")
	_check(raid != null, "after %.0f s a raid sets out" % Church.RAID_FIRST)
	if raid == null:
		return _done()
	print("raid of %d on %s, road %.1f km; said: %s" % [raid.size(), town["name"], raid.length() / 1000.0, _said.back()])
	_check(raid.route[raid.route.size() - 1].distance_to(c) < float(town["radius"]), "its road ends in the town")
	_check(_said.back().contains("to punish %s" % town["name"]), "the player is warned")
	_check(not church.raiding(id), "far off on the road, it isn't in the town yet")

	# 2. It arrives and ravages: roots burn, faith creeps back, fear rises; then it goes home.
	var before := _root_length()
	var faith0 := float(rec["faith_base"])
	var fear0 := float(rec["fear"])
	var t := 0.0
	while raid.state == "go" and t < 2000.0:
		church.sim_step(DT)
		t += DT
	print("arrived after %.0f s (%.1f game days)" % [t, t / _main.DAY_LENGTH])
	_check(raid.state == "ravage", "it reaches the town and starts burning")
	_check(church.raiding(id), "the town knows raiders are in its streets")
	var lines := StrangerTalk.LINES["raid"] as Array
	_check(lines.size() >= 4, "townsfolk have raid lines")
	t = 0.0
	while raid.state == "ravage" and t < 600.0:
		church.sim_step(DT)
		t += DT
	var lost := before - _root_length()
	print("ravaged %.0f s: %.0f m of roots lost, faith_base %.2f -> %.2f, fear %.2f -> %.2f" % [t, lost, faith0, rec["faith_base"], fear0, rec["fear"]])
	_check(lost > 5.0, "roots in the town burn")
	_check(float(rec["faith_base"]) > faith0 + 0.15 and float(rec["fear"]) > fear0, "the town's faith creeps back and it grows afraid")
	_check(raid.state == "home" and absf(t - Church.RAID_STAY) < 2.0, "after %.0f s they go home" % Church.RAID_STAY)
	church.bands.erase(raid)
	_check(church.next_raid > _main.sim_time, "another raid is due")

	# 3. Next time the town's levy is at home: it routs the raiders.
	rec["faith_base"] = 0.15
	roots.load_points(pts, parents)
	w.muster(town)
	_main.sim_time = church.next_raid + 1.0
	church.sim_step(DT)
	church.finish_raid_route()
	raid = _band(church, "raid")
	_check(raid != null, "a second raid sets out")
	if raid == null:
		return _done()
	t = 0.0
	while raid.state == "go" and t < 2000.0:
		church.sim_step(DT)
		w.sim_step(DT)
		t += DT
	t = 0.0
	before = _root_length()
	while raid.state == "ravage" and t < 600.0:
		church.sim_step(DT)
		w.sim_step(DT)
		t += DT
	var li := w.levy_of(id)
	print("levy vs raid: raid %s after %.0f s; levy left %.2f; roots lost %.0f m; said: %s" % [raid.state, t,
		w.bands[li].count if li >= 0 else 0.0, before - _root_length(), _said.back()])
	_check(raid.state == "home" and t < Church.RAID_STAY * 0.5, "the levy drives them off quickly")
	_check(_said.any(func(x: String): return x.contains("broke and ran from")), "the player is told they ran")
	church.bands.erase(raid)

	# 4. Rain turns a raid back on the last stretch of road.
	_main.sim_time = church.next_raid + 1.0
	church.sim_step(DT)
	church.finish_raid_route()
	raid = _band(church, "raid")
	_main.raining = true
	t = 0.0
	while raid != null and raid.state == "go" and t < 2000.0:
		church.sim_step(DT)
		t += DT
	_main.raining = false
	_check(raid != null and raid.state == "home" and raid.s < raid.length(), "rain turns the raiders back on the road")
	church.bands.erase(raid)

	# 5. Saved: when the next raid comes.
	var d := JSON.parse_string(JSON.stringify(church.to_dict())) as Dictionary
	var due := church.next_raid
	church.next_raid = -1.0
	church.from_dict(d)
	_check(absf(church.next_raid - due) < 1.0, "a save keeps when the next raid comes")

	# 6. No raids once the cathedral has fallen.
	church.fallen = true
	church.bands.clear()
	_main.sim_time = church.next_raid + 1.0
	church.sim_step(DT)
	church.finish_raid_route()
	_check(_band(church, "raid") == null, "no raids after the cathedral falls")
	return _done()


func _band(church: Church, kind: String) -> Church.Band:
	for b: Church.Band in church.bands:
		if b.kind == kind:
			return b
	return null


func _root_length() -> float:
	var total := 0.0
	for v: float in _main.roots.cell_lengths.values():
		total += v
	return total


func _steps_life(seconds: float) -> void:
	for i in int(round(seconds / 0.5)):
		_main.town_life.sim_step(0.5)
		_main.sim_time += 0.5


func _done() -> bool:
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false
