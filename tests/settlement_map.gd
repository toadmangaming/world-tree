extends SceneTree
## Map of the generated settlements around the spawn, over the biomes, with counts per size.
## Run: godot --headless --path . --script res://tests/settlement_map.gd -- <out.png> [span_km]

const W := 800
const DOT := [Color(0.95, 0.9, 0.7), Color(1.0, 0.75, 0.3), Color(1.0, 0.35, 0.2), Color(0.85, 0.1, 0.6)]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "/tmp/settlement_map.png"
	var span: float = (float(args[1]) if args.size() > 1 else 160.0) * 1000.0
	var t0 := Time.get_ticks_msec()
	var w := WorldHeight.new()
	w.setup(1337)
	print("setup %d ms" % (Time.get_ticks_msec() - t0))
	var st := w.settlements
	var cap: Dictionary = st.capital
	print("capital %s: %d people at (%.1f, %.1f) km, %.1f km from the tree, land radius %.0f m, walls %.0f m, %s" % [
		cap["name"], cap["people"], cap["pos"].x / 1000.0, cap["pos"].y / 1000.0, cap["pos"].length() / 1000.0,
		cap["radius"], cap["core"], Biomes.name_of(w.biome_at(cap["pos"].x, cap["pos"].y))])
	var img := Image.create(W, W, false, Image.FORMAT_RGB8)
	var step := 4
	for py in range(0, W, step):
		for px in range(0, W, step):
			var x := (px + 0.5) / W * span - span * 0.5
			var z := (py + 0.5) / W * span - span * 0.5
			var h := w.land_height(x, z)
			var c := Color(0.16, 0.36, 0.58) if h < w.water_level else _tint(w.biome_at(x, z))
			img.fill_rect(Rect2i(px, py, step, step), c)
	t0 = Time.get_ticks_msec()
	var all := st.in_rect(Rect2(-span * 0.5, -span * 0.5, span, span))
	print("lookup %d ms" % (Time.get_ticks_msec() - t0))
	var counts := [0, 0, 0, 0]
	var people := [0, 0, 0, 0]
	for s in all:
		counts[s["tier"]] += 1
		people[s["tier"]] += s["people"]
		var p: Vector2 = (s["pos"] + Vector2(span, span) * 0.5) / span * W
		var r: int = [1, 2, 3, 5][s["tier"]] + (3 if s["capital"] else 0)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if dx * dx + dy * dy <= r * r and Rect2i(0, 0, W, W).has_point(Vector2i(p) + Vector2i(dx, dy)):
					img.set_pixelv(Vector2i(p) + Vector2i(dx, dy), DOT[s["tier"]])
	for k in range(-6, 7):
		img.set_pixel(W / 2 + k, W / 2, Color.RED)
		img.set_pixel(W / 2, W / 2 + k, Color.RED)
	for t in 4:
		print("%-7s %4d, %7d people" % [Settlements.TIER_NAMES[t], counts[t], people[t]])
	print("nearest to the tree:")
	for s in st.near(0, 0, 15000.0).slice(0, 6):
		print("  %s %s, %d people, %.1f km" % [Settlements.TIER_NAMES[s["tier"]], s["name"], s["people"], s["pos"].length() / 1000.0])
	img.save_png(out)
	print("saved ", out)
	quit()


func _tint(biome: int) -> Color:
	var c := {Biomes.TEMPERATE: Color(0.36, 0.5, 0.26), Biomes.BOREAL: Color(0.22, 0.38, 0.28),
		Biomes.TUNDRA: Color(0.55, 0.58, 0.5), Biomes.ICE: Color(0.92, 0.94, 0.96), Biomes.ALPINE: Color(0.55, 0.52, 0.48),
		Biomes.DESERT: Color(0.82, 0.72, 0.48), Biomes.SAVANNA: Color(0.66, 0.62, 0.34), Biomes.JUNGLE: Color(0.12, 0.4, 0.16),
		Biomes.SWAMP: Color(0.3, 0.36, 0.28), Biomes.STEPPE: Color(0.6, 0.6, 0.4)}
	return c.get(biome, Color(0.3, 0.3, 0.3)).darkened(0.25)
