class_name TownPlan
extends RefCounted
## Lays out one settlement: its streets, the buildings along them, town walls, landmarks and the
## open fields around it. Pure data, built from the settlement's seed and the ground, so the same
## place always comes out the same; safe to build on a worker thread once TownKit is built.
##
## Positions are local to the settlement's centre (x, z in meters); building heights are world
## heights. The layouts follow how medieval places grew:
## - Hamlet: a handful of farmsteads strung loosely along a lane.
## - Village: a street village (houses both sides of the road, crofts between) or a green village
##   (houses around a common green), with a church, often a manor, a smithy and an alehouse, and
##   two or three great open fields ploughed in strips.
## - Town and city: a market place where the main roads meet, ring streets and cross streets
##   between them, narrow town houses packed along every street front, the parish church (or the
##   cathedral) by the market, a castle near the edge, stone walls with gates where the roads
##   leave, houses straggling out along the roads beyond the gates, and fields all around.

const CELL := 24.0  ## Collision grid cell.
enum { BOX_STREET, BOX_SQUARE, BOX_BUILDING, BOX_OTHER, BOX_CLOSE }
const MIN_PIECE := 14.0  ## Clipped street pieces shorter than this are dropped.

var center := Vector2.ZERO  ## World x, z.
var tier := 0
var name := ""
var people := 0
var walled := false
var wall_radius := 0.0
## [PackedVector2Array points, width, kind]; kind 0 dirt road, 1 town street (cobbles).
var streets: Array = []
var _seat_gate := Vector2.INF  ## The cathedral close's back gate (capital only).
## [centre Vector2, radius, kind]; kind 0 village green, 1 market place.
var squares: Array = []
## [origin Vector2, u Vector2, v Vector2, size Vector2, crop int]; crop -1 is fallow.
var fields: Array = []
## Buildings, one entry each across these arrays.
var ids := PackedInt32Array()  ## TownKit variant.
var spots := PackedVector3Array()  ## Footprint centre (local x, world height, local z).
var yaws := PackedFloat32Array()  ## Turn about y: the variant's +z front ends up facing this way.
var stretch := PackedFloat32Array()  ## Scale along the variant's x (wall sections), else 1.

## The church's seat, in the capital only: {pos (local), front (unit, toward the market), size
## (the walled close: x along the front, y deep)}. Empty elsewhere.
var seat := {}

var fails := {}  ## Why lots were refused (for tuning).

var _rng := RandomNumberGenerator.new()
var _heights: WorldHeight
var _water := 0.0
var _ob_k := PackedByteArray()  ## Collision boxes: kind (BOX_*), centre, x axis (unit), half size.
var _ob_c := PackedVector2Array()
var _ob_u := PackedVector2Array()
var _ob_h := PackedVector2Array()
var _grid := {}  ## Vector2i -> PackedInt32Array of box indices.
var decks: Array = []  ## [bridge, width] of the streets laid so far.
var _rivers: Array = []  ## [centre (local), radius] no-build circles where a river runs.
var _wobble: Array = []  ## How a town's rings bulge (empty for villages).


static func make(s: Dictionary, heights: WorldHeight) -> TownPlan:
	var plan := TownPlan.new()
	plan._build(s, heights)
	return plan


func building_count() -> int:
	return ids.size()


func _build(s: Dictionary, heights: WorldHeight) -> void:
	center = s["pos"]
	tier = s["tier"]
	name = s["name"]
	people = s["people"]
	_heights = heights
	_water = heights.water_level
	_rng.seed = s["seed"]
	_find_rivers(float(s["radius"]))
	match tier:
		Settlements.HAMLET:
			_plan_hamlet(s)
		Settlements.VILLAGE:
			_plan_village(s)
		_:
			_plan_town(s)


# --- Hamlets and villages -------------------------------------------------------------------------

func _plan_hamlet(s: Dictionary) -> void:
	var core: float = s["core"]
	var dir := Vector2.from_angle(_rng.randf() * TAU)
	var through := _through_line(s, core + 120.0, dir, 20.0, 0.12)
	var lane: PackedVector2Array = through[0]
	var mid: float = through[1]
	dir = through[2]
	_add_street(lane, 3.0, 0)
	var homes := maxi(int(people / 4.5), 3)
	var placed := 0
	for i in homes * 6:
		if placed >= homes:
			break
		var at := _point_at(lane, mid + _rng.randf_range(-core, core))
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		var n := Vector2(-at[1].y, at[1].x) * side
		var id := TownKit.pick(TownKit.LONGHOUSE if _rng.randf() < 0.6 else TownKit.COTTAGE, _rng)
		var depth: float = TownKit.sizes[id].y
		var c: Vector2 = at[0] + n * (2.5 + _rng.randf_range(2.0, 12.0) + depth * 0.5)
		if _try_place(id, c, -n.rotated(_rng.randf_range(-0.35, 0.35)), 1.4):
			placed += 1
	if placed >= 4 and _rng.randf() < 0.5:
		_place_near_line(lane, TownKit.pick(TownKit.BARN, _rng), core, 6.0)
	_add_fields(core + 15.0, float(s["radius"]), 3 + int(people > 35) * 2, Vector2(60, 120), Vector2(40, 90), dir)


