extends SceneTree
## Headless check of the ambient townsfolk and road travellers: the capital's streets fill up by
## day, people move with the clock and are back in the same spot for the same time, nobody shows
## where the tree can't see, carts travel the roads, an update stays cheap, and clicking someone
## lets you listen in on them.
## Run: godot --headless --path . --script res://tests/crowds_test.gd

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
	var crowds: Crowds = _main.crowds
	crowds.wait_for_scan = true
	var cap: Dictionary = heights.settlements.capital
	var cp: Vector2 = cap["pos"]
	var at := Vector3(cp.x + 60.0, 0.0, cp.y + 40.0)
	_main.towns.finish_now(at)
	_main.rig.target_x = at.x  # Looking at the market from 200 m.
	_main.rig.target_z = at.z
	_main.rig.distance = 200.0
	_main.sim_time = _main.DAY_LENGTH * 0.25  # Midday.
	print("hour %.1f" % _main.hour())

	# Unseen: nobody shows.
	crowds.refresh(at, _main.sim_time)
	_check(crowds.stats["walkers"] == 0, "nobody shows where the tree can't see (%d)" % crowds.stats["walkers"])

	_main.perception.add_circle(Vector3(cp.x, 0, cp.y), 2500.0)
	var t0 := Time.get_ticks_usec()
	crowds.refresh(at, _main.sim_time)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("capital by day: %d walkers, %d carts, %d towns, %d roads (%.1f ms)" % [crowds.stats["walkers"],
		crowds.stats["carts"], crowds.stats["towns"], crowds.stats["roads"], ms])
	_check(crowds.stats["walkers"] >= 100, "the capital's streets are busy by day")
	var a := _positions(crowds)
	crowds.refresh(at, _main.sim_time)
	_check(a == _positions(crowds), "the same time puts everyone in the same place")
	var day: int = crowds.stats["walkers"]
	crowds.refresh(at, _main.sim_time + 10.0)
	var b := _positions(crowds)
	t0 = Time.get_ticks_usec()
	for i in 20:  # All at once, a tenth of a second at a time.
		crowds.refresh(at, _main.sim_time + 10.0 + i * 0.1)
	ms = (Time.get_ticks_usec() - t0) / 20000.0
	# As in play: each update worked out in slices over a few frames.
	crowds.stats["item_max"] = 0
	var worst_slice := 0.0
	var slices := 0
	var times := PackedFloat32Array()
	for i in 20:
		crowds._begin(at, _main.sim_time + 12.0 + i * 0.1)
		var done := false
		while not done:
			var s0 := Time.get_ticks_usec()
			done = crowds._work(Crowds.FRAME_BUDGET_US)
			worst_slice = maxf(worst_slice, (Time.get_ticks_usec() - s0) / 1000.0)
			times.append((Time.get_ticks_usec() - s0) / 1000.0)
			slices += 1
		crowds._finish()
	print("sliced: %d slices for 20 updates, worst %.2f ms, biggest item %d us %s" % [slices, worst_slice, crowds.stats.get("item_max", 0), crowds.stats.get("item_kind", "")])
	times.sort()
	var p95 := times[int(times.size() * 0.95)]
	# The 95th percentile, not the worst: one slow slice in a hundred is the machine, not the work.
	_check(p95 < 1.2, "95%% of update slices take under %.2f ms (worst %.2f)" % [p95, worst_slice])
	print("towns, roads, drawing (us): %s" % [crowds.stats["us"]])
	var moved := 0
	for i in mini(a.size(), b.size()):
		if a[i].distance_to(b[i]) > 3.0:
			moved += 1
	_check(moved > a.size() / 2, "people walk on as time passes (%d of %d moved)" % [moved, a.size()])
	print("a whole update at once takes %.1f ms (spread over frames in play)" % ms)

	# Click someone in the capital and listen in.
	crowds.refresh(at, _main.sim_time)
	_on_the_streets(crowds)
	var someone: Vector3 = crowds._who_pos[crowds._who_pos.size() / 2]
	var got := crowds.pick(someone + Vector3(0.4, 0, 0.3), 2.0)
	_check(not got.is_empty() and crowds.selected >= 0, "clicking a townsperson selects them")
	var info := crowds.describe(_main.sim_time, _main.hour())
	print("picked: %s, %s, %s" % [info.get("name"), info.get("job"), info.get("doing")])
	print("  %s\n  %s" % [info.get("home"), info.get("district")])
	var ward := crowds.districts_of(cap["id"])
	var ward_names := []
	for dd: Dictionary in ward.list:
		ward_names.append(dd["name"])
	var here := String(info.get("doing", "")).get_slice(", in ", 1)
	_check(ward_names.has(here), "they're out in one of %s's districts (%s)" % [cap["name"], here])
	_check(String(info.get("home", "")).begins_with("Lives") and String(info.get("district", "")) != "", "they have a home and a district")
	var again := crowds.describe(_main.sim_time, _main.hour())
	_check(again["name"] == info["name"] and again["home"] == info["home"], "the same person when asked again")
	var who_seed := crowds.selected
	var heard := PackedStringArray()
	for i in 12:  # Listen for a couple of game minutes.
		var tt: float = _main.sim_time + i * StrangerTalk.SAY_EVERY
		crowds.refresh(at, tt)
		if crowds.selected != who_seed:
			break
		for line in crowds.describe(tt, _main.hour()).get("lines", []):
			if not heard.has(line):
				heard.append(line)
	for line in heard:
		print("   \"%s\"" % line)
	_check(heard.size() >= 3, "they say different things as time passes (%d lines)" % heard.size())
	var bad := 0
	for line in heard:
		if line.contains("{") or line.contains("}"):
			bad += 1
	_check(bad == 0, "every line has its names filled in")
	_check(crowds.describe(_main.sim_time, 12.0)["name"] == info["name"], "the same person keeps the same name")
	_check(crowds.selected_pos.distance_to(someone) > 1.0, "the selection follows them as they walk")
	_main.rig.target_x = at.x + 20000.0  # Look far away: they're out of view.
	crowds.refresh(at + Vector3(20000, 0, 0), _main.sim_time)
	_main.rig.target_x = at.x
	_check(crowds.selected < 0, "they're let go once out of view")
	_check(crowds.pick(at + Vector3(5000, 0, 5000), 2.0).is_empty(), "clicking empty ground selects nobody")

	_main.sim_time = _main.DAY_LENGTH * 0.75 + 30.0  # The middle of the night.
	crowds.refresh(at, _main.sim_time)
	print("capital at night (%.1f h): %d walkers" % [_main.hour(), crowds.stats["walkers"]])
	_check(crowds.stats["walkers"] < day * 0.3, "the streets empty at night")

	# Out on a country road between two towns.
	_main.sim_time = _main.DAY_LENGTH * 0.25
	var road: Array = []
	for l in heights.roads.links_of(cap):
		if l[0]["tier"] >= Settlements.TOWN:
			road = l
			break
	var path: PackedVector2Array = road[1]
	var mid := path[path.size() / 2]
	var out := Vector3(mid.x, 0, mid.y)
	_main.towns.finish_now(out)
	_main.perception.add_circle(out, 2000.0)
	crowds.refresh(out, _main.sim_time)
	print("road to %s by day: %d walkers, %d carts on %d roads" % [road[0]["name"], crowds.stats["walkers"],
		crowds.stats["carts"], crowds.stats["roads"]])
	_check(crowds.stats["walkers"] + crowds.stats["carts"] >= 2, "travellers are out on the roads")
	if crowds._who_pos.size() > 0:
		crowds.pick(crowds._who_pos[0], 1.0)
		var tr := crowds.describe(_main.sim_time, 12.0)
		print("traveller: %s, %s, %s: %s" % [tr["name"], tr["job"], tr["doing"], tr["lines"]])
		_check(String(tr["doing"]).contains(" to "), "a traveller says where they're going")

	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	return true


