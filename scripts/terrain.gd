class_name Terrain
extends Node3D
## The ground, streamed in square chunks around the camera. Chunks near the camera are small and
## detailed; each step out doubles their size and halves their detail (a quadtree), so the cost stays
## about the same whether the camera hugs the tree or flies 100 km away. Heights come from
## WorldHeight. Chunk meshes are built on worker threads; the main thread only uploads them, within a
## small time budget each frame. A chunk is swapped out only once everything replacing it is ready,
## so the ground never shows holes.

const ROOT_VIEW_SHADER := preload("res://scripts/root_view.gdshader")
const WATER_SHADER := preload("res://scripts/water.gdshader")

const BASE_SIZE := 64.0  ## Meters across the smallest chunk.
const QUADS := 32  ## Quads along each chunk side (2 m apart in the smallest chunks).
## River colours by state (flowing water, ice, dried-out bed) live in fogged.gdshaderinc.
const BANK_FAR := 40.0  ## Bank distance (m) stored where no river is near.
const CLIMATE_EVERY := 4  ## Vertices between climate lookups when building a chunk.
const LEVELS := 12  ## Chunk sizes from 64 m up to 131 km.
const SPLIT := 1.6  ## Split a chunk while the camera is closer than 0.8 chunk widths to it.
const UPLOAD_BUDGET_MS := 3.0
const EXACT_RANGE := 16384.0  ## Within this many meters of the start, heights are smooth to 2 mm.
const MAX_JOBS := 6  ## Chunk builds running on worker threads at once.

var world_size := 400.0
var water_level := -0.6
var _soil_origin := Vector2(-512, -512)  ## World corner of the root view\'s soil window.
var heights := WorldHeight.new()
var view_range := 6000.0  ## Meters of ground kept around the camera.

var _surface_material: ShaderMaterial
var _root_material := ShaderMaterial.new()
var _root_view := false
var _water: MeshInstance3D
var _road := MeshInstance3D.new()

## key (Vector3i: x index, z index, level) -> MeshInstance3D, for every chunk in the scene.
var _chunks := {}
var _wanted := {}  ## Keys of the chunks the camera wants right now.
var _jobs := {}  ## key -> WorkerThreadPool task id.
var _results := {}  ## key -> mesh arrays, built and waiting to upload.
var _mutex := Mutex.new()
var _last_focus := Vector3(INF, INF, INF)
var _cell_x := INF  ## The grid cell height_at() used last, and the heights of its corners.
var _cell_z := INF
var _cell_heights := Vector4.ZERO
var stats := {"chunks": 0, "uploads": 0, "built": 0}


func setup(p_world_size: float, world_seed: int, soil_texture: Texture2D) -> void:
	world_size = p_world_size
	heights.setup(world_seed)
	water_level = heights.water_level
	_surface_material = FogShading.make(Color.WHITE, 0.95, false, FogShading.GROUND_SHADER)
	_root_material.shader = ROOT_VIEW_SHADER
	_root_material.set_shader_parameter("fog_map", FogShading.fog_texture)
	_root_material.set_shader_parameter("soil_map", soil_texture)
	FogShading.register(_root_material)
	_add_water()
	_add_road()
	update_view(Vector3(0, 10, 0))
	finish_now()


## Ground height for everything standing on it, the camera and the mouse (main thread only). Far out
## the height noise only tells spots a few cm apart from each other, so its height comes in small
## jumps and the camera would shake up and down. There this blends between the corners of the 2 m grid the ground is drawn on instead.
func height_at(x: float, z: float) -> float:
	if maxf(absf(x), absf(z)) < EXACT_RANGE:
		return heights.height_at(x, z)
	var step := BASE_SIZE / QUADS
	var gx := floorf(x / step)
	var gz := floorf(z / step)
	if gx != _cell_x or gz != _cell_z:  # Neighbouring lookups mostly land in the same cell.
		_cell_x = gx
		_cell_z = gz
		_cell_heights = Vector4(heights.height_at(gx * step, gz * step), heights.height_at((gx + 1.0) * step, gz * step),
			heights.height_at(gx * step, (gz + 1.0) * step), heights.height_at((gx + 1.0) * step, (gz + 1.0) * step))
	var fx := x / step - gx
	var fz := z / step - gz
	return lerpf(lerpf(_cell_heights.x, _cell_heights.y, fx), lerpf(_cell_heights.z, _cell_heights.w, fx), fz)


## Where the root view's soil map sits (it has its own window, always at full detail).
func set_soil_window(origin: Vector2, size: float) -> void:
	_soil_origin = origin
	_root_material.set_shader_parameter("soil_origin", FloatingOrigin.to_render_2d(origin))
	_root_material.set_shader_parameter("soil_size", size)