func _plan_village(s: Dictionary) -> void:
	var core: float = s["core"]
	var reach: float = s["radius"]
	var dir := Vector2.from_angle(_rng.randf() * TAU)
	var through := _through_line(s, reach + 80.0, dir, 25.0, 0.08)
	var road: PackedVector2Array = through[0]
	var mid: float = through[1]
	dir = through[2]
	_add_street(road, 4.0, 0)
	var green := _rng.randf() < 0.4
	var homes := maxi(int(people / 4.5), 6)
	var placed := 0
	if green:
		# A common green beside the road, with the houses round it facing in.
		var at := _point_at(road, mid)
		var n: Vector2 = Vector2(-at[1].y, at[1].x) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var r := _rng.randf_range(18.0, 30.0) + people * 0.03
		var gc: Vector2 = at[0] + n * (r + 3.0)
		squares.append([gc, r, 0])
		_block_box(gc, Vector2.RIGHT, Vector2(r, r) * 0.9, BOX_SQUARE)
		var ring := _circle(gc, r + 2.5, 28)
		_add_street(ring, 3.0, 0)
		placed += _line_lots(ring, 3.0, [-1.0], 0.0, INF, Vector2(1.5, 5.0), Vector2(1.0, 4.0), _village_kind)
		if _rng.randf() < 0.8:
			_try_place(TownKit.pick(TownKit.WELL, _rng), gc + Vector2(r * 0.3, 0), Vector2.DOWN, 3.0)
	# The church first, so it gets a good spot near the middle, then the manor and its barn.
	var church_s := mid + _rng.randf_range(-0.6, 0.6) * core
	_place_by_line(road, TownKit.pick(TownKit.CHURCH, _rng), church_s, 4.0, 10.0, 3.0)
	if people > 150 and _rng.randf() < 0.5:
		var ms := mid + _rng.randf_range(-0.8, 0.8) * core
		if _place_by_line(road, TownKit.pick(TownKit.MANOR, _rng), ms, 4.0, 20.0, 3.0):
			_place_by_line(road, TownKit.pick(TownKit.BARN, _rng), ms + 22.0, 4.0, 24.0, 3.0)
	_place_by_line(road, TownKit.pick(TownKit.SMITHY, _rng), mid + _rng.randf_range(-0.4, 0.4) * core, 4.0, 3.0, 2.0)
	if people > 100:
		_place_by_line(road, TownKit.pick(TownKit.ALEHOUSE, _rng), mid + _rng.randf_range(-0.3, 0.3) * core, 4.0, 2.0, 2.0)
	# Homes along the street, each with its croft (the gap) beside it.
	var sub := _sub_line(road, mid - core, mid + core)
	placed += _line_lots(sub, 4.0, [1.0, -1.0], 0.0, INF, Vector2(2.0, 5.0), Vector2(3.0, 12.0), _village_kind)
	# A back lane or two for the rest.
	var lanes := 0
	while placed < homes and lanes < 3:
		lanes += 1
		var at := _point_at(road, mid + _rng.randf_range(-0.7, 0.7) * core)
		var n: Vector2 = Vector2(-at[1].y, at[1].x) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var lane := _wander_line(at[0] + n * 2.0, n, _rng.randf_range(50.0, 90.0) + core * 0.3, 15.0, 0.15)
		_add_street(lane, 3.0, 0)
		placed += _line_lots(_sub_line(lane, 8.0, INF), 3.0, [1.0, -1.0], 0.0, INF, Vector2(1.5, 4.0), Vector2(3.0, 9.0), _village_kind)
	_add_fields(core + 20.0, reach, 8 + people / 25, Vector2(90, 200), Vector2(60, 130), dir)


func _village_kind(_r: float) -> int:
	return TownKit.pick(TownKit.LONGHOUSE if _rng.randf() < 0.55 else TownKit.COTTAGE, _rng)


# --- Towns and cities ---------------------------------------------------------------------------

