extends SceneTree
## Headless check of the planet's shape: about half of it is ocean (Tyler's choice), the spawn valley
## is dry land with no water close by, and the hand-tuned valley keeps its exact heights.
## Run: godot --headless --path . --script res://tests/planet_test.gd

const SEED := 1337  # The game's world seed (main.gd WORLD_SEED).


func _initialize() -> void:
	var ok := true
	for sd in [SEED, 7, 42]:
		var w := WorldHeight.new()
		w.setup(sd)
		var ocean := w.ocean_fraction(4000)
		var sea_km := _nearest_sea_km(w)
		print("seed %d: %.1f%% ocean, plains slope %.0f, nearest open water (sea or lake) about %.0f km" % [sd, ocean * 100.0,
			w._plains_slope, sea_km])
		if ocean < 0.45 or ocean > 0.55:
			print("  FAIL: ocean share should be about half")
			ok = false
		if sea_km < 5.0:
			print("  FAIL: the spawn should not sit on a shore")
			ok = false
		if absf(w.continent_height(Vector3.UP) - WorldHeight.OPEN_LAND) > 0.01:
			print("  FAIL: open land at the spawn moved")
			ok = false
		# Tyler chose a few wild patches (swamp, heath, rocky upland) an Elder Tree can reach with offshoots.
		for patch in w._patches:
			var c: Vector2 = patch[0]
			if w.biome_at(c.x, c.y) != patch[2] or c.length() > 3300.0:
				print("  FAIL: %s patch at %s is not reachable or not that biome" % [Biomes.name_of(patch[2]), c])
				ok = false
		# Inside VALLEY_KEEP the ground comes only from the valley shape, never from the continents.
		var worst := 0.0
		for i in 400:
			var a := i * 2.39996
			var r := sqrt((i + 0.5) / 400.0) * WorldHeight.VALLEY_KEEP
			var x := cos(a) * r
			var z := sin(a) * r
			worst = maxf(worst, absf(w.height_at(x, z) - w._valley_height(x, z)))
			if w.height_at(x, z) < w.water_level - 6.0:
				worst = INF
		if worst > 0.0001:
			print("  FAIL: valley heights changed by %.4f m" % worst)
			ok = false
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit()


func _nearest_sea_km(w: WorldHeight) -> float:
	for k in range(1, 600):
		var d := k * 2000.0
		for j in 24:
			var a := j * TAU / 24
			if w.height_at(cos(a) * d, sin(a) * d) < w.water_level:
				return d / 1000.0
	return INF
