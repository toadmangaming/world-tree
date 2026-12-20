extends SceneTree
## Draws the rivers around a point over the biome colours, and reports how long the river tiles
## took to build. Run: godot --headless --path . --script res://tests/river_map.gd -- <out.png> [x_km z_km span_km]

const W := 720
const COLORS := [Color(0.15, 0.35, 0.75), Color(0.85, 0.95, 1.0), Color(0.55, 0.40, 0.25)]


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "/tmp/river_map.png"
	var cx := float(args[1]) * 1000.0 if args.size() > 1 else 0.0
	var cz := float(args[2]) * 1000.0 if args.size() > 2 else 0.0
	var span := float(args[3]) * 1000.0 if args.size() > 3 else 360000.0
	var w := WorldHeight.new()
	w.setup(1337)
	var img := Image.create(W, W, false, Image.FORMAT_RGB8)
	var t0 := Time.get_ticks_msec()
	var states := [0, 0, 0]
	var px_m := span / W
	for py in W:
		for px in W:
			var x := cx + (px + 0.5) / W * span - span * 0.5
			var z := cz + (py + 0.5) / W * span - span * 0.5
			var r := w.rivers.nearest(x, z)
			if r.x < maxf(r.z * 0.5, px_m * 0.7):
				img.set_pixel(px, py, COLORS[int(r.w)])
				states[int(r.w)] += 1
				continue
			var h := w.height_at(x, z, px_m)
			var c := Color(0.12, 0.25, 0.45) if h < w.water_level else w.color_at(x, z, h, 1.0)
			img.set_pixel(px, py, c)
	for k in range(-5, 6):
		var sx := int((0.0 - cx + span * 0.5) / span * W)
		var sy := int((0.0 - cz + span * 0.5) / span * W)
		if sx >= 0 and sx < W and sy >= 0 and sy < W:
			img.set_pixel(clampi(sx + k, 0, W - 1), sy, Color.RED)
			img.set_pixel(sx, clampi(sy + k, 0, W - 1), Color.RED)
	img.save_png(out)
	print("saved %s in %d ms; river pixels flowing %d, frozen %d, dry %d; tiles %d" % [out,
		Time.get_ticks_msec() - t0, states[0], states[1], states[2], w.rivers._tiles.size()])
	quit()
