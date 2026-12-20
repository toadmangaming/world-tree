class_name RootNetwork
extends Node3D
## The tree's roots as a graph. Point 0 is the base of the trunk; every other point
## has a parent with a lower index, so thickness can be summed in one backward pass.

const SEGMENT := 1.0
const DEPTH := 0.35
const SIDES := 6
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
var _material := StandardMaterial3D.new()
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
var _rng := RandomNumberGenerator.new()


func setup(soil: Soil, height_at: Callable) -> void:
	_soil = soil
	_height_at = height_at
	_rng.seed = 99
	points.append(Vector3(0, _depth_at(0, 0), 0))
	leftovers.append(Vector2.ZERO)
	parents.append(-1)
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(0.95, 0.88, 0.72)
	_material.no_depth_test = true
	_material.render_priority = 2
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
	if _all_dirty:
		_rebuild_all()
		return
	for key: Vector2i in _fresh_dirty:
		_build_fresh(key)
	_fresh_dirty.clear()
	if not _dirty.is_empty() and _settle_clock >= SETTLE_EVERY:
		_settle_clock = 0.0
		var key: Vector2i = _dirty.keys()[0]
		_dirty.erase(key)
		_build_tile(key)


## Brings the drawn roots fully up to date now (tests and screenshots).
func flush_mesh() -> void:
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
	if not _tiles.has(key):
		var mi := MeshInstance3D.new()
		mi.material_override = _material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(ox, 0.0, oz)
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


## The pieces' tubes as one mesh (vertices only; the material is unshaded), relative to (ox, oz).
func _tube_mesh(pieces: PackedInt32Array, ox: float, oz: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	verts.resize(pieces.size() * SIDES * 6)
	var w := 0
	var ring_a: Array[Vector3] = []
	var ring_b: Array[Vector3] = []
	ring_a.resize(SIDES + 1)
	ring_b.resize(SIDES + 1)
	for i in pieces:
		var a := relative_point(parents[i], ox, oz)
		var b := relative_point(i, ox, oz)
		var ra := 0.03 + 0.022 * sqrt(_load[parents[i]])
		var rb := 0.03 + 0.022 * sqrt(_load[i])
		var axis := (b - a).normalized()
		var u := axis.cross(Vector3.UP)
		if u.length_squared() < 0.25:
			u = Vector3.RIGHT
		u = u.normalized()
		var v := axis.cross(u).normalized()
		for k in SIDES + 1:
			var d: Vector3 = u * _COS[k] + v * _SIN[k]
			ring_a[k] = a + d * ra
			ring_b[k] = b + d * rb
		for k in SIDES:
			verts[w] = ring_a[k]
			verts[w + 1] = ring_b[k]
			verts[w + 2] = ring_a[k + 1]
			verts[w + 3] = ring_a[k + 1]
			verts[w + 4] = ring_b[k]
			verts[w + 5] = ring_b[k + 1]
			w += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