## Everyone's position, from the buffers handed to the MultiMeshes (headless has no renderer to ask).
func _positions(crowds: Crowds) -> Array:
	var out := []
	var bufs: Array = crowds._bufs.duplicate()
	bufs.append(crowds._cart_buf)
	for buf: PackedFloat32Array in bufs:
		for i in range(0, buf.size(), 12):
			out.append(Vector3(buf[i + 3], buf[i + 7], buf[i + 11]))
	return out


## Townsfolk stand on the streets as they are drawn, not in them.
func _on_the_streets(crowds: Crowds) -> void:
	var town: Object = _main.towns.loaded_towns()[0]
	for t in _main.towns.loaded_towns():
		if t.info["capital"]:
			town = t
	var centre: Vector2 = town.info["pos"]
	var tris := {}  # 8 m squares -> triangles of the drawn streets and squares.
	for child in town.node.get_children():
		if not child.has_meta("ground"):
			continue
		var arrays: Array = child.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for t in v.size() / 3:
			var mid := (v[t * 3] + v[t * 3 + 1] + v[t * 3 + 2]) / 3.0
			tris.get_or_add(Vector2i(floori(mid.x / 8.0), floori(mid.z / 8.0)), []).append([v[t * 3], v[t * 3 + 1], v[t * 3 + 2]])
	var gaps := []
	for who in crowds._who_pos:
		if gaps.size() >= 300:
			break
		var p := Vector2(who.x, who.z) - centre
		var home := Vector2i((p / 8.0).floor())
		var top := -INF
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				for tri: Array in tris.get(home + Vector2i(dx, dz), []):
					var a: Vector3 = tri[0]
					if Geometry2D.point_is_inside_triangle(p, Vector2(a.x, a.z), Vector2(tri[1].x, tri[1].z), Vector2(tri[2].x, tri[2].z)):
						var n: Vector3 = (tri[1] - a).cross(tri[2] - a)
						top = maxf(top, a.y - (n.x * (p.x - a.x) + n.z * (p.y - a.z)) / n.y)
		if top > -INF:
			gaps.append(who.y - top)
	gaps.sort()
	var sunk := gaps.filter(func(g: float) -> bool: return g < -0.1).size()
	print("%d townsfolk against the drawn streets: %d more than 10 cm under, from %.2f to %.2f m" % [gaps.size(), sunk,
		gaps.front() if not gaps.is_empty() else 0.0, gaps.back() if not gaps.is_empty() else 0.0])
	_check(gaps.size() > 50 and sunk * 20 < gaps.size(), "townsfolk stand on the streets")
