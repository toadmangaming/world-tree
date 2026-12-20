extends SceneTree
## Headless check of the floating origin: sends the camera to 100 km, 1,000 km and 6,000 km from
## the start and back, and checks that what is drawn stays near (0, 0, 0) while the game keeps
## world positions (clicking the ground, the fog window, terrain and forest around the camera).
## Run: godot --headless --path . --script res://tests/origin_test.gd

const DISTANCES := [0.0, 1440.0, 100000.0, 1000000.0, 6000000.0, 0.0]  ## Meters from the start.

var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var ok := true
	var rig: CameraRig = _main.rig
	for d in DISTANCES:
		var spot := _land_at(d)
		var before := FloatingOrigin.offset()
		rig.target = Vector3(spot.x, 0, spot.y)
		rig.distance = 60.0
		rig.bounds = INF
		rig._apply()
		var s := Time.get_ticks_usec()
		_main.update_origin()
		var shift_ms := (Time.get_ticks_usec() - s) * 0.001
		var off := FloatingOrigin.offset()
		var moved := off != before
		var notes := []
		# The offset sits on the snap grid, within a snap of the camera's target.
		if fmod(off.x, FloatingOrigin.SNAP) != 0.0 or fmod(off.z, FloatingOrigin.SNAP) != 0.0:
			notes.append("offset off the snap grid")
		if absf(off.x - spot.x) > FloatingOrigin.REBASE or absf(off.z - spot.y) > FloatingOrigin.REBASE:
			notes.append("offset too far from the camera")
		if not _main.position.is_equal_approx(-off):
			notes.append("Main not at -offset")
		var cam: Vector3 = rig.camera.global_position
		if Vector2(cam.x, cam.z).length() > FloatingOrigin.REBASE * 1.5 + 200.0:
			notes.append("camera drawn %.0f m from the origin" % Vector2(cam.x, cam.z).length())
		# Clicking the middle of the screen finds the ground under the target, in world positions.
		var mid := Vector2(root.get_viewport().get_visible_rect().size) * 0.5
		var hit = rig.screen_to_ground(mid)
		var miss := -1.0
		if hit == null:
			notes.append("no ground under the screen middle")
		else:
			miss = Vector2(hit.x - spot.x, hit.z - spot.y).length()
			if miss > 2.0:
				notes.append("screen middle hits %.1f m from the target" % miss)
		# Small pans move the camera by exactly that much, not in the 6 cm steps a Vector3 holds out there.
		var from_x: float = rig.camera.global_position.x + FloatingOrigin.x
		var from_z: float = rig.camera.global_position.z + FloatingOrigin.z
		var jolt := 0.0  # Biggest change in climb between two steps: the camera shaking up and down.
		var climb := INF
		for i in 100:
			var y_before: float = rig.target_y
			rig._pan(Vector2(0.01, 0.0))
			rig._apply()
			if climb != INF:
				jolt = maxf(jolt, absf(rig.target_y - y_before - climb))
			climb = rig.target_y - y_before
		if jolt > 0.005:
			notes.append("camera height jolts by %.3f m" % jolt)
		var gone := Vector2(rig.camera.global_position.x + FloatingOrigin.x - from_x,
			rig.camera.global_position.z + FloatingOrigin.z - from_z)
		if gone.distance_to(Vector2(cos(rig.yaw), -sin(rig.yaw))) > 0.005:
			notes.append("a 1 m pan moved the camera %s" % gone)
		# A root grown to a clicked spot ends there.
		var roots: RootNetwork = _main.roots
		var drawn_hit: Vector3 = rig.ground_under(mid + Vector2(37, 23))
		var aim := FloatingOrigin.to_world(drawn_hit)
		roots.load_points(PackedVector3Array([Vector3(spot.x, 0, spot.y)]), PackedInt32Array([-1]))
		roots.add_stroke(0, aim, 100.0, FloatingOrigin.world_leftover(drawn_hit))
		var tip := roots.relative_point(roots.points.size() - 1, FloatingOrigin.x, FloatingOrigin.z)
		var tip_miss := Vector2(tip.x - drawn_hit.x, tip.z - drawn_hit.z).length()
		if tip_miss > 0.005:
			notes.append("root ends %.3f m from the click" % tip_miss)
		# Fog window: materials get it in drawn positions, small numbers near the camera.
		if _main.perception.follow(rig.target, Perception.level_for(rig.distance)):
			FogShading.set_window(_main.perception.window_origin, _main.perception.window_size())
		var m: ShaderMaterial = FogShading._made[0]
		var drawn: Vector2 = m.get_shader_parameter("map_origin")
		var want := FloatingOrigin.to_render_2d(FogShading.map_origin)
		if not drawn.is_equal_approx(want) or drawn.length() > FloatingOrigin.REBASE * 2.0 + 20000.0:
			notes.append("fog window drawn at %s" % drawn)
		# Terrain and forest around the camera are drawn close to the origin.
		var world_cam := FloatingOrigin.to_world(cam)
		_main.terrain.update_view(world_cam)
		_main.terrain.finish_now()
		_main.forest.finish_now(world_cam)
		var near_chunks := 0
		for key in _main.terrain._chunks:
			var mi: Node3D = _main.terrain._chunks[key]
			var gp := mi.global_position
			var wp := FloatingOrigin.to_world(gp)
			if Vector2(wp.x - spot.x, wp.z - spot.y).length() < 600.0:
				near_chunks += 1
				if Vector2(gp.x, gp.z).length() > FloatingOrigin.REBASE * 1.5 + 1200.0:
					notes.append("chunk drawn at %s" % gp)
					break
		if near_chunks == 0:
			notes.append("no terrain chunks near the camera")
		for key in _main.forest._tiles:
			for inst in _main.forest._tiles[key]:
				var gp: Vector3 = inst.global_position
				var wp := FloatingOrigin.to_world(gp)
				if not wp.is_equal_approx(Vector3(key.x * ForestStreamer.TILE, 0, key.y * ForestStreamer.TILE)):
					notes.append("forest tile %s drawn in the wrong place" % key)
					break
		print("%9.0f,%9.0f m (%s): offset %s%s, shift %.2f ms, click miss %.2f m, chunks near %d, trees %d%s" % [
			spot.x, spot.y, Biomes.name_of(_main.terrain.heights.biome_at(spot.x, spot.y)), off, " (moved)" if moved else "", shift_ms, miss, near_chunks,
			_main.forest.tree_count(), "" if notes.is_empty() else "  FAIL " + ", ".join(notes)])
		if not notes.is_empty():
			ok = false
	# A small pan does not move the origin.
	var off := FloatingOrigin.offset()
	rig.target = Vector3(300, 0, -200)
	rig._apply()
	_main.update_origin()
	if FloatingOrigin.offset() != off:
		print("FAIL: a 360 m pan moved the origin")
		ok = false
	if FloatingOrigin.offset() != Vector3.ZERO:
		print("FAIL: back home but the offset is %s" % FloatingOrigin.offset())
		ok = false
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	return true


## A spot on land about `d` meters from the start (so there is forest and ground to check).
func _land_at(d: float) -> Vector2:
	if d == 0.0:
		return Vector2.ZERO
	var heights: WorldHeight = _main.terrain.heights
	for k in 64:
		var a := 0.6 + TAU * k / 64.0
		var p := Vector2(cos(a), sin(a)) * d
		if heights.biome_at(p.x, p.y) not in [Biomes.SEA, Biomes.ICE]:
			return p.round()
	return Vector2(d, 0)