func _plan_town(s: Dictionary) -> void:
	var city := tier == Settlements.CITY
	var R: float = s["core"]
	var reach: float = s["radius"]
	walled = city or people >= 1800
	wall_radius = R
	var square_r := clampf(R * 0.09, 16.0, 55.0)
	var wobble := [_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf_range(0.03, 0.07), _rng.randf_range(0.02, 0.05)]
	_wobble = wobble
	# Main roads out from the market place.
	# The roads to other places come in as main streets (the same paths RoadStreamer draws outside);
	# more are added in the widest gaps until the town has its usual number.
	var n_roads := 6 if city else (5 if people > 2500 else 4)
	var mains := []
	var road_angles := []
	for line in _link_lines(s, Roads.plan_extent(s)):
		var sub := _ashore(_sub_line(line, square_r * 0.6, INF), 8.0 if city else 6.5)
		if sub.size() >= 2:
			mains.append(sub)
			road_angles.append(fposmod(sub[sub.size() - 1].angle(), TAU))
	if road_angles.is_empty():
		road_angles.append(_rng.randf() * TAU)
		mains.append(_wander_line(Vector2.from_angle(road_angles[0]) * square_r * 0.6, Vector2.from_angle(road_angles[0]),
			reach * 1.05, 30.0, 0.1))
	while road_angles.size() < n_roads:
		var sorted := road_angles.duplicate()
		sorted.sort()
		var best_gap := -1.0
		var best_a := 0.0
		for i in sorted.size():
			var a: float = sorted[i]
			var b: float = sorted[(i + 1) % sorted.size()] + (TAU if i == sorted.size() - 1 else 0.0)
			if b - a > best_gap:
				best_gap = b - a
				best_a = (a + b) * 0.5 + _rng.randf_range(-0.12, 0.12) * (b - a)
		var dir := Vector2.from_angle(best_a)
		road_angles.append(fposmod(best_a, TAU))
		mains.append(_wander_line(dir * square_r * 0.6, dir, reach * 1.05, 30.0, 0.1))
	n_roads = road_angles.size()
	var a0: float = road_angles[0]
	# Cobbled inside the walls (or the built-up core), packed earth beyond, like the country roads.
	for road in mains:
		var cut: float = R - (road[0] as Vector2).length()
		if not _rivers.is_empty():  # Not in the middle of a bridge.
			var cum := Crowds._running(road)
			var dry := cut
			while dry < cut + Bridges.MAX_SPAN and _to_water(Crowds._at(road, cum, dry)[0]) < Bridges.BANK + 1.0:
				dry += 4.0
			if dry < minf(cut + Bridges.MAX_SPAN, cum[cum.size() - 1]):
				cut = dry
		var inner := _sub_line(road, 0.0, cut)
		var outer := _sub_line(road, cut, INF)
		for part in [[inner, 1], [outer, 0]]:
			if part[0].size() >= 2:
				for piece in _dry_pieces(part[0], 8.0 if city else 6.5):
					_add_street(piece, 8.0 if city else 6.5, part[1])
	# Sorted round the circle, for the gaps between them below.
	road_angles.sort()
	squares.append([Vector2.ZERO, square_r, 1])
	_block_box(Vector2.ZERO, Vector2.RIGHT, Vector2(square_r, square_r) * 0.92, BOX_SQUARE)
	# Ring streets inside the walls (radii only for now: landmarks claim their ground first).
	var band := _rng.randf_range(46.0, 56.0)
	var rings := [square_r + 4.0]
	var r := square_r + band * (1.8 if city else 1.0)  # Room for the cathedral by the market.
	while r < R - 34.0:
		rings.append(r)
		r += band * _rng.randf_range(0.9, 1.1)
	var lane_r := R - 10.0 if walled else -1.0
	var outer := lane_r if walled else R
	# Walls, towers and gates.
	if walled:
		_build_walls(R, wobble, mains)
	# Landmarks: the great church by the market, the market hall and cross, the castle, parish churches.
	var gaps := []
	for i in n_roads:
		var a: float = road_angles[i]
		var b: float = road_angles[(i + 1) % n_roads] + (TAU if i == n_roads - 1 else 0.0)
		gaps.append((a + b) * 0.5)
	_shuffle(gaps)
	var big := TownKit.pick(TownKit.CATHEDRAL if city else TownKit.CHURCH, _rng)
	var placed_big: bool = s.get("capital", false) and _place_seat(big, gaps, square_r)
	for step in (0 if placed_big else 8):
		for gi in gaps.size():
			var a: float = gaps[gi]
			var depth: float = TownKit.sizes[big].y
			var c := Vector2.from_angle(a) * (square_r + depth * 0.5 + 6.0 + step * 8.0)
			if _try_place(big, c, -c.normalized(), 8.0):
				placed_big = true
				break
		if placed_big:
			break
	if people >= 1200:
		_try_place(TownKit.pick(TownKit.MARKET_HALL, _rng), Vector2.from_angle(gaps[0]) * square_r * 0.35, Vector2.from_angle(gaps[0]), 3.0, true)
	_try_place(TownKit.pick(TownKit.MARKET_CROSS, _rng), -Vector2.from_angle(gaps[0]) * square_r * 0.4, Vector2.DOWN, 2.0, true)
	if city or people > 2500:
		for gi in range(gaps.size() - 1, -1, -1):
			var c := Vector2.from_angle(gaps[gi]) * R * 0.72
			if _try_place(TownKit.pick(TownKit.CASTLE, _rng), c, -c.normalized(), 9.0):
				break
	var churches := maxi(people / 3000, 0)
	for i in churches * 10:
		if churches <= 0:
			break
		var c := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(R * 0.3, R * 0.85)
		if _try_place(TownKit.pick(TownKit.CHURCH, _rng), c, -c.normalized(), 4.0):
			churches -= 1
	# Now the ring streets and the cross streets between them, routed round the landmarks.
	var ring_lines := []
	for k in range(1, rings.size()):
		var w := 7.0 if city and absf(rings[k] - R * 0.55) < band * 0.5 else 5.0
		for piece in _add_street_clipped(_ring(rings[k], wobble, 12.0), w, 1):
			ring_lines.append([piece, w])
	if walled:
		for piece in _add_street_clipped(_ring(lane_r, wobble, 12.0), 4.0, 1):
			ring_lines.append([piece, 4.0])
	var bounds := rings.duplicate()
	bounds.append(outer)
	var cross := []
	for k in range(0, bounds.size() - 1):
		var r0: float = bounds[k]
		var r1: float = bounds[k + 1]
		var rm := (r0 + r1) * 0.5
		var count := int(TAU * rm / _rng.randf_range(80.0, 110.0))
		var off := _rng.randf() * TAU
		for j in count:
			var a := off + TAU * j / count + _rng.randf_range(-0.08, 0.08)
			if _near_angle(a, road_angles, 16.0 / rm):
				continue
			var p0 := Vector2.from_angle(a) * r0 * _wob(a, wobble)
			var p1 := Vector2.from_angle(a + _rng.randf_range(-0.05, 0.05)) * r1 * _wob(a, wobble)
			var line := PackedVector2Array([p0, p0.lerp(p1, 0.5) + Vector2.from_angle(a + PI * 0.5) * _rng.randf_range(-3.0, 3.0), p1])
			cross.append_array(_add_street_clipped(line, 4.0, 1))
	# The close's back gate path runs on to the nearest street outside.
	if _seat_gate != Vector2.INF:
		_join_to_street(_seat_gate, 60.0, 3.0)
	# House lots along every street front: round the market place, main roads, rings, cross streets.
	var gap := Vector2(0.0, 0.5)
	_line_lots(_circle(Vector2.ZERO, square_r + 0.5, 24), 0.0, [-1.0], 0.0, INF, gap, Vector2(0.2, 0.6), _town_kind)
	for road in mains:
		_line_lots(_sub_line(road, 0.0, outer), 8.0 if city else 6.5, [1.0, -1.0], 0.0, outer - 4.0, gap, Vector2(0.3, 1.0), _town_kind)
	for rl in ring_lines:
		_line_lots(rl[0], rl[1], [1.0, -1.0], 0.0, outer - 3.0, gap, Vector2(0.3, 1.0), _town_kind)
	for line in cross:
		_line_lots(line, 4.0, [1.0, -1.0], 0.0, outer - 3.0, gap, Vector2(0.3, 1.0), _town_kind)
	# Suburbs straggling out along the roads beyond the gates.
	var suburb := (300.0 if city else 120.0) + people * 0.004
	for road in mains:
		_line_lots(_sub_line(road, 0.0, INF), 8.0 if city else 6.5, [1.0, -1.0], R + 14.0, R + suburb, Vector2(1.0, 6.0),
			Vector2(1.0, 5.0), _suburb_kind)
	_add_fields(R + suburb * 0.7, reach, 260 if city else 40 + people / 60, Vector2(120, 240), Vector2(80, 170), Vector2.from_angle(a0))


