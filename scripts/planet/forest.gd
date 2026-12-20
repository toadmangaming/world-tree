class_name ForestStreamer
extends Node3D
## Wild forest and rocks beyond the valley, streamed in 512 m tiles around the camera. Each tile is
## scattered from the world seed and its coordinates, so it always grows back the same. Forest comes
## in patches (a noise mask), thins out on steep or high ground, and stays out of water. Tiles are
## built on worker threads as raw MultiMesh buffers; the main thread only hands them over.
## The valley itself (inside WorldHeight.VALLEY_KEEP) keeps the hand-placed Decor.

const TILE := 512.0
const RADIUS := 1100.0  ## Tiles whose nearest edge is within this distance of the camera are kept.
const DENSITY := 0.0034  ## Trees per square meter inside a forest patch.
const MAX_JOBS := 3

var _heights: WorldHeight
var _seed := 0
var _meshes: Array[Mesh] = []
var _material: ShaderMaterial
var _mask := FastNoiseLite.new()
var _tiles := {}  ## Vector2i -> Array of MultiMeshInstance3D.
var _jobs := {}  ## Vector2i -> task id.
var _results := {}  ## Vector2i -> Array of PackedFloat32Array (one buffer per kind).
var _mutex := Mutex.new()
var _last := Vector2(INF, INF)


func setup(heights: WorldHeight, world_seed: int) -> void:
	_heights = heights
	_seed = world_seed
	_mask.seed = world_seed + 41
	_mask.frequency = 1.0 / 900.0
	_mask.fractal_octaves = 3
	_meshes = [Decor.pine_mesh(false), Decor.pine_mesh(true), Decor.oak_mesh(), Decor.rock_mesh()]
	_material = FogShading.make(Color.WHITE, 0.9)


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		update_view(cam.global_position)
	_collect()


func update_view(focus: Vector3) -> void:
	var flat := Vector2(focus.x, focus.z)
	if flat.distance_to(_last) > 32.0:
		_last = flat
		var wanted := {}
		var reach := int(ceil(RADIUS / TILE)) + 1
		var c := Vector2i(floori(focus.x / TILE), floori(focus.z / TILE))
		for x in range(c.x - reach, c.x + reach + 1):
			for z in range(c.y - reach, c.y + reach + 1):
				var key := Vector2i(x, z)
				if _gap(key, flat) <= RADIUS:
					wanted[key] = true
		for key: Vector2i in _tiles.keys():
			if not wanted.has(key):
				for inst in _tiles[key]:
					inst.queue_free()
				_tiles.erase(key)
		var todo := wanted.keys().filter(func(k): return not _tiles.has(k) and not _jobs.has(k) and not _results.has(k))
		todo.sort_custom(func(a, b): return _gap(a, flat) < _gap(b, flat))
		for key in todo:
			if _jobs.size() >= MAX_JOBS:
				break
			_jobs[key] = WorkerThreadPool.add_task(_build_job.bind(key))
		_wanted = wanted


var _wanted := {}


func _gap(key: Vector2i, flat: Vector2) -> float:
	var lo := Vector2(key) * TILE
	var dx := maxf(maxf(lo.x - flat.x, flat.x - lo.x - TILE), 0.0)
	var dz := maxf(maxf(lo.y - flat.y, flat.y - lo.y - TILE), 0.0)
	return Vector2(dx, dz).length()


func _build_job(key: Vector2i) -> void:
	var bufs := build_buffers(key)
	_mutex.lock()
	_results[key] = bufs
	_mutex.unlock()


func _collect() -> void:
	for key: Vector2i in _jobs.keys():
		if WorkerThreadPool.is_task_completed(_jobs[key]):
			WorkerThreadPool.wait_for_task_completion(_jobs[key])
			_jobs.erase(key)
	_mutex.lock()
	var ready := _results.duplicate()
	_results.clear()
	_mutex.unlock()
	for key: Vector2i in ready:
		if _wanted.has(key) and not _tiles.has(key):
			_add_tile(key, ready[key])
	if not ready.is_empty():
		_last = Vector2(INF, INF)  # Start the next jobs.


## Builds every wanted tile now, waiting for the threads. For startup, screenshots and tests.
func finish_now(focus: Vector3) -> void:
	_last = Vector2(INF, INF)
	for i in 50:
		update_view(focus)
		for key: Vector2i in _jobs.keys():
			WorkerThreadPool.wait_for_task_completion(_jobs[key])
			_jobs.erase(key)
		_collect()
		if _wanted.keys().all(func(k): return _tiles.has(k)):
			return


func tree_count() -> int:
	var n := 0
	for key in _tiles:
		for inst in _tiles[key]:
			n += inst.multimesh.instance_count
	return n


func _add_tile(key: Vector2i, bufs: Array) -> void:
	var insts: Array = []
	for k in bufs.size():
		var buf: PackedFloat32Array = bufs[k]
		if buf.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _meshes[k]
		mm.instance_count = buf.size() / 16
		mm.buffer = buf
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = _material
		if k == 3:
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)
		insts.append(inst)
	_tiles[key] = insts


## Instance buffers for one tile: pines, firs, oaks, rocks. 16 floats per instance (3 x 4 transform,
## then colour). Runs on worker threads.
func build_buffers(key: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, _seed))
	var bufs: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	var tries := int(TILE * TILE * DENSITY)
	var water := _heights.water_level
	for i in tries:
		var x := (key.x + rng.randf()) * TILE
		var z := (key.y + rng.randf()) * TILE
		var roll := rng.randf()
		var d := sqrt(x * x + z * z)
		if d < WorldHeight.VALLEY_KEEP:
			continue
		# Thick forest hugs the valley, then breaks into patches with meadows between.
		var patch := smoothstep(0.0, 0.25, _mask.get_noise_2d(x, z) + 0.05)
		var near_valley := 1.0 - smoothstep(WorldHeight.VALLEY_KEEP + 40.0, 600.0, d)
		if roll > maxf(patch, near_valley * 0.9):
			continue
		var y := _heights.height_at(x, z)
		if y < water + 0.4 or y > 700.0:
			continue
		var slope := absf(_heights.height_at(x + 2.0, z) - y) + absf(_heights.height_at(x, z + 2.0) - y)
		if slope > 2.6:
			continue
		var kind := 0
		var r2 := rng.randf()
		if rng.randf() < 0.06:
			kind = 3  # A boulder.
		elif y > 220.0 or r2 < 0.45:
			kind = 0
		elif r2 < 0.65:
			kind = 1
		else:
			kind = 2
		var s := rng.randf_range(0.9, 2.2) if kind != 3 else rng.randf_range(0.3, 1.6)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.1), s))
		var tint := Color(0.9, 0.94, 0.88).lerp(Color(1.0, 1.0, 0.92), rng.randf())
		var o := Vector3(x, y - 0.1, z)
		bufs[kind].append_array(PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, o.x, basis.x.y, basis.y.y,
			basis.z.y, o.y, basis.x.z, basis.y.z, basis.z.z, o.z, tint.r, tint.g, tint.b, 1.0]))
	return bufs
