extends SceneTree
## Draws two maps of the planet from WorldHeight: the whole globe (equirectangular, spawn marked at the
## top) and the 4,000 km around the spawn. Run: godot --headless --path . --script res://tests/planet_map.gd -- <out.png>

const W := 720


func _initialize() -> void:
	var w := WorldHeight.new()
	w.setup(1337)
	var img := Image.create(W * 2 + 20, W / 2 + W + 20, false, Image.FORMAT_RGB8)
	img.fill(Color(0.1, 0.1, 0.12))
	# Whole planet: longitude across, latitude down. The spawn is the north pole of this frame.
	for py in W / 2:
		var lat := PI * 0.5 - PI * (py + 0.5) / (W / 2)
		for px in W * 2:
			var lon := TAU * (px + 0.5) / (W * 2)
			var dir := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			img.set_pixel(px, py, _tint(w.continent_height(dir)))
	# Around the spawn: 4,000 km square on the flat local map, full detail.
	var span := 4000000.0
	for py in W:
		for px in W:
			var x := (px + 0.5) / W * span - span * 0.5
			var z := (py + 0.5) / W * span - span * 0.5
			img.set_pixel(W / 2 + px + 10, W / 2 + 20 + py, _tint(w.height_at(x, z)))
	for k in range(-6, 7):
		img.set_pixel(W / 2 + W / 2 + 10 + k, W / 2 + 20 + W / 2, Color.RED)
		img.set_pixel(W / 2 + W / 2 + 10, W / 2 + 20 + W / 2 + k, Color.RED)
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "/tmp/planet_map.png"
	img.save_png(out)
	print("saved ", out)
	quit()


func _tint(h: float) -> Color:
	if h < -0.6:
		return Color(0.16, 0.36, 0.58).lerp(Color(0.05, 0.12, 0.30), clampf(-h / 3000.0, 0.0, 1.0))
	if h < 120.0:
		return Color(0.40, 0.56, 0.26).lerp(Color(0.48, 0.58, 0.30), h / 120.0)
	if h < 700.0:
		return Color(0.48, 0.58, 0.30).lerp(Color(0.55, 0.47, 0.33), (h - 120.0) / 580.0)
	if h < 1300.0:
		return Color(0.55, 0.47, 0.33).lerp(Color(0.55, 0.54, 0.52), (h - 700.0) / 600.0)
	return Color(0.93, 0.94, 0.96)
