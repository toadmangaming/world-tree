extends SceneTree
## Headless check of the kingdoms: three neighbouring crowns with capitals of their own; land belongs
## to the nearest; the tree hears of its own king first and the others after; gifts and deeds move a
## crown; friends send tribute and foes knights; wars close roads, march soldiers, take feeding, and
## move the border; saves keep it all.
## Run: godot --headless --path . --script res://tests/realms_test.gd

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
	var realms: Realms = _main.realms
	var life: TownLife = _main.town_life
	var st: Settlements = _main.terrain.heights.settlements
	var day: float = _main.DAY_LENGTH
	realms.message.connect(func(t: String): _messages.append(t))
	realms.banner.connect(func(t: String): _messages.append(t))

	# 1. The map.
	var tempers := {}
	for r: Dictionary in realms.realms.values():
		tempers[r["temper"]] = true
		print("%s, ruled by %s from %s, %.0f km %s, %s" % [r["name"], r["crown"], r["capital"]["name"],
			(r["capital"]["pos"] as Vector2).length() / 1000.0, Realms.compass(r["capital"]["pos"]), Realms.TEMPERS[r["temper"]]])
	_check(st.crowns.size() == 3 and realms.realms.size() == 4, "three neighbours round the home kingdom")
	_check(tempers.size() == 4, "each with a temper of its own")
	_check(realms.at(Vector2.ZERO) == "capital", "the tree grows in the home kingdom")
	var other := ""
	for c in st.crowns:
		if realms.at(c["pos"]) != c["id"] or st.at(c["pos"].x, c["pos"].y).get("id", "") != c["id"]:
			other = c["id"]
	_check(other == "", "every crown holds its own capital, and it stands there")
	_check(realms.at(Vector2(9e6, 0)) == "", "far land is nobody's")
	var border := INF
	for i in 72:
		var dir := Vector2.from_angle(TAU * i / 72.0)
		for km in range(1, 90):
			if realms.at(dir * km * 1000.0) != "capital":
				border = minf(border, km)
				break
	print("nearest border: %.0f km from the tree" % border)
	_check(border > 10.0 and border < 60.0, "a border within the tree's reach")

	# 2. News.
	realms._hear_news()
	_check(realms.met().is_empty(), "a tree nobody knows hears nothing")
	var near := st.near(0, 0, 12000.0)
	for i in 3:
		life.towns[near[i]["id"]] = life._new_record(near[i])
	realms._hear_news()
	_check(realms.met().size() == 1 and realms.realms["capital"]["met"] and _heard("This land is part of"), "its own king first")
	for i in 3:
		_main.sim_time += day * 1.6
		realms._hear_news()
	_check(realms.met().size() == 4 and _heard("Carters bring word of") and realms.ties.size() == 6, "then the neighbours, one by one")
	_check(realms.next_war > 0.0, "and trouble is coming")

	# 3. What moves a crown.
	var r: Dictionary = realms.realms["crown:0"]
	var tree: TreeState = _main.tree
	tree.energy = 0.0
	_check(realms.gift("crown:0") != "", "a gift has to be paid for")
	tree.energy = tree.energy_cap()
	tree.nutrients = tree.nutrient_cap()
	var a: float = r["attitude"]
	_check(realms.gift("crown:0") == "" and r["attitude"] > a and tree.energy < tree.energy_cap(), "a gift warms them")
	tree.energy = tree.energy_cap()
	tree.nutrients = tree.nutrient_cap()
	_check(realms.gift("crown:0") != "", "one at a time")
	var home: Dictionary = realms.realms["capital"]
	a = home["attitude"]
	realms.deed(near[0]["id"], "taken", near[0]["name"])
	_check(home["attitude"] < a and home["deeds"].size() == 1, "taking a town angers the crown over it")
	r["attitude"] = 0.6
	tree.water = 0.0
	_step(realms)
	_step(realms)
	_check(r["stance"] == "friend" and tree.water > 0.0 and _heard("sends tribute"), "a friend sends tribute")
	home["attitude"] = -0.6
	_main.church.active = true
	_main.church.recruits = 0
	_step(realms)
	_main.sim_time += day
	home["attitude"] = -0.6
	_step(realms)
	_check(home["stance"] == "foe" and _main.church.recruits == 2, "a foe sends knights to the church")
	_check(realms.lean_on_lords(near[0]["id"]) < 0.0, "and turns its lords")
	_main.church.active = false
	print("\n".join(LordsPanel.crowns(realms, _main.sim_time / day)))

	# 4. War.
	realms.declare("capital", "crown:0")
	_check(realms.at_war("crown:0", "capital") and not realms.at_war("capital", "crown:1"), "two crowns at war")
	_check(realms.road_closed(st.capital["pos"], st.crowns[0]["pos"]) and not realms.road_closed(near[0]["pos"], near[1]["pos"]), "traders stay out of enemy land")
	tree.energy = tree.energy_cap()
	tree.nutrients = tree.nutrient_cap()
	a = r["attitude"]
	_check(realms.aid("crown:1") != "" and realms.aid("crown:0") == "" and realms.war["front"] < -0.1 and r["attitude"] > a, "feeding an army moves the front")
	var trade: Caravans = _main.caravans
	for i in 3:
		trade._asked = near[i]
		trade._look(near[i])
		trade._links[near[i]["id"]] = trade._found
	realms.next_march = 0.0
	realms._step_march()
	_check(not realms.march.is_empty() and _heard("march out of"), "soldiers march out of a town you know")
	_check(not realms.writhe(), "beyond your roots they march in peace")
	_main.sim_time += 20.0
	var p: Vector2 = trade.wagon_at(realms.march, 0)[0]
	_main.roots.load_points(PackedVector3Array([_main.roots.points[0], Vector3(p.x - 1.0, 0, p.y), Vector3(p.x + 1.0, 0, p.y)]), PackedInt32Array([-1, 0, 1]))
	var front: float = realms.war["front"]
	_check(realms.writhe() and realms.war["front"] < front and home["deeds"].back()[1] == false, "Writhe scatters them, and it costs them ground")
	_check(not realms.writhe(), "once")
	realms._process(0.1)
	_check(realms._men.size() == Realms.MARCH_MEN, "there are soldiers to see")
	_main.perception.add_circle(Vector3(p.x, 0, p.y), 60.0)
	realms._process(0.1)
	var poses := realms._men.map(func(m: MeshInstance3D) -> Variant: return m.get_instance_shader_parameter("gait"))
	_main.sim_time += 0.15
	realms._process(0.1)
	_check(range(poses.size()).any(func(k: int) -> bool: return poses[k] != null and realms._men[k].get_instance_shader_parameter("gait") != poses[k]), "whose legs move as they walk")
	_main.sim_time -= 0.15
	var d: Dictionary = JSON.parse_string(JSON.stringify(realms.to_dict()))

	var mid: Vector2 = (st.capital["pos"] as Vector2).lerp(st.crowns[0]["pos"], 0.49)
	_check(realms.at(mid) == "capital", "land just inside the border")
	realms.war["front"] = -1.0
	_step(realms)
	_check(realms.war.is_empty() and _heard("has beaten"), "the war is won")
	_check(realms.at(mid) == "crown:0", "and that land has a new crown")
	_check(realms.next_war > _main.sim_time + day * 5.0, "then some peace")

	# 5. Saves, new and old.
	realms.from_dict(d)
	var back: Dictionary = realms.realms["crown:0"]
	_check(back["met"] and back["name"] == r["name"] and back["crown"] == r["crown"] and absf(back["attitude"] - d["realms"]["crown:0"]["attitude"]) < 1e-4, "a save keeps the crowns")
	_check(realms.at_war("crown:0", "capital") and realms.ties.size() == 6, "and their war")
	_step(realms)
	realms.from_dict({})
	_check(realms.met().is_empty() and realms.realms.size() == 4 and realms.war.is_empty(), "an older save starts with no news")

	# 6. Far away, a city rules.
	var found := {}
	for i in range(3, 40):
		found = Realms.city_near(st, Vector2(i * 150000.0, 40000.0))
		if not found.is_empty():
			break
	_check(not found.is_empty() and found["tier"] == Settlements.CITY, "far off, %s rules its land" % found.get("name", ""))
	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _step(realms: Realms) -> void:
	realms.sim_step(Realms.CHECK_EVERY)


func _heard(part: String) -> bool:
	return _messages.any(func(m: String) -> bool: return m.contains(part))


func _check(ok: bool, what: String) -> void:
	print("%s %s" % ["ok  " if ok else "FAIL", what])
	_ok = _ok and ok
