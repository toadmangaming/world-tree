class_name Roads
extends RefCounted
## Roads between the generated settlements. Pure data and thread-safe, like Settlements.
##
## Each settlement picks a few others to link to (its "choices"): one step toward the nearest bigger
## place (the next place on the way, or that place itself), plus a neighbour of its own size
## (villages and towns one, cities two; hamlets none). Every road is somebody's choice, so the roads near any
## place can be found by asking the settlements around it. A road's path is the same whoever asks:
## a gently winding line from one centre to the other, every SPACING meters.
##
## Inside a settlement the town plan draws the first few roads as its own main streets (they use the
## exact same path, see through()); RoadStreamer draws the rest of every road outside.

const SPACING := 40.0
const PEERS := [0, 1, 1, 2]  ## Same-size neighbours each tier links to.
const PEER_RANGE := [4000.0, 7000.0, 40000.0, 300000.0]
const PARENT_RANGE := [7000.0, 20000.0, 80000.0, 0.0]  ## How far each looks for a bigger place.
const THROUGH := [2, 3, 6, 8]  ## Roads a settlement's plan turns into its own main streets.
const WIDTH := [3.0, 4.5, 6.5, 8.0]  ## By the smaller end's tier.
const HOME_KEEP := 2500.0  ## No road comes closer than this to the spawn (the valley stays wild).
const BEND := 1500.0
const DETOUR := 1.25  ## A road may go by way of another place if that adds at most this much.  ## Meters from each end over which a road's winding fades in.

## Thornwick (the hand-made village by the tree) is not a generated place, but its road runs off the
## west edge of the valley; it joins the network there, heading for the nearest village to the west.
const THORNWICK := "thornwick"
const THORNWICK_DIR := Vector2(-0.983, 0.181)  ## Along the valley road's last stretch, westward.
const THORNWICK_LEAD := 300.0  ## Meters it keeps that line before winding toward its goal.
const THORNWICK_SEARCH := 8000.0

var thornwick := {"id": THORNWICK, "tier": Settlements.HAMLET, "pos": Vector2(-196.0, -20.0), "people": 55,
	"radius": 0.0, "core": 0.0, "name": "Thornwick", "capital": false, "seed": 0}
var _settlements: Settlements
var _heights: WorldHeight
var _mutex := Mutex.new()
var _choices := {}  ## Settlement id -> Array of settlement dicts it links to.
var _paths := {}  ## "a:b" (a < b) -> PackedVector2Array from a to b, or an empty array if no road.
var _links := {}  ## Settlement id -> Array of [other, path from this one] (all its roads).


func setup(heights: WorldHeight, settlements: Settlements) -> void:
	_heights = heights
	_settlements = settlements


## Every road of `s`, as [other settlement, path from s to it], most important first: bigger places,
## then nearer ones. The first THROUGH[tier] are drawn by s's own plan inside its land.
func links_of(s: Dictionary) -> Array:
	var id: String = s["id"]
	_mutex.lock()
	var have: Variant = _links.get(id)
	_mutex.unlock()
	if have != null:
		return have
	var others := {}
	for o in _choose(s):
		others[o["id"]] = o
	# Smaller or same-size places nearby that chose s.
	var p: Vector2 = s["pos"]
	var tier: int = s["tier"]
	for t in tier + 1:
		var look: float = PEER_RANGE[t] if t == tier else PARENT_RANGE[t]
		for o in _of_tier_near(p, look, t):
			if o["tier"] != t or o["id"] == id or others.has(o["id"]):
				continue
			for c in _choose(o):
				if c["id"] == id:
					others[o["id"]] = o
					break
	if id != THORNWICK:
		for t in _choose(thornwick):
			if t["id"] == id:
				others[THORNWICK] = thornwick
	var list := []
	for oid in others:
		var o: Dictionary = others[oid]
		var path := path_between(s, o)
		if not path.is_empty():
			list.append([o, path])
	list.sort_custom(func(a: Array, b: Array) -> bool:
		if a[0]["tier"] != b[0]["tier"]:
			return a[0]["tier"] > b[0]["tier"]
		return p.distance_squared_to(a[0]["pos"]) < p.distance_squared_to(b[0]["pos"]))
	_mutex.lock()
	_links[id] = list
	_mutex.unlock()
	return list