func _town_kind(r: float) -> int:
	if r < wall_radius * 0.35 and _rng.randf() < 0.35:
		return TownKit.pick(TownKit.MERCHANT, _rng)
	if _rng.randf() < 0.04:
		return TownKit.pick(TownKit.ALEHOUSE, _rng)
	if not walled and _rng.randf() < 0.25:
		return TownKit.pick(TownKit.COTTAGE, _rng)
	return TownKit.pick(TownKit.TOWNHOUSE, _rng)


func _suburb_kind(_r: float) -> int:
	var roll := _rng.randf()
	if roll < 0.3:
		return TownKit.pick(TownKit.TOWNHOUSE, _rng)
	if roll < 0.33:
		return TownKit.pick(TownKit.SMITHY, _rng)
	return TownKit.pick(TownKit.COTTAGE if roll < 0.7 else TownKit.LONGHOUSE, _rng)


## Distance from the centre, measured against the town's bulging rings (so lots near the walls line
## up with them).
func _radius_of(p: Vector2) -> float:
	return p.length() if _wobble.is_empty() else p.length() / _wob(p.angle(), _wobble)


func _wob(a: float, w: Array) -> float:
	return 1.0 + sin(a * 3.0 + w[0]) * w[2] + sin(a * 5.0 + w[1]) * w[3]


func _ring(r: float, wobble: Array, step: float) -> PackedVector2Array:
	var n := maxi(int(TAU * r / step), 12)
	var pts := PackedVector2Array()
	for i in n + 1:
		var a := TAU * i / n
		pts.append(Vector2.from_angle(a) * r * _wob(a, wobble))
	return pts


## Shuffles with the plan's own random numbers (Array.shuffle uses the global ones).
func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp


func _near_angle(a: float, angles: Array, tol: float) -> bool:
	for b: float in angles:
		if absf(angle_difference(a, b)) < tol:
			return true
	return false


func _build_walls(R: float, wobble: Array, mains: Array) -> void:
	var gates := []
	for road in mains:
		# The gate goes where the road crosses the wall line.
		var walked := 0.0
		for i in road.size() - 1:
			var a: Vector2 = road[i]
			var b: Vector2 = road[i + 1]
			var ra := R * _wob(a.angle(), wobble)
			var rb := R * _wob(b.angle(), wobble)
			if a.length() <= ra and b.length() > rb:
				var t := (ra - a.length()) / maxf(b.length() - a.length(), 0.01)
				var p := a.lerp(b, t)
				gates.append([p, (b - a).normalized()])
				break
	var ring := _ring(R, wobble, WALL_STEP)
	var since_tower := 0.0
	for i in ring.size() - 1:
		var a := ring[i]
		var b := ring[i + 1]
		var mid := (a + b) * 0.5
		var near_gate := false
		for g in gates:
			if mid.distance_to(g[0]) < 10.0:
				near_gate = true
		if near_gate:
			continue
		var along := (b - a)
		var length := along.length()
		# Sections face outward: the section's -z (outer face) away from the town.
		var out := Vector2(along.y, -along.x).normalized()
		if out.dot(mid) < 0.0:
			out = -out
		_place_free(TownKit.pick(TownKit.WALL, _rng), mid, -out, length / TownKit.WALL_LENGTH + 0.12)
		_block_box(mid + out * 0.5, along / length, Vector2(length * 0.5, 4.5))
		since_tower += length
		if since_tower > 62.0:
			since_tower = 0.0
			_place_free(TownKit.pick(TownKit.TOWER, _rng), b, -b.normalized(), 1.0)
			_block_box(b, along / length, Vector2(5.0, 5.0))
	for g in gates:
		var p: Vector2 = g[0]
		var d: Vector2 = g[1]
		# The gatehouse's road runs along its z; its wall runs along x.
		_place_free(TownKit.pick(TownKit.GATEHOUSE, _rng), p, -d, 1.0)
		_block_box(p, Vector2(-d.y, d.x), Vector2(9.0, 4.5))

const WALL_STEP := 14.0


# --- Fields ---------------------------------------------------------------------------------------

## Packs open fields (furlongs ploughed in strips) into the ring between r0 and r1, nearest the
## houses first, lined up with `dir` or across it. Up to `count` of them.
func _add_fields(r0: float, r1: float, count: int, long_side: Vector2, short_side: Vector2, dir: Vector2) -> void:
	if r1 <= r0 + 60.0:
		r1 = r0 + 200.0
	var made := 0
	for attempt in count * 12:
		if made >= count:
			break
		var a := _rng.randf() * TAU
		var dist := r0 + (r1 - r0) * pow(_rng.randf(), 1.7)
		var size := Vector2(_rng.randf_range(long_side.x, long_side.y), _rng.randf_range(short_side.x, short_side.y))
		var u := dir.rotated(_rng.randf_range(-0.25, 0.25)) if _rng.randf() < 0.5 else dir.rotated(PI * 0.5 + _rng.randf_range(-0.25, 0.25))
		var v := Vector2(-u.y, u.x)
		var c := Vector2.from_angle(a) * dist
		if c.length() - size.length() * 0.5 < r0 * 0.9:
			continue
		if _hits(c, u, size * 0.5 + Vector2(2.5, 2.5)):
			continue
		if not _ground_ok(c, u, v, size * 0.5, maxf(size.x, size.y) * 0.12):
			continue
		_block_box(c, u, size * 0.5 + Vector2(1.5, 1.5))
		var crop := -1 if _rng.randf() < 0.28 else _rng.randi() % 5
		fields.append([c - u * size.x * 0.5 - v * size.y * 0.5, u, v, size, crop])
		made += 1


# --- Lots along streets -------------------------------------------------------------------------

