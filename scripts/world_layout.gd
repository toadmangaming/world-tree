class_name WorldLayout
extends RefCounted
## Fixed places in the valley. The tree starts at the origin, in the wild. A dirt road runs past
## about 38 m away, and the village of Thornwick lies far down that road, beyond what a young tree can sense.

const WORLD_SIZE := 400.0
const VILLAGE_CENTER := Vector3(120.0, 0.0, -95.0)  ## About 153 m from the tree.
const VILLAGE_RADIUS := 20.0
const VILLAGE_NAME := "Thornwick"
const DISCOVER_MARGIN := 22.0  ## Sensing this close to the village center reveals it.
const ROAD_WIDTH := 2.6
## The road, from the western edge of the map to the village square.
const ROAD := [
	Vector3(-196.0, 0.0, -20.0),
	Vector3(-120.0, 0.0, -34.0),
	Vector3(-50.0, 0.0, -44.0),
	Vector3(0.0, 0.0, -38.0),
	Vector3(45.0, 0.0, -48.0),
	Vector3(85.0, 0.0, -70.0),
	Vector3(108.0, 0.0, -88.0),
	Vector3(120.0, 0.0, -95.0),
]


static func village_distance(pos: Vector3) -> float:
	return Vector2(pos.x - VILLAGE_CENTER.x, pos.z - VILLAGE_CENTER.z).length()


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func road_length() -> float:
	var total := 0.0
	for i in ROAD.size() - 1:
		total += flat_distance(ROAD[i], ROAD[i + 1])
	return total


## The point `s` meters along the road (y is 0; set it from the terrain).
static func road_point(s: float) -> Vector3:
	for i in ROAD.size() - 1:
		var a: Vector3 = ROAD[i]
		var b: Vector3 = ROAD[i + 1]
		var seg := flat_distance(a, b)
		if s <= seg:
			return a.lerp(b, s / seg)
		s -= seg
	return ROAD[ROAD.size() - 1]


## Distance along the road of the point closest to `pos`.
static func road_closest_s(pos: Vector3) -> float:
	var best := INF
	var best_s := 0.0
	var walked := 0.0
	for i in ROAD.size() - 1:
		var a: Vector3 = ROAD[i]
		var b: Vector3 = ROAD[i + 1]
		var seg := flat_distance(a, b)
		var ab := Vector2(b.x - a.x, b.z - a.z)
		var ap := Vector2(pos.x - a.x, pos.z - a.z)
		var t := clampf(ap.dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := (ap - ab * t).length()
		if d < best:
			best = d
			best_s = walked + seg * t
		walked += seg
	return best_s


static func road_distance(pos: Vector3) -> float:
	return flat_distance(pos, road_point(road_closest_s(pos)))
