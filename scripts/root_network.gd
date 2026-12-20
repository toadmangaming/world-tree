class_name RootNetwork
extends Node3D
## The tree's roots as a graph. Point 0 is the base of the trunk; every other point
## has a parent with a lower index, so thickness can be summed in one backward pass.

const SEGMENT := 1.0
const DEPTH := 0.35
const SIDES := 6

var points := PackedVector3Array()
var parents := PackedInt32Array()
var cell_lengths: Dictionary = {}  ## Soil cell index -> meters of root in that cell.
var version := 0  ## Goes up whenever the network (and so cell_lengths) changes.
var total_length := 0.0

var _soil: Soil
var _height_at: Callable
var _mesh_instance := MeshInstance3D.new()
var _rng := RandomNumberGenerator.new()


func setup(soil: Soil, height_at: Callable) -> void:
	_soil = soil
	_height_at = height_at
	_rng.seed = 99
	points.append(Vector3(0, _depth_at(0, 0), 0))
	parents.append(-1)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.95, 0.88, 0.72)
	mat.no_depth_test = true
	mat.render_priority = 2
	_mesh_instance.material_override = mat
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)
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


## Grows a root from `from_index` toward `target`, up to `max_length` meters. Returns meters added.
func add_stroke(from_index: int, target: Vector3, max_length: float) -> float:
	var start := points[from_index]
	var flat := Vector2(target.x - start.x, target.z - start.z)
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
		var xz := Vector2(start.x, start.z) + dir * along + side * wiggle
		var p := Vector3(xz.x, _depth_at(xz.x, xz.y), xz.y)
		points.append(p)
		parents.append(parent)
		var seg_len := prev.distance_to(p)
		var cell := _soil.index_at((prev + p) * 0.5)
		if cell >= 0:
			cell_lengths[cell] = cell_lengths.get(cell, 0.0) + seg_len
		total_length += seg_len
		parent = points.size() - 1
		prev = p
	_rebuild_mesh()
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
	var new_parents := PackedInt32Array()
	for i in points.size():  # Parents always come before children, so one pass keeps order.
		if removed.has(i):
			remap[i] = -1
			continue
		remap[i] = new_points.size()
		new_points.append(points[i])
		new_parents.append(-1 if parents[i] < 0 else remap[parents[i]])
	load_points(new_points, new_parents)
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
	var new_parents := PackedInt32Array()
	for i in n:
		if removed[i] == 1:
			remap[i] = -1
			lost += points[parents[i]].distance_to(points[i])
			continue
		remap[i] = new_points.size()
		new_points.append(points[i])
		new_parents.append(-1 if parents[i] < 0 else remap[parents[i]])
	load_points(new_points, new_parents)
	return lost


## Replaces the whole network, for loading a save.
func load_points(new_points: PackedVector3Array, new_parents: PackedInt32Array) -> void:
	points = new_points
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
	_rebuild_mesh()


func _depth_at(x: float, z: float) -> float:
	return _height_at.call(x, z) - DEPTH


func _rebuild_mesh() -> void:
	version += 1
	var n := points.size()
	var load := PackedFloat32Array()
	load.resize(n)
	for i in range(n - 1, 0, -1):
		load[i] += 1.0
		load[parents[i]] += load[i]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, n):
		var a := points[parents[i]]
		var b := points[i]
		var ra := 0.03 + 0.022 * sqrt(load[parents[i]])
		var rb := 0.03 + 0.022 * sqrt(load[i])
		_tube(st, a, b, ra, rb)
	if n > 1:
		_mesh_instance.mesh = st.commit()


func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP).normalized()
	if u.length_squared() < 0.5:
		u = Vector3.RIGHT
	var v := axis.cross(u).normalized()
	for i in SIDES:
		var a0 := TAU * i / SIDES
		var a1 := TAU * (i + 1) / SIDES
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		st.add_vertex(a + d0 * ra)
		st.add_vertex(b + d0 * rb)
		st.add_vertex(a + d1 * ra)
		st.add_vertex(a + d1 * ra)
		st.add_vertex(b + d0 * rb)
		st.add_vertex(b + d1 * rb)
