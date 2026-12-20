class_name Ribbon
extends RefCounted
## A strip that lies on the ground along a line: town streets and country roads.
##
## Corners are mitred, so a bend has no wedge-shaped gaps or overlaps, and each end can get a round
## cap, so a street meeting another at an angle doesn't poke a square corner out past its edge.
## Normals follow the strip's own slope, so it is shaded smoothly like the ground it lies on rather
## than in flat steps.

const CAP_SIDES := 8
const MITER_MAX := 2.0  ## Sharp bends don't stretch the corner farther than this many half widths.


## Adds the strip for `line` (world or local x, z points), `hw` meters either side, cut into pieces
## at most `step` long. `height` takes a Vector2 and returns the ground height there (the strip is
## drawn `lift` above it). Points are moved by -`origin` when added to `kit`. `skip` (optional)
## takes the two ends of a piece and returns true to leave it out (where a bridge deck covers it).
## `caps` rounds the start and end. `before` and `after`, if given, are the points the line comes
## from and goes on to (where it is cut into pieces drawn separately), so its ends are mitred to
## meet the next piece exactly.
static func add(kit: MeshKit, line: PackedVector2Array, hw: float, step: float, height: Callable, lift: float,
		col: Color, origin := Vector2.ZERO, skip := Callable(), caps := Vector2i(1, 1),
		before := Vector2(NAN, NAN), after := Vector2(NAN, NAN)) -> void:
	var n := line.size()
	if n < 2:
		return
	# Cross-sections: centre, side offset (centre to the left edge).
	var cs := PackedVector2Array()
	var sides := PackedVector2Array()
	for i in n - 1:
		var a := line[i]
		var b := line[i + 1]
		var length := a.distance_to(b)
		if length < 0.01:
			continue
		var dir := (b - a) / length
		var side := Vector2(-dir.y, dir.x) * hw
		var pieces := maxi(int(ceil(length / step)), 1)
		for j in pieces:
			if j == 0:
				cs.append(a)
				if i > 0:
					sides.append(_miter(line[i - 1], a, dir, hw))
				elif not is_nan(before.x):
					sides.append(_miter(before, a, dir, hw))
				else:
					sides.append(side)
			else:
				cs.append(a.lerp(b, float(j) / pieces))
				sides.append(side)
	if cs.is_empty():
		return
	var last_dir := (line[n - 1] - line[n - 2]).normalized()
	cs.append(line[n - 1])
	if not is_nan(after.x) and after.distance_to(line[n - 1]) > 0.01:
		sides.append(_miter(line[n - 2], line[n - 1], (after - line[n - 1]).normalized(), hw))
	else:
		sides.append(Vector2(-last_dir.y, last_dir.x) * hw)
	# Heights at each edge, then normals from the strip's own shape.
	var m := cs.size()
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	left.resize(m)
	right.resize(m)
	for k in m:
		var l := cs[k] + sides[k]
		var r := cs[k] - sides[k]
		left[k] = Vector3(l.x - origin.x, float(height.call(l)) + lift, l.y - origin.y)
		right[k] = Vector3(r.x - origin.x, float(height.call(r)) + lift, r.y - origin.y)
	var normals := PackedVector3Array()
	normals.resize(m)
	for k in m:
		var prev := maxi(k - 1, 0)
		var next := mini(k + 1, m - 1)
		var along := (left[next] + right[next]) - (left[prev] + right[prev])
		var across := right[k] - left[k]
		var nrm := across.cross(along)
		if nrm.y < 0.0:
			nrm = -nrm
		normals[k] = nrm.normalized() if nrm.length_squared() > 1e-9 else Vector3.UP
	for k in m - 1:
		if skip.is_valid() and skip.call(cs[k], cs[k + 1]):
			continue
		kit.tri_up_n(left[k], right[k], right[k + 1], normals[k], normals[k], normals[k + 1], col)
		kit.tri_up_n(left[k], right[k + 1], left[k + 1], normals[k], normals[k + 1], normals[k + 1], col)
	if caps.x != 0:
		_cap(kit, cs[0], -(cs[1] - cs[0]).normalized(), hw, height, lift, col, origin, normals[0])
	if caps.y != 0:
		_cap(kit, cs[m - 1], (cs[m - 1] - cs[m - 2]).normalized(), hw, height, lift, col, origin, normals[m - 1])


## The side offset at `at`, where the line comes in from `from` and leaves in direction `dir`:
## halfway between the two directions, lengthened so the edges stay `hw` from the centre line.
static func _miter(from: Vector2, at: Vector2, dir: Vector2, hw: float) -> Vector2:
	var dir_in := (at - from).normalized()
	var mid := (dir_in + dir)
	if mid.length_squared() < 1e-6:
		return Vector2(-dir.y, dir.x) * hw
	mid = mid.normalized()
	var cos_half := maxf(mid.dot(dir), 1.0 / MITER_MAX)
	return Vector2(-mid.y, mid.x) * hw / cos_half


## A half disc at the end `c` of a strip running in direction `out` there.
static func _cap(kit: MeshKit, c: Vector2, out: Vector2, hw: float, height: Callable, lift: float, col: Color,
		origin: Vector2, nrm: Vector3) -> void:
	var side := Vector2(-out.y, out.x)
	var centre := Vector3(c.x - origin.x, float(height.call(c)) + lift, c.y - origin.y)
	var prev := Vector3.ZERO
	for k in CAP_SIDES + 1:
		var a := PI * k / CAP_SIDES
		var p2 := c + (side * cos(a) + out * sin(a)) * hw
		var p := Vector3(p2.x - origin.x, float(height.call(p2)) + lift, p2.y - origin.y)
		if k > 0:
			kit.tri_up_n(centre, prev, p, nrm, nrm, nrm, col)
		prev = p
