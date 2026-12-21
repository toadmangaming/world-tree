class_name Rivers
extends RefCounted
## Rivers across the whole planet, from the world seed alone.
##
## A lattice of nodes (NODE m apart, jittered) covers the map. Each node drains to one of its eight
## neighbours that sits lower on the continent field, so water always runs downhill toward the
## coast and can never loop; a slowly turning noise field picks among the downhill neighbours, so
## streams wander and merge into bigger rivers. A node becomes river once enough nodes drain
## through it, and the river widens as more join. Where no neighbour is lower, the water pools in a
## lake. The climate decides how each stretch looks: flowing, frozen in the cold, and in dry lands
## gone, with now and then a dried-out bed left behind.
##
## The network is worked out per tile (TILE_NODES nodes square) with a margin around it for the
## water arriving from upstream, then cut into short pieces bucketed by CELL. Tiles are made the
## first time anything asks about that part of the world and kept; a mutex makes that safe from
## the terrain's worker threads.

enum { FLOW, FROZEN, DRY }

const NODE := 4000.0  ## Meters between lattice nodes.
const TILE_NODES := 16
const MARGIN := 34  ## Nodes of upstream catchment looked at around a tile.
const CELL := 1000.0  ## Bucket size for the river pieces.
const WIDTH_CAP := 90  ## Rivers stop widening here, so tiles that see different catchments still agree.
const MIN_COUNT := 7  ## Nodes draining through a node before it carries a river.
const PIECES := 14  ## Pieces per river stretch between two nodes.
const BED_BASE := 10.0  ## River bed height above the continent field at each node.
const HOME_CLEAR := 700.0  ## No river carves the ground this close to the spawn.
const BORDER := 3  ## Nodes outside a tile whose stretches can still reach into it.
## Node bed height below which the node is open sea. The real coast sits where the continent field
## plus the hills' average lift (~35 m) meets the water, so river beds there are about -25 m.
const SEA_BED := -25.0
const FREEZE_BELOW := 2.0  ## Average temperature (C) under which rivers and lakes are frozen over.
const DRY_BELOW := 0.26  ## Moisture under which rivers dry up.

var _heights_ref: WeakRef  ## WorldHeight owns this object, so only a weak link back (no cycle).
var _seed := 0
var _turn := FastNoiseLite.new()  ## Which way water prefers to wander.
var _dry := FastNoiseLite.new()  ## Where old riverbeds survive in dry land.
var _tiles := {}  ## Vector2i tile -> Dictionary of Vector2i cell -> PackedFloat32Array of pieces.
var _mutex := Mutex.new()
var _keep := Rect2i()  ## Cells of the tile being built; pieces outside it belong to other tiles.
## Piece layout in the bucket arrays: ax, az, bx, bz, bed_a, bed_b, width_a, width_b, state.
const STRIDE := 9


func setup(heights: WorldHeight, world_seed: int) -> void:
	_heights_ref = weakref(heights)
	_seed = world_seed
	_turn.seed = world_seed + 53
	_turn.frequency = 1.0 / 60000.0
	_turn.fractal_octaves = 2
	_dry.seed = world_seed + 59
	_dry.frequency = 1.0 / 30000.0


# --- Asking about a place -----------------------------------------------------------------------

## The river pieces whose reach (channel plus valley) touches the CELL bucket around (x, z).
func pieces_at(x: float, z: float) -> PackedFloat32Array:
	var cell := Vector2i(floori(x / CELL), floori(z / CELL))
	var tile_cells := int(NODE * TILE_NODES / CELL)
	var tile := Vector2i(floori(float(cell.x) / tile_cells), floori(float(cell.y) / tile_cells))
	return _tile(tile).get(cell, PackedFloat32Array())


func _tile(tile: Vector2i) -> Dictionary:
	_mutex.lock()
	var t: Dictionary = _tiles.get(tile, {})
	var have := _tiles.has(tile)
	_mutex.unlock()
	if have:
		return t
	# Built outside the lock so other threads keep going; two threads may build the same tile
	# at once, which only wastes a little time (the result is the same).
	t = _build_tile(tile)
	_mutex.lock()
	if _tiles.has(tile):
		t = _tiles[tile]
	else:
		_tiles[tile] = t
	_mutex.unlock()
	return t


