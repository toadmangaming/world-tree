class_name RootNetwork
extends Node3D
## The tree's roots as a graph. Point 0 is the base of the trunk; every other point
## has a parent with a lower index, so thickness can be summed in one backward pass.

const SEGMENT := 1.0
const DEPTH := 0.35
const SIDES := 6
const BENDS := 3  ## Each piece of root is drawn as this many short lengths, so it can curve.
const HAIR_LOAD := 4.0  ## Roots this thin (points beyond them) sprout fine hairs.
const THIN_SIDES := 4
const THIN_BENDS := 2
const HAIRS := 2
const HAIR_VERTS := 7
const HAIR_INDICES: Array[int] = [0, 1, 2, 2, 1, 3, 2, 3, 4, 4, 3, 5, 4, 5, 6]
const ROOT_SHADER := preload("res://scripts/root.gdshader")
const TILE := 64.0  ## Meters across the square of ground that shares one root mesh.
const FRESH_MAX := 160  ## New pieces a square collects in its small "fresh" mesh before a full redraw.
const SETTLE_EVERY := 0.25  ## Seconds between full redraws of squares whose roots have thickened.
## A root piece is redrawn once its thickness has grown by this share since it was last drawn
## (new roots far out thicken every root back to the trunk a little).
const REDRAW_GROWTH := 1.08

var points := PackedVector3Array()
## What rounding each point's x and z to a Vector3 lost (up to 3 cm at 1,000 km). Drawing adds it
## back so roots stay smooth far out; the simulation doesn't need it.
var leftovers := PackedVector2Array()
var parents := PackedInt32Array()
var cell_lengths: Dictionary = {}  ## Soil cell index -> meters of root in that cell.
var version := 0  ## Goes up whenever the network (and so cell_lengths) changes.
## The soil cells new roots ran through, in order (a cell can come up more than once). Lets the
## soil and the dangers catch up on growth without going over every cell. `resets` goes up when
## roots are taken away or replaced (loading, dying back, fire), when the log starts again empty.
var grow_log := PackedInt64Array()
var resets := 0
var reloads := 0  ## Goes up when the roots are replaced from outside (a save loads), not when cut.
var _cutting := false
const GROW_LOG_MAX := 200000
var total_length := 0.0

var _soil: Soil
var _height_at: Callable
var _material := ShaderMaterial.new()
var _next := PackedInt32Array()  ## Each point's first child, or -1: the way the root carries on.
var _along := PackedFloat32Array()  ## Meters of root from each point back to the trunk (drawing only).
var _tiles := {}  ## Vector2i tile coords -> MeshInstance3D, with vertices relative to the tile's corner.
## Drawing is lazy and only happens while the roots are shown (root view). A new root goes into its
## square's small "fresh" mesh at once; full redraws of a square (to merge the fresh pieces, or
## because roots there thickened as the network grew) are spread out, one every SETTLE_EVERY.
var _load := PackedFloat32Array()  ## Points beyond each point, plus itself (thickness).
var _drawn_load := PackedFloat32Array()  ## _load when that point's piece was last drawn.
var _tile_pieces := {}  ## Vector2i -> PackedInt32Array of points whose piece (from its parent) is in it.
var _dirty := {}  ## Squares to redraw in full, when their turn comes.
var _fresh := {}  ## Vector2i -> PackedInt32Array of new pieces drawn in the square's fresh mesh.
var _fresh_dirty := {}  ## Squares whose fresh mesh needs rebuilding this frame.
var _fresh_mi := {}  ## Vector2i -> MeshInstance3D for the fresh pieces.
var _settle_clock := 0.0
var _all_dirty := true
var _job := -1  ## Worker task redrawing a square, or -1 (a big square takes too long for one frame).
var _job_key := Vector2i.ZERO
var _job_fresh := 0  ## Fresh pieces the job takes in.
var _job_shot: Snapshot
var _job_pieces := PackedInt32Array()
var _job_arrays: Array = []  ## Written by the worker; read only once its task is complete.
var _rng := RandomNumberGenerator.new()