## Re-sends the soil window after the floating origin moved.
func origin_moved() -> void:
	_root_material.set_shader_parameter("soil_origin", FloatingOrigin.to_render_2d(_soil_origin))


func set_root_view(enabled: bool) -> void:
	_root_view = enabled
	for key in _chunks:
		_chunks[key].material_override = _root_material if enabled else _surface_material
	_water.visible = not enabled
	_road.visible = not enabled


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		update_view(FloatingOrigin.to_world(cam.global_position))
	_upload(UPLOAD_BUDGET_MS)


## Works out which chunks the camera at `focus` wants and starts building any that are missing.
func update_view(focus: Vector3) -> void:
	if focus.distance_to(_last_focus) > BASE_SIZE * 0.25:
		_last_focus = focus
		view_range = maxf(6000.0, (focus.y - water_level) * 40.0)
		_wanted.clear()
		var top := BASE_SIZE * pow(2.0, LEVELS - 1)
		var reach := int(ceil(view_range / top))
		var cx := int(floor(focus.x / top))
		var cz := int(floor(focus.z / top))
		for ix in range(cx - reach, cx + reach + 1):
			for iz in range(cz - reach, cz + reach + 1):
				_select(Vector3i(ix, iz, LEVELS - 1), focus)
		_retire()
		water_follow(focus)
	_start_jobs()


func _select(key: Vector3i, focus: Vector3) -> void:
	var size := chunk_size(key.z)
	var center := Vector3((key.x + 0.5) * size, 0.0, (key.y + 0.5) * size)
	var flat := Vector2(focus.x - center.x, focus.z - center.z)
	# Distance from the camera to the nearest part of the chunk, counting the camera's height.
	var dx := maxf(absf(flat.x) - size * 0.5, 0.0)
	var dz := maxf(absf(flat.y) - size * 0.5, 0.0)
	var gap := Vector3(dx, maxf(focus.y - water_level, 0.0) * 0.7, dz).length()
	if gap > view_range:
		return
	if key.z > 0 and gap < size * SPLIT * 0.5:
		for sx in 2:
			for sz in 2:
				_select(Vector3i(key.x * 2 + sx, key.y * 2 + sz, key.z - 1), focus)
		return
	_wanted[key] = true


static func chunk_size(level: int) -> float:
	return BASE_SIZE * pow(2.0, level)


## Drops chunks the camera no longer wants, once whatever covers their ground is ready.
func _retire() -> void:
	for key in _chunks.keys():
		if _wanted.has(key):
			continue
		if _covered(key):
			_chunks[key].queue_free()
			_chunks.erase(key)


## True when every wanted chunk over this chunk's ground has been built.
func _covered(key: Vector3i) -> bool:
	# A wanted ancestor (the camera moved away and chunks merged)?
	var k := key
	while k.z < LEVELS - 1:
		k = Vector3i(k.x >> 1, k.y >> 1, k.z + 1)
		if _wanted.has(k):
			return _chunks.has(k)
	# Otherwise wanted descendants (the camera came closer and the chunk split).
	for w in _wanted:
		if w.z < key.z and (w.x >> (key.z - w.z)) == key.x and (w.y >> (key.z - w.z)) == key.y:
			if not _chunks.has(w):
				return false
	return true


func _exit_tree() -> void:
	for key: Vector3i in _jobs:
		WorkerThreadPool.wait_for_task_completion(_jobs[key])
	_jobs.clear()


func _start_jobs() -> void:
	if _jobs.size() >= MAX_JOBS:
		return
	# Nearest and smallest first.
	var todo: Array = []
	for key in _wanted:
		if not _chunks.has(key) and not _jobs.has(key) and not _results.has(key):
			todo.append(key)
	if todo.is_empty():
		return
	var focus := _last_focus
	todo.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
		return _chunk_gap(a, focus) < _chunk_gap(b, focus))
	for key in todo:
		if _jobs.size() >= MAX_JOBS:
			break
		_jobs[key] = WorkerThreadPool.add_task(_build_job.bind(key))


func _chunk_gap(key: Vector3i, focus: Vector3) -> float:
	var size := chunk_size(key.z)
	return Vector2((key.x + 0.5) * size - focus.x, (key.y + 0.5) * size - focus.z).length() - size * 0.5


func _build_job(key: Vector3i) -> void:
	var arrays := build_arrays(key)
	_mutex.lock()
	_results[key] = arrays
	_mutex.unlock()


