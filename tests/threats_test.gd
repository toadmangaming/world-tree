extends SceneTree
## Headless check of the threat ladder: who comes at which height, that each kind does its harm,
## and that Writhe, lightning, rain and the church's shared fear calls drive them off.
## Run: godot --headless --path . --script res://tests/threats_test.gd

const DT := 0.1

var _main: Node
var _ok := true
var _messages: Array[String] = []
var _banners: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var th: Threats = _main.threats
	th.message.connect(func(t: String): _messages.append(t))
	th.banner.connect(func(t: String): _banners.append(t))
	var tree: TreeState = _main.tree

	# 1. A seed is left alone; the first deer comes after FIRST once the tree is a Seedling.
	_steps(Threats.FIRST + 5.0)
	_check(th.bands.is_empty(), "nothing comes for a seed")
	tree.height = 1.6
	_steps(25.0)
	_check(th.bands.size() == 1 and th.bands[0].kind == "deer", "a deer comes for a seedling")

	# 2. Deer browse at the leaves, and one Writhe sends them off.
	var b: Threats.Band = th.bands[0]
	_until(func(): return b.state == "work", 120.0)
	_check(b.state == "work", "the deer reach the leaves")
	tree.energy = 50.0
	tree.health = 100.0
	_steps(20.0)
	_check(tree.energy < 50.0, "deer eat energy (%.1f left of 50)" % tree.energy)
	tree.energy = tree.energy_cap()
	_main._power_cooldown = 0.0
	_main.use_power("writhe")
	_check(b.state == "home" and b.routed, "one Writhe routs the deer")
	_until(func(): return th.bands.is_empty(), 200.0)
	_check(th.bands.is_empty(), "the deer leave the map")
	var gap: float = th.next_at - _main.sim_time
	_check(gap >= Threats.GAP.x - 1.0 and gap <= Threats.GAP.y, "the next threat waits %.0f s" % gap)

	# 3. The ladder: each new rung comes first as soon as the tree is tall enough.
	var ladder := [[3.5, "gatherers"], [5.0, "boars"], [13.0, "bandits"], [20.0, "surveyor"], [31.0, "hunter"]]
	for rung in ladder:
		tree.height = rung[0]
		var k := th.pick_kind()
		_check(k == rung[1], "at %.1f m the next new threat is %s (got %s)" % [rung[0], rung[1], k])
		th.met[k] = true
	tree.height = 15.0
	_check(th.pick_kind() != "deer", "deer stop coming once the tree is past their reach")
	th.met.clear()

	# 4. Gatherers hack at the trunk; two Writhes drive them off.
	tree.height = 3.5
	b = _send_and_wait(th, "gatherers")
	tree.health = 100.0
	_steps(10.0)
	_check(tree.health < 100.0, "gatherers hurt the trunk (%.1f)" % tree.health)
	_writhe_until_routed(b, 3)
	_check(b.routed, "Writhe drives the gatherers off")
	_clear(th)

	# 5. Boars tear up roots.
	tree.height = 5.0
	_fan_of_roots(Vector2(12, 8))
	var lost := [0.0]
	th.roots_lost.connect(func(m: float): lost[0] += m)
	b = _send_and_wait(th, "boars")
	_steps(Threats.BOAR_EVERY * 3.0 + 1.0)
	print("boars tore up %.1f m of %.0f m of root in 3 bites" % [lost[0], 8 * 42.0])
	_check(lost[0] > 1.0, "boars tear up roots")
	_check(lost[0] < 3.0 * Threats.BOAR_MAX_BITE + 1.0, "boars chew root ends, not whole roots")
	_writhe_until_routed(b, 5)
	_check(b.routed, "Writhe drives the boars off")
	_clear(th)

	# 6. Bandits camp by the road; driving them off leaves grain in the soil.
	tree.height = 13.0
	tree.stage = 3
	b = _send_and_wait(th, "bandits")
	_check(b.spot.distance_to(Vector2.ZERO) < 30.0, "bandits camp by the road near the tree (%.0f m)" % b.spot.length())
	var n0 := 10.0
	tree.nutrients = n0
	_writhe_until_routed(b, 8)
	_check(b.routed, "Writhe drives the bandits off")
	_check(tree.nutrients > n0 + 50.0, "their stolen grain feeds the tree (%.0f)" % tree.nutrients)
	_clear(th)

	# 7. A surveyor left alone brings the timber crew; one frightened off doesn't.
	tree.height = 20.0
	b = _send_and_wait(th, "surveyor")
	_until(func(): return b.state == "home", 100.0)
	_check(th.crew_at > 0.0, "an unfrightened surveyor sends for a timber crew")
	_until(func(): return th.bands.is_empty(), 200.0)
	th.next_at = INF
	_until(func(): return not th.bands.is_empty(), Threats.CREW_DELAY + 10.0)
	_check(not th.bands.is_empty() and th.bands[0].kind == "woodsmen", "the timber crew comes a day later")
	b = th.bands[0]
	_until(func(): return b.state == "work", 200.0)
	tree.health = 100.0
	_steps(10.0)
	_check(tree.health < 95.0, "woodsmen chop hard (%.1f)" % tree.health)
	# Lightning, through the church (as the Storm Oak's bolts do), scatters them.
	for i in 3:
		_main.church.lightning(Vector3(0, 0, 0), 10.0)
	_check(b.routed, "lightning scatters the woodsmen")
	_clear(th)
	b = _send_and_wait(th, "surveyor")
	_writhe_until_routed(b, 5)
	_check(b.routed and th.crew_at < 0.0, "a frightened surveyor brings no crew")
	_clear(th)

	# 8. The witch-hunter burns, and rain puts him out.
	tree.height = 31.0
	b = _send_and_wait(th, "hunter")
	tree.health = 100.0
	_steps(5.0)
	_check(tree.health < 100.0, "the witch-hunter's torches burn (%.1f)" % tree.health)
	_main.raining = true
	_steps(0.5)
	_main.raining = false
	_check(b.routed, "rain sends the witch-hunter off")
	_clear(th)

	# 9. The evolutions' and wardens' shared fear call reaches threats too.
	tree.height = 5.0
	b = _send_and_wait(th, "boars")
	var hit: int = _main.church.frighten_at(Vector3(b.spot.x, 0, b.spot.y), 10.0, 0.3)
	_check(hit > 0, "Church.frighten_at reaches the boars (%d)" % hit)
	_check(_main.church.nearest_zealot(Vector3(b.spot.x, 0, b.spot.y), 20.0) != Vector3.INF, "wardens can find the boars")
	_clear(th)

	# 10. The schedule survives a save.
	th.next_at = _main.sim_time + 77.0
	th.crew_at = _main.sim_time + 40.0
	th.met = {"deer": true, "boars": true}
	var d := th.to_dict()
	th.from_dict(JSON.parse_string(JSON.stringify(d)))
	_check(absf(th.next_at - _main.sim_time - 77.0) < 0.01 and th.met.has("boars") and absf(th.crew_at - _main.sim_time - 40.0) < 0.01,
		"the schedule is saved and loaded")
	_check(_banners.size() >= 4, "new kinds come with a banner (%d)" % _banners.size())
	return _finish()


