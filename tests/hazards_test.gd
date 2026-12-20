extends SceneTree
## Headless check of the biome dangers: puts a patch of roots in each dangerous biome (found by
## searching the planet) and plays a few in-game days, checking each danger does its job.
## Run: godot --headless --path . --script res://tests/hazards_test.gd

const DT := 0.1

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
	var targets := {Biomes.DESERT: "heat", Biomes.SWAMP: "rot", Biomes.TUNDRA: "frost",
		Biomes.SAVANNA: "wildfire", Biomes.ALPINE: "rockslide"}
	var found := {}
	var t_search := Time.get_ticks_msec()
	for ring in range(1, 60):
		if found.size() == targets.size():
			break
		for k in ring * 8:
			var a := TAU * k / (ring * 8)
			var p := Vector2(cos(a), sin(a)) * ring * 50000.0
			# Ground without rivers first: every point is a new 64 km river tile, which is slow.
			var b := _land_biome(heights, p.x, p.y)
			if targets.has(b) and not found.has(b):
				# Only a spot whose whole patch is in that biome (rivers and all).
				if heights.biome_at(p.x, p.y) == b and heights.biome_at(p.x + 40, p.y + 40) == b \
						and heights.biome_at(p.x - 40, p.y - 40) == b:
					found[b] = p
	print("biome search: %.1f s" % ((Time.get_ticks_msec() - t_search) / 1000.0))
	# Baseline: roots only at home, no dangers at all.
	_main.hazards.sim_step(DT, 1.0, false)
	if not _main.hazards.share.is_empty():
		print("FAIL: dangers at home: %s" % _main.hazards.share)
		ok = false
	for b in targets:
		if not found.has(b):
			print("FAIL: no %s found" % Biomes.name_of(b))
			ok = false
			continue
		var r := _run(found[b], targets[b])
		print("%-10s %-9s at %6.0f,%6.0f km: %s" % [Biomes.name_of(b), targets[b], found[b].x / 1000.0,
			found[b].y / 1000.0, r[1]])
		if not r[0]:
			ok = false
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	return true


## WorldHeight.biome_at without the rivers.
static func _land_biome(heights: WorldHeight, x: float, z: float) -> int:
	var h := heights.land_height(x, z)
	var pw := heights.patch_at(x, z)
	if pw.y > 0.5:
		return int(pw.x)
	var c := heights.climate_at(x, z, h)
	return Biomes.classify(c.x, c.y, h, heights.water_level)


## Gives the tree a patch of roots at `at` (the long link home is left out of the shares) and plays
## two in-game days. Returns [passed, summary].
func _run(at: Vector2, danger: String) -> Array:
	var roots: RootNetwork = _main.roots
	var tree: TreeState = _main.tree
	var h: float = _main.terrain.height_at(at.x, at.y)
	var pts := PackedVector3Array([roots.points[0], Vector3(at.x, h, at.y)])
	var parents := PackedInt32Array([-1, 0])
	for i in 60:  # A little fan of roots, 30 x 2 m.
		var a := i * 0.7
		pts.append(Vector3(at.x + cos(a) * (2.0 + i * 0.4), h, at.y + sin(a) * (2.0 + i * 0.4)))
		parents.append(1 if i % 6 == 0 else pts.size() - 2)
	roots.load_points(pts, parents)
	var link: int = _main.soil.index_at((pts[0] + pts[1]) * 0.5)
	roots.cell_lengths.erase(link)
	roots.version += 1
	tree.health = TreeState.HEALTH_CAP
	tree.water = tree.water_cap()
	var hz: Hazards = _main.hazards
	var events := [0]
	var on_lost := func(_m: float): events[0] += 1
	hz.roots_lost.connect(on_lost)
	var start_len := roots.total_length
	var min_health := tree.health
	var min_water := tree.water
	var frozen_seen := 0.0
	var steps := int(_main.DAY_LENGTH * 2.0 / DT)
	for s in steps:
		var light: float = _main.daylight()
		frozen_seen = maxf(frozen_seen, hz.frozen_share(light))
		hz.sim_step(DT, light, false)
		_main.sim_time += DT
		tree.water = maxf(tree.water, 0.0)
		min_health = minf(min_health, tree.health)
		min_water = minf(min_water, tree.water)
		if danger != "heat":
			tree.water = tree.water_cap()
		tree.health = minf(tree.health + TreeState.HEALTH_REGEN * DT, TreeState.HEALTH_CAP) if danger == "heat" else tree.health
	hz.roots_lost.disconnect(on_lost)
	var share: float = hz.share.get(danger, 0.0)
	var summary := "share %.2f, lowest health %.0f, lowest water %.1f/%.1f, frozen at night %.2f, events %d, roots %.0f -> %.0f m" % [
		share, min_health, min_water, tree.water_cap(), frozen_seen, events[0], start_len, roots.total_length]
	var passed: bool = share > 0.5 or events[0] > 0
	match danger:
		"heat":
			passed = passed and min_water < tree.water_cap() * 0.5
		"rot":
			passed = passed and min_health < TreeState.HEALTH_CAP - 20.0
		"frost":
			passed = passed and frozen_seen > 0.5 and min_health < TreeState.HEALTH_CAP - 5.0
		"wildfire", "rockslide":
			passed = events[0] > 0 and roots.total_length < start_len
	return [passed, summary]