func setup(soil: Soil, height_at: Callable) -> void:
	_soil = soil
	_height_at = height_at
	_rng.seed = 99
	points.append(Vector3(0, _depth_at(0, 0), 0))
	leftovers.append(Vector2.ZERO)
	parents.append(-1)
	_material.shader = ROOT_SHADER
	# A few starter rootlets so the seed can drink from the first second.
	for angle in [0.4, 2.5, 4.4]:
		add_stroke(0, Vector3(cos(angle), 0, sin(angle)) * 1.6, 1.6)


func nearest_point(pos: Vector3, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist * max_dist
	for i in points.size():
		var p := points[i]
		var d := Vector2(p.x - pos.x, p.z - pos.z).length_squared()
		if d <= best_d:
			best_d = d
			best = i
	return best


## Point `i` measured from the world spot (ox, oz), exact when that spot is nearby.
func relative_point(i: int, ox: float, oz: float) -> Vector3:
	var p := points[i]
	return Vector3(p.x - ox + leftovers[i].x, p.y, p.z - oz + leftovers[i].y)


## Flat step from point `i` to `target` (plus what rounding the target lost).
func flat_to(i: int, target: Vector3, leftover := Vector2.ZERO) -> Vector2:
	var p := points[i]
	return Vector2(target.x - p.x, target.z - p.z) + leftover - leftovers[i]


## Grows a root from `from_index` toward `target`, up to `max_length` meters. Returns meters added.
func add_stroke(from_index: int, target: Vector3, max_length: float, leftover := Vector2.ZERO) -> float:
	var start := points[from_index]
	var start_x := start.x + leftovers[from_index].x  # 64-bit from here on.
	var start_z := start.z + leftovers[from_index].y
	var flat := flat_to(from_index, target, leftover)
	var length := minf(flat.length(), max_length)
	if length < 0.25:
		return 0.0
	var dir := flat.normalized()
	var side := Vector2(-dir.y, dir.x)
	var steps := int(ceil(length / SEGMENT))
	var parent := from_index
	var prev := start
	for s in steps:
		var along := length * (s + 1) / steps
		var wiggle := _rng.randf_range(-0.25, 0.25) if s < steps - 1 else 0.0
		var step := dir * along + side * wiggle
		var px := start_x + step.x
		var pz := start_z + step.y
		var p := Vector3(px, _depth_at(px, pz), pz)
		points.append(p)
		leftovers.append(Vector2(px - p.x, pz - p.z))
		parents.append(parent)
		var seg_len := prev.distance_to(p)
		var cell := _soil.index_at((prev + p) * 0.5)
		if cell >= 0:
			cell_lengths[cell] = cell_lengths.get(cell, 0.0) + seg_len
			grow_log.append(cell)
		total_length += seg_len
		parent = points.size() - 1
		prev = p
	version += 1
	if grow_log.size() > GROW_LOG_MAX:
		_reset_log()
	_grew(from_index, steps)
	return length


## Dying back: trims the tips of every root, one segment at a time, until about `fraction` of the
## total length is gone. Points within `keep_radius` of anything in `keep` (offshoots) survive.
## Returns the meters lost.
func die_back(fraction: float, keep: Array, keep_radius: float = 1.5) -> float:
	var target := total_length * fraction
	var removed := {}
	var lost := 0.0
	while lost < target:
		var has_child := {}
		for i in range(1, points.size()):
			if not removed.has(i):
				has_child[parents[i]] = true
		var tips: Array[int] = []
		for i in range(1, points.size()):
			if removed.has(i) or has_child.has(i):
				continue
			var protected := false
			for k in keep:
				if Vector2(points[i].x - k.x, points[i].z - k.z).length() < keep_radius:
					protected = true
					break
			if not protected:
				tips.append(i)
		if tips.is_empty():
			break
		# Farthest tips first, so the last round stops close to the target.
		tips.sort_custom(func(a: int, b: int) -> bool:
			return Vector2(points[a].x, points[a].z).length() > Vector2(points[b].x, points[b].z).length())
		for i in tips:
			removed[i] = true
			lost += points[parents[i]].distance_to(points[i])
			if lost >= target:
				break
	if removed.is_empty():
		return 0.0
	var remap := PackedInt32Array()
	remap.resize(points.size())
	var new_points := PackedVector3Array()
	var new_leftovers := PackedVector2Array()
	var new_parents := PackedInt32Array()
	for i in points.size():  # Parents always come before children, so one pass keeps order.
		if removed.has(i):
			remap[i] = -1
			continue
		remap[i] = new_points.size()
		new_points.append(points[i])
		new_leftovers.append(leftovers[i])
		new_parents.append(-1 if parents[i] < 0 else remap[parents[i]])
	_cutting = true
	load_points(new_points, new_parents, new_leftovers)
	_cutting = false
	return lost


## Removes every root point within `radius` of `center` (flat distance) and everything growing
## beyond it, sparing the trunk and roots that lead to the trunks in `keep`. Returns meters lost.
func cut_area(center: Vector3, radius: float, keep: Array, keep_radius: float = 1.5) -> float:
	var n := points.size()
	var removed := PackedByteArray()
	removed.resize(n)
	var any := false
	for i in range(1, n):  # Parents come before children, so one pass carries cuts outward.
		var p := points[i]
		var hit := Vector2(p.x - center.x, p.z - center.z).length() < radius
		if hit or removed[parents[i]] == 1:
			removed[i] = 1
			any = true
	if not any:
		return 0.0
	# Never cut the path to an offshoot's trunk.
	for i in range(1, n):
		if removed[i] == 0:
			continue
		for k in keep:
			if Vector2(points[i].x - k.x, points[i].z - k.z).length() < keep_radius:
				var j := i
				while j > 0 and removed[j] == 1:
					removed[j] = 0
					j = parents[j]
				break
	var lost := 0.0
	var remap := PackedInt32Array()
	remap.resize(n)
	var new_points := PackedVector3Array()
	var new_leftovers := PackedVector2Array()
	var new_parents := PackedInt32Array()
	for i in n:
		if removed[i] == 1:
			remap[i] = -1
			lost += points[parents[i]].distance_to(points[i])
			continue
		remap[i] = new_points.size()
		new_points.append(points[i])
		new_leftovers.append(leftovers[i])
		new_parents.append(-1 if parents[i] < 0 else remap[parents[i]])
	_cutting = true
	load_points(new_points, new_parents, new_leftovers)
	_cutting = false
	return lost


## Replaces the whole network, for loading a save. Without leftovers the points count as exact.
func load_points(new_points: PackedVector3Array, new_parents: PackedInt32Array,
		new_leftovers := PackedVector2Array()) -> void:
	_drop_job()
	if not _cutting:
		reloads += 1
	points = new_points
	leftovers = new_leftovers
	leftovers.resize(points.size())
	parents = new_parents
	cell_lengths.clear()
	total_length = 0.0
	for i in range(1, points.size()):
		var a := points[parents[i]]
		var b := points[i]
		var seg_len := a.distance_to(b)
		var cell := _soil.index_at((a + b) * 0.5)
		if cell >= 0:
			cell_lengths[cell] = cell_lengths.get(cell, 0.0) + seg_len
		total_length += seg_len
	version += 1
	_reset_log()
	_along.clear()
	_next.clear()
	_all_dirty = true


func _reset_log() -> void:
	grow_log = PackedInt64Array()
	resets += 1


func _depth_at(x: float, z: float) -> float:
	return _height_at.call(x, z) - DEPTH


## `count` new points were just added in a chain from `from_index`: update thicknesses and mark
## the squares that need redrawing.
func _grew(from_index: int, count: int) -> void:
	if _all_dirty:
		return  # Everything is redrawn anyway.
	var n := points.size()
	_load.resize(n)
	_drawn_load.resize(n)
	for k in count:
		var i := n - count + k
		_load[i] = count - k
		_drawn_load[i] = _load[i]
		var key := _key_of(parents[i])
		if not _tile_pieces.has(key):
			_tile_pieces[key] = PackedInt32Array()
		_tile_pieces[key].append(i)
		if not _fresh.has(key):
			_fresh[key] = PackedInt32Array()
		_fresh[key].append(i)
		_fresh_dirty[key] = true
		if _fresh[key].size() > FRESH_MAX:
			_dirty[key] = true
	var j := from_index
	while j >= 0:
		_load[j] += count
		if j > 0 and _load[j] > _drawn_load[j] * REDRAW_GROWTH * REDRAW_GROWTH:  # Radius goes with sqrt(load).
			_dirty[_key_of(parents[j])] = true
		j = parents[j]


func _key_of(i: int) -> Vector2i:
	return Vector2i(floori(points[i].x / TILE), floori(points[i].z / TILE))


func _process(delta: float) -> void:
	_settle_clock += delta
	if not is_visible_in_tree():
		return
	if _job >= 0 and WorkerThreadPool.is_task_completed(_job):
		_finish_job()
	if _all_dirty:
		_rebuild_all()
		return
	for key: Vector2i in _fresh_dirty:
		_build_fresh(key)
	_fresh_dirty.clear()
	if _job < 0 and not _dirty.is_empty() and _settle_clock >= SETTLE_EVERY:
		_settle_clock = 0.0
		var key: Vector2i = _dirty.keys()[0]
		_dirty.erase(key)
		_start_job(key)


## Redraws a square on a worker thread, from a copy of the roots as they are now.
func _start_job(key: Vector2i) -> void:
	var pieces: PackedInt32Array = _tile_pieces.get(key, PackedInt32Array())
	if pieces.is_empty():
		return
	_job_key = key
	_job_pieces = pieces.duplicate()
	_job_fresh = _fresh[key].size() if _fresh.has(key) else 0
	_job_shot = _snapshot(true)
	_job = WorkerThreadPool.add_task(_run_job.bind(_job_shot, _job_pieces, key.x * TILE, key.y * TILE))


func _run_job(shot: Snapshot, pieces: PackedInt32Array, ox: float, oz: float) -> void:
	_job_arrays = _tube_arrays(shot, pieces, ox, oz)


## Puts the finished square on screen; new pieces grown since it started stay in the fresh mesh.
func _finish_job() -> void:
	if _job < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_job)
	_job = -1
	for i in _job_pieces:
		_drawn_load[i] = _job_shot.load[i]
	_show_tile(_job_key, _mesh_of(_job_arrays))
	if _fresh.has(_job_key):
		var rest: PackedInt32Array = _fresh[_job_key].slice(_job_fresh)
		if rest.is_empty():
			_fresh.erase(_job_key)
		else:
			_fresh[_job_key] = rest
		_fresh_dirty.erase(_job_key)
		_build_fresh(_job_key)
	_job_arrays = []
	_job_shot = null