func _send_and_wait(th: Threats, kind: String) -> Threats.Band:
	_clear(th)
	th.next_at = INF
	var b := th.send(kind)
	_until(func(): return b.state == "work", 300.0)
	_check(b.state == "work", "%s arrive and get to work" % kind)
	return b


func _writhe_until_routed(b: Threats.Band, tries: int) -> void:
	for i in tries:
		if b.routed:
			return
		_main.tree.energy = _main.tree.energy_cap()
		_main._power_cooldown = 0.0
		_main.use_power("writhe")
		_steps(1.0)
	print("  %s routed: %s" % [b.kind, b.routed])


func _clear(th: Threats) -> void:
	th.bands.clear()
	th.crew_at = -1.0


## Roots like a player draws them: eight strokes out from the trunk, each with side roots.
func _fan_of_roots(_at: Vector2) -> void:
	var roots: RootNetwork = _main.roots
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	for k in 8:
		var a := TAU * k / 8.0
		var d := Vector2(cos(a), sin(a))
		var prev := 0
		for step in range(1, 13):  # 24 m in 2 m pieces.
			var q := d * step * 2.0
			pts.append(Vector3(q.x, 0, q.y))
			parents.append(prev)
			prev = pts.size() - 1
			if step % 4 == 0:  # A 6 m side root.
				var side := Vector2(-d.y, d.x) * (1.0 if step % 8 == 0 else -1.0)
				var sp := prev
				for j in range(1, 4):
					var r := q + side * j * 2.0
					pts.append(Vector3(r.x, 0, r.y))
					parents.append(sp)
					sp = pts.size() - 1
	roots.load_points(pts, parents)


func _until(cond: Callable, max_s: float) -> void:
	var t0: float = _main.sim_time
	while not cond.call() and _main.sim_time - t0 < max_s:
		_steps(1.0)


func _steps(seconds: float) -> void:
	for i in int(round(seconds / DT)):
		_main.threats.sim_step(DT)
		_main.sim_time += DT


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
