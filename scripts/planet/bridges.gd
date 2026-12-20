class_name Bridges
extends RefCounted
## Bridges where a road or street crosses a river. find() walks a line and returns each crossing;
## add() builds one into a MeshKit: timber for lanes and village roads, stone for town roads.
## Dried-up river beds get no bridge (carts ford them). Thread-safe (only reads the rivers).

const FINE := 4.0  ## Meters between checks across a river.
const BANK := 6.0  ## How far past the water's edge each end of the bridge rests.
const CLEAR := 2.2  ## Deck height above the river bed, at least.
const MAX_SPAN := 140.0  ## Longest stretch of water a bridge crosses.
const TIMBER := Color(0.46, 0.34, 0.22)
const TIMBER_DARK := Color(0.34, 0.25, 0.17)
const STONE := Color(0.62, 0.60, 0.55)
const STONE_DARK := Color(0.50, 0.48, 0.44)


## Crossings along `line` (world x, z), each [start, end, deck height, bed height]. `start` and
## `end` sit BANK meters beyond the water on each side.
static func find(heights: WorldHeight, line: PackedVector2Array) -> Array:
	var out := []
	var rivers := heights.rivers
	var i := 0
	while i < line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var length := a.distance_to(b)
		# Cheap test at the segment's middle: is any river channel close?
		var mid := (a + b) * 0.5
		var r := rivers.nearest(mid.x, mid.y)
		if r.x == INF or int(r.w) == Rivers.DRY or r.x > r.z * 0.5 + length * 0.5 + BANK:
			i += 1
			continue
		# Walk it finely to find where the water starts and ends (it may run past this segment).
		var s := 0.0
		var wet_from := -1.0
		var bed := 0.0
		var wide := 0.0
		var span := length + 200.0  # A crossing can run on into the next segments.
		var moved := false
		while s <= span:
			var p := _along(line, i, s)
			if p.x == INF:
				break
			var q := rivers.nearest(p.x, p.y)
			var wet := q.x != INF and int(q.w) != Rivers.DRY and q.x < q.z * 0.5 + 1.0
			if wet and wet_from < 0.0:
				wet_from = s
				bed = q.y
				wide = q.z
			elif not wet and wet_from >= 0.0:
				var p0 := _along(line, i, wet_from - BANK)
				var p1 := _along(line, i, s + BANK)
				if p1.x == INF:
					p1 = p
				if _wet(rivers, p1):
					s += FINE  # Only a sandbar or a bend: the water goes on.
					continue
				# A road running along the water rather than across it gets no bridge.
				if s - wet_from <= MAX_SPAN and not _wet(rivers, p0):
					var deck := maxf(maxf(heights.height_at(p0.x, p0.y), heights.height_at(p1.x, p1.y)) + 0.25, bed + CLEAR)
					out.append([p0, p1, deck, bed, wide])
				# Carry on from the far end.
				i = _segment_at(line, i, s)
				moved = true
				break
			if wet_from < 0.0 and s > length:
				break
			s += FINE
		if not moved:
			i += 1
	return out


## Builds a bridge from `a` to `b` (world x, z) with its deck top at `deck` and the river bed at
## `bed`, for a road `width` meters wide, into `kit` with positions relative to `origin`.
static func add(kit: MeshKit, a: Vector2, b: Vector2, deck: float, bed: float, width: float, stone: bool,
		origin: Vector2) -> void:
	var length := a.distance_to(b)
	if length < 1.0:
		return
	var u := (b - a) / length
	var c := (a + b) * 0.5 - origin
	var old := kit.xf
	kit.xf = Transform3D(Basis(Vector3.UP, atan2(-u.y, u.x)), Vector3(c.x, 0.0, c.y))
	var w := width + 0.8
	var main := STONE if stone else TIMBER
	var dark := STONE_DARK if stone else TIMBER_DARK
	var thick := 0.9 if stone else 0.4
	kit.box(Vector3(0, deck - thick * 0.5, 0), Vector3(length, thick, w), main, true, true)
	if stone:
		# Parapets along both sides, and piers down to the bed.
		for side in [-1.0, 1.0]:
			kit.box(Vector3(0, deck + 0.4, side * (w * 0.5 - 0.2)), Vector3(length, 0.8, 0.4), dark)
		var piers := maxi(int(length / 12.0), 1)
		for k in range(1, piers):
			var x := -length * 0.5 + length * k / piers
			var h := deck - thick - (bed - 0.5)
			if h > 0.3:
				kit.box(Vector3(x, bed - 0.5 + h * 0.5, 0), Vector3(1.6, h, w * 0.9), dark)
	else:
		# Posts and a rail on each side; trestles under the deck.
		var posts := maxi(int(length / 3.0), 1)
		for side in [-1.0, 1.0]:
			var z: float = side * (w * 0.5 - 0.1)
			for k in posts + 1:
				var x := -length * 0.5 + length * k / posts
				kit.box(Vector3(x, deck + 0.45, z), Vector3(0.18, 0.9, 0.18), dark)
			kit.box(Vector3(0, deck + 0.85, z), Vector3(length, 0.12, 0.12), main)
		var legs := maxi(int(length / 6.0), 1)
		for k in range(1, legs):
			var x := -length * 0.5 + length * k / legs
			var h := deck - thick - (bed - 0.3)
			if h > 0.3:
				for side in [-1.0, 1.0]:
					kit.box(Vector3(x, bed - 0.3 + h * 0.5, side * w * 0.38), Vector3(0.3, h, 0.3), dark)
	kit.xf = old


## True if the point (x, z) lies on one of `bridges` (as returned by find), within `margin` of its
## centre line; used to leave the road ribbon out under the deck.
static func covers(bridges: Array, p: Vector2, margin: float) -> bool:
	for br in bridges:
		var a: Vector2 = br[0]
		var b: Vector2 = br[1]
		var ab := b - a
		var t := (p - a).dot(ab) / maxf(ab.length_squared(), 0.0001)
		if t > 0.02 and t < 0.98 and p.distance_to(a + ab * t) < margin:
			return true
	return false


static func _wet(rivers: Rivers, p: Vector2) -> bool:
	var q := rivers.nearest(p.x, p.y)
	return q.x != INF and int(q.w) != Rivers.DRY and q.x < q.z * 0.5 + 1.0


static func _along(line: PackedVector2Array, i: int, s: float) -> Vector2:
	while s < 0.0:  # Before line[i]: walk back along the earlier segments.
		if i == 0:
			return line[0]
		s += line[i - 1].distance_to(line[i])
		i -= 1
	while i < line.size() - 1:
		var seg := line[i].distance_to(line[i + 1])
		if s <= seg:
			return line[i].lerp(line[i + 1], s / maxf(seg, 0.001))
		s -= seg
		i += 1
	return Vector2(INF, INF)


static func _segment_at(line: PackedVector2Array, i: int, s: float) -> int:
	while i < line.size() - 1:
		var seg := line[i].distance_to(line[i + 1])
		if s <= seg:
			return i + 1
		s -= seg
		i += 1
	return line.size()