## Waits for a redraw under way and throws it away (the roots it drew are gone or all redrawn).
func _drop_job() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_job_arrays = []
		_job_shot = null


func _exit_tree() -> void:
	_drop_job()


## Brings the drawn roots fully up to date now (tests and screenshots).
func flush_mesh() -> void:
	_finish_job()
	if _all_dirty:
		_rebuild_all()
		return
	for key: Vector2i in _fresh_dirty:
		_build_fresh(key)
	_fresh_dirty.clear()
	for key: Vector2i in _dirty:
		_build_tile(key)
	_dirty.clear()


func _rebuild_all() -> void:
	_drop_job()
	_all_dirty = false
	_dirty.clear()
	_fresh_dirty.clear()
	for key in _fresh.keys():
		_fresh.erase(key)
		_build_fresh(key)
	var n := points.size()
	_load = PackedFloat32Array()
	_load.resize(n)
	for i in range(n - 1, 0, -1):
		_load[i] += 1.0
		_load[parents[i]] += _load[i]
	_drawn_load = _load.duplicate()
	_tile_pieces.clear()
	for i in range(1, n):
		var key := _key_of(parents[i])
		if not _tile_pieces.has(key):
			_tile_pieces[key] = PackedInt32Array()
		_tile_pieces[key].append(i)
	for key: Vector2i in _tiles.keys():
		if not _tile_pieces.has(key):
			_tiles[key].queue_free()
			_tiles.erase(key)
	for key: Vector2i in _tile_pieces:
		_build_tile(key)