## Uploads finished chunks until `budget_ms` is spent.
func _upload(budget_ms: float) -> void:
	var start := Time.get_ticks_usec()
	for key in _jobs.keys():
		if WorkerThreadPool.is_task_completed(_jobs[key]):
			WorkerThreadPool.wait_for_task_completion(_jobs[key])
			_jobs.erase(key)
	var done: Array = []
	_mutex.lock()
	done = _results.keys()
	_mutex.unlock()
	var added := false
	for key in done:
		if (Time.get_ticks_usec() - start) * 0.001 > budget_ms:
			break
		_mutex.lock()
		var arrays: Array = _results[key]
		_results.erase(key)
		_mutex.unlock()
		if not _wanted.has(key) or _chunks.has(key):
			continue
		_add_chunk(key, arrays)
		added = true
	if added:
		_retire()
	stats["chunks"] = _chunks.size()


## Builds everything the camera wants right now, waiting for the threads. For startup and tests.
func finish_now() -> void:
	for i in 200:
		_start_jobs()
		for key in _jobs.keys():
			WorkerThreadPool.wait_for_task_completion(_jobs[key])
			_jobs.erase(key)
		_upload(1.0e9)
		var missing := false
		for key in _wanted:
			if not _chunks.has(key):
				missing = true
				break
		if not missing:
			break


func is_settled() -> bool:
	for key in _wanted:
		if not _chunks.has(key):
			return false
	return true


func _add_chunk(key: Vector3i, arrays: Array) -> void:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _root_material if _root_view else _surface_material
	mi.position = Vector3(key.x * chunk_size(key.z), 0.0, key.y * chunk_size(key.z))
	if key.z > 3:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_chunks[key] = mi
	stats["uploads"] += 1


## The mesh arrays for one chunk, with vertices relative to its corner. Runs on worker threads.
func build_arrays(key: Vector3i) -> Array:
	var size := chunk_size(key.z)
	var step := size / QUADS
	var ox := key.x * size
	var oz := key.y * size
	var n := QUADS + 1
	var g := n + 2  # One extra ring of heights for the normals.
	var hs := PackedFloat32Array()
	hs.resize(g * g)
	# Rivers: gather the pieces near this chunk once, then carve every sample from that short list.
	var pieces := heights.rivers.pieces_in(Rect2(ox - step, oz - step, size + 2.0 * step, size + 2.0 * step))
	var near := PackedFloat32Array()
	if not pieces.is_empty():
		near = heights.rivers.rasterize(pieces, ox - step, oz - step, step, g, step)
	var surface := PackedVector3Array()  # (metres from the edge, state, half width; 0 = no river)
	surface.resize(g * g)
	for zi in g:
		for xi in g:
			var k := zi * g + xi
			var hv := heights.land_height(ox + (xi - 1) * step, oz + (zi - 1) * step)
			if not near.is_empty():
				var r := heights.rivers.bank(near, k, hv)
				hv = r.x
				surface[k] = Vector3(r.y, r.z, r.w)
			hs[k] = hv
	var skirt := 1.5 + size * 0.02
	var count := n * n + 4 * n
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var banks := PackedVector2Array()  # (metres from the river's edge, state) for the ground shader.
	banks.resize(count)
	verts.resize(count)
	normals.resize(count)
	colors.resize(count)
	# Climate changes slowly: look it up on a coarse grid (at sea level) and blend between, then
	# cool each vertex for its own height. A full lookup per vertex doubled build times.
	var cn := QUADS / CLIMATE_EVERY + 1
	var climate := PackedVector2Array()
	climate.resize(cn * cn)
	for cz in cn:
		for cx in cn:
			climate[cz * cn + cx] = heights.climate_at(ox + cx * CLIMATE_EVERY * step, oz + cz * CLIMATE_EVERY * step, 0.0)
	for zi in n:
		@warning_ignore("integer_division")
		var cz0 := mini(zi / CLIMATE_EVERY, cn - 2)
		var fz := (zi - cz0 * CLIMATE_EVERY) / float(CLIMATE_EVERY)
		for xi in n:
			var gi := (zi + 1) * g + xi + 1
			var h := hs[gi]
			var normal := Vector3(hs[gi - 1] - hs[gi + 1], 2.0 * step, hs[gi - g] - hs[gi + g]).normalized()
			var i := zi * n + xi
			verts[i] = Vector3(xi * step, h, zi * step)
			normals[i] = normal
			@warning_ignore("integer_division")
			var cx0 := mini(xi / CLIMATE_EVERY, cn - 2)
			var fx := (xi - cx0 * CLIMATE_EVERY) / float(CLIMATE_EVERY)
			var c0 := climate[cz0 * cn + cx0].lerp(climate[cz0 * cn + cx0 + 1], fx)
			var c1 := climate[(cz0 + 1) * cn + cx0].lerp(climate[(cz0 + 1) * cn + cx0 + 1], fx)
			var cl := c0.lerp(c1, fz)
			cl.x -= WorldHeight.LAPSE * maxf(h, 0.0)
			var col := heights.color_at(ox + xi * step, oz + zi * step, h, normal.y, cl)
			colors[i] = col
			var river := surface[gi]
			# Coarse chunks keep a river at least a little wider than their vertex spacing, so a
			# thin river can't slip between two vertices and vanish.
			banks[i] = Vector2(river.x - maxf(0.0, step * 0.6 - river.z), river.y) if river.z > 0.0 else Vector2(BANK_FAR, 0.0)
	# Skirts: a strip hanging down from each edge hides cracks between chunks of different detail.
	var edges := _edge_indices(n)
	var indices := PackedInt32Array()
	indices.resize(QUADS * QUADS * 6 + 4 * QUADS * 12)
	var k := 0
	for zi in QUADS:
		for xi in QUADS:
			var a := zi * n + xi
			var b := a + 1
			var c := a + n
			var d := c + 1
			indices[k] = a
			indices[k + 1] = b
			indices[k + 2] = c
			indices[k + 3] = b
			indices[k + 4] = d
			indices[k + 5] = c
			k += 6
	for e in 4:
		var edge: Array = edges[e]
		var base := n * n + e * n
		for j in n:
			var src: int = edge[j]
			verts[base + j] = verts[src] - Vector3(0, skirt, 0)
			normals[base + j] = normals[src]
			colors[base + j] = colors[src]
			banks[base + j] = banks[src]
		for j in QUADS:
			var a: int = edge[j]
			var b: int = edge[j + 1]
			# Both windings, so the skirt shows from either side.
			for t in [a, base + j, b, b, base + j, base + j + 1, a, b, base + j, b, base + j + 1, base + j]:
				indices[k] = t
				k += 1
	indices.resize(k)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = banks
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


