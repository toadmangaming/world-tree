class_name RoadStreamer
extends Node3D
## Draws the roads between settlements (Roads) near the camera, as dirt ribbons laid over the ground.
## The land is cut into TILE squares; each square's ribbons are built on a worker thread and drawn as
## one mesh placed at the square's corner (so the floating origin only moves that node). Inside a
## settlement its own plan draws the road as a street, so a ribbon starts where the plan's ends.

const TILE := 1024.0
const SHOW := 3500.0  ## Squares whose centre is this close to the camera are drawn.
const KEEP := 1.3
const MAX_JOBS := 2
const STEP := 8.0  ## Meters between ribbon cross-sections (follows the ground).
const LIFT := 0.42  ## Same height as town streets (TownStreamer.LIFT * 3).
const COLOR := Color(0.50, 0.42, 0.30)
## Thornwick's road keeps the valley road's look (Terrain draws that one in this color too).
const THORNWICK_COLOR := Color(0.40, 0.33, 0.23)

var stats := {"tiles": 0, "jobs": 0}
var bridge_count := 0  ## Squares drawn with at least one bridge (tests).

var _heights: WorldHeight
var _tiles := {}  ## Vector2i -> Node3D holding the square's road and bridge meshes (null if none).
var _jobs := {}  ## Vector2i -> task id.
var _done: Array = []
var _mutex := Mutex.new()
var _last_scan := Vector3(INF, INF, INF)
var _material: ShaderMaterial


func setup(heights: WorldHeight) -> void:
	_heights = heights
	_material = FogShading.make(Color.WHITE, 1.0, true)
	_material.set_shader_parameter("depth_pull", 0.004)


func _exit_tree() -> void:
	for k in _jobs:
		if _jobs[k] >= 0:
			WorkerThreadPool.wait_for_task_completion(_jobs[k])
	_jobs.clear()


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _heights == null:
		return
	update_view(FloatingOrigin.to_world(cam.global_position))
	_collect()


func update_view(focus: Vector3) -> void:
	if focus.distance_to(_last_scan) < 120.0:
		return
	_last_scan = focus
	var f := Vector2(focus.x, focus.z)
	var wanted := {}
	var r := SHOW * KEEP
	for cx in range(floori((f.x - r) / TILE), floori((f.x + r) / TILE) + 1):
		for cz in range(floori((f.y - r) / TILE), floori((f.y + r) / TILE) + 1):
			var key := Vector2i(cx, cz)
			var d := f.distance_to((Vector2(key) + Vector2(0.5, 0.5)) * TILE)
			if d < SHOW or (d < SHOW * KEEP and (_tiles.has(key) or _jobs.has(key))):
				wanted[key] = d
	for key in _tiles.keys():
		if not wanted.has(key):
			if _tiles[key] != null:
				_tiles[key].queue_free()
			_tiles.erase(key)
	var order := wanted.keys()
	order.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return wanted[a] < wanted[b])
	for key in order:
		if _jobs.size() >= MAX_JOBS:
			break
		if not _tiles.has(key) and not _jobs.has(key):
			_jobs[key] = WorkerThreadPool.add_task(_job.bind(key))
	stats["tiles"] = _tiles.size()
	stats["jobs"] = _jobs.size()


## Finishes every pending square and draws it (tests and screenshots).
func finish_now(focus: Vector3) -> void:
	for round in 100:
		_last_scan = Vector3(INF, INF, INF)
		update_view(focus)
		if _jobs.is_empty():
			break
		for k in _jobs.keys():
			WorkerThreadPool.wait_for_task_completion(_jobs[k])
			_jobs[k] = -1
		_collect()


## Squares drawn with at least one road in them.
func drawn_count() -> int:
	var n := 0
	for k in _tiles:
		if _tiles[k] != null:
			n += 1
	return n


## The drawn country bridges within `reach` of `p` (as Bridges.find gives them).
func bridges_near(p: Vector2, reach := 0.0) -> Array:
	var out := []
	var home := Vector2i((p / TILE).floor())
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var node: Node3D = _tiles.get(home + Vector2i(dx, dz))
			if node != null and not node.get_meta("bridges").is_empty():
				out.append_array(Bridges.near(node.get_meta("bridges"), p, reach))
	return out


func _job(key: Vector2i) -> void:
	var arrays := build_tile(key, _heights)
	_mutex.lock()
	_done.append([key, arrays])
	_mutex.unlock()


func _collect() -> void:
	_mutex.lock()
	var done := _done
	_done = []
	_mutex.unlock()
	for item in done:
		var key: Vector2i = item[0]
		if _jobs.has(key):
			if _jobs[key] >= 0:
				WorkerThreadPool.wait_for_task_completion(_jobs[key])
			_jobs.erase(key)
		var parts: Array = item[1]
		if parts.is_empty():
			_tiles[key] = null
			continue
		var node := Node3D.new()
		node.position = Vector3(key.x * TILE, 0.0, key.y * TILE)
		add_child(node)
		_tiles[key] = node
		node.set_meta("bridges", parts[2])
		if not parts[0].is_empty():
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[0])
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = _material
			mi.set_meta("ground", true)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(mi)
		if not parts[1].is_empty():
			var bmesh := ArrayMesh.new()
			bmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[1])
			var bmi := MeshInstance3D.new()
			bmi.mesh = bmesh
			bmi.material_override = VillageBuilder.shared()
			bmi.name = "Bridges"
			node.add_child(bmi)
			bridge_count += 1
	stats["tiles"] = _tiles.size()