## Fills one or both sides of a street with buildings, front to the street. `r_min`/`r_max` limit
## how far from the centre lots may go; `gap` is the space between neighbours, `setback` from the
## street edge (both random ranges). `kind_for(r)` picks the variant. Returns how many it placed.
func _line_lots(line: PackedVector2Array, width: float, sides: Array, r_min: float, r_max: float, gap: Vector2,
		setback: Vector2, kind_for: Callable) -> int:
	var total := lane_length(line)
	var placed := 0
	for side: float in sides:
		var s := _rng.randf() * 3.0
		var tries := 0
		while s < total and tries < 4000:
			tries += 1
			var probe := _point_at(line, s)
			var r := _radius_of(probe[0])
			if r < r_min or r > r_max:
				s += 4.0
				continue
			var id: int = kind_for.call(r)
			var size: Vector2 = TownKit.sizes[id]
			var at := _point_at(line, s + size.x * 0.5)
			var dir: Vector2 = at[1]
			var n := Vector2(-dir.y, dir.x) * side
			var back := _rng.randf_range(setback.x, setback.y)
			var c: Vector2 = at[0] + n * (width * 0.5 + back + size.y * 0.5)
			var cr := _radius_of(c)
			if cr >= r_min and cr <= r_max and _try_place(id, c, -n, 2.0):
				placed += 1
				s += size.x + _rng.randf_range(gap.x, gap.y)
			else:
				s += 2.5
	return placed


## Places one building beside a street at distance `s` along it, set back `back` from its edge,
## trying a little up and down the street and both sides.
func _place_by_line(line: PackedVector2Array, id: int, s: float, width: float, back: float, tol: float) -> bool:
	var size: Vector2 = TownKit.sizes[id]
	for k in 12:
		var ss := s + (k / 2) * 7.0 * (1.0 if k % 4 < 2 else -1.0)
		var side := 1.0 if k % 2 == 0 else -1.0
		var at := _point_at(line, ss)
		var n := Vector2(-at[1].y, at[1].x) * side
		var c: Vector2 = at[0] + n * (width * 0.5 + back + size.y * 0.5)
		if _try_place(id, c, -n, tol):
			return true
	return false


func _place_near_line(line: PackedVector2Array, id: int, core: float, back: float) -> void:
	var mid := lane_length(line) * 0.5
	_place_by_line(line, id, mid + _rng.randf_range(-core, core), 3.0, back, 2.0)


# --- Placing and collisions -----------------------------------------------------------------------

## The capital's cathedral close, the seat of the church: the cathedral facing the market across
## the close's open front, the cloister and the archbishop's palace behind it, and a low wall
## round the rest with a gate at the back. Tried in each gap between the main roads, a little
## farther out each time. Returns false (placing nothing) if there's no room.
func _place_seat(cathedral: int, gaps: Array, square_r: float) -> bool:
	var cs: Vector2 = TownKit.sizes[cathedral]
	var cloister := TownKit.pick(TownKit.CLOISTER, _rng)
	var palace := TownKit.pick(TownKit.PALACE, _rng)
	var back := maxf(TownKit.sizes[cloister].y, TownKit.sizes[palace].x) + 6.0  # The palace stands sideways.
	var size := Vector2(cs.x + 34.0, cs.y + 8.0 + back + 4.0)
	for step in 12:
		for a: float in gaps:
			var out := Vector2.from_angle(a)
			var front := -out
			var u := Vector2(front.y, -front.x)  # Along the front, as _try_place turns things.
			var pc := out * (square_r + 6.0 + size.y * 0.5 + step * 10.0)
			if _hits(pc, u, size * 0.5 + Vector2(2.0, 2.0)):
				continue
			var cc := pc + front * (size.y * 0.5 - 6.0 - cs.y * 0.5)
			# Behind the cathedral: the cloister on one side, the palace on the other, facing the
			# path between them if the ground allows, else the market like the cathedral.
			var row := pc - front * (size.y * 0.5 - 3.0 - back * 0.5)
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var kc := row + u * side * (size.x * 0.25)
			var pp := row - u * side * (size.x * 0.25)
			var pf := u * side
			if not _fits(palace, pp, pf, 6.0):
				pp -= u * side * 2.0
				pf = front
			if not (_fits(cathedral, cc, front, 8.0) and _fits(cloister, kc, front, 6.0) and _fits(palace, pp, pf, 6.0)):
				continue
			_try_place(cathedral, cc, front, 8.0)
			_try_place(cloister, kc, front, 6.0)
			_try_place(palace, pp, pf, 6.0)
			# Graves in the front corners beside the cathedral, and a path from the back gate.
			for gs: float in [-1.0, 1.0]:
				var gc := pc + u * gs * (size.x * 0.5 - 8.5) + front * (size.y * 0.5 - 18.0)
				_try_place(TownKit.pick(TownKit.GRAVEYARD, _rng), gc, front, 3.0)
			var gate := pc - front * (size.y * 0.5 + 4.0)
			# Into the cathedral's footprint (the apse doesn't fill it), so it meets the walls.
			_add_street(PackedVector2Array([gate, cc - front * (cs.y * 0.25)]), 3.0, 0)
			_seat_gate = gate
			# The wall: both sides and the back, with a gate in the back; the front stays open
			# to the market except for short stretches either side of the cathedral.
			var h := size * 0.5
			var fl := pc + front * h.y - u * h.x
			var fr := pc + front * h.y + u * h.x
			var bl := pc - front * h.y - u * h.x
			var br := pc - front * h.y + u * h.x
			var open := cs.x * 0.5 + 3.0
			_close_wall(fl, pc + front * h.y - u * open)
			_close_wall(pc + front * h.y + u * open, fr)
			_close_wall(fl, bl)
			_close_wall(fr, br)
			_close_wall(bl, pc - front * h.y - u * 4.0)
			_close_wall(pc - front * h.y + u * 4.0, br)
			_add_box(pc, u, h, BOX_CLOSE)
			seat = {"pos": cc, "front": front, "size": size, "centre": pc}
			return true
	return false


