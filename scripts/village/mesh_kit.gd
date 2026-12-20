class_name MeshKit
extends RefCounted
## Builds one flat-shaded, vertex-coloured mesh out of many simple parts, so a whole building
## is a single draw call with one shared material.

var st := SurfaceTool.new()
var xf := Transform3D.IDENTITY  ## Applied to every part added after it is set.
## Each face's colour varies by up to this much (0..1), for a hand-made, faceted look.
var jitter := 0.0
var _count := 0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	_tri(a, b, c, _vary(color))


func _vary(color: Color) -> Color:
	if jitter <= 0.0:
		return color
	var j := _rng.randf_range(-jitter, jitter)
	return color.lightened(j) if j > 0.0 else color.darkened(-j)


func _tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	a = xf * a
	b = xf * b
	c = xf * c
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	# Godot's front faces wind clockwise; callers pass counter-clockwise from outside.
	for p in [a, c, b]:
		st.set_color(color)
		st.set_normal(n)
		st.add_vertex(p)
	_count += 3


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	color = _vary(color)
	_tri(a, b, c, color)
	_tri(a, c, d, color)


## A triangle with its own normal at each corner (smooth shading), turned to face up.
func tri_up_n(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, color: Color) -> void:
	a = xf * a
	b = xf * b
	c = xf * c
	var n := (b - a).cross(c - a)
	if n.length_squared() < 1e-12:
		return
	if n.y < 0.0:
		var t := b
		b = c
		c = t
		var tn := nb
		nb = nc
		nc = tn
	var basis := xf.basis
	# Godot's front faces wind clockwise.
	for k in 3:
		st.set_color(color)
		st.set_normal((basis * [na, nc, nb][k]).normalized())
		st.add_vertex([a, c, b][k])
	_count += 3


