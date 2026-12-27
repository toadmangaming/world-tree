class_name RoadSurface
extends RefCounted
## Where the surface of a drawn road is, for people and wagons walking on it. A road's ribbon runs
## straight between cross-sections several meters apart (Ribbon), so in dips and over rises it is
## not at the ground's own height; bridges carry it over water. Main thread only.

const STREET_STEP := 4.0  ## Cross-sections are this close on a town's own streets.

var _main


func setup(main) -> void:
	_main = main


## Half the width of the road caravan or column `c` is on.
static func half_width(c: Dictionary) -> float:
	var a: Dictionary = c["from"]
	var b: Dictionary = c["to"]
	if a["id"] == Roads.THORNWICK or b["id"] == Roads.THORNWICK:
		return WorldLayout.ROAD_WIDTH * 0.5
	return Roads.width_of(a, b) * 0.5


## The road's height `s` meters along the road of `c`, `off` meters to its left (less than zero: right).
func height(c: Dictionary, s: float, off := 0.0) -> float:
	var path: PackedVector2Array = c["path"]
	var cum: PackedFloat32Array = c["cum"]
	s = clampf(s, 0.0, cum[cum.size() - 1])
	var at := Crowds._at(path, cum, s)
	var dir: Vector2 = at[1]
	var p: Vector2 = at[0] + Vector2(-dir.y, dir.x) * off
	if maxf(absf(p.x), absf(p.y)) < 200.0:  # The valley's own road.
		return _main.terrain.height_at(p.x, p.y) + Caravans.lift(p)
	for br in _main.road_view.bridges_near(p) + _main.towns.bridges_near(p):
		var deck := on_bridge(br, p)
		if not is_nan(deck):  # The road runs on under a ramp and can come out above its foot.
			return maxf(deck, _ribbon(c, s, off, p))
	return _ribbon(c, s, off, p)


func _ribbon(c: Dictionary, s: float, off: float, p: Vector2) -> float:
	var step := RoadStreamer.STEP
	for place: Dictionary in [c["from"], c["to"]]:
		if p.distance_to(place["pos"]) < Roads.plan_extent(place):
			step = STREET_STEP
	var kept: Dictionary = c.get_or_add("edges_%d" % int(step), {})
	return ribbon(_main.terrain.heights, kept, c["path"], c["cum"], s, off, half_width(c), step)


## The height of the ribbon drawn along `path` (moved by `origin`; `cum` its running lengths), `hw`
## meters either side with cross-sections every `step`, at `s` meters along and `off` to the left.
## `kept` holds the edge heights worked out so far for this path and step.
static func ribbon(heights: WorldHeight, kept: Dictionary, path: PackedVector2Array, cum: PackedFloat32Array, s: float,
		off: float, hw: float, step: float, origin := Vector2.ZERO) -> float:
	var i := clampi(cum.bsearch(s) - 1, 0, path.size() - 2)
	var length := cum[i + 1] - cum[i]
	var pieces := maxi(ceili(length / step), 1)
	var f := (s - cum[i]) / maxf(length, 0.001) * pieces
	var k := clampi(int(f), 0, pieces - 1)
	var key := i * 4096 + k
	var e: Variant = kept.get(key)
	if e == null:
		var e0 := _edge(heights, path, i, k, pieces, hw, origin)
		var e1 := _edge(heights, path, i, k + 1, pieces, hw, origin)
		e = Vector4(e0.x, e0.y, e1.x, e1.y)  # Left and right edge here, then at the next cross-section.
		kept[key] = e
	var h: Vector4 = e
	var across := clampf(off / hw * 0.5 + 0.5, 0.0, 1.0)
	var on := clampf(f - k, 0.0, 1.0)
	# The two triangles Ribbon makes of each piece, split from its near left corner to its far right.
	if across <= 1.0 - on:
		return h.y + across * (h.x - h.y) + on * (h.w - h.y) + RoadStreamer.LIFT
	return h.z + (1.0 - across) * (h.w - h.z) + (1.0 - on) * (h.x - h.z) + RoadStreamer.LIFT


## Heights of the left and right edge at cross-section `k` of `pieces` between path[i] and path[i + 1].
static func _edge(heights: WorldHeight, path: PackedVector2Array, i: int, k: int, pieces: int, hw: float, origin: Vector2) -> Vector2:
	var a := path[i]
	var b := path[i + 1]
	var dir := (b - a).normalized()
	var centre := a.lerp(b, float(k) / pieces)
	var side := Vector2(-dir.y, dir.x) * hw
	if k == 0 and i > 0:
		side = Ribbon._miter(path[i - 1], a, dir, hw)
	elif k == pieces and i + 2 < path.size():
		side = Ribbon._miter(a, b, (path[i + 2] - b).normalized(), hw)
	var left := centre + side + origin
	var right := centre - side + origin
	var water := heights.water_level + 0.05
	return Vector2(maxf(heights.height_at(left.x, left.y), water), maxf(heights.height_at(right.x, right.y), water))


## The height of bridge `br` (as Bridges.find gives it) under `p`, its end ramps included, or NAN off it.
static func on_bridge(br: Array, p: Vector2) -> float:
	var a: Vector2 = br[0]
	var b: Vector2 = br[1]
	var length := a.distance_to(b)
	var u := (b - a) / maxf(length, 0.001)
	var along := (p - a).dot(u)
	if absf((p - a).dot(Vector2(-u.y, u.x))) > 5.0 or along < -Bridges.RAMP_MAX or along > length + Bridges.RAMP_MAX:
		return NAN
	var deck: float = br[2]
	if along >= 0.0 and along <= length:
		return deck
	var foot: float = (br[5] if along < 0.0 else br[6]) + RoadStreamer.LIFT
	var run := Bridges.ramp_length(deck - foot)
	var out := -along if along < 0.0 else along - length
	return lerpf(deck, foot, out / run) if out < run and deck - foot > 0.0 else NAN
