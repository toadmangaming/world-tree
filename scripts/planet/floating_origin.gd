class_name FloatingOrigin
extends RefCounted
## Keeps what is drawn near the camera close to (0, 0, 0), where 32-bit floats are precise.
##
## The simulation keeps true world coordinates. Everything drawn hangs under the Main node, which
## sits at -offset, so a thing at world position p is drawn at p - offset. When the camera wanders
## more than REBASE from the current offset, the offset jumps to the camera's spot (snapped to
## SNAP, so grids and tiles in the shaders stay lined up). Shader windows (fog, soil) are sent as
## world origin minus offset, worked out in 64-bit GDScript floats, so they stay exact too.
##
## Without this, at a few hundred km from the start the GPU would get huge coordinates and the
## ground, roots and camera would shake.

const SNAP := 512.0
const REBASE := 3072.0

static var x := 0.0
static var z := 0.0


static func offset() -> Vector3:
	return Vector3(x, 0.0, z)


## World position of something given in drawn (render) coordinates.
static func to_world(p: Vector3) -> Vector3:
	return Vector3(p.x + x, p.y, p.z + z)


## What to_world() had to round off in x and z (a Vector3 only holds steps of 6 cm at 1,000 km).
static func world_leftover(p: Vector3) -> Vector2:
	var w := to_world(p)
	return Vector2(p.x + x - w.x, p.z + z - w.z)


## Drawn position of a 2D world point (x, z), exact even far from the start.
static func to_render_2d(p: Vector2) -> Vector2:
	return Vector2(p.x - x, p.y - z)


## Moves the offset to the camera's world spot if it has wandered far enough. Returns true if it moved.
static func follow(world_x: float, world_z: float) -> bool:
	if absf(world_x - x) < REBASE and absf(world_z - z) < REBASE:
		return false
	x = roundf(world_x / SNAP) * SNAP
	z = roundf(world_z / SNAP) * SNAP
	return true


static func reset() -> void:
	x = 0.0
	z = 0.0
