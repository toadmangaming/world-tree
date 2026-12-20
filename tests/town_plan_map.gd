extends SceneTree
## Draws generated settlement plans from above (streets, buildings, walls, fields) as PNGs:
## the capital, the nearest town, a village and a hamlet. Prints building counts and build times.
## Run: godot --headless --path . --script res://tests/town_plan_map.gd -- <outdir>

const KIND_COLORS := {
	TownKit.COTTAGE: Color(0.78, 0.66, 0.40), TownKit.LONGHOUSE: Color(0.72, 0.60, 0.36),
	TownKit.TOWNHOUSE: Color(0.70, 0.36, 0.26), TownKit.MERCHANT: Color(0.55, 0.55, 0.6),
	TownKit.CHURCH: Color(0.9, 0.9, 0.95), TownKit.CATHEDRAL: Color(1, 1, 1), TownKit.CASTLE: Color(0.3, 0.3, 0.35),
	TownKit.WALL: Color(0.25, 0.25, 0.28), TownKit.TOWER: Color(0.2, 0.2, 0.22), TownKit.GATEHOUSE: Color(0.15, 0.15, 0.2),
	TownKit.MARKET_HALL: Color(0.9, 0.5, 0.2), TownKit.MANOR: Color(0.6, 0.6, 0.7), TownKit.BARN: Color(0.6, 0.5, 0.3),
}


func _initialize() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "/tmp"
	var w := WorldHeight.new()
	w.setup(1337)
	var t0 := Time.get_ticks_msec()
	TownKit.build()
	print("kit: %d variants in %d ms" % [TownKit.meshes.size(), Time.get_ticks_msec() - t0])
	var picks := {"capital": w.settlements.capital}
	for s in w.settlements.near(0, 0, 60000.0):
		var key: String = ["hamlet", "village", "town", "city"][s["tier"]]
		if not picks.has(key) and not s["capital"]:
			picks[key] = s
	for key in picks:
		var s: Dictionary = picks[key]
		t0 = Time.get_ticks_msec()
		var plan := TownPlan.make(s, w)
		var ms := Time.get_ticks_msec() - t0
		var counts := {}
		for id in plan.ids:
			var k: int = TownKit.kinds[id]
			counts[k] = counts.get(k, 0) + 1
		print("%-8s %s (%d people): %d buildings, %d streets, %d fields, walled %s, %d ms. kinds %s fails %s" % [key, s["name"],
			s["people"], plan.building_count(), plan.streets.size(), plan.fields.size(), plan.walled, ms, counts, plan.fails])
		_draw(plan, float(s["radius"]) * 1.1, "%s/plan_%s.png" % [out, key])
		if key == "capital":
			_draw(plan, float(s["core"]) * 0.45, "%s/plan_capital_centre.png" % out)
	quit()


func _draw(plan: TownPlan, half: float, path: String) -> void:
	var W := 1000
	var img := Image.create(W, W, false, Image.FORMAT_RGB8)
	img.fill(Color(0.30, 0.42, 0.22))
	var scale := W / (half * 2.0)
	var to_px := func(p: Vector2) -> Vector2: return (p + Vector2(half, half)) * scale
	for f in plan.fields:
		var col: Color = Color(0.42, 0.52, 0.26) if f[4] < 0 else [Color(0.78, 0.66, 0.34), Color(0.70, 0.64, 0.38),
			Color(0.48, 0.58, 0.26), Color(0.55, 0.42, 0.28), Color(0.62, 0.56, 0.30)][f[4]]
		_quad(img, to_px, f[0], f[1] * f[3].x, f[2] * f[3].y, col)
	for sq in plan.squares:
		_disc(img, to_px.call(sq[0]), sq[1] * scale, Color(0.55, 0.5, 0.42) if sq[2] == 1 else Color(0.42, 0.6, 0.3))
	for st in plan.streets:
		var line: PackedVector2Array = st[0]
		for i in line.size() - 1:
			_line(img, to_px.call(line[i]), to_px.call(line[i + 1]), maxf(st[1] * scale, 1.0),
				Color(0.62, 0.58, 0.5) if st[2] == 1 else Color(0.58, 0.48, 0.34))
	for i in plan.ids.size():
		var id := plan.ids[i]
		var size: Vector2 = TownKit.sizes[id] * Vector2(plan.stretch[i], 1.0)
		var yaw := plan.yaws[i]
		var front := Vector2(sin(yaw), cos(yaw))
		var xa := Vector2(front.y, -front.x)
		var c := Vector2(plan.spots[i].x, plan.spots[i].z)
		_quad(img, to_px, c - xa * size.x * 0.5 - front * size.y * 0.5, xa * size.x, front * size.y,
			KIND_COLORS.get(TownKit.kinds[id], Color(0.8, 0.8, 0.8)))
	img.save_png(path)
	print("  saved ", path)


func _quad(img: Image, to_px: Callable, o: Vector2, a: Vector2, b: Vector2, col: Color) -> void:
	var p0: Vector2 = to_px.call(o)
	var pa: Vector2 = to_px.call(o + a) - p0
	var pb: Vector2 = to_px.call(o + b) - p0
	var n := int(maxf(pa.length(), pb.length()) * 1.5) + 2
	for i in n:
		for j in n:
			var p := p0 + pa * (i / float(n - 1)) + pb * (j / float(n - 1))
			if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
				img.set_pixel(int(p.x), int(p.y), col)


func _disc(img: Image, c: Vector2, r: float, col: Color) -> void:
	for y in range(int(c.y - r), int(c.y + r) + 1):
		for x in range(int(c.x - r), int(c.x + r) + 1):
			if Vector2(x, y).distance_to(c) <= r and x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height():
				img.set_pixel(x, y, col)


func _line(img: Image, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var n := int(a.distance_to(b)) + 1
	for i in n + 1:
		_disc(img, a.lerp(b, i / float(n)), width * 0.5, col)
