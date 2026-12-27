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
## Per biome: share of forest tries kept, weights for [pine, fir, oak, rock], tree shape, tint.
## Temperate woodland keeps its own rules (below) so the land around the valley is unchanged.
const GROWTH := {
	Biomes.BOREAL: [1.3, [5, 5, 0, 0.6], Vector3(0.9, 1.15, 0.9), Color(0.85, 0.95, 0.9)],
	Biomes.TUNDRA: [0.15, [0, 3, 0, 4], Vector3(0.5, 0.5, 0.5), Color(0.9, 0.9, 0.75)],
	Biomes.ICE: [0.03, [0, 0, 0, 1], Vector3.ONE, Color(1, 1, 1)],
	Biomes.ALPINE: [0.3, [5, 1, 0, 4], Vector3(0.8, 0.9, 0.8), Color(0.9, 0.95, 0.9)],
	Biomes.DESERT: [0.06, [0, 0, 2, 7], Vector3(0.5, 0.45, 0.5), Color(1.0, 0.82, 0.5)],
	Biomes.STEPPE: [0.18, [0, 1, 5, 2], Vector3(0.7, 0.6, 0.7), Color(1.0, 0.92, 0.6)],
	Biomes.SAVANNA: [0.22, [0, 0, 9, 1], Vector3(1.5, 0.6, 1.5), Color(1.0, 0.9, 0.55)],
	Biomes.JUNGLE: [1.6, [0, 0, 10, 0.3], Vector3(1.3, 1.4, 1.3), Color(0.65, 0.92, 0.55)],
	Biomes.SWAMP: [0.6, [0, 3, 6, 0.3], Vector3(1.0, 0.85, 1.0), Color(0.75, 0.82, 0.62)],
}

var _heights: WorldHeight
var _seed := 0
var _meshes: Array[Mesh] = []
var _near: NearDetail  ## The trees by the camera, in full; the tiles draw light models.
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
	_meshes = [Decor.pine_mesh(false, true), Decor.pine_mesh(true, true), Decor.oak_mesh(true), Decor.rock_mesh(true)]
	_near = NearDetail.new()
	_near.setup([Decor.pine_mesh(false), Decor.pine_mesh(true), Decor.oak_mesh(), Decor.rock_mesh()],
		heights.height_at, 3)
	add_child(_near)


func _exit_tree() -> void:
	for key: Vector2i in _jobs:
		WorkerThreadPool.wait_for_task_completion(_jobs[key])
	_jobs.clear()


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		update_view(FloatingOrigin.to_world(cam.global_position))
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
				_near.remove_group(key)
		var todo := wanted.keys().filter(func(k): return not _tiles.has(k) and not _jobs.has(k) and not _results.has(k))
		todo.sort_custom(func(a, b): return _gap(a, flat) < _gap(b, flat))
		for key in todo:
			if _jobs.size() >= MAX_JOBS:
				break
			_jobs[key] = WorkerThreadPool.add_task(_build_job.bind(key))
		_wanted = wanted
		_update_shadows(flat)


var _wanted := {}


## Only tiles near the camera cast shadows: shadows end 90 m from it, and a far tile would still
## draw all its trees into the shadow map whenever its box touched the shadowed stretch.
const SHADOW_GAP := 120.0


func _update_shadows(flat: Vector2) -> void:
	for key: Vector2i in _tiles:
		_set_shadows(key, _gap(key, flat) < SHADOW_GAP)


func _set_shadows(key: Vector2i, on: bool) -> void:
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for inst: MultiMeshInstance3D in _tiles[key]:
		if inst.multimesh.mesh != _meshes[3]:  # Rocks never cast shadows.
			inst.cast_shadow = mode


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
		inst.material_override = _near.light_material
		if k == 3:
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.position = Vector3(key.x * TILE, 0.0, key.y * TILE)  # Instances are tile-relative.
		add_child(inst)
		insts.append(inst)
	_tiles[key] = insts
	_near.add_group(key, Vector3(key.x * TILE, 0.0, key.y * TILE), Rect2(Vector2(key) * TILE, Vector2(TILE, TILE)), bufs)
	_set_shadows(key, _gap(key, _last) < SHADOW_GAP)


## Instance buffers for one tile: pines, firs, oaks, rocks. 16 floats per instance (3 x 4 transform,
## then colour). Runs on worker threads.
## True where people have cleared the land: the houses and the fields around a settlement, where
## only an odd hedgerow tree is left standing.
static func _cleared(towns: Array, x: float, z: float) -> bool:
	for t in towns:
		var dist := Vector2(x, z).distance_to(t["pos"])
		if dist < float(t["radius"]):
			return dist < float(t["core"]) * 1.3 + 30.0 or fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0) > 0.05
	return false