## Vertex indices along the four edges, each running so its skirt faces outward.
static func _edge_indices(n: int) -> Array:
	var north: Array = []
	var south: Array = []
	var west: Array = []
	var east: Array = []
	for j in n:
		north.append(j)  # z = 0
		south.append((n - 1) * n + (n - 1 - j))  # z = max
		west.append((n - 1 - j) * n)  # x = 0
		east.append(j * n + n - 1)  # x = max
	return [north, east, south, west]


## The water is one big plane that follows the camera, snapped so its waves don't slide.
func water_follow(focus: Vector3) -> void:
	if _water == null:
		return
	var span := maxf(view_range * 2.2, 2000.0)
	(_water.mesh as PlaneMesh).size = Vector2(span, span)
	var snap := 64.0
	_water.position = Vector3(floor(focus.x / snap) * snap, water_level, floor(focus.z / snap) * snap)


func _add_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(world_size, world_size)
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.set_shader_parameter("fog_map", FogShading.fog_texture)
	FogShading.register(mat)
	_water = MeshInstance3D.new()
	_water.mesh = plane
	_water.material_override = mat
	_water.position.y = water_level
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)


## A dirt strip that follows the ground along WorldLayout.ROAD.
func _add_road() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := WorldLayout.road_length()
	var spacing := 1.5
	var steps := int(length / spacing)
	var half_w := WorldLayout.ROAD_WIDTH * 0.5
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for i in steps + 1:
		var s := minf(i * spacing, length)
		var p := WorldLayout.road_point(s)
		var ahead := WorldLayout.road_point(minf(s + 1.0, length))
		var behind := WorldLayout.road_point(maxf(s - 1.0, 0.0))
		var dir := Vector2(ahead.x - behind.x, ahead.z - behind.z).normalized()
		var side := Vector3(-dir.y, 0, dir.x) * half_w
		var l := p + side
		var r := p - side
		l.y = height_at(l.x, l.z) + Caravans.lift(Vector2(p.x, p.z))
		r.y = height_at(r.x, r.z) + Caravans.lift(Vector2(p.x, p.z))
		if i > 0:
			for v in [prev_l, prev_r, l, prev_r, r, l, l, prev_r, prev_l, l, r, prev_r]:
				st.set_color(RoadStreamer.THORNWICK_COLOR)
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
		prev_l = l
		prev_r = r
	# The color goes in the vertices, not the tint: the Compatibility renderer skips the tint's
	# sRGB step, and then this road wouldn't match the generated road it joins.
	var mat := FogShading.make(Color.WHITE, 1.0, true)
	mat.set_shader_parameter("depth_pull", 0.004)
	_road.mesh = st.commit()
	_road.material_override = mat
	_road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_road)
