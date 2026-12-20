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

var stats := {"tiles": 0, "jobs": 0}

var _heights: WorldHeight
var _tiles := {}  ## Vector2i -> MeshInstance3D (null when the square has no road).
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
		var arrays: Array = item[1]
		if arrays.is_empty():
			_tiles[key] = null
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _material
		mi.set_meta("ground", true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(key.x * TILE, 0.0, key.y * TILE)
		add_child(mi)
		_tiles[key] = mi
	stats["tiles"] = _tiles.size()


## The ribbons of one square as mesh arrays (empty if no road crosses it). Thread-safe.
static func build_tile(key: Vector2i, heights: WorldHeight) -> Array:
	var rect := Rect2(Vector2(key) * TILE, Vector2(TILE, TILE))
	var roads := heights.roads
	var kit := MeshKit.new()
	var ox := rect.position.x
	var oz := rect.position.y
	var water := heights.water_level
	for r in roads.in_rect(rect):
		var a: Dictionary = r[0]
		var b: Dictionary = r[1]
		var path: PackedVector2Array = r[2]
		var hw := Roads.width_of(a, b) * 0.5
		var pa: Vector2 = a["pos"]
		var pb: Vector2 = b["pos"]
		var ea := roads.inner_end(a, b["id"])
		var eb := roads.inner_end(b, a["id"])
		for i in path.size() - 1:
			var p0 := path[i]
			var p1 := path[i + 1]
			var mid := (p0 + p1) * 0.5
			if not rect.has_point(mid):
				continue  # Each piece belongs to the square its middle is in.
			# Trim where the settlements' own streets take over.
			var t0 := 0.0
			var t1 := 1.0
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
				continue
			var q0 := p0.lerp(p1, t0)
			var q1 := p0.lerp(p1, t1)
			# Sides at the joints follow the bend, so neighbouring pieces meet without gaps.
			var dir := (p1 - p0).normalized()
			var dir_in := (p0 - path[i - 1]).normalized() if i > 0 else dir
			var dir_out := (path[i + 2] - p1).normalized() if i + 2 < path.size() else dir
			var s_in := _perp((dir_in + dir).normalized()) * hw
			var s_out := _perp((dir + dir_out).normalized()) * hw
			var steps := maxi(int(ceil(q0.distance_to(q1) / STEP)), 1)
			for j in steps:
				var u0 := float(j) / steps
				var u1 := float(j + 1) / steps
				var c0 := q0.lerp(q1, u0)
				var c1 := q0.lerp(q1, u1)
				var w0 := s_in.lerp(s_out, lerpf(t0, t1, u0))
				var w1 := s_in.lerp(s_out, lerpf(t0, t1, u1))
				var v := []
				for pt: Vector2 in [c0 + w0, c0 - w0, c1 - w1, c1 + w1]:
					var y := maxf(heights.height_at(pt.x, pt.y), water + 0.05) + LIFT
					v.append(Vector3(pt.x - ox, y, pt.y - oz))
				kit.quad_up(v[0], v[1], v[2], v[3], COLOR)
	if kit._count == 0:
		return []
	return kit.st.commit_to_arrays()


static func _perp(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)
