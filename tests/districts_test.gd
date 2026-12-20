extends SceneTree
## Headless checks of town districts and their households: every home is in one district, the
## capital has its market, close and wards, the people add up to the town, making it again (or
## rebuilding the town) gives the same people, and it's quick enough to do on a click.
## Run: godot --headless --path . --script res://tests/districts_test.gd

var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var ok := true
	var heights: WorldHeight = _main.terrain.heights
	var st := heights.settlements
	var picks := [st.capital]
	var want := {Settlements.TOWN: 1, Settlements.VILLAGE: 1}
	for s in st.near(0, 0, 25000.0):
		if want.get(s["tier"], 0) > 0:
			want[s["tier"]] -= 1
			picks.append(s)
	for s: Dictionary in picks:
		var plan := TownPlan.make(s, heights)
		var t0 := Time.get_ticks_usec()
		var d := Districts.make(s, plan)
		var make_ms := (Time.get_ticks_usec() - t0) / 1000.0
		print("\n%s %s (%d people, %d buildings): %d districts in %.1f ms" % [Settlements.TIER_NAMES[s["tier"]], s["name"],
			s["people"], plan.building_count(), d.list.size(), make_ms])
		if make_ms > 1000.0:
			print("FAIL: districts take over a second")
			ok = false
		# Every home in exactly one district, and the people add up.
		var seen := {}
		var people := 0
		var names := {}
		for di in d.list.size():
			var dd: Dictionary = d.list[di]
			if names.has(dd["name"]):
				print("FAIL: two districts called %s" % dd["name"])
				ok = false
			names[dd["name"]] = true
			people += int(dd["people"])
			for h: int in dd["houses"]:
				if seen.has(h) or d.home_of[h] != di:
					print("FAIL: house %d in two districts" % h)
					ok = false
				seen[h] = true
			print("  %-20s %-8s %5d people in %4d homes %s" % [dd["name"], Districts.KIND_NAMES[dd["kind"]], dd["people"],
				(dd["houses"] as PackedInt32Array).size(), dd["where"]])
		var homes := 0
		for i in plan.ids.size():
			if Districts.HOMES.has(TownKit.kinds[plan.ids[i]]):
				homes += 1
				if not seen.has(i):
					print("FAIL: house %d is in no district" % i)
					ok = false
		print("  %d homes, %d people (town says %d)" % [homes, people, s["people"]])
		if absf(people - float(s["people"])) > float(s["people"]) * 0.15 + 5.0:
			print("FAIL: district people don't add up to the town")
			ok = false
		if s.get("capital", false):
			var kinds := {}
			for dd: Dictionary in d.list:
				kinds[dd["kind"]] = kinds.get(dd["kind"], 0) + 1
			if not kinds.has(Districts.MARKET) or not kinds.has(Districts.CLOSE) or kinds.get(Districts.WEALTHY, 0) < 2 \
					or kinds.get(Districts.CRAFT, 0) < 4 or kinds.get(Districts.SUBURB, 0) < 4 or d.list.size() < 12:
				print("FAIL: the capital should have a market, the close, wealthy and craft wards and suburbs: %s" % kinds)
				ok = false
		for dd: Dictionary in d.list:
			if int(dd["people"]) <= 0 and dd["kind"] != Districts.MARKET:
				print("FAIL: nobody lives in %s" % dd["name"])
				ok = false
		# Same people when made again, and when the town is rebuilt (leaving and coming back).
		var d2 := Districts.make(s, plan)
		var d3 := Districts.make(s, TownPlan.make(s, heights))
		var rng := RandomNumberGenerator.new()
		rng.seed = 7
		var same := true
		var near_home := 0
		var tries := 300
		var t1 := Time.get_ticks_usec()
		var sample := []
		for k in tries:
			var si := rng.randi() % plan.streets.size()
			var seed := rng.randi() & 0x7FFFFFFF
			var a := d.walker(si, seed)
			if a.is_empty():
				print("FAIL: walker on street %d has no home" % si)
				ok = false
				continue
			if a != d2.walker(si, seed) or a != d3.walker(si, seed):
				same = false
			var hp := Vector2(plan.spots[a["house"]].x, plan.spots[a["house"]].z)
			var line: PackedVector2Array = plan.streets[si][0]
			var gap := INF
			for q in line:
				gap = minf(gap, q.distance_to(hp))
			for q in range(line.size() - 1):
				gap = minf(gap, Geometry2D.get_closest_point_to_segment(hp, line[q], line[q + 1]).distance_to(hp))
			if gap < Districts.HOME_REACH + 5.0 or int(plan.streets[si][2]) == 0:
				near_home += 1  # Country roads past the last houses: folk from the nearest district.
			if sample.size() < 4:
				sample.append(a)
		var per_us := (Time.get_ticks_usec() - t1) / float(tries)
		print("  same people again: %s; %d/%d live by their street; %.0f us per walker" % [same, near_home, tries, per_us / 3.0])
		if not same:
			print("FAIL: different people the second time")
			ok = false
		if near_home < tries * (0.8 if s.get("capital", false) else 0.5):
			print("FAIL: most walkers should live near the street they walk")
			ok = false
		for a: Dictionary in sample:
			var di: int = d.home_of[a["house"]]
			print("  %s, %s, %d: %s" % [a["name"], a["job"], a["age"], d.home_line(a)])
			print("    %s" % Districts.doing(a, 10.0, d.list[di]["name"], 1))
			print("    %s" % d.summary(di, d.totals(di, {}, false, 0)))
		# Unfolding a whole district (every household in it) when the camera walks in.
		var big := 0
		for di in d.list.size():
			if int(d.list[di]["people"]) > int(d.list[big]["people"]):
				big = di
		var t2 := Time.get_ticks_usec()
		var folk := 0
		for h: int in d.list[big]["houses"]:
			folk += d.household(h).size()
		var unfold_ms := (Time.get_ticks_usec() - t2) / 1000.0
		print("  unfolding %s: %d people in %.1f ms" % [d.list[big]["name"], folk, unfold_ms])
		if unfold_ms > 1000.0:
			print("FAIL: unfolding a district takes over a second")
			ok = false
		# Totals react to the town's feelings.
		var fond := d.totals(big, {"food": 0.8, "faith": 0.6, "love": 0.8, "fear": 0.0}, false, 0)
		var scared := d.totals(big, {"food": 0.2, "faith": 0.6, "love": 0.1, "fear": 0.8}, true, 0)
		print("  fond: %s\n  scared: %s" % [d.summary(big, fond), d.summary(big, scared)])
		if fond["love"] <= scared["love"] or scared["fear"] <= fond["fear"] or scared["food"] >= fond["food"]:
			print("FAIL: district totals should follow the town")
			ok = false
	print("\nRESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