## The roads `s`'s plan draws as main streets: [other, path from s] for the first THROUGH[tier].
func through(s: Dictionary) -> Array:
	var all := links_of(s)
	return all.slice(0, mini(all.size(), THROUGH[s["tier"]]))


## How far from `s`'s centre its plan draws the road to `other` (RoadStreamer starts there), or
## where the road stops at the edge of s's land if the plan doesn't draw it.
func inner_end(s: Dictionary, other_id: String) -> float:
	if s["id"] == THORNWICK:
		return 0.0  # The valley road (Terrain) ends exactly where this one starts.
	var ts := through(s)
	for l in ts:
		if l[0]["id"] == other_id:
			return plan_extent(s)
	return float(s["radius"])


## How far out a settlement's plan draws its main roads.
static func plan_extent(s: Dictionary) -> float:
	match s["tier"]:
		Settlements.HAMLET:
			return float(s["core"]) + 120.0
		Settlements.VILLAGE:
			return float(s["radius"]) + 80.0
	return float(s["radius"]) * 1.05


static func width_of(a: Dictionary, b: Dictionary) -> float:
	return WIDTH[mini(a["tier"], b["tier"])]


## Every road with some part inside `rect`, as [a, b, path from a to b]; each road once.
func in_rect(rect: Rect2) -> Array:
	var out := []
	var seen := {}
	var c := rect.get_center()
	var half := rect.size.length() * 0.5
	for t in 4:
		for s in _of_tier_near(c, half + maxf(PEER_RANGE[t], PARENT_RANGE[t]), t):
			if s["tier"] != t:
				continue
			for o in _choose(s):
				var key := _key(s, o)
				if seen.has(key):
					continue
				seen[key] = true
				if not _may_touch(s, o, rect):
					continue
				var path := path_between(s, o)
				if not path.is_empty() and _touches(path, rect):
					out.append([s, o, path])
	for o in _choose(thornwick):
		if not seen.has(_key(thornwick, o)) and _may_touch(thornwick, o, rect):
			var path := path_between(thornwick, o)
			if not path.is_empty() and _touches(path, rect):
				out.append([thornwick, o, path])
	return out


## False when the road between a and b can't come near `rect` however it winds (cheap, no path).
static func _may_touch(a: Dictionary, b: Dictionary, rect: Rect2) -> bool:
	var pa: Vector2 = a["pos"]
	var pb: Vector2 = b["pos"]
	var wind := minf(pa.distance_to(pb) * 0.05, 700.0) + SPACING * 2.0
	return Rect2(pa.min(pb), (pb - pa).abs()).grow(wind).intersects(rect)


## The path from a's centre to b's, or an empty array when there is no road (it would cross the sea
## or run through the home valley).
func path_between(a: Dictionary, b: Dictionary) -> PackedVector2Array:
	var key := _key(a, b)
	_mutex.lock()
	var have: Variant = _paths.get(key)
	_mutex.unlock()
	var path: PackedVector2Array
	if have != null:
		path = have
	else:
		path = _make_path(a, b) if String(a["id"]) < String(b["id"]) else _make_path(b, a)
		if path.size() >= 2:
			path = Bridges.ashore(_heights, path, width_of(a, b))
		_mutex.lock()
		_paths[key] = path
		_mutex.unlock()
	if path.is_empty() or String(a["id"]) < String(b["id"]):
		return path
	var rev := path.duplicate()
	rev.reverse()
	return rev


# --- Inside ---------------------------------------------------------------------------------------

static func _key(a: Dictionary, b: Dictionary) -> String:
	var x: String = a["id"]
	var y: String = b["id"]
	return x + ":" + y if x < y else y + ":" + x


