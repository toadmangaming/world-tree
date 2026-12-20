class_name Perception
extends RefCounted
## What the tree can see and hear: circles around every root point, the trunk and any offshoots.
## Roots never shrink, so anything once perceived stays perceived. Also used for the Death Tree's
## rot and the Spore Mother's fungus.
##
## Stored sparsely in chunks of 64 x 64 cells (2 m each, so 128 m), created only where something is
## perceived, so it costs nothing for the rest of the planet. The GPU gets a window of WINDOW meters
## around the camera, rebuilt from the chunks when it moves or something changes.

const CELL_SIZE := 2.0
const CHUNK := 64  ## Cells along a chunk side.
const CHUNK_M := CELL_SIZE * CHUNK
const WINDOW_CHUNKS := 8  ## The GPU window is 8 x 8 chunks: 1,024 m, 512 x 512 pixels.
const WINDOW := CHUNK_M * WINDOW_CHUNKS
const EDGE := 3.0  ## Meters over which sight fades out at the edge.

var chunks := {}  ## Vector2i chunk coords -> PackedByteArray of CHUNK * CHUNK values (0-255).
var image: Image
var texture: ImageTexture
var extent := 0.0  ## Farthest perceived distance from the trunk.
var window_origin := Vector2(-WINDOW * 0.5, -WINDOW * 0.5)  ## World x, z of the window's corner.
## Window coarseness: each step doubles the window's width and halves its detail, so a camera pulled
## far back (a big tree) still sees its fog. 0 = 2 m per pixel over 1,024 m.
var level := 0
var _dirty := {}  ## Chunk coords whose pixels changed since the last flush.
var _all_dirty := true
var _scroll := Vector2i.ZERO  ## Chunks the window has moved since the last flush (same level).


func _init(_unused_world_size: float = 0.0) -> void:
	var px := CHUNK * WINDOW_CHUNKS
	image = Image.create(px, px, false, Image.FORMAT_L8)
	texture = ImageTexture.create_from_image(image)


func add_circle(center: Vector3, radius: float) -> void:
	var r := radius + EDGE
	var x0 := int(floor((center.x - r) / CELL_SIZE))
	var x1 := int(floor((center.x + r) / CELL_SIZE))
	var y0 := int(floor((center.z - r) / CELL_SIZE))
	var y1 := int(floor((center.z + r) / CELL_SIZE))
	for cy in range(_chunk_of(y0), _chunk_of(y1) + 1):
		for cx in range(_chunk_of(x0), _chunk_of(x1) + 1):
			var key := Vector2i(cx, cy)
			var data: PackedByteArray = chunks.get(key, PackedByteArray())
			var fresh := data.is_empty()
			if fresh:
				data.resize(CHUNK * CHUNK)
			var changed := false
			var gx0 := maxi(x0, cx * CHUNK)
			var gx1 := mini(x1, cx * CHUNK + CHUNK - 1)
			var gy0 := maxi(y0, cy * CHUNK)
			var gy1 := mini(y1, cy * CHUNK + CHUNK - 1)
			for gy in range(gy0, gy1 + 1):
				var cz := (gy + 0.5) * CELL_SIZE - center.z
				var row := (gy - cy * CHUNK) * CHUNK - cx * CHUNK
				for gx in range(gx0, gx1 + 1):
					var dx := (gx + 0.5) * CELL_SIZE - center.x
					var v := int(clampf((r - sqrt(dx * dx + cz * cz)) / EDGE, 0.0, 1.0) * 255.0)
					var i := row + gx
					if v > data[i]:
						data[i] = v
						changed = true
			if changed:
				chunks[key] = data
				_dirty[key] = true
			elif fresh:
				pass  # Nothing landed in it; don't keep an empty chunk.
	extent = maxf(extent, Vector2(center.x, center.z).length() + radius)


static func _chunk_of(cell: int) -> int:
	return floori(float(cell) / CHUNK)


func at(pos: Vector3) -> float:
	var gx := int(floor(pos.x / CELL_SIZE))
	var gy := int(floor(pos.z / CELL_SIZE))
	var key := Vector2i(_chunk_of(gx), _chunk_of(gy))
	var data: PackedByteArray = chunks.get(key, PackedByteArray())
	if data.is_empty():
		return 0.0
	return data[(gy - key.y * CHUNK) * CHUNK + gx - key.x * CHUNK] / 255.0


