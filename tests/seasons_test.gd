extends SceneTree
## Headless check of the year: the calendar, what each season does to light, rain, thirst, crops and
## gifts, the harvest feast, grass fires and both ways to put them out, falling stars, and saving.
## Run: godot --headless --path . --script res://tests/seasons_test.gd

const SAVE := "user://seasons_test.json"

var _main: Node
var _ok := true
var _said: Array[String] = []
var _banners: Array[String] = []


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var s: Seasons = _main.seasons
	var tree: TreeState = _main.tree
	var village: Village = _main.village
	var day: float = _main.DAY_LENGTH
	s.message.connect(func(t: String): _said.append(t))
	s.banner.connect(func(t: String): _banners.append(t))

	# 1. The calendar.
	_check(s.index() == Seasons.SPRING and s.title() == "Spring, day 1", "the game starts in spring")
	s.sim_step(0.1)
	_check(_banners.is_empty(), "with no banner for it")
	var order := []
	for k in 5:
		s.jump_to(k)
		s.sim_step(0.1)
		order.append(s.index())
	_check(order == [0, 1, 2, 3, 0] and s.year() == 1 and _banners.size() == 4, "four seasons, then a new year")

	# 2. Light, rain, thirst and growth.
	var noon := {}
	var wet := {}
	for k in 4:
		_main.sim_time = 0.0
		s.jump_to(k, 1.23)
		_main.raining = false
		noon[k] = _main.daylight()
		var drops := 0
		_main.weather_time = 0.0
		for i in 6400:
			_main.weather_time += 0.1 * s.effect("rain")
			drops += 1 if fmod(_main.weather_time, _main.RAIN_EVERY) > _main.RAIN_EVERY - _main.RAIN_DURATION * s.effect("rain") else 0
		wet[k] = drops * 0.1
	_check(noon[3] < noon[0] * 0.75 and noon[1] > noon[0], "winter sun is weak, summer sun strong (%.2f %.2f %.2f %.2f)" % [noon[0], noon[1], noon[2], noon[3]])
	_check(wet[1] < wet[0] * 0.7, "summer is dry (%.0f s of rain in two days, spring %.0f s)" % [wet[1], wet[0]])
	s.jump_to(Seasons.SPRING)
	s.sim_step(0.1)
	var cheap := tree.growth_cost_per_meter().x
	s.jump_to(Seasons.SUMMER)
	s.sim_step(0.1)
	_check(cheap < tree.growth_cost_per_meter().x, "growing is cheapest in spring")

	# 3. Fields and gifts.
	var grown := {}
	for k in 4:
		s.jump_to(k)
		village.food = 0.0
		village._grow_crops(1.0)
		grown[k] = village.food
	_check(grown[3] == 0.0 and grown[2] > grown[0], "autumn fills the barns and winter grows nothing")
	s.jump_to(Seasons.AUTUMN)
	_check(village.offering_mult() == 2.0, "autumn gifts count double")

	# 4. The feast, once a year, for a tree they like.
	village.knows_tree = true
	for v in village.villagers:
		v.love = 0.5
	s.jump_to(Seasons.AUTUMN, 1.25)
	for i in 30:
		s.sim_step(0.1)
	var coming := village.villagers.filter(func(v: Villager) -> bool: return v.errand == "offering").size()
	_check(coming == Seasons.FEAST_GUESTS, "%d people set out from the harvest feast" % coming)
	var said := _said.size()
	for i in 30:
		s.sim_step(0.1)
	_check(_said.size() == said, "once a year")

	# 5. Grass fires.
	var roots: RootNetwork = _main.roots
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	for arm in 6:
		var prev := 0
		for step in range(1, 13):
			var q := Vector3(cos(arm * TAU / 6.0), 0, sin(arm * TAU / 6.0)) * step * 2.0
			pts.append(Vector3(q.x, _main.terrain.height_at(q.x, q.z), q.z))
			parents.append(prev)
			prev = pts.size() - 1
	roots.load_points(pts, parents)
	var whole := roots.total_length
	_main.raining = false
	s.jump_to(Seasons.SPRING, 2.0)
	s.next_fire = -1.0
	_run(s, 300.0)
	_check(s.fire.is_empty(), "no fires in spring")
	s.jump_to(Seasons.SUMMER, 0.0)
	_run(s, Seasons.FIRST_FIRE + 1.0)
	_check(not s.fire.is_empty() and s.status_line() != "", "one in summer: %s" % s.status_line())
	tree.energy = tree.energy_cap()
	tree.height = 5.0
	tree.energy = 60.0
	_main._power_cooldown = 0.0
	_main.use_power("writhe")
	_check(s.fire.is_empty() and s.fires_out == 1 and roots.total_length == whole, "writhing smothers it")
	s.start_fire()
	_main.raining = true
	s.sim_step(0.1)
	_main.raining = false
	_check(s.fire.is_empty() and s.fires_out == 2, "and so does rain")
	s.start_fire()
	_main.goals.slots.erase("quick")
	_main.goals.check()
	_check(_main.goals.slots["quick"]["id"] == "fire", "the quick goal is to put it out")
	_run(s, 10.0)

	# 6. Saving in the middle of one.
	var left: float = s.fire["left"]
	SaveGame.save(_main, SAVE)
	s.fire = {}
	s.fires_out = 0
	_main.weather_time = 0.0
	SaveGame.load_into(_main, SAVE)
	_check(not s.fire.is_empty() and absf(s.fire["left"] - left) < 0.01 and s.fires_out == 2 and _main.weather_time > 0.0, "a fire survives a save")
	_run(s, Seasons.FIRE_TIME)
	var lost := whole - roots.total_length
	_check(s.fire.is_empty() and lost > 2.0 and lost <= 14.0, "left alone it burns %.1f m of %.0f" % [lost, whole])

	# 7. Falling stars, on quiet nights only.
	var st: Starfall = _main.stars
	st.star = {}
	_main.sim_time = 0.0
	s.jump_to(Seasons.SPRING, 1.2)
	st._last_news = 0.0
	st._last_star = -1000.0
	st.sim_step(1.0)
	_check(st.star.is_empty(), "no stars by day")
	s.jump_to(Seasons.SPRING, 1.6)
	st.news()
	st.sim_step(1.0)
	_check(st.star.is_empty(), "or on a busy night")
	st._last_news = 0.0
	st.sim_step(1.0)
	_check(not st.star.is_empty(), "one falls on a quiet night")
	tree.energy = 60.0
	tree.nutrients = 0.0
	_main.try_grow_root(roots.nearest_point(st.star["at"], 50.0), st.star["at"])
	st.sim_step(1.0)
	_check(st.star.is_empty() and st.caught == 1 and tree.nutrients > 0.0, "a root to it drinks its light")
	st.fall()
	for i in int(Starfall.LASTS) + 2:
		st.sim_step(1.0)
	_check(st.star.is_empty() and st.caught == 1, "left alone it goes cold")

	# 8. What it looks like, by place.
	s.jump_to(Seasons.WINTER, 2.0)
	_check(s.look_at_climate(45.0, 14.0).y > 0.9, "snow lies at home in winter")
	_check(s.look_at_climate(5.0, 27.0).y == 0.0 and s.look_at_climate(-45.0, 14.0).y == 0.0, "but not in the tropics or the south")
	s.jump_to(Seasons.AUTUMN, 2.0)
	_check(s.look_at_climate(45.0, 14.0).x > 0.9 and s.look_at_climate(45.0, 14.0).y == 0.0, "leaves turn in autumn")

	print("RESULT: %s" % ("PASS" if _ok else "FAIL"))
	quit(0 if _ok else 1)
	return true


func _run(s: Seasons, seconds: float) -> void:
	for i in int(seconds / 0.1):
		_main.sim_time += 0.1
		s.sim_step(0.1)


func _check(good: bool, what: String) -> void:
	print("  %s %s" % ["ok  " if good else "FAIL", what])
	_ok = _ok and good