func _build_tile(key: Vector2i) -> void:
	var pieces: PackedInt32Array = _tile_pieces.get(key, PackedInt32Array())
	if pieces.is_empty():
		return
	if _fresh.has(key):  # The full mesh takes in the fresh pieces.
		_fresh.erase(key)
		_fresh_dirty.erase(key)
		_build_fresh(key)
	var ox := key.x * TILE
	var oz := key.y * TILE
	var mesh := _tube_mesh(pieces, ox, oz)
	for i in pieces:
		_drawn_load[i] = _load[i]
	_show_tile(key, mesh)


func _show_tile(key: Vector2i, mesh: ArrayMesh) -> void:
	if not _tiles.has(key):
		var mi := MeshInstance3D.new()
		mi.material_override = _material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(key.x * TILE, 0.0, key.y * TILE)
		add_child(mi)
		_tiles[key] = mi
	_tiles[key].mesh = mesh


## Rebuilds a square's small mesh of new pieces (or drops it once they are in the full mesh).
func _build_fresh(key: Vector2i) -> void:
	var pieces: PackedInt32Array = _fresh.get(key, PackedInt32Array())
	if pieces.is_empty():
		if _fresh_mi.has(key):
			_fresh_mi[key].queue_free()
			_fresh_mi.erase(key)
		return
	var mesh := _tube_mesh(pieces, key.x * TILE, key.y * TILE)
	var ox := key.x * TILE
	var oz := key.y * TILE
	if not _fresh_mi.has(key):
		var mi := MeshInstance3D.new()
		mi.material_override = _material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(ox, 0.0, oz)
		add_child(mi)
		_fresh_mi[key] = mi
	_fresh_mi[key].mesh = mesh


