extends SceneTree
## Headless check of the church's war on the tree: it wakes when roots reach the capital, its
## cleansers burn roots in the city, crusades find the road to the trunk and set it on fire, and
## rain, Writhe and lightning drive them off.
## Run: godot --headless --path . --script res://tests/church_test.gd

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
	var church: Church = _main.church
	church.message.connect(func(t: String): _messages.append(t))
	church.banner.connect(func(t: String): _banners.append(t))
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	var cap: Dictionary = _main.terrain.heights.settlements.capital
	_check(not cap.is_empty(), "the world has a capital")
	print("capital %s at %.1f km, seat %.0f m from its centre" % [cap["name"], (cap["pos"] as Vector2).length() / 1000.0,
		church._seat.distance_to(cap["pos"])])

	# 1. Roots at home only: the church sleeps.
	_steps(10.0)
	_check(not church.active, "church sleeps while roots stay home")

	# 2. A long root to the capital with a fan of roots near the cathedral.
	var seat: Vector2 = church._seat
	var at: Vector2 = seat + (cap["pos"] - seat).normalized() * 25.0
	var h: float = _main.terrain.height_at(at.x, at.y)
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(at.length() / 100.0)
	for k in range(1, link + 1):  # The long way there, in 100 m pieces like real roots.
		var q := at * (float(k) / link)
		pts.append(Vector3(q.x, 0.0, q.y))
		parents.append(k - 1)
	var hub := pts.size() - 1
	pts[hub].y = h
	for i in 40:
		var a := i * 0.9
		var r := 2.0 + i * 0.5
		pts.append(Vector3(at.x + cos(a) * r, h, at.y + sin(a) * r))
		parents.append(hub if i % 5 == 0 else pts.size() - 2)
	roots.load_points(pts, parents)
	var start_len := roots.total_length
	_steps(Church.CHECK_EVERY + DT * 2)
	_check(church.active, "church wakes when roots reach the capital")
	_check(_banners.size() == 1, "one banner when the church wakes (%s)" % [_banners])

	# 3. Cleansers walk from the close and burn roots in the city.
	var lost := [0.0]
	var on_lost := func(m: float): lost[0] += m
	church.roots_lost.connect(on_lost)
	var t0: float = _main.sim_time
	while lost[0] == 0.0 and _main.sim_time - t0 < 120.0:
		_steps(1.0)
	church.roots_lost.disconnect(on_lost)
	print("cleansers burned %.0f m of %.0f m in the city after %.0f s" % [lost[0], start_len, _main.sim_time - t0])
	_check(lost[0] > 5.0, "cleansers burn city roots")
	_check(lost[0] < 400.0, "cleansers burn only near where they reach")
	_check(roots.total_length < start_len, "root length drops")

	# 4. The crusade's road.
	var t_route := Time.get_ticks_msec()
	church.finish_route()
	var route: PackedVector2Array = church._route
	var cum := Crowds._running(route)
	print("route: %d points, %.1f km (straight %.1f km), last town %s, %d ms" % [route.size(), cum[cum.size() - 1] / 1000.0,
		seat.length() / 1000.0, church._route_from, Time.get_ticks_msec() - t_route])
	_check(route.size() > 10, "route follows roads")
	_check(route[0].distance_to(seat) < 1.0, "route starts at the cathedral")
	_check(route[route.size() - 1].length() < 8.0, "route ends at the trunk")
	_check(cum[cum.size() - 1] < seat.length() * 2.0, "route is not wildly long")
	_check(church._route_from != "", "route knows the last town on the way")

	# 5. A crusade marches, arrives and burns the trunk.
	church.bands = church.bands.filter(func(b): return b.kind != "crusade")
	tree.health = TreeState.HEALTH_CAP
	tree.grace = 0.0
	_main.sim_time = church.next_crusade
	var b: Church.Band = _march(church)
	_check(b != null and b.state == "burn", "crusade reaches the trunk and burns it")
	if b == null:
		return _finish()
	var before := tree.health
	_steps(10.0, true)
	church._process(0.0)
	print("10 s of fire: health %.1f -> %.1f (%d zealots)" % [before, tree.health, b.size()])
	_check(tree.health < before - 10.0 and tree.health > before - 30.0, "fire hurts the trunk")
	_check(church._fire.visible, "fire drawn at the trunk")
	_check(church._views.size() >= b.size(), "zealots drawn at the trunk")
	_main.raining = true
	_steps(DT * 2, true)
	_main.raining = false
	_check(b.state == "home", "rain puts out the fire")
	_steps(Church.NEAR * 1.6 / Church.WALK, true)
	_check(not church.bands.has(b), "beaten crusade leaves")

	# 6. Writhe: two are not enough, three rout them.
	tree.health = TreeState.HEALTH_CAP
	_main.sim_time = church.next_crusade
	b = _march(church)
	_check(b != null and b.state == "burn", "second crusade arrives")
	if b != null:
		church.writhe(1.0)
		church.writhe(1.0)
		_check(b.state == "burn", "two Writhes do not rout zealots")
		church.writhe(1.0)
		_check(b.state == "home", "three Writhes rout zealots")
		church.bands.erase(b)

	# 7. Lightning at the trunk scatters them.
	_main.sim_time = church.next_crusade
	b = _march(church)
	if b != null:
		church.lightning(Vector3.ZERO, 10.0)
		_check(b.state == "home", "lightning at the trunk routs zealots")
		church.bands.erase(b)

	# 7b. Each evolution has its own way to drive them off.
	var evo: Evolution = _main.evolution
	tree.energy = tree.energy_cap()
	_evo_case(church, ["evo_sun", "sanctuary"], func() -> int:
		for k in 2:
			evo.cooldown = 0.0
			tree.energy = 10000.0
			print("    " + evo.use_power(null))
		return 2)
	_evo_case(church, ["evo_spore", "spore_cloud"], func() -> int:
		for k in 2:
			evo.cooldown = 0.0
			tree.energy = 10000.0
			print("    " + evo.use_power(Vector3(3.0, 0, 0)))
		return 2)
	_evo_case(church, ["evo_death", "grave_call"], func() -> int:
		for k in 3:
			evo._add_thrall(Vector3(6.0 + k, 0, 5.0))
		var t_start: float = _main.sim_time
		var zb: Church.Band = _crusade_at_trunk(church)
		while zb != null and zb.state == "burn" and _main.sim_time - t_start < 60.0:
			evo._step_thralls(DT)
			church.sim_step(DT)
			_main.sim_time += DT
		print("    the dead routed them in %.0f s" % (_main.sim_time - t_start))
		for th in evo.thralls:
			th["view"].queue_free()
		evo.thralls.clear()
		return 0)
	_evo_case(church, ["evo_storm", "lightning"], func() -> int:
		var t_start: float = _main.sim_time
		var zb: Church.Band = _crusade_at_trunk(church)
		evo._zealot_strike_timer = 0.0
		while zb != null and zb.state == "burn" and _main.sim_time - t_start < 200.0:
			evo.sim_step(DT, 0.0, false)
			church.sim_step(DT)
			_main.sim_time += DT
		print("    the sky routed them in %.0f s" % (_main.sim_time - t_start))
		return 0)

	# 8. Rain on the way turns them back before they arrive.
	_main.sim_time = church.next_crusade
	_steps(DT)
	b = _crusade(church)
	_check(b != null, "eighth crusade sets out")
	if b != null:
		_main.raining = true
		while b.state == "go":
			_steps(1.0, true)
		_main.raining = false
		_check(b.length() - b.s < Church.NEAR * 2.0 and b.length() - b.s > 1.0, "rain turns them back on the road (%.0f m out)" % (b.length() - b.s))
	_check(church.crusades == 8, "each crusade counted (%d)" % church.crusades)

	# 9. Townsfolk talk about it once the church is roused.
	var heard := 0
	var ctx := {"town": cap["name"], "capital": cap["name"], "in_capital": true, "crusade": true}
	for seed in 200:
		var who := StrangerTalk.who(seed, false)
		for line in StrangerTalk.overheard(seed, who, ctx, 5000.0, 12.0):
			if StrangerTalk.LINES["crusade"].has(line):
				heard += 1
	ctx.erase("crusade")
	var before_rouse := 0
	for seed in 200:
		for line in StrangerTalk.overheard(seed, StrangerTalk.who(seed, false), ctx, 5000.0, 12.0):
			if StrangerTalk.LINES["crusade"].has(line):
				before_rouse += 1
	print("crusade talk: %d lines from 200 townsfolk (%d without the church roused)" % [heard, before_rouse])
	_check(heard > 40 and before_rouse == 0, "townsfolk talk about the crusade only once it has begun")

	# 10. Save and load.
	var d := church.to_dict()
	var copy := JSON.parse_string(JSON.stringify(d)) as Dictionary
	church.active = false
	church.crusades = 0
	church.from_dict(copy)
	_check(church.active and church.crusades == 8, "save keeps the church's state")
	_check(absf(church.next_crusade - _main.sim_time - float(d["next"])) < 0.01, "save keeps when the next crusade comes")
	return _finish()


