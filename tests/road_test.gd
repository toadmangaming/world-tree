extends SceneTree
## Headless check of the roads between settlements: most places get a road, paths are the same from
## both ends, no road runs into the sea or the home valley, the capital's main streets meet its roads
## exactly, and roads stream in around the camera.
## Run: godot --headless --path . --script res://tests/road_test.gd [-- <map.png>]

var _main: Node
var _fails := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var heights: WorldHeight = _main.terrain.heights
	var roads: Roads = heights.roads
	var cap: Dictionary = heights.settlements.capital
	var cp: Vector2 = cap["pos"]

	var t0 := Time.get_ticks_msec()
	var cap_links := roads.links_of(cap)
	print("capital %s: %d roads (%d ms)" % [cap["name"], cap_links.size(), Time.get_ticks_msec() - t0])
	_check(cap_links.size() >= 3, "the capital has at least 3 roads")

	# Every place within 40 km of the capital.
	var area := Rect2(cp - Vector2(40000, 40000), Vector2(80000, 80000))
	t0 = Time.get_ticks_msec()
	var places := heights.settlements.in_rect(area)
	var linked := 0
	var by_tier := [0, 0, 0, 0]
	var linked_tier := [0, 0, 0, 0]
	for s in places:
		by_tier[s["tier"]] += 1
		if not roads.links_of(s).is_empty():
			linked += 1
			linked_tier[s["tier"]] += 1
	print("places %d, with a road %d (by tier %s of %s), %d ms" % [places.size(), linked, linked_tier, by_tier,
		Time.get_ticks_msec() - t0])
	_check(linked >= places.size() * 0.85, "at least 85% of places have a road")
	_check(linked_tier[Settlements.TOWN] == by_tier[Settlements.TOWN], "every town has a road")

	t0 = Time.get_ticks_msec()
	var all := roads.in_rect(area)
	print("roads in the area: %d (%d ms)" % [all.size(), Time.get_ticks_msec() - t0])
	var wet := 0
	var home := 0
	var asym := 0
	var km := 0.0
	for r in all:
		var path: PackedVector2Array = r[2]
		var back := roads.path_between(r[1], r[0])
		if back.size() != path.size() or not back[0].is_equal_approx(path[path.size() - 1]):
			asym += 1
		for i in path.size():
			var q := path[i]
			if i > 0:
				km += q.distance_to(path[i - 1]) / 1000.0
			if q.length() < Roads.HOME_KEEP and r[0]["id"] != Roads.THORNWICK and r[1]["id"] != Roads.THORNWICK:
				home += 1
			if i % 4 == 0 and heights.height_at(q.x, q.y) < heights.water_level:
				wet += 1
	print("%.0f km of road" % km)
	_check(asym == 0, "each road is the same path from both ends (%d differ)" % asym)
	_check(wet == 0, "no road runs into water (%d points)" % wet)
	_check(home == 0, "no road comes near the home valley (%d points)" % home)

	# The capital's main streets end exactly where its roads go on.
	var plan := TownPlan.make(cap, heights)
	var extent := Roads.plan_extent(cap)
	var joined := 0
	var through := roads.through(cap)
	for l in through:
		var path: PackedVector2Array = l[1]
		var expect := Vector2.INF
		for i in range(1, path.size()):
			if path[i].distance_to(cp) >= extent:
				var a := path[i - 1]
				var t := (extent - a.distance_to(cp)) / maxf(path[i].distance_to(cp) - a.distance_to(cp), 0.001)
				expect = a.lerp(path[i], t) - cp
				break
		for st in plan.streets:
			var line: PackedVector2Array = st[0]
			if line[line.size() - 1].distance_to(expect) < 1.0:
				joined += 1
				break
	_check(joined == through.size(), "all %d of the capital's through roads meet its main streets (%d do)" % [through.size(), joined])

	# Walkers stand on the road as it is drawn: compare RoadSurface with the ribbon's own triangles.
	var home_town: Dictionary = {}
	for s in heights.settlements.near(0, 0, 12000.0):
		if s["tier"] >= Settlements.VILLAGE:
			home_town = s
			break
	var link: Array = roads.links_of(home_town)[0]
	var trip := {"from": home_town, "to": link[0], "path": link[1], "cum": Crowds._running(link[1])}
	var tiles := {}
	var worst_gap := 0.0
	var ground_gap := 0.0
	var checked := 0
	var start := Roads.plan_extent(home_town) + 60.0
	for k in 60:
		var at_s := start + k * 5.3
		var off := 1.2 if k % 2 == 0 else -0.7
		var at_road := Crowds._at(trip["path"], trip["cum"], at_s)
		var dir2: Vector2 = at_road[1]
		var q: Vector2 = at_road[0] + Vector2(-dir2.y, dir2.x) * off
		var tile := Vector2i((q / RoadStreamer.TILE).floor())
		if not tiles.has(tile):
			tiles[tile] = RoadStreamer.build_tile(tile, heights)
		var drawn := _drawn_height(tiles[tile], q - Vector2(tile) * RoadStreamer.TILE)
		if not is_nan(drawn):
			checked += 1
			worst_gap = maxf(worst_gap, absf(_main.road_surface.height(trip, at_s, off) - drawn))
			ground_gap = maxf(ground_gap, absf(_main.terrain.height_at(q.x, q.y) + RoadStreamer.LIFT - drawn))
	print("walkers against the drawn road at %d spots: %.3f m off at most (the plain ground: %.2f m)" % [checked, worst_gap, ground_gap])
	_check(checked > 30 and worst_gap < 0.05, "walkers stand on the drawn road")
	# Bridges: wherever a road crosses running water, with both ends on dry ground.
	t0 = Time.get_ticks_msec()
	var bridges := 0
	var wet_ends := 0
	var low := 0
	for r in all:
		if not area.has_point(r[0]["pos"]) or not area.has_point(r[1]["pos"]):
			continue
		for br in Bridges.find(heights, r[2]):
			bridges += 1
			for end in [br[0], br[1]]:
				var q: Vector4 = heights.rivers.nearest(end.x, end.y)
				if q.x != INF and int(q.w) != Rivers.DRY and q.x < q.z * 0.5:
					wet_ends += 1
					print("  wet end at %s: %.1f m from a %.0f m river, bridge %.0f m" % [end, q.x, q.z, br[0].distance_to(br[1])])
			if br[2] < br[3] + Bridges.CLEAR - 0.01:
				low += 1
	print("bridges on roads near the capital: %d (%d ms)" % [bridges, Time.get_ticks_msec() - t0])
	_check(bridges >= 3, "roads cross rivers on bridges")
	_check(wet_ends == 0, "every bridge ends on dry ground (%d ends in water)" % wet_ends)
	_check(low == 0, "every deck clears the river bed (%d too low)" % low)

	# Thornwick's road joins the network at the west edge of the valley.
	var tw := roads.links_of(roads.thornwick)
	_check(tw.size() == 1, "Thornwick's road leads somewhere (%s)" % ("to " + tw[0][0]["name"] if tw.size() == 1 else "nowhere"))
	if tw.size() == 1:
		var tp: PackedVector2Array = tw[0][1]
		_check(tp[0].is_equal_approx(Vector2(-196, -20)), "it starts where the valley road ends")
		var back := false
		for l in roads.links_of(tw[0][0]):
			back = back or l[0]["id"] == Roads.THORNWICK
		_check(back, "%s knows about the road from Thornwick" % tw[0][0]["name"])
		print("Thornwick's road: %.1f km to %s" % [TownPlan.lane_length(tp) / 1000.0, tw[0][0]["name"]])

	# Streaming near the capital.
	var rv: RoadStreamer = _main.road_view
	var at := Vector3(cp.x + 2500.0, 0.0, cp.y)
	t0 = Time.get_ticks_msec()
	rv.finish_now(at)
	print("road squares drawn near the capital: %d of %d (%d ms)" % [rv.drawn_count(), rv.stats["tiles"],
		Time.get_ticks_msec() - t0])
	_check(rv.drawn_count() >= 3, "roads are drawn around the capital")
	rv.finish_now(at + Vector3(80000, 0, 0))
	_check(rv.stats["tiles"] < 60, "old squares are dropped after moving away")
	rv.finish_now(Vector3(-700, 0, -20))
	_check(rv.drawn_count() >= 1, "Thornwick's road is drawn west of the valley")

	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_map(args[0], area, places, all, heights)

	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	return true