## The settlements `s` itself links to.
func _choose(s: Dictionary) -> Array:
	var id: String = s["id"]
	_mutex.lock()
	var have: Variant = _choices.get(id)
	_mutex.unlock()
	if have != null:
		return have
	var tier: int = s["tier"]
	var p: Vector2 = s["pos"]
	var picks := []
	if id == THORNWICK:
		var target := _thornwick_target()
		if not target.is_empty():
			picks.append(target)
		_mutex.lock()
		_choices[id] = picks
		_mutex.unlock()
		return picks
	if tier < Settlements.CITY:
		# Head for the nearest bigger place, by way of the nearest place on the way there (the
		# way a village's road joins the next village's on its way to market).
		var goal := {}
		for o in _of_tier_near(p, PARENT_RANGE[tier], tier + 1):
			goal = o
			break
		if not goal.is_empty():
			var g: Vector2 = goal["pos"]
			var direct := p.distance_to(g)
			var step := goal
			for o in _of_tier_near(p, direct, maxi(tier, Settlements.VILLAGE)):
				if o["id"] == id:
					continue
				var op: Vector2 = o["pos"]
				if op.distance_to(g) < direct - 200.0 and p.distance_to(op) + op.distance_to(g) < direct * DETOUR:
					step = o
					break
			picks.append(step)
	var peers: int = PEERS[tier]
	if picks.is_empty():
		peers += 1  # Nothing bigger in range: link to one more neighbour instead.
	for o in _of_tier_near(p, PEER_RANGE[tier], tier):
		if peers <= 0:
			break
		if o["id"] != id and o["tier"] == tier:
			picks.append(o)
			peers -= 1
	_mutex.lock()
	_choices[id] = picks
	_mutex.unlock()
	return picks


## The nearest village or bigger place out to the west of the valley, where Thornwick's road goes.
func _thornwick_target() -> Dictionary:
	var p: Vector2 = thornwick["pos"]
	for o in _of_tier_near(p, THORNWICK_SEARCH, Settlements.VILLAGE):
		var d: Vector2 = (o["pos"] - p).normalized()
		if d.dot(THORNWICK_DIR) > 0.5:
			return o
	return {}


## Settlements of at least `min_tier` within `radius` of `p`, nearest first. Only looks in the
## lattices that can hold them, so wide searches for cities stay cheap.
func _of_tier_near(p: Vector2, radius: float, min_tier: int) -> Array:
	var found := []
	for cap in _settlements.capitals():
		if p.distance_to(cap["pos"]) < radius:
			found.append(cap)
	var lattices := [Settlements.CITY, Settlements.TOWN, Settlements.VILLAGE]
	for lattice in lattices:
		if lattice == Settlements.VILLAGE and min_tier > Settlements.VILLAGE:
			continue
		if lattice < min_tier:
			continue
		var size := Settlements._cell_size(lattice)
		for cx in range(floori((p.x - radius) / size), floori((p.x + radius) / size) + 1):
			for cz in range(floori((p.y - radius) / size), floori((p.y + radius) / size) + 1):
				var s := _settlements.cell(Vector2i(cx, cz), lattice)
				if s.is_empty() or s["tier"] < min_tier or p.distance_to(s["pos"]) >= radius:
					continue
				found.append(s)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return p.distance_squared_to(a["pos"]) < p.distance_squared_to(b["pos"]))
	return found


func _make_path(a: Dictionary, b: Dictionary) -> PackedVector2Array:
	if a["id"] == THORNWICK or b["id"] == THORNWICK:
		# Thornwick's road leaves the valley along its own line for a while, then winds on.
		var other: Dictionary = b if a["id"] == THORNWICK else a
		var start: Vector2 = thornwick["pos"]
		var lead := start + THORNWICK_DIR * THORNWICK_LEAD
		var out := PackedVector2Array([start])
		out.append_array(_wind(lead, other["pos"], _key(a, b), false))
		if a["id"] != THORNWICK:
			out.reverse()
		return out if out.size() > 2 else PackedVector2Array()
	return _wind(a["pos"], b["pos"], _key(a, b), true)


