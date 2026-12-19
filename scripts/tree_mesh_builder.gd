class_name TreeMeshBuilder
extends RefCounted
## Builds the tree's mesh for a given height. The same seed always gives the same tree,
## so it grows smoothly instead of changing shape each rebuild.

const SIDES := 7


static func build(height: float, tree_seed: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var bark := SurfaceTool.new()
	bark.begin(Mesh.PRIMITIVE_TRIANGLES)
	var leaves := SurfaceTool.new()
	leaves.begin(Mesh.PRIMITIVE_TRIANGLES)

	var depth := clampi(int(height / 1.1), 0, 4)
	var trunk_len := height * (0.55 if depth > 0 else 0.9)
	var trunk_radius := 0.015 + height * 0.04
	var leaf_size := clampf(height * 0.22, 0.12, 2.6)
	_branch(bark, leaves, rng, Vector3.ZERO, Vector3.UP, trunk_len, trunk_radius, depth, leaf_size, true)
	if depth == 0:
		# Seedling: two leaves on the stem.
		var top := Vector3(0, trunk_len, 0)
		_leaf_blob(leaves, rng, top + Vector3(leaf_size * 0.6, 0, 0), leaf_size * Vector3(0.8, 0.25, 0.5))
		_leaf_blob(leaves, rng, top + Vector3(-leaf_size * 0.6, 0, 0), leaf_size * Vector3(0.8, 0.25, 0.5))

	bark.index()
	bark.generate_normals()
	leaves.index()
	leaves.generate_normals()
	var mesh := bark.commit()
	leaves.commit(mesh)
	return mesh


static func _branch(bark: SurfaceTool, leaves: SurfaceTool, rng: RandomNumberGenerator, start: Vector3,
		dir: Vector3, length: float, radius: float, depth: int, leaf_size: float, is_trunk: bool) -> void:
	var segments := 3
	var pos := start
	var r := radius
	for s in segments:
		var bend := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.4), rng.randf_range(-1, 1)) * 0.18
		dir = (dir + bend).normalized()
		var next := pos + dir * (length / segments)
		var r_next := r * 0.82
		_tube(bark, pos, next, r, r_next)
		pos = next
		r = r_next

	if depth == 0:
		_leaf_blob(leaves, rng, pos, Vector3.ONE * leaf_size * rng.randf_range(0.8, 1.2))
		return

	var children := 3 if is_trunk else 2 + rng.randi() % 2
	var phase := rng.randf() * TAU
	for c in children:
		var angle := phase + TAU * c / children + rng.randf_range(-0.3, 0.3)
		var side := Vector3(cos(angle), 0, sin(angle))
		var spread := rng.randf_range(0.5, 0.85)
		var child_dir := (dir * (1.0 - spread) + side * spread + Vector3.UP * 0.35).normalized()
		_branch(bark, leaves, rng, pos, child_dir, length * rng.randf_range(0.62, 0.78), r * 0.72,
			depth - 1, leaf_size * 0.85, false)
	if depth <= 2:
		_leaf_blob(leaves, rng, pos + dir * leaf_size * 0.3, Vector3.ONE * leaf_size * 0.9)


static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float) -> void:
	var axis := (b - a).normalized()
	var ref := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	st.set_color(Color(0.36, 0.26, 0.18))
	for i in SIDES:
		var a0 := TAU * i / SIDES
		var a1 := TAU * (i + 1) / SIDES
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		var p00 := a + d0 * ra
		var p01 := a + d1 * ra
		var p10 := b + d0 * rb
		var p11 := b + d1 * rb
		st.add_vertex(p00)
		st.add_vertex(p10)
		st.add_vertex(p01)
		st.add_vertex(p01)
		st.add_vertex(p10)
		st.add_vertex(p11)


## A lumpy low-poly blob of foliage.
static func _leaf_blob(st: SurfaceTool, rng: RandomNumberGenerator, center: Vector3, size: Vector3) -> void:
	var lon := 8
	var lat := 5
	var ring := []
	var tint := Color(0.25, 0.48, 0.17).lerp(Color(0.42, 0.58, 0.20), rng.randf())
	for j in lat + 1:
		var row := []
		var t := PI * j / lat
		for i in lon:
			var p := TAU * i / lon
			var jitter := 1.0 if j == 0 or j == lat else rng.randf_range(0.8, 1.15)
			row.append(center + Vector3(sin(t) * cos(p) * size.x, cos(t) * size.y * 0.8, sin(t) * sin(p) * size.z) * jitter)
		ring.append(row)
	for j in lat:
		var shade := lerpf(1.1, 0.75, float(j) / lat)
		st.set_color(tint * shade)
		for i in lon:
			var i2 := (i + 1) % lon
			var p00: Vector3 = ring[j][i]
			var p01: Vector3 = ring[j][i2]
			var p10: Vector3 = ring[j + 1][i]
			var p11: Vector3 = ring[j + 1][i2]
			st.add_vertex(p00)
			st.add_vertex(p01)
			st.add_vertex(p10)
			st.add_vertex(p01)
			st.add_vertex(p11)
			st.add_vertex(p10)
