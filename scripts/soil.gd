class_name Soil
extends RefCounted
## Underground resources in 2 m cells. Water refills slowly when dry and quickly when it rains.
## Nutrients are finite deposits, so the roots have to keep spreading.
##
## Stored sparsely in chunks of 64 x 64 cells (128 m). A chunk only exists once something has
## touched it; until then its soil is exactly what the seed gives, so the rest of the planet costs
## nothing and saves hold only the chunks that changed. A cell is named by one int id that encodes
## its global cell coordinates, valid anywhere on the planet.

const CELL_SIZE := 2.0
const CHUNK := 64
const CHUNK_M := CELL_SIZE * CHUNK
const DRY_REFILL := 0.006  ## Share of missing water restored per second.
const RAIN_REFILL := 0.08
const MAX_WATER := 4.0
const MAX_NUTRIENTS := 8.0
const BIAS := 1 << 30  ## Keeps cell ids positive.
const SPAN := 1 << 31
## The original 400 m map's cell (0, 0) was at (-200, -200); noise keeps using those coordinates
## so the soil around the tree is unchanged.
const NOISE_OFFSET := 100
const RIVER_BANK := 30.0  ## Meters beyond a river's edge whose soil it waters.
const RIVER_FILL := [1.0, 0.35, 0.55]  ## Water capacity near flowing, frozen and dried-up rivers.

## One 128 m chunk of soil. A class, so its arrays are changed in place.
class Chunk:
	var water := PackedFloat32Array()
	var cap := PackedFloat32Array()
	var nutrients := PackedFloat32Array()
	## Each cell's refill stamp: water seeps back lazily, worked out from the stamp whenever the cell
	## is next read, so idle soil costs nothing however much of it there is.
	var stamp := PackedFloat64Array()
	var dirty := true  ## Changed since its root-view picture was made.
	var refill_k := 1.0  ## How fast water seeps back here compared with the valley (the biome's).

	# Access goes through methods: inside the class the arrays change in place, without a copy.
	func sync(i: int, refill: float) -> void:
		var st := stamp[i]
		if st != refill:
			water[i] = cap[i] - (cap[i] - water[i]) * exp((st - refill) * refill_k)
			stamp[i] = refill

	func sync_all(refill: float) -> void:
		for i in stamp.size():
			sync(i, refill)

	func get_water(i: int, refill: float) -> float:
		sync(i, refill)
		return water[i]

	func put_water(i: int, v: float, refill: float) -> void:
		sync(i, refill)
		water[i] = v
		dirty = true

	func put_nutrients(i: int, v: float) -> void:
		nutrients[i] = v
		dirty = true

	## Takes up to `w` water and `n` nutrients from cell `i`. Returns what it took.
	func take(i: int, w: float, n: float, refill: float) -> Vector2:
		sync(i, refill)
		var tw := minf(water[i], w)
		var tn := minf(nutrients[i], n)
		water[i] -= tw
		nutrients[i] -= tn
		dirty = true
		return Vector2(tw, tn)


var chunks := {}  ## Vector2i chunk coords -> Chunk.
var image: Image  ## R = water fill, G = nutrients, B = water capacity, for the root view's window.
var window_origin := Vector2(-512, -512)
## Where biomes come from. Without it (some tests) all soil is temperate valley soil.
var heights: WorldHeight
var _water_noise := FastNoiseLite.new()
var _nutrient_noise := FastNoiseLite.new()
var _tiles := {}  ## Chunk coords -> Image of its soil, for the root view.
var _last_key := Vector2i(1 << 30, 0)  ## The chunk used last: most lookups hit the same one.
var _last_chunk: Chunk
## Total refill so far, as -log of the share of missing water still missing. Grows with time,
## faster in rain; each cell catches up to it when it is next touched.
var _refill := 0.0
var _epoch := 0  ## Goes up when chunks are replaced (loading), so cached chunk references go stale.
var _ab_version := -2
var _ab_epoch := -1
var _ab_chunks: Array = []
var _ab_slots := PackedInt32Array()
var _ab_meters := PackedFloat32Array()


func _init(_unused_world_size: float, world_seed: int) -> void:
	_water_noise.seed = world_seed + 11
	_water_noise.frequency = 0.045
	_nutrient_noise.seed = world_seed + 23
	_nutrient_noise.frequency = 0.09
	var px := CHUNK * Perception.WINDOW_CHUNKS
	image = Image.create(px, px, false, Image.FORMAT_RGB8)


# --- Cell ids ----------------------------------------------------------------------------------

func index_at(pos: Vector3) -> int:
	return id_of(int(floor(pos.x / CELL_SIZE)), int(floor(pos.z / CELL_SIZE)))


