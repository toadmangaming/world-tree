class_name MeshKit
extends RefCounted
## Builds one flat-shaded, vertex-coloured mesh out of many simple parts, so a whole building
## is a single draw call with one shared material.

var st := SurfaceTool.new()
var xf := Transform3D.IDENTITY  ## Applied to every part added after it is set.
var _count := 0


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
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
	tri(a, b, c, color)
	tri(a, c, d, color)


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
func hip_roof(c: Vector3, size: Vector2, y0: float, height: float, color: Color, hip: float = 0.8) -> void:
	var hx := size.x * 0.5
	var hz := size.y * 0.5
	var y1 := y0 + height
	var e := [c + Vector3(-hx, y0, -hz), c + Vector3(hx, y0, -hz), c + Vector3(hx, y0, hz), c + Vector3(-hx, y0, hz)]
	var dark := color.darkened(0.12)
	if hx >= hz:
		var r := maxf(hx - hz * hip, 0.05)
		var ra := c + Vector3(-r, y1, 0)
		var rb := c + Vector3(r, y1, 0)
		quad(e[3], e[2], rb, ra, color)  # +z slope
		quad(e[1], e[0], ra, rb, dark)  # -z slope
		tri(e[2], e[1], rb, color.darkened(0.05))  # +x hip
		tri(e[0], e[3], ra, color.darkened(0.05))  # -x hip
	else:
		var r := maxf(hz - hx * hip, 0.05)
		var ra := c + Vector3(0, y1, -r)
		var rb := c + Vector3(0, y1, r)
		quad(e[2], e[1], ra, rb, color)
		quad(e[0], e[3], rb, ra, dark)
		tri(e[3], e[2], rb, color.darkened(0.05))
		tri(e[1], e[0], ra, color.darkened(0.05))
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


func commit() -> ArrayMesh:
	if _count == 0:
		return null
	return st.commit()
