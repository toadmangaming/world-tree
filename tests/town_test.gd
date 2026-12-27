extends SceneTree
## Headless checks of the settlement generator: where places go, that plans come out the same
## every time with no buildings on top of each other or in water, that the capital is the city it
## should be, and that the streamer loads, details and drops towns as the camera moves.
## Run: godot --headless --path . --script res://tests/town_test.gd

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
	# Placement.
	var cap: Dictionary = st.capital
	var cap_km: float = cap["pos"].length() / 1000.0
	print("capital %s: %d people, %.1f km away" % [cap["name"], cap["people"], cap_km])
	if cap_km < 30.0 or cap_km > 50.0 or cap["people"] != Settlements.CAPITAL_PEOPLE:
		print("FAIL: capital should be 30-50 km away with %d people" % Settlements.CAPITAL_PEOPLE)
		ok = false
	var near := st.near(0, 0, 9000.0)
	if near.is_empty() or near[0]["pos"].length() < Settlements.HOME_CLEAR:
		print("FAIL: nearest settlement %s" % ("none" if near.is_empty() else str(near[0]["pos"].length())))
		ok = false
	else:
		print("nearest: %s %s at %.1f km; %d within 9 km" % [Settlements.TIER_NAMES[near[0]["tier"]], near[0]["name"],
			near[0]["pos"].length() / 1000.0, near.size()])
	if st.at(0, 0).size() > 0:
		print("FAIL: the tree stands inside a generated settlement")
		ok = false
	# Plans: same every time, nothing overlapping, nothing in water.
	var picks := [cap]
	for s in near:
		if picks.size() < 4:
			picks.append(s)
	for s in picks:
		var t0 := Time.get_ticks_msec()
		var a := TownPlan.make(s, heights)
		var ms := Time.get_ticks_msec() - t0
		var b := TownPlan.make(s, heights)
		var same := a.ids == b.ids and a.spots == b.spots and a.yaws == b.yaws and a.fields.size() == b.fields.size()
		var overlaps := _overlaps(a)
		var wet := 0
		for p in a.spots:
			if p.y < heights.water_level:
				wet += 1
		print("%-7s %-12s %6d people: %5d buildings, %3d fields, %4d ms, same %s, overlaps %d, in water %d" % [
			Settlements.TIER_NAMES[s["tier"]], s["name"], s["people"], a.building_count(), a.fields.size(), ms, same, overlaps, wet])
		if not same or overlaps > 0 or wet > 0 or a.building_count() < 3:
			print("FAIL: %s" % s["name"])
			ok = false
		if s["capital"]:
			var kinds := {}
			for id in a.ids:
				kinds[TownKit.kinds[id]] = kinds.get(TownKit.kinds[id], 0) + 1
			for k in [TownKit.CATHEDRAL, TownKit.CASTLE, TownKit.MARKET_HALL, TownKit.CLOISTER, TownKit.PALACE, TownKit.CLOSE_WALL]:
				if not kinds.has(k):
					print("FAIL: the capital has no %d" % k)
					ok = false
			if kinds.get(TownKit.GATEHOUSE, 0) < 4 or a.building_count() < 3000 or not a.walled:
				print("FAIL: the capital needs walls with at least 4 gates and 3,000 buildings")
				ok = false
			if a.seat.is_empty():
				print("FAIL: the capital has no seat for the church")
				ok = false
			else:
				print("church seat: cathedral close %.0f x %.0f m, %.0f m from the market" % [a.seat["size"].x, a.seat["size"].y, (a.seat["pos"] as Vector2).length()])
	# Streets cross rivers on bridges and never run along in the water: the capital and the first town by the river.
	var river_town := {}
	for s in st.near(0, 0, 40000.0):
		if s["tier"] == Settlements.TOWN:
			river_town = s
			break
	for s: Dictionary in [cap, river_town]:
		var plan := TownPlan.make(s, heights)
		var worst := 0.0
		for street in plan.streets:
			var line := PackedVector2Array()
			for q in street[0]:
				line.append(q + plan.center)
			var bridges := Bridges.find(heights, line)
			for i in line.size() - 1:
				var n := maxi(int(line[i].distance_to(line[i + 1]) / 4.0), 1)
				for k in n:
					var q := line[i].lerp(line[i + 1], float(k) / n)
					var r := heights.rivers.nearest(q.x, q.y)
					if r.x != INF and int(r.w) != Rivers.DRY and not Bridges.covers(bridges, q, 3.0):
						worst = maxf(worst, r.z * 0.5 - r.x)
		for i in plan.decks.size():
			for j in i:
				if Bridges.collide(plan.decks[i][0], plan.decks[i][1], plan.decks[j][0], plan.decks[j][1]):
					print("FAIL: two bridges run into each other at %s" % ((plan.decks[i][0][0] - plan.center) as Vector2).round())
					ok = false
		print("%s: %d streets, deepest any runs into a river without a bridge: %.0f m" % [s["name"], plan.streets.size(), worst])
		if worst > 2.0:
			print("FAIL: a street runs through the river")
			ok = false
	# Streaming: go to the capital, check it loads and is detailed near the camera, then leave.
	var towns: TownStreamer = _main.towns
	var at := Vector3(cap["pos"].x, heights.height_at(cap["pos"].x, cap["pos"].y) + 200.0, cap["pos"].y)
	var t0 := Time.get_ticks_msec()
	towns.finish_now(at)
	var calls := 0
	var capital_node: Node3D = null
	for child in towns.get_children():
		if child.name.begins_with("Town_%s" % cap["name"]):
			capital_node = child
	if capital_node == null:
		print("FAIL: the capital did not load")
		ok = false
	else:
		for c in capital_node.get_children():
			if c is GeometryInstance3D:
				calls += 1
	print("at the capital: %d towns loaded in %d ms, %d buildings, %d detailed, capital draws %d meshes" % [
		towns.town_count(), Time.get_ticks_msec() - t0, towns.stats["buildings"], towns.stats["detailed"], calls])
	if towns.stats["detailed"] < 100 or calls > 60:
		print("FAIL: expected detail near the camera and at most 60 meshes for the capital")
		ok = false
	towns.finish_now(at + Vector3(60000, 0, 0))
	await process_frame
	var left := false
	for child in towns.get_children():
		if child.name.begins_with("Town_%s" % cap["name"]) and not child.is_queued_for_deletion():
			left = true
	if left:
		print("FAIL: the capital stayed loaded 60 km away")
		ok = false
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit()
	return true


