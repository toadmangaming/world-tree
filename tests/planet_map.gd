extends SceneTree
## Draws two biome maps of the planet from WorldHeight: the whole globe (equirectangular by true latitude) and the 4,000 km around the spawn. Run: godot --headless --path . --script res://tests/planet_map.gd -- <out.png>

const W := 720


func _initialize() -> void:
	var w := WorldHeight.new()
	w.setup(1337)
	var img := Image.create(W * 2 + 20, W / 2 + W + 20, false, Image.FORMAT_RGB8)
	img.fill(Color(0.1, 0.1, 0.12))
	# Whole planet: longitude across, latitude down (true latitude, so the poles are cold).
	var tilt := deg_to_rad(WorldHeight.SPAWN_LATITUDE)
	var north := Vector3(0.0, sin(tilt), -cos(tilt))
	var e1 := Vector3(0.0, cos(tilt), sin(tilt))  # Points at the spawn's meridian on the equator.
	var e2 := north.cross(e1)
	for py in W / 2:
		var lat := PI * 0.5 - PI * (py + 0.5) / (W / 2)
		for px in W * 2:
			var lon := TAU * (px + 0.5) / (W * 2)
			var dir := e1 * (cos(lat) * cos(lon)) + north * sin(lat) + e2 * (cos(lat) * sin(lon))
			var h := w.continent_height(dir)
			var cl := w.climate_of(dir, lon * WorldHeight.RADIUS, lat * WorldHeight.RADIUS, h)
			img.set_pixel(px, py, _biome_tint(Biomes.classify(cl.x, cl.y, h, w.water_level), h))
	# Around the spawn: 4,000 km square on the flat local map, full detail.
	var span := 4000000.0
	for py in W:
		for px in W:
			var x := (px + 0.5) / W * span - span * 0.5
			var z := (py + 0.5) / W * span - span * 0.5
			var h := w.height_at(x, z)
			img.set_pixel(W / 2 + px + 10, W / 2 + 20 + py, _biome_tint(w.biome_at(x, z), h))
	for k in range(-6, 7):
		img.set_pixel(W / 2 + W / 2 + 10 + k, W / 2 + 20 + W / 2, Color.RED)
		img.set_pixel(W / 2 + W / 2 + 10, W / 2 + 20 + W / 2 + k, Color.RED)
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "/tmp/planet_map.png"
	img.save_png(out)
	print("saved ", out)
	quit()


const BIOME_COLORS := {
	Biomes.TEMPERATE: Color(0.40, 0.55, 0.24), Biomes.BOREAL: Color(0.18, 0.36, 0.22),
	Biomes.TUNDRA: Color(0.58, 0.56, 0.45), Biomes.ICE: Color(0.93, 0.95, 0.98),
	Biomes.ALPINE: Color(0.55, 0.53, 0.52), Biomes.DESERT: Color(0.86, 0.74, 0.46),
	Biomes.SAVANNA: Color(0.70, 0.64, 0.33), Biomes.JUNGLE: Color(0.10, 0.42, 0.12),
	Biomes.SWAMP: Color(0.30, 0.38, 0.30), Biomes.STEPPE: Color(0.66, 0.66, 0.42),
}


func _biome_tint(biome: int, h: float) -> Color:
	if biome == Biomes.SEA:
		return _tint(h)
	return BIOME_COLORS[biome]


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