func _wind(pa: Vector2, pb: Vector2, key: String, keep_home: bool) -> PackedVector2Array:
	var length := pa.distance_to(pb)
	if length < 1.0:
		return PackedVector2Array()
	var dir := (pb - pa) / length
	var side := Vector2(-dir.y, dir.x)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var amp := minf(length * 0.05, 700.0)
	var f1 := maxf(length / 9000.0, 1.0)
	var f2 := f1 * rng.randf_range(2.3, 3.1)
	var p1 := rng.randf() * TAU
	var p2 := rng.randf() * TAU
	var n := maxi(int(length / SPACING), 2)
	var out := PackedVector2Array()
	out.resize(n + 1)
	var water := _heights.water_level
	var keep2 := HOME_KEEP * HOME_KEEP
	for i in n + 1:
		var t := float(i) / n
		var along := t * length
		var fade := smoothstep(0.0, BEND, along) * smoothstep(0.0, BEND, length - along)
		var wave := 0.7 * sin(TAU * f1 * t + p1) + 0.3 * sin(TAU * f2 * t + p2)
		var q := pa + dir * along + side * (wave * amp * fade)
		if keep_home and q.length_squared() < keep2:
			return PackedVector2Array()
		if i % 4 == 0 and _heights.height_at(q.x, q.y) < water + 0.3:
			return PackedVector2Array()
		out[i] = q
	return out


static func _touches(path: PackedVector2Array, rect: Rect2) -> bool:
	var g := rect.grow(SPACING)
	var lo := path[0]
	var hi := path[0]
	for q in path:
		lo = lo.min(q)
		hi = hi.max(q)
	if not g.intersects(Rect2(lo, hi - lo)):
		return false
	for q in path:
		if g.has_point(q):
			return true
	return false


# --- Keeping trees off the roads ------------------------------------------------------------------

const CLEAR_CELL := 32.0

## Road pieces inside `rect`, bucketed by CLEAR_CELL squares, for is_on_road. Each piece is
## [a, b, half width + margin].
func clearance(rect: Rect2, margin: float, home_only := false) -> Dictionary:
	var grid := {}
	var roads := []
	if home_only:  # Near home only Thornwick's road comes this close.
		for o in _choose(thornwick):
			var path := path_between(thornwick, o)
			if not path.is_empty() and _touches(path, rect):
				roads.append([thornwick, o, path])
	else:
		roads = in_rect(rect)
	for r in roads:
		var hw: float = width_of(r[0], r[1]) * 0.5 + margin
		var path: PackedVector2Array = r[2]
		var g := rect.grow(hw + SPACING)
		for i in path.size() - 1:
			var a := path[i]
			var b := path[i + 1]
			if not g.has_point(a) and not g.has_point(b):
				continue
			var lo := a.min(b) - Vector2(hw, hw)
			var hi := a.max(b) + Vector2(hw, hw)
			for cx in range(floori(lo.x / CLEAR_CELL), floori(hi.x / CLEAR_CELL) + 1):
				for cz in range(floori(lo.y / CLEAR_CELL), floori(hi.y / CLEAR_CELL) + 1):
					var key := Vector2i(cx, cz)
					if not grid.has(key):
						grid[key] = []
					grid[key].append([a, b, hw])
	return grid


static func is_on_road(grid: Dictionary, x: float, z: float) -> bool:
	var pieces: Variant = grid.get(Vector2i(floori(x / CLEAR_CELL), floori(z / CLEAR_CELL)))
	if pieces == null:
		return false
	var p := Vector2(x, z)
	for piece in pieces:
		var a: Vector2 = piece[0]
		var b: Vector2 = piece[1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if p.distance_to(a + ab * t) < piece[2]:
			return true
	return false