const _COS := [1.0, 0.5, -0.5, -1.0, -0.5, 0.5, 1.0]  ## cos(TAU * k / SIDES), k = 0..6.
const _SIN := [0.0, 0.8660254, 0.8660254, 0.0, -0.8660254, -0.8660254, 0.0]
const _THIN_COS := [0.0, -1.0, 0.0, 1.0, 0.0]  ## Four sides, one facing up.
const _THIN_SIN := [1.0, 0.0, -1.0, 0.0, 1.0]


## The pieces' roots as one mesh, relative to (ox, oz). Each piece is a gently curving tube from
## its parent point, closed with a rounded joint (or a pointed growing tip), and thin ones carry
## hairs. The curve comes from where the piece is, so it never changes when a square is redrawn.
## Thick roots get more sides and bends than the many thin ones.
func _tube_mesh(pieces: PackedInt32Array, ox: float, oz: float) -> ArrayMesh:
	return _mesh_of(_tube_arrays(_snapshot(false), pieces, ox, oz))


static func _mesh_of(arrays: Array) -> ArrayMesh:
	if arrays.is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## What drawing needs to know about the roots. With `copy` it is safe to read on another thread
## while the network carries on growing.
func _snapshot(copy: bool) -> Snapshot:
	while _along.size() < points.size():  # Parents always come first.
		var k := _along.size()
		_along.append(0.0 if parents[k] < 0 else _along[parents[k]] + points[parents[k]].distance_to(points[k]))
		_next.append(-1)
		if parents[k] >= 0 and _next[parents[k]] < 0:
			_next[parents[k]] = k
	var shot := Snapshot.new()
	shot.points = points.duplicate() if copy else points
	shot.leftovers = leftovers.duplicate() if copy else leftovers
	shot.parents = parents.duplicate() if copy else parents
	shot.load = _load.duplicate() if copy else _load
	shot.along = _along.duplicate() if copy else _along
	shot.next = _next.duplicate() if copy else _next
	return shot