## Steps the church (and the clock). With `fixed`, the tree heals nothing in between.
func _steps(seconds: float, _fixed := false) -> void:
	for i in int(round(seconds / DT)):
		_main.church.sim_step(DT)
		_main.sim_time += DT


## Gives the tree an evolution (and its power), marches the next crusade to the trunk, lets
## `act` fight it, and checks the zealots ran. Takes the evolution away again after.
func _evo_case(church: Church, skills: Array, act: Callable) -> void:
	var tree: TreeState = _main.tree
	for k in skills:
		tree.skills.levels[k] = 1
	tree.health = TreeState.HEALTH_CAP
	_main.sim_time = church.next_crusade
	var b := _march(church)
	if b != null and b.state == "burn":
		act.call()
		_check(b.state == "home", "%s drives the zealots off" % skills[0])
	else:
		_check(false, "crusade reaches the trunk for %s" % skills[0])
	church.bands.erase(b)
	for k in skills:
		tree.skills.levels.erase(k)


func _crusade_at_trunk(church: Church) -> Church.Band:
	for x: Church.Band in church.bands:
		if x.kind == "crusade" and x.state == "burn":
			return x
	return null


func _crusade(church: Church) -> Church.Band:
	for x: Church.Band in church.bands:
		if x.kind == "crusade" and x.state == "go":
			return x
	return null


## Lets the next crusade set out and march until it burns or gives up.
func _march(church: Church) -> Church.Band:
	_steps(DT)
	var b := _crusade(church)
	if b == null:
		print("no crusade set out")
		return null
	var t0: float = _main.sim_time
	var warned := _messages.size()
	while b.state == "go" and _main.sim_time - t0 < Church.JOURNEY + 2000.0:
		_steps(1.0)
	print("crusade %d (%d zealots) arrived after %.0f s, state %s" % [church.crusades, b.size(), _main.sim_time - t0, b.state])
	var heard := false
	for k in range(warned, _messages.size()):
		if "torches" in _messages[k]:
			heard = true
	_check(heard, "a warning as the crusade comes near")
	return b


func _check(cond: bool, what: String) -> void:
	print(("ok   " if cond else "FAIL ") + what)
	if not cond:
		_ok = false


func _finish() -> bool:
	for m in _messages:
		print("  msg: " + m)
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	return true