## A quad that always faces up, whatever order its corners come in.
func quad_up(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	if (b - a).cross(c - a).y < 0.0:
		quad(a, d, c, b, color)
	else:
		quad(a, b, c, d, color)


## Axis-aligned box (before `xf`) centred at `c`. `top` false leaves the lid off.
func box(c: Vector3, size: Vector3, color: Color, top: bool = true, bottom: bool = false) -> void:
	var h := size * 0.5
	var p := [
		c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(-h.x, -h.y, h.z),
		c + Vector3(-h.x, h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z),
	]
	quad(p[3], p[2], p[6], p[7], color)  # +z
	quad(p[1], p[0], p[4], p[5], color)  # -z
	quad(p[2], p[1], p[5], p[6], color)  # +x
	quad(p[0], p[3], p[7], p[4], color)  # -x
	if top:
		quad(p[7], p[6], p[5], p[4], color.lightened(0.04))
	if bottom:
		quad(p[0], p[1], p[2], p[3], color)


## A hipped roof: eaves rectangle `size` (x by z) at height `y0`, ridge at `y0 + height`.
## The ridge runs along the longer side; `hip` is how far in the short ends slope (0..1).
## `bands` > 1 lays it in overlapping courses, each lower edge lipping over the one below,
## the way thatch is laid.
func hip_roof(c: Vector3, size: Vector2, y0: float, height: float, color: Color, hip: float = 0.8,
		bands: int = 1) -> void:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var y1 := y0 + height
	var e := [c + Vector3(-hx, y0, -hz), c + Vector3(hx, y0, -hz), c + Vector3(hx, y0, hz), c + Vector3(-hx, y0, hz)]
	var along_x := hx >= hz
	var r := maxf((hx - hz * hip) if along_x else (hz - hx * hip), 0.05)
	var ra := c + (Vector3(-r, y1, 0) if along_x else Vector3(0, y1, -r))
	var rb := c + (Vector3(r, y1, 0) if along_x else Vector3(0, y1, r))
	var ridge := [ra, rb, rb, ra] if along_x else [ra, ra, rb, rb]
	# Edge i runs from corner i to i+1: 0 faces -z, 1 faces +x, 2 faces +z, 3 faces -x.
	var hip_col := color.darkened(0.05)
	var cols := [color.darkened(0.12), hip_col, color, hip_col] if along_x \
		else [hip_col, color, hip_col, color.darkened(0.12)]
	for b in bands:
		var t0 := float(b) / bands
		var t1 := float(b + 1) / bands
		var lo := []
		var hi := []
		for k in 4:
			var p0: Vector3 = (e[k] as Vector3).lerp(ridge[k], t0)
			if b > 0:
				# Lip out over the course below.
				var out := p0 - Vector3(c.x, p0.y, c.z)
				p0 += out.normalized() * 0.1 + Vector3(0, -0.06, 0)
			lo.append(p0)
			hi.append((e[k] as Vector3).lerp(ridge[k], t1))
		for k in 4:
			var k2 := (k + 1) % 4
			var col: Color = cols[k] if b % 2 == 0 else (cols[k] as Color).lightened(0.05)
			quad(lo[k2], lo[k], hi[k], hi[k2], col)
	# Underside, so the eaves don't look hollow from low angles.
	quad(e[0], e[1], e[2], e[3], color.darkened(0.45))


## A gable roof with its ridge along x.
func gable_roof(c: Vector3, size: Vector2, y0: float, height: float, color: Color, gable_color: Color) -> void:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var y1 := y0 + height
	var a := c + Vector3(-hx, y0, -hz)
	var b := c + Vector3(hx, y0, -hz)
	var cc := c + Vector3(hx, y0, hz)
	var d := c + Vector3(-hx, y0, hz)
	var ra := c + Vector3(-hx, y1, 0)
	var rb := c + Vector3(hx, y1, 0)
	quad(d, cc, rb, ra, color)
	quad(b, a, ra, rb, color.darkened(0.12))
	tri(cc, b, rb, gable_color)
	tri(a, d, ra, gable_color)
	quad(a, b, cc, d, color.darkened(0.45))


## The thick edge of a thatched roof: a band facing out all round the eaves, `thick` deep below `y0`.
func eave_band(c: Vector3, size: Vector2, y0: float, thick: float, color: Color) -> void:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var top := [c + Vector3(-hx, y0, hz), c + Vector3(hx, y0, hz), c + Vector3(hx, y0, -hz), c + Vector3(-hx, y0, -hz)]
	var down := Vector3(0, -thick, 0)
	for i in 4:
		var a: Vector3 = top[i]
		var b: Vector3 = top[(i + 1) % 4]
		quad(a + down, b + down, b, a, color)
	quad(top[3] + down, top[2] + down, top[1] + down, top[0] + down, color.darkened(0.45))


func pyramid(c: Vector3, size: Vector2, y0: float, height: float, color: Color) -> void:
	hip_roof(c, size, y0, height, color, 1.0)


func cylinder(c: Vector3, radius: float, height: float, color: Color, sides: int = 8, top_radius: float = -1.0) -> void:
	var tr := radius if top_radius < 0.0 else top_radius
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var b0 := c + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var b1 := c + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var t0 := c + Vector3(cos(a0) * tr, height, sin(a0) * tr)
		var t1 := c + Vector3(cos(a1) * tr, height, sin(a1) * tr)
		if tr > 0.001:
			quad(b1, b0, t0, t1, color)
			tri(c + Vector3(0, height, 0), t1, t0, color.lightened(0.05))
		else:
			tri(b1, b0, t0, color)


## A tapered tube between any two points, `sides` around, with a cap on the far end.
func tube(a: Vector3, b: Vector3, ra: float, rb: float, color: Color, sides: int = 6, cap: bool = true) -> void:
	var axis := b - a
	if axis.length_squared() < 1e-10:
		return
	axis = axis.normalized()
	var ref := Vector3.RIGHT if absf(axis.dot(Vector3.UP)) > 0.9 else Vector3.UP
	var u := axis.cross(ref).normalized()
	var v := axis.cross(u).normalized()
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := u * cos(a0) + v * sin(a0)
		var d1 := u * cos(a1) + v * sin(a1)
		quad(a + d0 * ra, a + d1 * ra, b + d1 * rb, b + d0 * rb, color)
		if cap and rb > 0.001:
			tri(b, b + d0 * rb, b + d1 * rb, color.lightened(0.04))


## A lumpy faceted ball (an icosahedron, subdivided `detail` times) with radii `size`.
## `wobble` pushes each corner in or out at random; faces facing down are shaded darker by
## `underside`, and faces facing up lighter by `top`, which reads as soft light from the sky.
func ico(c: Vector3, size: Vector3, color: Color, rng: RandomNumberGenerator, wobble: float = 0.15,
		detail: int = 0, underside: float = 0.3, top: float = 0.08) -> void:
	var geo: Array = _ico_geometry(detail)
	var verts: Array[Vector3] = geo[0]
	var faces: Array = geo[1]
	var pts: Array[Vector3] = []
	for p in verts:
		pts.append(c + p * size * (1.0 + rng.randf_range(-wobble, wobble)))
	for f in faces:
		var a: Vector3 = pts[f[0]]
		var b: Vector3 = pts[f[1]]
		var cc: Vector3 = pts[f[2]]
		var ny := (b - a).cross(cc - a).normalized().y
		var col := color.darkened(clampf(-ny, 0.0, 1.0) * underside) if ny < 0.0 \
			else color.lightened(ny * top)
		tri(a, b, cc, col)


static var _ico_cache := {}


## Unit icosphere corners and faces, built once per detail level.
static func _ico_geometry(detail: int) -> Array:
	if _ico_cache.has(detail):
		return _ico_cache[detail]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts: Array[Vector3] = []
	for p in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
			Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
			Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		verts.append(p.normalized())
	var faces := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4],
		[11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for d in detail:
		var mids := {}
		var next := []
		for f in faces:
			var m := []
			for k in 3:
				var i0: int = f[k]
				var i1: int = f[(k + 1) % 3]
				var key := Vector2i(mini(i0, i1), maxi(i0, i1))
				if not mids.has(key):
					mids[key] = verts.size()
					verts.append((verts[i0] + verts[i1]).normalized())
				m.append(mids[key])
			next.append([f[0], m[0], m[2]])
			next.append([f[1], m[1], m[0]])
			next.append([f[2], m[2], m[1]])
			next.append([m[0], m[1], m[2]])
		faces = next
	_ico_cache[detail] = [verts, faces]
	return _ico_cache[detail]


## Adds this kit's parts as another surface of `mesh` (for a second material).
func commit_into(mesh: ArrayMesh) -> void:
	if _count > 0:
		st.commit(mesh)


## The mesh arrays, for building on a worker thread (empty if nothing was added).
func arrays() -> Array:
	if _count == 0:
		return []
	return st.commit_to_arrays()


func commit() -> ArrayMesh:
	if _count == 0:
		return null
	return st.commit()