static func _tube_arrays(shot: Snapshot, pieces: PackedInt32Array, ox: float, oz: float) -> Array:
	var points := shot.points
	var parents := shot.parents
	var load_of := shot.load
	var along_of := shot.along
	var next := shot.next
	# Size the arrays once: growing them a piece at a time is slow.
	var vert_total := 0
	var index_total := 0
	for i in pieces:
		var thick := load_of[i] > HAIR_LOAD
		var sides := SIDES if thick else THIN_SIDES
		var bends := BENDS if thick else THIN_BENDS
		var hairs := 0 if thick else HAIRS
		vert_total += (bends + 1) * (sides + 1) + 1 + hairs * HAIR_VERTS
		index_total += bends * sides * 6 + sides * 3 + hairs * HAIR_INDICES.size()
	if vert_total == 0:
		return []
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(vert_total)
	normals.resize(vert_total)
	uvs.resize(vert_total)
	colors.resize(vert_total)
	indices.resize(index_total)
	var w := 0  # Next vertex.
	var x := 0  # Next index.
	for i in pieces:
		var p := parents[i]
		var here := load_of[i]
		var thick := here > HAIR_LOAD
		var sides := SIDES if thick else THIN_SIDES
		var bends := BENDS if thick else THIN_BENDS
		var ring_cos: Array = _COS if thick else _THIN_COS
		var ring_sin: Array = _SIN if thick else _THIN_SIN
		var a := shot.relative_point(p, ox, oz)
		var b := shot.relative_point(i, ox, oz)
		var rb := 0.035 + 0.024 * sqrt(here)
		var ra := minf(0.035 + 0.024 * sqrt(load_of[p]), rb * 1.5)  # A side root leaves a thick one without swallowing it.
		var run := b - a
		var length := maxf(run.length(), 0.01)
		var side := run.cross(Vector3.UP).normalized()
		var seed_v := absf(sin(points[i].x * 12.9898 + points[i].z * 78.233) * 43758.5453)
		var r1 := fposmod(seed_v, 1.0)
		var r2 := fposmod(seed_v * 7.31, 1.0)
		var bow := (r1 - 0.5) * 0.24 * length
		var tip := here <= 1.0
		var mature_a := minf(sqrt(load_of[p]) / 8.0, 1.0)
		var mature_b := minf(sqrt(here) / 8.0, 1.0)
		var start := along_of[p]
		# Where a root carries on, the two pieces share a direction at the joint, so it flows.
		var dir_a := run / length
		var dir_b := dir_a
		if next[p] == i and parents[p] >= 0:
			dir_a = (dir_a + (a - shot.relative_point(parents[p], ox, oz)).normalized()).normalized()
		if next[i] >= 0:
			dir_b = (dir_b + (shot.relative_point(next[i], ox, oz) - b).normalized()).normalized()
		var m0 := dir_a * length
		var m1 := dir_b * length
		var first := w
		var centre := a
		var dir := dir_a
		var u := side
		var v := side
		for s in bends + 1:
			var t := float(s) / bends
			var t2 := t * t
			var t3 := t2 * t
			var swing := sin(PI * t)
			centre = a * (2.0 * t3 - 3.0 * t2 + 1.0) + m0 * (t3 - 2.0 * t2 + t) + b * (3.0 * t2 - 2.0 * t3) \
				+ m1 * (t3 - t2) + side * (swing * swing * bow)
			dir = ((a - b) * (6.0 * t2 - 6.0 * t) + m0 * (3.0 * t2 - 4.0 * t + 1.0) + m1 * (3.0 * t2 - 2.0 * t)
				+ side * (PI * sin(TAU * t) * bow)).normalized()
			u = dir.cross(Vector3.UP).normalized()
			v = u.cross(dir)
			var radius := lerpf(ra, rb, t)
			if s > 0 and s < bends:
				radius *= 0.96 + 0.14 * (r1 if s == 1 else r2)  # A little swollen here and there.
			var tone := Color(lerpf(mature_a, mature_b, t), 0.0, 0.0, r1)
			var along := start + length * t
			for k in sides + 1:
				var out: Vector3 = u * ring_cos[k] + v * ring_sin[k]
				verts[w] = centre + out * radius
				normals[w] = out
				uvs[w] = Vector2(float(k) / sides, along)
				colors[w] = tone
				w += 1
		for s in bends:
			var ring := first + s * (sides + 1)
			for k in sides:
				var c := ring + k
				var d := c + sides + 1
				indices[x] = c
				indices[x + 1] = d
				indices[x + 2] = c + 1
				indices[x + 3] = c + 1
				indices[x + 4] = d
				indices[x + 5] = d + 1
				x += 6
		# The end: a short dome over a joint, or a long point where the root is still growing.
		var end_ring := first + bends * (sides + 1)
		verts[w] = centre + dir * (0.3 if tip else rb * 0.9)
		normals[w] = dir
		uvs[w] = Vector2(0.5, along_of[i] + 0.3)
		colors[w] = Color(mature_b, 0.0, 1.0 if tip else 0.0, r1)
		for k in sides:
			indices[x] = end_ring + k
			indices[x + 1] = w
			indices[x + 2] = end_ring + k + 1
			x += 3
		w += 1
		if thick:
			continue
		var ahead := run / length
		var half := ahead * rb * 0.24
		var hair_tone := Color(0.0, 0.75, 0.0, r2)
		for h in HAIRS:
			var t := 0.25 + 0.4 * h + 0.2 * fposmod(seed_v * (3.7 + h), 1.0)
			var swing := sin(PI * t)
			var at := a.lerp(b, t) + side * (swing * swing * bow)
			var sgn := 1.0 if (h + int(r1 * 10.0)) % 2 == 0 else -1.0
			var reach := 0.22 + 0.36 * fposmod(seed_v * (11.3 + h), 1.0)
			var mid := at + (u * sgn + ahead * 0.5).normalized() * reach * 0.5
			var bend := mid + (u * sgn * 0.5 + ahead).normalized() * reach * 0.3
			var end := bend + (ahead - u * sgn * (r2 - 0.4)).normalized() * reach * 0.25
			verts[w] = at - half
			verts[w + 1] = at + half
			verts[w + 2] = mid - half * 0.55
			verts[w + 3] = mid + half * 0.55
			verts[w + 4] = bend - half * 0.3
			verts[w + 5] = bend + half * 0.3
			verts[w + 6] = end
			var uv := Vector2(0.25, start + length * t)
			for k in HAIR_VERTS:
				normals[w + k] = v
				uvs[w + k] = uv
				colors[w + k] = hair_tone
			for tri: int in HAIR_INDICES:
				indices[x] = w + tri
				x += 1
			w += HAIR_VERTS
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays


class Snapshot:
	var points: PackedVector3Array
	var leftovers: PackedVector2Array
	var parents: PackedInt32Array
	var load: PackedFloat32Array
	var along: PackedFloat32Array
	var next: PackedInt32Array

	func relative_point(i: int, ox: float, oz: float) -> Vector3:
		var p := points[i]
		return Vector3(p.x - ox + leftovers[i].x, p.y, p.z - oz + leftovers[i].y)