## A run of close wall from `a` to `b`, in sections of about WALL_LENGTH.
func _close_wall(a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	if length < 1.0:
		return
	var n := maxi(1, int(round(length / TownKit.WALL_LENGTH)))
	var d := (b - a) / length
	var id := TownKit.pick(TownKit.CLOSE_WALL, _rng)
	for i in n:
		var c := a + d * (length * (i + 0.5) / n)
		_place_free(id, c, Vector2(-d.y, d.x), length / n / TownKit.WALL_LENGTH)
		_add_box(c, d, Vector2(length / n * 0.5, 0.6), BOX_BUILDING)


## True if `_try_place` would place this building here (and changes nothing).
func _fits(id: int, c: Vector2, front: Vector2, tol: float) -> bool:
	var size: Vector2 = TownKit.sizes[id]
	front = front.normalized()
	var x_axis := Vector2(front.y, -front.x)
	if _hits(c, x_axis, size * 0.5 - Vector2(0.05, 0.05)):
		return false
	for rv in _rivers:
		if c.distance_to(rv[0]) < float(rv[1]) + (size * 0.5).length():
			return false
	return not is_nan(_ground_y(c, x_axis, front, size * 0.5, tol))


## Places a building if its footprint is clear, dry and flat enough (corner heights within `tol`).
## `front` is the way its +z side faces. `ignore_squares` lets market buildings stand in the square.
func _try_place(id: int, c: Vector2, front: Vector2, tol: float, in_square := false) -> bool:
	var size: Vector2 = TownKit.sizes[id]
	front = front.normalized()
	# The variant's +x: with yaw = atan2(front), local +z turns to `front` and +x to this.
	var x_axis := Vector2(front.y, -front.x)
	# Neighbouring houses may touch (terraced rows); streets carry their own margin.
	var half := size * 0.5 - Vector2(0.05, 0.05)
	if _hits(c, x_axis, half, BOX_SQUARE if in_square else -1):
		fails["hit"] = fails.get("hit", 0) + 1
		return false
	for rv in _rivers:
		if c.distance_to(rv[0]) < float(rv[1]) + half.length():
			fails["river"] = fails.get("river", 0) + 1
			return false
	var y := _ground_y(c, x_axis, front, size * 0.5, tol)
	if is_nan(y):
		fails["ground"] = fails.get("ground", 0) + 1
		return false
	_add_box(c, x_axis, half, BOX_BUILDING)
	_record(id, c, y, front, 1.0)
	return true


## Places without collision or ground checks (walls, which follow the ring whatever the ground).
func _place_free(id: int, c: Vector2, front: Vector2, sx: float) -> void:
	var y := _h(c)
	_record(id, c, y - 0.6, front.normalized(), sx)


func _record(id: int, c: Vector2, y: float, front: Vector2, sx: float) -> void:
	ids.append(id)
	spots.append(Vector3(c.x, y, c.y))
	yaws.append(atan2(front.x, front.y))
	stretch.append(sx)


## Lowest corner height if the footprint is dry and within `tol` meters of level, else NAN.
func _ground_y(c: Vector2, xa: Vector2, za: Vector2, half: Vector2, tol: float) -> float:
	var lo := INF
	var hi := -INF
	for k in 5:
		var p := c
		if k < 4:
			p += xa * half.x * (1.0 if k % 2 == 0 else -1.0) + za * half.y * (1.0 if k < 2 else -1.0)
		var h := _h(p)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	if lo < _water + 0.4 or hi - lo > tol:
		return NAN
	return lo


func _ground_ok(c: Vector2, u: Vector2, v: Vector2, half: Vector2, tol: float) -> bool:
	var lo := INF
	var hi := -INF
	for k in 9:
		var p := c + u * half.x * ((k % 3) - 1) + v * half.y * ((k / 3) - 1)
		var h := _h(p)
		lo = minf(lo, h)
		hi = maxf(hi, h)
	for rv in _rivers:
		if c.distance_to(rv[0]) < float(rv[1]) + half.length():
			return false
	return lo > _water + 0.3 and hi - lo < tol


func _h(local: Vector2) -> float:
	return _heights.height_at(center.x + local.x, center.y + local.y)


## Marks where rivers run through the settlement (nothing is built in or right beside them).
func _find_rivers(reach: float) -> void:
	var step := 40.0
	var n := int(reach * 1.2 / step)
	for i in range(-n, n + 1):
		for j in range(-n, n + 1):
			var p := Vector2(i, j) * step
			var info := _heights.rivers.nearest(center.x + p.x, center.y + p.y)
			if info.x < info.z * 0.5 + 10.0 and int(info.w) != Rivers.DRY:
				_rivers.append([p, info.z * 0.5 + 10.0])


func _add_street(line: PackedVector2Array, width: float, kind: int) -> void:
	streets.append([line, width, kind])
	if not _rivers.is_empty():
		for br in _bridges(line):
			decks.append([br, width])
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var d := b - a
		var length := d.length()
		if length < 0.01:
			continue
		_add_box((a + b) * 0.5, d / length, Vector2(length * 0.5 + 0.2, width * 0.5 + 0.4), BOX_STREET)


## Runs a path from `p` to the nearest point of another street within `max_d`, if there is one.
func _join_to_street(p: Vector2, max_d: float, width: float) -> void:
	var best := Vector2.INF
	var best_d := max_d
	for st in streets:
		var line: PackedVector2Array = st[0]
		if line[0].distance_to(p) < 0.5:
			continue  # The path that starts here.
		for i in line.size() - 1:
			var q := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
			var d := q.distance_to(p)
			if d < best_d:
				best_d = d
				best = q
	if best != Vector2.INF and best_d > 0.5:
		_add_street(PackedVector2Array([p, best]), width, 0)


## Adds a street, leaving out the stretches that would run through a building already placed.
## Returns the pieces that were kept.
## `line` with any stretch that runs along in a river, where no bridge could cross, moved to the bank.
func _ashore(line: PackedVector2Array, width: float) -> PackedVector2Array:
	if _rivers.is_empty() or line.size() < 2 or _dry_pieces(line, width).size() == 1:
		return line
	var fine := PackedVector2Array([line[0]])
	for i in line.size() - 1:
		var n := maxi(ceili(line[i].distance_to(line[i + 1]) / 12.0), 1)
		for k in range(1, n + 1):
			fine.append(line[i].lerp(line[i + 1], float(k) / n))
	var bridges := _bridges(fine)
	var out := PackedVector2Array([fine[0]])
	for i in range(1, fine.size() - 1):
		var p := fine[i]
		var gap := _to_water(p) - width * 0.5 - 6.0
		if gap >= 0.0 or Bridges.covers(bridges, p + center, 3.0):
			out.append(p)
			continue
		# Straight away from the middle of the river, on the side the road is already on.
		var dir := (fine[i + 1] - fine[i - 1]).normalized()
		var side := Vector2(-dir.y, dir.x)
		if _to_water(out[out.size() - 1] + side * 4.0) < _to_water(out[out.size() - 1] - side * 4.0):
			side = -side
		var q := p
		for k in 40:
			if _to_water(q) >= width * 0.5 + 6.0:
				break
			q += side * 4.0
		out.append(q)
	out.append(fine[fine.size() - 1])
	for pass_ in 2:  # Ease the corners.
		for i in range(1, out.size() - 1):
			var q := (out[i - 1] + out[i] * 2.0 + out[i + 1]) * 0.25
			if _to_water(q) >= width * 0.5 or _to_water(out[i]) < 0.0:
				out[i] = q
	return out


## Meters from `p` to the edge of the nearest running river (less than zero in the water).
func _to_water(p: Vector2) -> float:
	var r := _heights.rivers.nearest(center.x + p.x, center.y + p.y)
	return INF if r.x == INF or int(r.w) == Rivers.DRY else r.x - r.z * 0.5


func _bridges(line: PackedVector2Array) -> Array:
	var world := PackedVector2Array()
	for q in line:
		world.append(q + center)
	return Bridges.find(_heights, world)


## `line` cut wherever it would lie in the water without a bridge to carry it, or where its bridge
## would run into one already there. Bridges are worked out from each piece again when it is drawn
## and can come out differently near its ends, so the pieces are checked until they hold.
func _dry_pieces(line: PackedVector2Array, width: float) -> Array:
	if _rivers.is_empty():
		return [line]
	var out := [line]
	for round_ in 4:
		var next := []
		for piece: PackedVector2Array in out:
			next.append_array(_cut_wet(piece, width))
		var same := next == out
		out = next
		if same:
			break
	return out


func _cut_wet(line: PackedVector2Array, width: float) -> Array:
	var margin := minf(width * 0.5, 3.0)  # Room for the street's round end.
	var bridges := _bridges(line).filter(func(br: Array) -> bool:
		return not decks.any(func(d: Array) -> bool: return Bridges.collide(br, width, d[0], d[1])))
	var out := []
	var run := PackedVector2Array([line[0]]) if _to_water(line[0]) > margin else PackedVector2Array()
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var n := maxi(ceili(a.distance_to(b) / 4.0), 1)
		var last := a
		for k in range(1, n + 1):
			var p := a.lerp(b, float(k) / n)
			if _to_water(p) > margin or Bridges.covers(bridges, p + center, 3.0):
				if run.is_empty() or k == n:
					run.append(p)
				last = p
			elif not run.is_empty():
				if run[run.size() - 1] != last:
					run.append(last)
				if _length(run) > MIN_PIECE:
					out.append(run)
				run = PackedVector2Array()
	if run.size() >= 2 and (_length(run) > MIN_PIECE or (out.is_empty() and run[0] == line[0])):
		out.append(run)
	return out


static func _length(line: PackedVector2Array) -> float:
	var sum := 0.0
	for i in line.size() - 1:
		sum += line[i].distance_to(line[i + 1])
	return sum


func _add_street_clipped(line: PackedVector2Array, width: float, kind: int) -> Array:
	var out := []
	for piece: PackedVector2Array in _dry_pieces(line, width):
		out.append_array(_add_street_unblocked(piece, width, kind))
	return out


func _add_street_unblocked(line: PackedVector2Array, width: float, kind: int) -> Array:
	var pieces := []
	var run := PackedVector2Array()
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var d := b - a
		var length := d.length()
		var mid := (a + b) * 0.5
		var half := Vector2(length * 0.5, width * 0.5 + 1.0)
		var blocked := length > 0.01 and (_hits_kind(mid, d / length, half, BOX_BUILDING) or _hits_kind(mid, d / length, half, BOX_CLOSE))
		if blocked:
			if run.size() >= 2:
				pieces.append(run)
			run = PackedVector2Array()
			continue
		if run.is_empty():
			run.append(a)
		run.append(b)
	if run.size() >= 2:
		pieces.append(run)
	# Stubs left between buildings lead nowhere; leave them out.
	pieces = pieces.filter(func(pc: PackedVector2Array) -> bool: return _line_length(pc) >= MIN_PIECE)
	for piece in pieces:
		_add_street(piece, width, kind)
	return pieces


static func _line_length(line: PackedVector2Array) -> float:
	var l := 0.0
	for i in line.size() - 1:
		l += line[i].distance_to(line[i + 1])
	return l


func _block_box(c: Vector2, u: Vector2, half: Vector2, kind := BOX_OTHER) -> void:
	_add_box(c, u.normalized(), half, kind)


func _add_box(c: Vector2, u: Vector2, half: Vector2, kind: int) -> void:
	var i := _ob_c.size()
	_ob_k.append(kind)
	_ob_c.append(c)
	_ob_u.append(u)
	_ob_h.append(half)
	var r := half.length()
	for gx in range(floori((c.x - r) / CELL), floori((c.x + r) / CELL) + 1):
		for gz in range(floori((c.y - r) / CELL), floori((c.y + r) / CELL) + 1):
			var key := Vector2i(gx, gz)
			if not _grid.has(key):
				_grid[key] = PackedInt32Array()
			var list: PackedInt32Array = _grid[key]
			list.append(i)
			_grid[key] = list


## True if the box overlaps anything placed so far, except boxes of kind `ignore`.
func _hits(c: Vector2, u: Vector2, half: Vector2, ignore := -1) -> bool:
	var r := half.length()
	for gx in range(floori((c.x - r) / CELL), floori((c.x + r) / CELL) + 1):
		for gz in range(floori((c.y - r) / CELL), floori((c.y + r) / CELL) + 1):
			for i in _grid.get(Vector2i(gx, gz), PackedInt32Array()):
				if _ob_k[i] != ignore and _overlap(c, u, half, _ob_c[i], _ob_u[i], _ob_h[i]):
					return true
	return false


## True if the box overlaps a box of kind `kind`.
func _hits_kind(c: Vector2, u: Vector2, half: Vector2, kind: int) -> bool:
	var r := half.length()
	for gx in range(floori((c.x - r) / CELL), floori((c.x + r) / CELL) + 1):
		for gz in range(floori((c.y - r) / CELL), floori((c.y + r) / CELL) + 1):
			for i in _grid.get(Vector2i(gx, gz), PackedInt32Array()):
				if _ob_k[i] == kind and _overlap(c, u, half, _ob_c[i], _ob_u[i], _ob_h[i]):
					return true
	return false


## Separating-axis test for two boxes (centre, unit x axis, half size).
static func _overlap(ca: Vector2, ua: Vector2, ha: Vector2, cb: Vector2, ub: Vector2, hb: Vector2) -> bool:
	var d := cb - ca
	if d.length_squared() > (ha.length() + hb.length()) ** 2:
		return false
	var va := Vector2(-ua.y, ua.x)
	var vb := Vector2(-ub.y, ub.x)
	for axis: Vector2 in [ua, va, ub, vb]:
		var ra := ha.x * absf(ua.dot(axis)) + ha.y * absf(va.dot(axis))
		var rb := hb.x * absf(ub.dot(axis)) + hb.y * absf(vb.dot(axis))
		if absf(d.dot(axis)) > ra + rb:
			return false
	return true


# --- Lines ----------------------------------------------------------------------------------------

## A road that starts at `from`, heads along `dir` for `length` meters and wanders a little.
## The roads this place's plan draws itself (Roads.through), in local coordinates from the centre
## out to `extent` meters away.
func _link_lines(s: Dictionary, extent: float) -> Array:
	var out := []
	if _heights == null or _heights.roads == null:
		return out
	for l in _heights.roads.through(s):
		var path: PackedVector2Array = l[1]
		var local := PackedVector2Array()
		for i in path.size():
			var q := path[i] - center
			if q.length() >= extent:
				if i > 0:
					var prev := local[local.size() - 1]
					var t := (extent - prev.length()) / maxf(q.length() - prev.length(), 0.001)
					local.append(prev.lerp(q, clampf(t, 0.0, 1.0)))
				break
			local.append(q)
		if local.size() >= 2:
			out.append(local)
	return out


## The street a hamlet or village grows along: in along its first road, out along its second (or
## straight on when it has only one road, or a wandering lane with none). Returns [line, distance
## along it to the centre, direction of the first road].
func _through_line(s: Dictionary, extent: float, dir: Vector2, step: float, bend: float) -> Array:
	var lines := _link_lines(s, extent)
	if lines.is_empty():
		return [_wander_line(-dir * extent, dir, extent * 2.0, step, bend), extent, dir]
	var first: PackedVector2Array = lines[0]
	var out_dir := first[first.size() - 1].normalized()
	var line := first.duplicate()
	line.reverse()
	var mid := lane_length(line)
	var second: PackedVector2Array
	if lines.size() > 1:
		second = lines[1]
	else:
		second = _wander_line(Vector2.ZERO, -out_dir, extent, step, bend)
	for i in range(1, second.size()):
		line.append(second[i])
	return [line, mid, -out_dir]


func _wander_line(from: Vector2, dir: Vector2, length: float, step: float, bend: float) -> PackedVector2Array:
	var pts := PackedVector2Array([from])
	var p := from
	var a := dir.angle()
	var drift := 0.0
	var n := maxi(int(length / step), 1)
	for i in n:
		drift = clampf(drift + _rng.randf_range(-bend, bend), -bend * 3.0, bend * 3.0)
		p += Vector2.from_angle(a + drift) * (length / n)
		pts.append(p)
	return pts


func _circle(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n + 1:
		pts.append(c + Vector2.from_angle(TAU * i / n) * r)
	return pts


static func lane_length(line: PackedVector2Array) -> float:
	var total := 0.0
	for i in line.size() - 1:
		total += line[i].distance_to(line[i + 1])
	return total


## [point, unit direction] at `s` meters along the line (clamped to its ends).
static func _point_at(line: PackedVector2Array, s: float) -> Array:
	s = maxf(s, 0.0)
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var seg := a.distance_to(b)
		if s <= seg or i == line.size() - 2:
			var d := (b - a) / maxf(seg, 0.001)
			return [a + d * minf(s, seg), d]
		s -= seg
	return [line[0], Vector2.RIGHT]


## The part of a line between distances s0 and s1 along it.
static func _sub_line(line: PackedVector2Array, s0: float, s1: float) -> PackedVector2Array:
	var total := lane_length(line)
	s0 = clampf(s0, 0.0, total)
	s1 = clampf(s1, 0.0, total)
	var out := PackedVector2Array([_point_at(line, s0)[0]])
	var walked := 0.0
	for i in line.size() - 1:
		walked += line[i].distance_to(line[i + 1])
		if walked > s0 and walked < s1:
			out.append(line[i + 1])
	out.append(_point_at(line, s1)[0])
	return out
