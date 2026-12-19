class_name WorldLayout
extends RefCounted
## Fixed places in the Phase 1 valley. The tree starts at the origin, in the wild;
## the village lies beyond what the young tree can sense.

const VILLAGE_CENTER := Vector3(36.0, 0.0, -27.0)  ## 45 m from the tree.
const VILLAGE_RADIUS := 20.0
const VILLAGE_NAME := "Thornwick"
const DISCOVER_MARGIN := 22.0  ## Sensing this close to the village center reveals it.


static func village_distance(pos: Vector3) -> float:
	return Vector2(pos.x - VILLAGE_CENTER.x, pos.z - VILLAGE_CENTER.z).length()


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