func sees(pos: Vector3) -> bool:
	return at(pos) > 0.5


## Centres of every cell above `threshold`, anywhere.
func positions_above(threshold: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var t := int(threshold * 255.0)
	for key: Vector2i in chunks:
		var data: PackedByteArray = chunks[key]
		for i in data.size():
			if data[i] > t:
				@warning_ignore("integer_division")
				var gy := key.y * CHUNK + i / CHUNK
				var gx := key.x * CHUNK + i % CHUNK
				out.append(Vector3((gx + 0.5) * CELL_SIZE, 0.0, (gy + 0.5) * CELL_SIZE))
	return out


func clear() -> void:
	chunks.clear()
	_dirty.clear()
	extent = 0.0
	_all_dirty = true


func window_size() -> float:
	return WINDOW * (1 << level)


## The window level that fits a camera `distance` meters from what it looks at.
static func level_for(distance: float) -> int:
	return clampi(int(ceil(log(maxf(distance * 3.0, 1.0) / WINDOW) / log(2.0))), 0, 4)


## Moves the GPU window if `focus` has wandered near its edge or the level changed.
## Returns true if it moved.
func follow(focus: Vector3, want_level: int = 0) -> bool:
	var size := window_size()
	var center := window_origin + Vector2(size, size) * 0.5
	var step := CHUNK_M * (1 << want_level)
	if want_level == level and absf(focus.x - center.x) < step * 1.5 and absf(focus.z - center.y) < step * 1.5:
		return false
	var same_level := want_level == level
	level = want_level
	size = window_size()
	var old := window_origin
	window_origin = Vector2(round(focus.x / step) * step, round(focus.z / step) * step) - Vector2(size, size) * 0.5
	if same_level and not _all_dirty:
		# Moved at the same detail: the flush slides the old pixels over and only draws the strip
		# that came into view, instead of redrawing every chunk.
		var d := window_origin - old
		_scroll += Vector2i(int(round(d.x / CHUNK_M)), int(round(d.y / CHUNK_M)))
		var span := WINDOW_CHUNKS << level
		if absi(_scroll.x) >= span or absi(_scroll.y) >= span:
			_all_dirty = true
	else:
		_all_dirty = true
	return true


## Uploads changes to the GPU. Cheap when nothing changed.
func flush() -> void:
	if not _all_dirty and _dirty.is_empty() and _scroll == Vector2i.ZERO:
		return
	var base := Vector2i(int(round(window_origin.x / CHUNK_M)), int(round(window_origin.y / CHUNK_M)))
	var span := WINDOW_CHUNKS << level  # Chunks across the window.
	var px := CHUNK >> level  # Pixels per chunk at this level.
	var keys: Array = []
	var kept := Rect2i(0, 0, span, span)  ## Chunks (window coords) already on screen before the scroll.
	if _all_dirty:
		image.fill(Color.BLACK)
		keys = chunks.keys()
	elif _scroll != Vector2i.ZERO:
		var old := image.duplicate() as Image
		var w := image.get_width()
		var shift := _scroll * px
		image.fill(Color.BLACK)
		image.blit_rect(old, Rect2i(maxi(shift.x, 0), maxi(shift.y, 0), w - absi(shift.x), w - absi(shift.y)),
			Vector2i(maxi(-shift.x, 0), maxi(-shift.y, 0)))
		kept = Rect2i(-_scroll, Vector2i(span, span))  # Where the old window lies now.
		keys = chunks.keys()
	else:
		keys = _dirty.keys()
	for key: Vector2i in keys:
		var local := key - base
		if local.x < 0 or local.y < 0 or local.x >= span or local.y >= span:
			continue
		if _scroll != Vector2i.ZERO and not _all_dirty and kept.has_point(local) and not _dirty.has(key):
			continue  # Already on screen, slid over with the rest.
		var data: PackedByteArray = chunks.get(key, PackedByteArray())
		if data.is_empty():
			continue
		var tile := Image.create_from_data(CHUNK, CHUNK, false, Image.FORMAT_L8, data)
		if level > 0:
			tile.resize(px, px, Image.INTERPOLATE_BILINEAR)
		image.blit_rect(tile, Rect2i(0, 0, px, px), local * px)
	_dirty.clear()
	_all_dirty = false
	_scroll = Vector2i.ZERO
	texture.update(image)