func build_buffers(key: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(key.x, key.y, _seed))
	var bufs: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	var tries := int(TILE * TILE * DENSITY)
	var water := _heights.water_level
	# Climate barely changes across a tile: take it once at the centre, then correct for height.
	var cx := (key.x + 0.5) * TILE
	var cz := (key.y + 0.5) * TILE
	var ch := _heights.height_at(cx, cz)
	var climate := _heights.climate_at(cx, cz, ch)
	var pieces := _heights.rivers.pieces_in(Rect2(key.x * TILE, key.y * TILE, TILE, TILE))
	var towns := _heights.settlements.in_rect(Rect2(key.x * TILE, key.y * TILE, TILE, TILE))
	# Near home only Thornwick's road comes close, so skip the wide (slow, at first) lookup there.
	var far_corner := Vector2(maxf(absf(key.x * TILE), absf((key.x + 1) * TILE)), maxf(absf(key.y * TILE), absf((key.y + 1) * TILE)))
	var road_grid := _heights.roads.clearance(Rect2(key.x * TILE, key.y * TILE, TILE, TILE), 3.0,
		far_corner.length() <= Roads.HOME_KEEP)
	for i in tries:
		var x := (key.x + rng.randf()) * TILE
		var z := (key.y + rng.randf()) * TILE
		var roll := rng.randf()
		var d := sqrt(x * x + z * z)
		if d < WorldHeight.VALLEY_KEEP:
			continue
		if not towns.is_empty() and _cleared(towns, x, z):
			continue
		if not road_grid.is_empty() and Roads.is_on_road(road_grid, x, z):
			continue
		# Thick forest hugs the valley, then breaks into patches with meadows between.
		var patch := smoothstep(0.0, 0.25, _mask.get_noise_2d(x, z) + 0.05)
		var near_valley := 1.0 - smoothstep(WorldHeight.VALLEY_KEEP + 40.0, 600.0, d)
		var y := 0.0
		var biome := Biomes.TEMPERATE
		if d <= WorldHeight.HOME_RADIUS and WorldHeight.home_biome != Biomes.TEMPERATE:
			biome = WorldHeight.home_biome
			if roll > maxf(patch, near_valley * 0.9) * float(GROWTH[biome][0]):
				continue
			y = _heights.height_at(x, z)
		elif d > WorldHeight.HOME_RADIUS:  # Inside this the land is all the home biome.
			y = _heights.height_at(x, z)
			biome = Biomes.classify(climate.x - WorldHeight.LAPSE * (y - maxf(ch, 0.0)), climate.y, y, water)
			if d < WorldHeight.PATCH_FAR:
				var pw := _heights.patch_at(x, z)
				if pw.y > 0.5:
					biome = int(pw.x)
			var keep: float = GROWTH.get(biome, [1.0])[0]
			if biome == Biomes.JUNGLE:
				patch = maxf(patch, 0.8)
			if roll > patch * keep:
				continue
		else:
			if roll > maxf(patch, near_valley * 0.9):
				continue
			y = _heights.height_at(x, z)
		if y < water + 0.4:
			continue
		if not pieces.is_empty() and _heights.rivers.sample(pieces, x, z, y, 0.0).y > 0.0:
			continue  # No trees in rivers (nor on their ice).
		var slope := absf(_heights.height_at(x + 2.0, z) - y) + absf(_heights.height_at(x, z + 2.0) - y)
		if slope > 2.6:
			continue
		var kind := 0
		var r2 := rng.randf()
		var scale := Vector3.ONE
		var tint := Color(1, 1, 1)
		if biome == Biomes.TEMPERATE:
			if rng.randf() < 0.06:
				kind = 3  # A boulder.
			elif y > 220.0 or r2 < 0.45:
				kind = 0
			elif r2 < 0.65:
				kind = 1
			else:
				kind = 2
		else:
			var g: Array = GROWTH[biome]
			var w: Array = g[1]  # Weights for pine, fir, oak, rock.
			var pick: float = rng.randf() * (w[0] + w[1] + w[2] + w[3])
			kind = 0 if pick < w[0] else (1 if pick < w[0] + w[1] else (2 if pick < w[0] + w[1] + w[2] else 3))
			scale = g[2]
			tint = g[3]
		var s := rng.randf_range(0.9, 2.2) if kind != 3 else rng.randf_range(0.3, 1.6)
		if kind == 3:
			scale = Vector3.ONE
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(s * scale.x, s * scale.y * rng.randf_range(0.9, 1.1), s * scale.z))
		var shade := Color(0.9, 0.94, 0.88).lerp(Color(1.0, 1.0, 0.92), rng.randf())
		if kind != 3:
			shade *= tint
		var o := Vector3(x - key.x * TILE, y - 0.1, z - key.y * TILE)
		bufs[kind].append_array(PackedFloat32Array([basis.x.x, basis.y.x, basis.z.x, o.x, basis.x.y, basis.y.y,
			basis.z.y, o.y, basis.x.z, basis.y.z, basis.z.z, o.z, shade.r, shade.g, shade.b, 1.0]))
	return bufs
