extends SceneTree
## Headless check of the noble houses: every town has a lord (its own if walled, else the nearest
## seat's), the same each time; a lord remembers deeds; a friend sends gifts, keeps its people from
## the crusades and swears fealty; an enemy sends axemen, which Writhe or a band turns back; saves
## keep it all.
## Run: godot --headless --path . --script res://tests/houses_test.gd

const DT := 0.5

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
	var houses: Houses = _main.houses
	var life: TownLife = _main.town_life
	var st: Settlements = _main.terrain.heights.settlements
	houses.message.connect(func(t: String): _messages.append(t))
	life.message.connect(func(t: String): _messages.append(t))

	# 1. Who holds what.
	var villages: Array = st.near(0, 0, 12000.0).filter(func(s: Dictionary) -> bool: return s["tier"] < Settlements.TOWN)
	var t0 := Time.get_ticks_msec()
	var seats := {}
	for s in villages:
		var seat := Houses.seat_of(st, s)
		seats[seat.get("id", "")] = seats.get(seat.get("id", ""), 0) + 1
		if seats[seat["id"]] == 1:
			var who := Houses.identity(seat)
			print("%s of House %s, seat %s (%d people, %.0f km off), wants %s" % [who["lord"], who["name"], seat["name"],
				seat["people"], seat["pos"].length() / 1000.0, Houses.WANTS[who["want"]]])
	print("%d villages within 12 km answer to %d seats (%d ms)" % [villages.size(), seats.size(), Time.get_ticks_msec() - t0])
	_check(not seats.has(""), "every village near home has a lord")
	_check(Houses.seat_of(st, st.capital)["id"] == "capital", "the capital is its own seat")
	_check(Houses.identity(st.capital)["want"] == Houses.REALM, "and the crown sits there")
	_check(Houses.identity(st.capital) == Houses.identity(st.capital), "a house is the same every time")

	# 2. Roots reach a village: its lord is known.
	var town: Dictionary = villages[0]
	var c: Vector2 = town["pos"]
	_grow_to(c, int(float(town["radius"]) * TownLife.HOLD_ROOTS / 2.0 * 1.3) + 10, float(town["radius"]) * 0.8)
	_steps(TownLife.CHECK_EVERY + Houses.CHECK_EVERY + DT)
	houses.finish()
	var id: String = town["id"]
	var h := houses.holder(id)
	_check(not h.is_empty() and _heard("on the land of"), "the lord of %s is met" % town["name"])
	if h.is_empty():
		return _finish()
	var seat_id: String = h["seat"]["id"]
	h["want"] = Houses.HARVEST
	print("\n".join(LordsPanel.describe(houses, life, 0.0)))

	# 3. Deeds are remembered, once each per while.
	var t: Dictionary = life.towns[id]
	h["standing"] = 0.0
	t["food"] = 0.3
	life.felt("fruit")
	var after: float = h["standing"]
	_check(after > 0.1, "feeding a hungry town pleases a lord who wants full barns (%.2f)" % after)
	t["food"] = 0.3
	life.felt("fruit")
	_check(is_equal_approx(h["standing"], after), "doing it again at once doesn't count twice")
	life.felt("writhe")
	_check(h["standing"] < after and h["deeds"].size() == 2, "Writhe displeases, and both are remembered")

	# 4. A friend.
	h["standing"] = 0.6
	t["love"] = 0.75
	t["fear"] = 0.0
	t["food"] = 0.9
	_main.tree.water = 0.0
	_messages.clear()
	_house_step(houses)
	_check(h["stance"] == "ally" and _heard("calls you a friend"), "a high standing makes a friend")
	h["next_gift"] = 0.0
	_house_step(houses)
	_check(_heard("sends wagons") and _main.tree.water > 0.0, "friends send gifts (%.0f water)" % _main.tree.water)
	_main.church.active = true
	_main.church.next_crusade = _main.sim_time + 1e6
	t["fear"] = 0.7
	t["faith"] = 0.8
	life._new_day()
	_check(not _heard("to the church's crusade"), "a friend's people stay out of the crusade")
	h["stance"] = ""
	life._new_day()
	_check(_heard("to the church's crusade"), "without that, the same town backs it")
	_check(houses.talk(id) == "lord" and houses.town_line(id).begins_with("Held by"), "people speak of their lord")

	# 5. Fealty brings the lord's towns along.
	h["stance"] = "ally"
	h["fealty"] = true
	t["love"] = 0.4
	t["fear"] = 0.0
	t["sway"] = 0.0
	var days := 0
	while t["rule"] == "" and days < 6:
		_steps(_main.DAY_LENGTH)
		h["standing"] = 0.9
		days += 1
	_check(t["rule"] == "sworn" and days <= 3, "a sworn lord's town follows in %d days" % days)
	life._free(t)

	# 6. An enemy.
	h["fealty"] = false
	h["stance"] = ""
	h["standing"] = -0.7
	t["love"] = 0.0
	t["fear"] = 0.7
	t["food"] = 0.2
	_messages.clear()
	_house_step(houses)
	_check(h["stance"] == "foe" and _heard("handing out axes"), "a low standing makes an enemy")
	h["next_cut"] = 0.0
	_house_step(houses)
	_check(not houses.cut.is_empty() and _heard("men with axes"), "axemen set out")
	_check(houses.men_positions().size() == Houses.CUT_MEN, "there are men to see")
	_main._power_cooldown = 0.0
	_main.tree.energy = 100.0
	_main.use_power("writhe")
	_check(houses.cut.is_empty() and _heard("drop their axes"), "Writhe sends them running")
	_check(h["next_cut"] > _main.sim_time + _main.DAY_LENGTH * 4.0, "and they stay away a while")
	h["next_cut"] = 0.0
	h["standing"] = -0.7
	_house_step(houses)
	var before: float = _main.roots.total_length
	_messages.clear()
	for i in 400:
		if houses.cut.is_empty():
			break
		_steps(1.0)
	_check(_heard("Axemen of House") and _main.roots.total_length < before, "left alone they cut roots (%.0f m)" % (before - _main.roots.total_length))
	_steps(TownLife.CHECK_EVERY)
	h["next_cut"] = 0.0
	h["standing"] = -0.7
	_house_step(houses)
	var at: Vector2 = houses.cut["at"]
	var b := Wardens.Band.new()
	b.pos = Vector3(at.x, 0, at.y)
	_main.wardens.bands.append(b)
	_messages.clear()
	houses.sim_step(DT)
	_check(houses.cut.is_empty() and _heard("standing over your roots"), "a band standing there turns them back")
	_main.wardens.bands.clear()

	# 7. Saving.
	var d: Dictionary = JSON.parse_string(JSON.stringify(houses.to_dict()))
	var was := h.duplicate(true)
	houses.from_dict(d)
	var now := houses.holder(id)
	var same := not now.is_empty()
	for k in ["name", "lord", "field", "stance", "fealty"]:
		same = same and now[k] == was[k]
	_check(same and absf(now["standing"] - was["standing"]) < 1e-4 and now["deeds"].size() == was["deeds"].size(), "a save keeps the house as it was")
	_check(houses.houses.has(seat_id) and houses.of[id] == seat_id, "and who holds what")
	_check(not LordsPanel.describe(houses, life, 5.0).is_empty(), "the panel reads after loading")
	return _finish()


func _house_step(houses: Houses) -> void:
	houses.sim_step(Houses.CHECK_EVERY)


## Roots from the trunk straight to `c`, then a spiral of `n` 2 m pieces through the town.
func _grow_to(c: Vector2, n: int, r: float) -> void:
	var pts := PackedVector3Array([_main.roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 10.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, 0, q.y))
		parents.append(pts.size() - 2)
	var pos := c
	var a := 0.0
	for k in n:
		a += 2.0 / maxf(8.0 + r * k / n, 8.0) * 1.0
		var goal := c + Vector2.from_angle(a) * (r * k / n)
		pos = pos.move_toward(goal, 2.0)
		pts.append(Vector3(pos.x, 0, pos.y))
		parents.append(pts.size() - 2)
	_main.roots.load_points(pts, parents)


func _steps(seconds: float) -> void:
	for i in int(ceil(seconds / DT)):
		_main.sim_time += DT
		_main.town_life.sim_step(DT)
		_main.houses.sim_step(DT)


func _heard(part: String) -> bool:
	return _messages.any(func(m: String) -> bool: return m.contains(part))


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	_ok = _ok and ok


func _finish() -> bool:
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true