## Buildings whose footprints overlap (walls, towers and gates are left out: they join up on purpose).
func _overlaps(plan: TownPlan) -> int:
	var skip := [TownKit.WALL, TownKit.TOWER, TownKit.GATEHOUSE, TownKit.CLOSE_WALL]
	var grid := {}
	var count := 0
	for i in plan.ids.size():
		if TownKit.kinds[plan.ids[i]] in skip:
			continue
		var box := _box(plan, i)
		var key := Vector2i(floori(box[0].x / 40.0), floori(box[0].y / 40.0))
		for dx in range(-2, 3):
			for dz in range(-2, 3):
				for j in grid.get(key + Vector2i(dx, dz), []):
					var o := _box(plan, j)
					if TownPlan._overlap(box[0], box[1], box[2] - Vector2(0.15, 0.15), o[0], o[1], o[2] - Vector2(0.15, 0.15)):
						count += 1
		if not grid.has(key):
			grid[key] = []
		grid[key].append(i)
	return count


func _box(plan: TownPlan, i: int) -> Array:
	var front := Vector2(sin(plan.yaws[i]), cos(plan.yaws[i]))
	return [Vector2(plan.spots[i].x, plan.spots[i].z), Vector2(front.y, -front.x), TownKit.sizes[plan.ids[i]] * 0.5]
