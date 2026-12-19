class_name Perception
extends RefCounted
## What the tree can see and hear: circles around every root point, the trunk and any offshoots.
## Roots never shrink, so anything once perceived stays perceived. Stored on the soil grid
## (2 m cells) and uploaded as a texture that darkens everything the tree can't sense.

const CELL_SIZE := 2.0
const EDGE := 3.0  ## Meters over which sight fades out at the edge.

var cells: int
var world_size: float
var value: PackedFloat32Array
var image: Image
var texture: ImageTexture
var extent := 0.0  ## Farthest perceived distance from the trunk.
var _dirty := true


func _init(p_world_size: float) -> void:
	world_size = p_world_size
	cells = int(world_size / CELL_SIZE)
	value.resize(cells * cells)
	image = Image.create(cells, cells, false, Image.FORMAT_L8)
	texture = ImageTexture.create_from_image(image)


func add_circle(center: Vector3, radius: float) -> void:
	var half := world_size * 0.5
	var r := radius + EDGE
	var x0 := maxi(int(floor((center.x - r + half) / CELL_SIZE)), 0)
	var x1 := mini(int(floor((center.x + r + half) / CELL_SIZE)), cells - 1)
	var y0 := maxi(int(floor((center.z - r + half) / CELL_SIZE)), 0)
	var y1 := mini(int(floor((center.z + r + half) / CELL_SIZE)), cells - 1)
	for y in range(y0, y1 + 1):
		var cz := y * CELL_SIZE - half + CELL_SIZE * 0.5
		for x in range(x0, x1 + 1):
			var cx := x * CELL_SIZE - half + CELL_SIZE * 0.5
			var d := Vector2(cx - center.x, cz - center.z).length()
			var v := clampf((r - d) / EDGE, 0.0, 1.0)
			var i := y * cells + x
			if v > value[i]:
				value[i] = v
				_dirty = true
	extent = maxf(extent, Vector2(center.x, center.z).length() + radius)


func at(pos: Vector3) -> float:
	var half := world_size * 0.5
	var x := int(floor((pos.x + half) / CELL_SIZE))
	var y := int(floor((pos.z + half) / CELL_SIZE))
	if x < 0 or y < 0 or x >= cells or y >= cells:
		return 0.0
	return value[y * cells + x]


func sees(pos: Vector3) -> bool:
	return at(pos) > 0.5


func clear() -> void:
	value.fill(0.0)
	extent = 0.0
	_dirty = true


## Uploads changes to the GPU. Cheap when nothing changed.
func flush() -> void:
	if not _dirty:
		return
	_dirty = false
	var data := PackedByteArray()
	data.resize(value.size())
	for i in value.size():
		data[i] = int(value[i] * 255.0)
	image.set_data(cells, cells, false, Image.FORMAT_L8, data)
	texture.update(image)