func _map(file: String, area: Rect2, places: Array, all: Array, heights: WorldHeight) -> void:
	var n := 800
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	var k := n / area.size.x
	for y in n:
		for x in n:
			var w := area.position + Vector2(x, y) / k
			img.set_pixel(x, y, Color(0.12, 0.25, 0.45) if heights.height_at(w.x, w.y) < heights.water_level
				else Color(0.30, 0.42, 0.24))
	for r in all:
		var path: PackedVector2Array = r[2]
		var col: Color = [Color(0.8, 0.7, 0.5), Color(0.9, 0.8, 0.55), Color(1, 0.9, 0.6), Color(1, 1, 0.8)][mini(r[0]["tier"], r[1]["tier"])]
		for q in path:
			var p := (q - area.position) * k
			if p.x >= 0 and p.y >= 0 and p.x < n and p.y < n:
				img.set_pixel(int(p.x), int(p.y), col)
	for s in places:
		var p: Vector2 = (s["pos"] - area.position) * k
		var r: int = [1, 2, 4, 7][s["tier"]]
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var px := int(p.x) + dx
				var py := int(p.y) + dy
				if dx * dx + dy * dy <= r * r and px >= 0 and py >= 0 and px < n and py < n:
					img.set_pixel(px, py, Color(0.9, 0.3, 0.25))
	img.save_png(file)


## Height of a built square's road ribbon at `p` (relative to its corner), or NAN where there is none.
static func _drawn_height(parts: Array, p: Vector2) -> float:
	if parts.is_empty() or parts[0].is_empty():
		return NAN
	var v: PackedVector3Array = parts[0][Mesh.ARRAY_VERTEX]
	var idx: Variant = parts[0][Mesh.ARRAY_INDEX]
	var best := NAN
	for t in (idx.size() if idx != null else v.size()) / 3:
		var a := v[idx[t * 3] if idx != null else t * 3]
		var b := v[idx[t * 3 + 1] if idx != null else t * 3 + 1]
		var c := v[idx[t * 3 + 2] if idx != null else t * 3 + 2]
		var a2 := Vector2(a.x, a.z)
		if a2.distance_to(p) < 20.0 and Geometry2D.point_is_inside_triangle(p, a2, Vector2(b.x, b.z), Vector2(c.x, c.z)):
			var n := (b - a).cross(c - a)
			var y := a.y - (n.x * (p.x - a.x) + n.z * (p.y - a.z)) / n.y
			best = y if is_nan(best) else maxf(best, y)
	return best
