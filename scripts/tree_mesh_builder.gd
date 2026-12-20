class_name TreeMeshBuilder
extends RefCounted
## Builds the tree's mesh for a given height: a flat-shaded, low-poly tree with a flared root base,
## a tapering trunk and branches, and leaves in faceted clumps. The same seed always gives the same
## tree, so it grows smoothly instead of changing shape each rebuild.
## Surface 0 is bark, surface 1 is leaves. Vertex colours only carry light and shade (near white);
## the materials in TreeVisual give the hue, so evolutions can recolour the tree and keep its shading.

const SIDES := 6


static func build(height: float, tree_seed: int) -> ArrayMesh:
	return mesh_from_arrays(build_arrays(height, tree_seed))


## The tree's surfaces (bark, then leaves if any) as mesh arrays. Touches no scene or GPU state, so
## it can run on a worker thread.
static func build_arrays(height: float, tree_seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = tree_seed
	var bark := MeshKit.new()
	bark.jitter = 0.06
	var leaves := MeshKit.new()
	leaves.jitter = 0.05

	var depth := clampi(int(height / 1.1), 0, 4)
	var trunk_len := height * (0.55 if depth > 0 else 0.9)
	var trunk_radius := 0.015 + height * 0.048
	var leaf_size := clampf(height * 0.22, 0.12, 2.6)
	if height > 0.6:
		_root_flare(bark, rng, trunk_radius)
	_branch(bark, leaves, rng, Vector3.ZERO, Vector3.UP, trunk_len, trunk_radius, depth, leaf_size, true)
	if depth == 0:
		# Seedling: two leaves on the stem.
		var top := Vector3(0, trunk_len, 0)
		for side: float in [-1.0, 1.0]:
			leaves.ico(top + Vector3(leaf_size * 0.6 * side, 0, 0), leaf_size * Vector3(0.8, 0.18, 0.45),
				Color(0.95, 1.0, 0.85), rng, 0.08, 0, 0.35, 0.1)

	var surfaces := []
	for kit: MeshKit in [bark, leaves]:
		var arrays := kit.arrays()
		if not arrays.is_empty():
			surfaces.append(arrays)
	return surfaces


static func mesh_from_arrays(surfaces: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for arrays: Array in surfaces:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Buttress roots spreading out from the foot of the trunk and dipping into the soil.
static func _root_flare(bark: MeshKit, rng: RandomNumberGenerator, r: float) -> void:
	var count := 5
	var phase := rng.randf() * TAU
	for i in count:
		var a := phase + TAU * i / count + rng.randf_range(-0.25, 0.25)
		var dir := Vector3(cos(a), 0, sin(a))
		var reach := r * rng.randf_range(2.6, 3.6)
		var top := dir * r * 0.5 + Vector3(0, r * rng.randf_range(1.6, 2.4), 0)
		var knee := dir * reach * 0.55 + Vector3(0, r * 0.35, 0)
		var tip := dir * reach + Vector3(0, -r * 0.4, 0)
		bark.tube(top, knee, r * 0.55, r * 0.32, Color(0.92, 0.92, 0.92), 4)
		bark.tube(knee, tip, r * 0.32, r * 0.08, Color(0.85, 0.85, 0.85), 4)


static func _branch(bark: MeshKit, leaves: MeshKit, rng: RandomNumberGenerator, start: Vector3,
		dir: Vector3, length: float, radius: float, depth: int, leaf_size: float, is_trunk: bool) -> void:
	var segments := 3
	var pos := start
	var r := radius
	for s in segments:
		var bend := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.2, 0.4), rng.randf_range(-1, 1)) * 0.18
		dir = (dir + bend).normalized()
		var next := pos + dir * (length / segments)
		var r_next := r * 0.82
		# Bark is darker low down and in the inner wood, paler toward the twigs.
		var shade := lerpf(0.82, 1.0, clampf(float(4 - depth) / 4.0 + s * 0.05, 0.0, 1.0))
		# Overlap each segment a little into the last so the joints don't show gaps.
		bark.tube(pos - dir * r * 0.3, next, r, r_next, Color(shade, shade, shade), SIDES if is_trunk else 5,
			s == segments - 1)
		pos = next
		r = r_next

	if depth == 0:
		_leaf_clump(leaves, rng, pos, leaf_size * rng.randf_range(0.8, 1.2))
		return

	var children := 3 if is_trunk else 2 + rng.randi() % 2
	var phase := rng.randf() * TAU
	for c in children:
		var angle := phase + TAU * c / children + rng.randf_range(-0.3, 0.3)
		var side := Vector3(cos(angle), 0, sin(angle))
		var spread := rng.randf_range(0.45, 0.8)
		var child_dir := (dir * (1.0 - spread) + side * spread + Vector3.UP * 0.5).normalized()
		_branch(bark, leaves, rng, pos, child_dir, length * rng.randf_range(0.62, 0.78), r * 0.72,
			depth - 1, leaf_size * 0.85, false)
	if depth <= 2:
		_leaf_clump(leaves, rng, pos + dir * leaf_size * 0.3, leaf_size * 0.9, true)


## A clump of foliage: one big faceted ball with a smaller one tucked in beside it, each a
## slightly different green so the crown reads as many leafy masses.
static func _leaf_clump(leaves: MeshKit, rng: RandomNumberGenerator, center: Vector3, size: float,
		inner: bool = false) -> void:
	var tint := Color(0.86, 1.0, 0.8).lerp(Color(1.0, 0.96, 0.7), rng.randf())
	var detail := 1 if size > 0.5 and not inner else 0  # Inner clumps are mostly hidden: keep them cheap.
	leaves.ico(center, Vector3(1.0, 0.8, 1.0) * size, tint, rng, 0.14, detail, 0.3, 0.12)
	var a := rng.randf() * TAU
	var off := Vector3(cos(a), rng.randf_range(-0.3, 0.2), sin(a)) * size * 0.75
	var t2 := tint.darkened(rng.randf_range(0.0, 0.12))
	leaves.ico(center + off, Vector3(0.65, 0.52, 0.65) * size, t2, rng, 0.18, 0, 0.3, 0.12)