## Every river piece that can affect ground inside `rect` (x, z, width, depth in meters), once each.
## Lets a caller sampling many points (a terrain chunk) skip the per-point lookups.
func pieces_in(rect: Rect2) -> PackedFloat32Array:
	var c0 := Vector2i(floori(rect.position.x / CELL), floori(rect.position.y / CELL))
	var c1 := Vector2i(floori(rect.end.x / CELL), floori(rect.end.y / CELL))
	if c0 == c1:
		return pieces_at(rect.position.x, rect.position.y)
	var out := PackedFloat32Array()
	var seen := {}
	var tile_cells := int(NODE * TILE_NODES / CELL)
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var tile := Vector2i(floori(float(cx) / tile_cells), floori(float(cz) / tile_cells))
			var p: PackedFloat32Array = _tile(tile).get(Vector2i(cx, cz), PackedFloat32Array())
			var i := 0
			while i < p.size():
				var key := Vector2(p[i], p[i + 1])
				if not seen.has(key):
					seen[key] = true
					out.append_array(p.slice(i, i + STRIDE))
				i += STRIDE
	return out


## For a square grid of g x g samples starting at (ox, oz), `step` apart: the nearest river at each
## sample as 4 floats (distance to centre line, bed height, width, state), distance INF where no
## river reaches. Walks each piece over only the samples near it, so it stays cheap for chunks
## with many pieces. Use apply() to turn an entry into height and surface.
func rasterize(p: PackedFloat32Array, ox: float, oz: float, step: float, g: int, detail: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(g * g * 4)
	var best := PackedFloat32Array()
	best.resize(g * g)
	best.fill(INF)
	for k in g * g:
		out[k * 4] = INF
	var i := 0
	while i < p.size():
		var wa := p[i + 6]
		var wb := p[i + 7]
		var w_max := maxf(wa, wb)
		if w_max * 3.0 < detail:
			i += STRIDE
			continue
		var ax := p[i]
		var az := p[i + 1]
		var bx := p[i + 2]
		var bz := p[i + 3]
		var reach := w_max * 0.5 + valley_width(w_max)
		var x0 := maxi(int(floor((minf(ax, bx) - reach - ox) / step)), 0)
		var x1 := mini(int(ceil((maxf(ax, bx) + reach - ox) / step)), g - 1)
		var z0 := maxi(int(floor((minf(az, bz) - reach - oz) / step)), 0)
		var z1 := mini(int(ceil((maxf(az, bz) + reach - oz) / step)), g - 1)
		var dx := bx - ax
		var dz := bz - az
		var inv_len2 := 1.0 / maxf(dx * dx + dz * dz, 0.001)
		for zi in range(z0, z1 + 1):
			var z := oz + zi * step
			for xi in range(x0, x1 + 1):
				var x := ox + xi * step
				if x * x + z * z < HOME_CLEAR * HOME_CLEAR:
					continue
				var t := clampf(((x - ax) * dx + (z - az) * dz) * inv_len2, 0.0, 1.0)
				var ex := ax + dx * t - x
				var ez := az + dz * t - z
				var d := sqrt(ex * ex + ez * ez)
				var w := lerpf(wa, wb, t)
				var r := d - w * 0.5 - valley_width(w)
				var k := zi * g + xi
				if r < 0.0 and r < best[k]:
					best[k] = r
					out[k * 4] = d
					out[k * 4 + 1] = lerpf(p[i + 4], p[i + 5], t)
					out[k * 4 + 2] = w
					out[k * 4 + 3] = p[i + 8]
		i += STRIDE
	return out


## One rasterize() entry applied to ground height `h`: (carved height, river surface 0..1, state).
func apply(r: PackedFloat32Array, k: int, h: float, detail: float) -> Vector3:
	var d := r[k * 4]
	if d == INF:
		return Vector3(h, 0.0, 0.0)
	var info := Vector4(d, r[k * 4 + 1], r[k * 4 + 2], r[k * 4 + 3])
	var edge := maxf(detail, 1.5)
	var half := info.z * 0.5
	return Vector3(_carved(info, h), 1.0 - smoothstep(half - edge, half + edge, d), info.w)


## Like apply(), for the ground shader: (carved height, metres from the channel's edge (negative
## in the water), state, half width). Half width is 0 where no river is near.
func bank(r: PackedFloat32Array, k: int, h: float) -> Vector4:
	var d := r[k * 4]
	if d == INF:
		return Vector4(h, 0.0, 0.0, 0.0)
	var info := Vector4(d, r[k * 4 + 1], r[k * 4 + 2], r[k * 4 + 3])
	var half := info.z * 0.5
	return Vector4(_carved(info, h), clampf(d - half, -40.0, 40.0), info.w, maxf(half, 0.01))


## Ground height and river surface at (x, z) from pieces already gathered with pieces_in:
## (carved height, river surface 0..1, state). Same result as carve() and surface_at().
func sample(p: PackedFloat32Array, x: float, z: float, h: float, detail: float) -> Vector3:
	if p.is_empty() or x * x + z * z < HOME_CLEAR * HOME_CLEAR:
		return Vector3(h, 0.0, 0.0)
	var info := _nearest(p, x, z, detail)
	if info.x == INF:
		return Vector3(h, 0.0, 0.0)
	var edge := maxf(detail, 1.5)
	var half := info.z * 0.5
	return Vector3(_carved(info, h), 1.0 - smoothstep(half - edge, half + edge, info.x), info.w)


## Carves river channels and valleys into ground height `h` at (x, z). Rivers narrower than about
## `detail` meters (a terrain chunk's vertex spacing) are skipped so far terrain does not alias.
func carve(x: float, z: float, h: float, detail: float = 0.0) -> float:
	if x * x + z * z < HOME_CLEAR * HOME_CLEAR:
		return h
	var p := pieces_at(x, z)
	if p.is_empty():
		return h
	var info := _nearest(p, x, z, detail)
	if info.x == INF:
		return h
	return _carved(info, h)


func _carved(info: Vector4, h: float) -> float:
	var d := info.x
	var bed := info.y
	var half := info.z * 0.5
	var bank := 1.2 if int(info.w) != DRY else 0.5
	# The channel is always at the bed, so the water only ever runs downhill; where the land is
	# lower than the river, the banks rise gently into a levee.
	if d < half:
		return bed
	var valley := half + clampf(absf(h - bed) * 4.0, info.z * 2.0 + 40.0, valley_width(info.z))
	if d >= valley:
		return h
	return lerpf(bed + bank, h, smoothstep(half, valley, d))


## (how much of this point is river surface 0..1, state) for ground colours. x < 0: no river.
func surface_at(x: float, z: float, detail: float = 0.0) -> Vector2:
	if x * x + z * z < HOME_CLEAR * HOME_CLEAR:
		return Vector2(-1, 0)
	var p := pieces_at(x, z)
	if p.is_empty():
		return Vector2(-1, 0)
	var info := _nearest(p, x, z, detail)
	if info.x == INF:
		return Vector2(-1, 0)
	var half := info.z * 0.5
	var edge := maxf(detail, 1.5)
	return Vector2(1.0 - smoothstep(half - edge, half + edge, info.x), info.w)


## Distance (m) to the nearest river channel edge's centre line, with its width and state; INF if none.
func nearest(x: float, z: float) -> Vector4:
	var p := pieces_at(x, z)
	if p.is_empty():
		return Vector4(INF, 0, 0, 0)
	return _nearest(p, x, z, 0.0)


## The farthest a river's valley can reach beyond its channel (deep cuts get wider valleys).
static func valley_width(width: float) -> float:
	return width * 2.0 + 300.0


## Nearest piece: (distance to centre line, bed height there, width there, state).
func _nearest(p: PackedFloat32Array, x: float, z: float, detail: float) -> Vector4:
	var best := Vector4(INF, 0, 0, 0)
	var best_reach := INF
	var i := 0
	var n := p.size()
	while i < n:
		if maxf(p[i + 6], p[i + 7]) * 3.0 < detail:
			i += STRIDE
			continue
		var ax := p[i]
		var az := p[i + 1]
		var dx := p[i + 2] - ax
		var dz := p[i + 3] - az
		var len2 := dx * dx + dz * dz
		var t := clampf(((x - ax) * dx + (z - az) * dz) / maxf(len2, 0.001), 0.0, 1.0)
		var ex := ax + dx * t - x
		var ez := az + dz * t - z
		var d := sqrt(ex * ex + ez * ez)
		var w := lerpf(p[i + 6], p[i + 7], t)
		# Compare by how deep into its own valley the point is, so a wide river wins over a nearby creek.
		var reach := d - w * 0.5 - valley_width(w)
		if reach < best_reach:
			best_reach = reach
			best = Vector4(d, lerpf(p[i + 4], p[i + 5], t), w, p[i + 8])
		i += STRIDE
	if best_reach >= 0.0:
		return Vector4(INF, 0, 0, 0)
	return best


# --- Building a tile ----------------------------------------------------------------------------

func _node_pos(i: int, j: int) -> Vector2:
	var hsh := hash(Vector3i(i, j, _seed))
	var jx := float(hsh & 1023) / 1023.0 - 0.5
	var jz := float((hsh >> 10) & 1023) / 1023.0 - 0.5
	return Vector2((i + 0.5 + jx * 0.7) * NODE, (j + 0.5 + jz * 0.7) * NODE)


func _build_tile(tile: Vector2i) -> Dictionary:
	var _heights: WorldHeight = _heights_ref.get_ref()
	var size := TILE_NODES + MARGIN * 2
	var i0 := tile.x * TILE_NODES - MARGIN
	var j0 := tile.y * TILE_NODES - MARGIN
	var count := size * size
	var pos := PackedVector2Array()
	var pot := PackedFloat32Array()  # Continent field: water runs from high to low.
	var bed := PackedFloat32Array()
	pos.resize(count)
	pot.resize(count)
	bed.resize(count)
	for j in size:
		for i in size:
			var k := j * size + i
			var p := _node_pos(i0 + i, j0 + j)
			pos[k] = p
			var dir := WorldHeight._direction(p.x, p.y)
			pot[k] = _heights.continent_field(dir)
			bed[k] = _heights.continent_height(dir) + BED_BASE
	# Where each node drains: the downhill neighbour best lined up with the wander field.
	var down := PackedInt32Array()
	down.resize(count)
	for j in size:
		for i in size:
			var k := j * size + i
			down[k] = -1
			if bed[k] < SEA_BED:
				continue  # Sea: the river has arrived.
			var turn := _turn.get_noise_2d(pos[k].x, pos[k].y) * TAU
			var want := Vector2(cos(turn), sin(turn))
			var best := -INF
			for dj in range(-1, 2):
				for di in range(-1, 2):
					if di == 0 and dj == 0:
						continue
					var ni := i + di
					var nj := j + dj
					if ni < 0 or nj < 0 or ni >= size or nj >= size:
						continue
					var nk := nj * size + ni
					var drop := pot[k] - pot[nk]
					if drop <= 0.0:
						continue
					var step := pos[nk] - pos[k]
					var score := drop / step.length() * (1.6 + want.dot(step.normalized()))
					if score > best:
						best = score
						down[k] = nk
	# How many nodes drain through each: walk from high to low, passing counts downstream.
	var order := range(count)
	order.sort_custom(func(a, b): return pot[a] > pot[b])
	var flow := PackedInt32Array()
	flow.resize(count)
	flow.fill(1)
	var main_up := PackedInt32Array()  # The biggest stream arriving at each node, for smooth curves.
	main_up.resize(count)
	main_up.fill(-1)
	for k: int in order:
		var d := down[k]
		if d >= 0:
			flow[d] += flow[k]
			# Biggest arriving stream, judged on capped flow with a fixed tie-break, so tiles that
			# see different amounts of the far upstream still pick the same one.
			var m := main_up[d]
			if m < 0:
				main_up[d] = k
			else:
				var fk := mini(flow[k], WIDTH_CAP)
				var fm := mini(flow[m], WIDTH_CAP)
				if fk > fm or (fk == fm and pot[k] > pot[m]):
					main_up[d] = k
	# Cut the river stretches that start inside this tile into pieces, then bucket them.
	var cells := {}
	var tile_cells := int(NODE * TILE_NODES / CELL)
	_keep = Rect2i(tile * tile_cells, Vector2i(tile_cells, tile_cells))
	for j in range(MARGIN - BORDER, MARGIN + TILE_NODES + BORDER):
		for i in range(MARGIN - BORDER, MARGIN + TILE_NODES + BORDER):
			var k := j * size + i
			if flow[k] < MIN_COUNT:
				continue
			var d := down[k]
			if d < 0:
				if bed[k] >= SEA_BED:
					_add_lake(cells, pos[k], bed[k], flow[k], hash(Vector2i(i0 + i, j0 + j)))
				continue
			var a := pos[k]
			var b := pos[d]
			var mid := (a + b) * 0.5
			var climate := _heights.climate_of(WorldHeight._direction(mid.x, mid.y), mid.x, mid.y,
				maxf((bed[k] + bed[d]) * 0.5, 0.0))
			var state := FLOW
			var dry_keep := 1.0
			if climate.x < FREEZE_BELOW:
				state = FROZEN
			elif climate.y < DRY_BELOW:
				# Dry land: no running water, only now and then a dried-out bed.
				# Kept in long runs (a slow noise), so old beds trail on for a while before fading out.
				if _dry.get_noise_2d(mid.x, mid.y) < 0.15:
					continue
				state = DRY
				dry_keep = 0.6
			var before: Vector2 = pos[main_up[k]] if main_up[k] >= 0 else a - (b - a)
			var after: Vector2 = pos[down[d]] if down[d] >= 0 else b + (b - a)
			var wa := river_width(flow[k]) * dry_keep
			var wb := river_width(flow[d] if bed[d] >= SEA_BED else flow[k]) * dry_keep
			_add_stretch(cells, before, a, b, after, bed[k], bed[d], wa, wb, state, hash(Vector2i(i0 + i, j0 + j)))
	return cells


static func river_width(nodes: int) -> float:
	return 4.0 + 8.0 * sqrt(float(mini(nodes, WIDTH_CAP)))


## One stretch from node a to node b: a smooth curve (Catmull-Rom through the neighbours) with
## gentle meanders that vanish at the nodes so stretches join without kinks.
func _add_stretch(cells: Dictionary, p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, bed_a: float,
		bed_b: float, wa: float, wb: float, state: int, h: int) -> void:
	var length := p1.distance_to(p2)
	var amp := length * 0.05 * (0.6 + float(h & 255) / 255.0)
	var waves := 1.0 + float((h >> 8) & 3)
	var phase := float((h >> 10) & 255) / 255.0 * TAU
	var side := (p2 - p1).orthogonal().normalized()
	var prev := p1
	var prev_t := 0.0
	for s in range(1, PIECES + 1):
		var t := float(s) / PIECES
		var q := _catmull(p0, p1, p2, p3, t)
		if s < PIECES:
			q += side * amp * sin(PI * t) * sin(TAU * waves * t + phase)
		else:
			q = p2
		_bucket(cells, PackedFloat32Array([prev.x, prev.y, q.x, q.y, lerpf(bed_a, bed_b, prev_t),
			lerpf(bed_a, bed_b, t), lerpf(wa, wb, prev_t), lerpf(wa, wb, t), state]))
		prev = q
		prev_t = t


func _add_lake(cells: Dictionary, at: Vector2, bed: float, nodes: int, k: int) -> void:
	var _heights: WorldHeight = _heights_ref.get_ref()
	var climate := _heights.climate_of(WorldHeight._direction(at.x, at.y), at.x, at.y, maxf(bed, 0.0))
	var state := FROZEN if climate.x < FREEZE_BELOW else (DRY if climate.y < DRY_BELOW else FLOW)
	var r := 120.0 + 50.0 * sqrt(float(mini(nodes, WIDTH_CAP)))
	# A lake is a short, very wide piece: the same carving and colours as a river.
	var e := Vector2(r * 0.4, 0.0).rotated(float(k % 360) * 0.0174533)
	_bucket(cells, PackedFloat32Array([at.x - e.x, at.y - e.y, at.x + e.x, at.y + e.y, bed - 2.0, bed - 2.0,
		r * 2.0, r * 2.0, state]))


func _bucket(cells: Dictionary, piece: PackedFloat32Array) -> void:
	var w := maxf(piece[6], piece[7])
	var reach := w * 0.5 + valley_width(w)
	var x0 := floori((minf(piece[0], piece[2]) - reach) / CELL)
	var x1 := floori((maxf(piece[0], piece[2]) + reach) / CELL)
	var z0 := floori((minf(piece[1], piece[3]) - reach) / CELL)
	var z1 := floori((maxf(piece[1], piece[3]) + reach) / CELL)
	for cz in range(maxi(z0, _keep.position.y), mini(z1 + 1, _keep.end.y)):
		for cx in range(maxi(x0, _keep.position.x), mini(x1 + 1, _keep.end.x)):
			var key := Vector2i(cx, cz)
			var arr: PackedFloat32Array = cells.get(key, PackedFloat32Array())
			arr.append_array(piece)
			cells[key] = arr


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)