static func id_of(gx: int, gy: int) -> int:
	return (gx + BIAS) * SPAN + (gy + BIAS)


static func cell_of(id: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(id / SPAN - BIAS, id % SPAN - BIAS)


func cell_center(id: int) -> Vector3:
	var c := cell_of(id)
	return Vector3((c.x + 0.5) * CELL_SIZE, 0.0, (c.y + 0.5) * CELL_SIZE)


## The id of the cell `dx`, `dy` cells away.
static func neighbor(id: int, dx: int, dy: int) -> int:
	return id + dx * SPAN + dy


## Every cell id within `radius` meters of `center`.
func cells_near(center: Vector3, radius: float) -> PackedInt64Array:
	var out := PackedInt64Array()
	var x0 := int(floor((center.x - radius) / CELL_SIZE))
	var x1 := int(floor((center.x + radius) / CELL_SIZE))
	var y0 := int(floor((center.z - radius) / CELL_SIZE))
	var y1 := int(floor((center.z + radius) / CELL_SIZE))
	for gy in range(y0, y1 + 1):
		for gx in range(x0, x1 + 1):
			var dx := (gx + 0.5) * CELL_SIZE - center.x
			var dz := (gy + 0.5) * CELL_SIZE - center.z
			if dx * dx + dz * dz <= radius * radius:
				out.append(id_of(gx, gy))
	return out


# --- Reading and writing cells ----------------------------------------------------------------

func water(id: int) -> float:
	return _chunk_of_id(id).get_water(_slot_of_id(id), _refill)


func water_cap(id: int) -> float:
	return _chunk_of_id(id).cap[_slot_of_id(id)]


func nutrients(id: int) -> float:
	return _chunk_of_id(id).nutrients[_slot_of_id(id)]


func set_water(id: int, value: float) -> void:
	_chunk_of_id(id).put_water(_slot_of_id(id), value, _refill)


func set_nutrients(id: int, value: float) -> void:
	_chunk_of_id(id).put_nutrients(_slot_of_id(id), value)


## Takes up to `amount` water from a cell. Returns what it took.
func take_water(id: int, amount: float) -> float:
	return _chunk_of_id(id).take(_slot_of_id(id), amount, 0.0, _refill).x


## The cell's slot inside its chunk. CHUNK is 64, so bit masks give the positive remainder.
static func _slot_of_id(id: int) -> int:
	@warning_ignore("integer_division")
	var gx := id / SPAN - BIAS
	var gy := id % SPAN - BIAS
	return (gy & (CHUNK - 1)) * CHUNK + (gx & (CHUNK - 1))


## The chunk holding a cell, generated from the seed the first time anything touches it.
func _chunk_of_id(id: int) -> Chunk:
	@warning_ignore("integer_division")
	var key := Vector2i((id / SPAN - BIAS) >> 6, (id % SPAN - BIAS) >> 6)
	if key == _last_key:
		return _last_chunk
	var ch: Chunk = chunks.get(key)
	if ch == null:
		ch = _generate(key)
		chunks[key] = ch
	_last_key = key
	_last_chunk = ch
	return ch


func _generate(key: Vector2i) -> Chunk:
	var n := CHUNK * CHUNK
	var ch := Chunk.new()
	ch.water.resize(n)
	ch.cap.resize(n)
	ch.nutrients.resize(n)
	ch.stamp.resize(n)
	ch.stamp.fill(_refill)
	var w := ch.water
	var cap := ch.cap
	var nu := ch.nutrients
	# The biome scales water and nutrients, blended between the chunk's corners so borders are soft.
	var corners := _corner_biomes(key)
	ch.refill_k = (Biomes.refill_mult(corners[0]) + Biomes.refill_mult(corners[1]) + Biomes.refill_mult(corners[2])
		+ Biomes.refill_mult(corners[3])) * 0.25
	var uniform := corners[0] == corners[1] and corners[1] == corners[2] and corners[2] == corners[3]
	var wm := Vector4(Biomes.water_cap_mult(corners[0]), Biomes.water_cap_mult(corners[1]),
		Biomes.water_cap_mult(corners[2]), Biomes.water_cap_mult(corners[3]))
	var nm := Vector4(Biomes.nutrient_mult(corners[0]), Biomes.nutrient_mult(corners[1]),
		Biomes.nutrient_mult(corners[2]), Biomes.nutrient_mult(corners[3]))
	# Rivers: banks of running water hold plenty, frozen ones little, a dry bed keeps some deep down.
	var river := PackedFloat32Array()
	if heights != null:
		var pieces := heights.rivers.pieces_in(Rect2(key.x * CHUNK_M, key.y * CHUNK_M, CHUNK_M, CHUNK_M))
		if not pieces.is_empty():
			river = heights.rivers.rasterize(pieces, key.x * CHUNK_M + CELL_SIZE * 0.5,
				key.y * CHUNK_M + CELL_SIZE * 0.5, CELL_SIZE, CHUNK, 0.0)
	for y in CHUNK:
		var fy := (y + 0.5) / CHUNK
		for x in CHUNK:
			var gx := key.x * CHUNK + x + NOISE_OFFSET
			var gy := key.y * CHUNK + y + NOISE_OFFSET
			var i := y * CHUNK + x
			var water_mult := wm.x
			var nutrient_mult := nm.x
			if not uniform:
				var fx := (x + 0.5) / CHUNK
				water_mult = lerpf(lerpf(wm.x, wm.y, fx), lerpf(wm.z, wm.w, fx), fy)
				nutrient_mult = lerpf(lerpf(nm.x, nm.y, fx), lerpf(nm.z, nm.w, fx), fy)
			var fill := (_water_noise.get_noise_2d(gx, gy) * 1.8 + 0.35) * water_mult
			if not river.is_empty() and river[i * 4] != INF:
				var near := 1.0 - smoothstep(river[i * 4 + 2] * 0.5, river[i * 4 + 2] * 0.5 + RIVER_BANK, river[i * 4])
				fill = maxf(fill, near * RIVER_FILL[int(river[i * 4 + 3])])
			cap[i] = clampf(fill, 0.05, 1.0) * MAX_WATER
			w[i] = cap[i]
			var nv := _nutrient_noise.get_noise_2d(gx, gy)
			nu[i] = (0.4 + clampf((nv - 0.2) * 5.0, 0.0, 1.0) * (MAX_NUTRIENTS - 0.4)) * nutrient_mult
	ch.water = w
	ch.cap = cap
	ch.nutrients = nu
	return ch


## Biomes at a chunk's four corners: top-left, top-right, bottom-left, bottom-right.
func _corner_biomes(key: Vector2i) -> PackedInt32Array:
	var out := PackedInt32Array([Biomes.TEMPERATE, Biomes.TEMPERATE, Biomes.TEMPERATE, Biomes.TEMPERATE])
	if heights == null:
		return out
	for c in 4:
		var x := (key.x + (c & 1)) * CHUNK_M
		var z := (key.y + (c >> 1)) * CHUNK_M
		var b := heights.biome_at(x, z)
		out[c] = Biomes.TEMPERATE if b == Biomes.SEA else b
	return out


## The biome a soil cell lies in.
func biome_of(id: int) -> int:
	if heights == null:
		return Biomes.TEMPERATE
	var c := cell_center(id)
	return heights.biome_at(c.x, c.z)


# --- Simulation --------------------------------------------------------------------------------

## Pull water and nutrients through roots. `cell_lengths` maps cell id to meters of root in it.
## Takes no more than `water_room` and `nutrient_room`. Returns (water, nutrients) taken.
## Pass the root network's `version` so the cell lookups are only redone when the roots change.
func absorb(cell_lengths: Dictionary, water_rate: float, nutrient_rate: float, delta: float,
		water_room: float, nutrient_room: float, roots_version := -1) -> Vector2:
	if roots_version < 0 or roots_version != _ab_version or _epoch != _ab_epoch:
		_ab_version = roots_version
		_ab_epoch = _epoch
		_ab_chunks.clear()
		_ab_slots.resize(cell_lengths.size())
		_ab_meters.resize(cell_lengths.size())
		var k := 0
		for id: int in cell_lengths:
			_ab_chunks.append(_chunk_of_id(id))
			_ab_slots[k] = _slot_of_id(id)
			_ab_meters[k] = cell_lengths[id]
			k += 1
	var count := _ab_chunks.size()
	var wd := water_rate * delta
	var nd := nutrient_rate * delta
	var want_w := 0.0
	var want_n := 0.0
	for k in count:
		var ch: Chunk = _ab_chunks[k]
		var s := _ab_slots[k]
		var m := _ab_meters[k]
		want_w += minf(ch.get_water(s, _refill), wd * m)
		want_n += minf(ch.nutrients[s], nd * m)
	var scale_w := 1.0 if want_w <= water_room else maxf(water_room, 0.0) / want_w
	var scale_n := 1.0 if want_n <= nutrient_room else maxf(nutrient_room, 0.0) / want_n
	var got_w := 0.0
	var got_n := 0.0
	for k in count:
		var ch: Chunk = _ab_chunks[k]
		var s := _ab_slots[k]
		var m := _ab_meters[k]
		var got := ch.take(s, minf(ch.water[s], wd * m) * scale_w, minf(ch.nutrients[s], nd * m) * scale_n, _refill)
		got_w += got.x
		got_n += got.y
	return Vector2(got_w, got_n)


## Water seeps back everywhere. Only the running total moves; cells catch up when next touched.
func regen(delta: float, raining: bool) -> void:
	var rate := minf((RAIN_REFILL if raining else DRY_REFILL) * delta, 0.999)
	_refill += -log(1.0 - rate)
	for key in chunks:
		chunks[key].dirty = true


# --- Root view window --------------------------------------------------------------------------

## Moves the soil window (always full detail) when `focus` nears its edge. Returns true if it moved.
func follow(focus: Vector3) -> bool:
	var size := Perception.WINDOW
	var center := window_origin + Vector2(size, size) * 0.5
	if absf(focus.x - center.x) < CHUNK_M * 1.5 and absf(focus.z - center.y) < CHUNK_M * 1.5:
		return false
	window_origin = Vector2(round(focus.x / CHUNK_M) * CHUNK_M, round(focus.z / CHUNK_M) * CHUNK_M) \
		- Vector2(size, size) * 0.5
	return true


## Rebuilds the root view's soil window around `window_origin` (kept in step with the fog window).
func refresh_image() -> void:
	var base := Vector2i(int(round(window_origin.x / CHUNK_M)), int(round(window_origin.y / CHUNK_M)))
	for ly in Perception.WINDOW_CHUNKS:
		for lx in Perception.WINDOW_CHUNKS:
			var key := base + Vector2i(lx, ly)
			var tile: Image = _tiles.get(key)
			var ch: Chunk = chunks.get(key)
			if tile == null or (ch != null and ch.dirty):
				tile = _make_tile(key)
				_tiles[key] = tile
				if ch != null:
					ch.dirty = false
			image.blit_rect(tile, Rect2i(0, 0, CHUNK, CHUNK), Vector2i(lx, ly) * CHUNK)
	if _tiles.size() > 400:  # Forget far-away tiles; they are cheap to make again.
		for key: Vector2i in _tiles.keys():
			var local := key - base
			if local.x < -2 or local.y < -2 or local.x > Perception.WINDOW_CHUNKS + 2 or local.y > Perception.WINDOW_CHUNKS + 2:
				_tiles.erase(key)


func _make_tile(key: Vector2i) -> Image:
	# An untouched chunk is generated just for its picture and not kept.
	var ch: Chunk = chunks.get(key)
	if ch == null:
		ch = _generate(key)
	ch.sync_all(_refill)
	var w := ch.water
	var cap := ch.cap
	var nu := ch.nutrients
	var data := PackedByteArray()
	data.resize(CHUNK * CHUNK * 3)
	for i in w.size():
		data[i * 3] = int(clampf(w[i] / MAX_WATER, 0.0, 1.0) * 255.0)
		data[i * 3 + 1] = int(clampf(nu[i] / MAX_NUTRIENTS, 0.0, 1.0) * 255.0)
		data[i * 3 + 2] = int(clampf(cap[i] / MAX_WATER, 0.0, 1.0) * 255.0)
	return Image.create_from_data(CHUNK, CHUNK, false, Image.FORMAT_RGB8, data)


# --- Saves -------------------------------------------------------------------------------------

## Only the chunks that have been touched.
func to_dict() -> Dictionary:
	var out := {}
	for key: Vector2i in chunks:
		var ch: Chunk = chunks[key]
		ch.sync_all(_refill)
		out["%d,%d" % [key.x, key.y]] = {"water": Array(ch.water), "nutrients": Array(ch.nutrients)}
	return {"chunks": out}


func from_dict(d: Dictionary) -> void:
	_epoch += 1
	chunks.clear()
	_tiles.clear()
	_last_key = Vector2i(1 << 30, 0)
	_last_chunk = null
	if d.has("chunks"):
		var saved: Dictionary = d["chunks"]
		for k: String in saved:
			var parts := k.split(",")
			var key := Vector2i(int(parts[0]), int(parts[1]))
			var ch := _generate(key)
			ch.water = PackedFloat32Array(saved[k]["water"])
			ch.nutrients = PackedFloat32Array(saved[k]["nutrients"])
			chunks[key] = ch
	elif d.has("water"):
		# Save version 2: one 200 x 200 grid over the old 400 m map.
		var w: Array = d["water"]
		var nu: Array = d["nutrients"]
		for i in w.size():
			@warning_ignore("integer_division")
			var id := id_of(i % 200 - NOISE_OFFSET, i / 200 - NOISE_OFFSET)
			set_water(id, w[i])
			set_nutrients(id, nu[i])