## One square's mesh arrays as [road ribbons, bridges, what Bridges.find gave] (any may be empty), or an empty array
## if no road crosses it. Thread-safe.
static func build_tile(key: Vector2i, heights: WorldHeight) -> Array:
	var rect := Rect2(Vector2(key) * TILE, Vector2(TILE, TILE))
	var roads := heights.roads
	var kit := MeshKit.new()
	var bridge_kit := MeshKit.new()
	var built := []
	var water := heights.water_level
	for r in roads.in_rect(rect):
		var a: Dictionary = r[0]
		var b: Dictionary = r[1]
		var path: PackedVector2Array = r[2]
		var home: bool = a["id"] == Roads.THORNWICK or b["id"] == Roads.THORNWICK
		var hw := WorldLayout.ROAD_WIDTH * 0.5 if home else Roads.width_of(a, b) * 0.5
		var col := THORNWICK_COLOR if home else COLOR
		var pa: Vector2 = a["pos"]
		var pb: Vector2 = b["pos"]
		var ea := roads.inner_end(a, b["id"])
		var eb := roads.inner_end(b, a["id"])
		var bridges := _bridges(path, rect, heights, pa, ea, pb, eb)
		for br in bridges:
			var bm: Vector2 = (br[0] + br[1]) * 0.5
			if rect.has_point(bm):
				built.append(br)
				Bridges.add(bridge_kit, br[0], br[1], br[2], br[3], hw * 2.0, hw * 2.0 >= Roads.WIDTH[Settlements.TOWN],
					rect.position, br[5], br[6], LIFT)
		var skip := Callable()
		if not bridges.is_empty():
			skip = func(c0: Vector2, c1: Vector2) -> bool: return Bridges.covers(bridges, c0, hw + 1.0) and Bridges.covers(bridges, c1, hw + 1.0)
		# The pieces whose middles are in this square, as runs of joined points. A run is capped
		# round where the road hands over to a settlement's streets, and mitred to meet the
		# neighbouring square's run where it crosses into it.
		var run := PackedVector2Array()
		var run_before := Vector2(NAN, NAN)  ## The path point before the run's first point, to mitre it.
		var last_i := -1  ## The last piece added to the run.
		var cap_start := 0
		for i in path.size() - 1:
			var p0 := path[i]
			var p1 := path[i + 1]
			var t0 := 0.0
			var t1 := 1.0
			if not rect.has_point((p0 + p1) * 0.5):
				t1 = -1.0  # Each piece belongs to the square its middle is in.
			else:
				# Trim where the settlements' own streets take over.
				for end in [[pa, ea], [pb, eb]]:
					var c: Vector2 = end[0]
					var e: float = end[1]
					var d0 := p0.distance_to(c)
					var d1 := p1.distance_to(c)
					if d0 < e and d1 < e:
						t1 = -1.0
					elif d0 < e:
						t0 = maxf(t0, (e - d0) / maxf(d1 - d0, 0.001))
					elif d1 < e:
						t1 = minf(t1, (d0 - e) / maxf(d0 - d1, 0.001))
			if t1 <= t0:
				if run.size() >= 2:
					var after := path[last_i + 2] if last_i + 2 < path.size() else Vector2(NAN, NAN)
					_draw_run(kit, run, run_before, after, hw, heights, water, col, rect.position, skip, cap_start, 0)
				run = PackedVector2Array()
				continue
			if run.is_empty():
				run.append(p0.lerp(p1, t0))
				run_before = path[i - 1] if t0 == 0.0 and i > 0 else Vector2(NAN, NAN)
				cap_start = 1 if t0 > 0.0 or i == 0 else 0
			run.append(p0.lerp(p1, t1))
			last_i = i
			if t1 < 1.0 or i == path.size() - 2:
				_draw_run(kit, run, run_before, Vector2(NAN, NAN), hw, heights, water, col, rect.position, skip, cap_start, 1)
				run = PackedVector2Array()
		if run.size() >= 2:
			var after := path[last_i + 2] if last_i + 2 < path.size() else Vector2(NAN, NAN)
			_draw_run(kit, run, run_before, after, hw, heights, water, col, rect.position, skip, cap_start, 0)
	if kit._count == 0 and bridge_kit._count == 0:
		return []
	return [kit.st.commit_to_arrays() if kit._count > 0 else [],
		bridge_kit.st.commit_to_arrays() if bridge_kit._count > 0 else [], built]


## Draws one run of a road (see build_tile). `before` and `after` are the path points either side
## of it (NAN where it starts or ends at a cap), so it meets the neighbouring squares' runs exactly.
static func _draw_run(kit: MeshKit, run: PackedVector2Array, before: Vector2, after: Vector2, hw: float,
		heights: WorldHeight, water: float, col: Color, origin: Vector2, skip: Callable, cap_start: int,
		cap_end: int) -> void:
	var h := func(p: Vector2) -> float: return maxf(heights.height_at(p.x, p.y), water + 0.05)
	Ribbon.add(kit, run, hw, STEP, h, LIFT, col, origin, skip, Vector2i(cap_start, cap_end), before, after)


## Bridges on the parts of `path` near `rect` that RoadStreamer draws (outside both places' own
## streets). Only looks near the square, so long roads don't ask about rivers far away.
static func _bridges(path: PackedVector2Array, rect: Rect2, heights: WorldHeight, pa: Vector2, ea: float,
		pb: Vector2, eb: float) -> Array:
	var out := []
	var near := rect.grow(80.0)
	var run := PackedVector2Array()
	for i in path.size():
		var q := path[i]
		var inside := near.has_point(q) and q.distance_to(pa) > ea and q.distance_to(pb) > eb
		if inside:
			run.append(q)
		if (not inside or i == path.size() - 1) and run.size() >= 2:
			out.append_array(Bridges.find(heights, run))
			run = PackedVector2Array()
		elif not inside:
			run = PackedVector2Array()
	return out
