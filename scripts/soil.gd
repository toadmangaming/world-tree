class_name Soil
extends RefCounted
## Underground resources on a grid of cells.
## Water refills slowly when dry and quickly when it rains.
## Nutrients are finite deposits, so the roots have to keep spreading.

const CELL_SIZE := 2.0
const DRY_REFILL := 0.006  ## Share of missing water restored per second.
const RAIN_REFILL := 0.08
const MAX_WATER := 4.0
const MAX_NUTRIENTS := 8.0

var cells: int
var world_size: float
var water: PackedFloat32Array
var water_cap: PackedFloat32Array
var nutrients: PackedFloat32Array
var image: Image  ## R = water fill, G = nutrients. Drawn by the root view.


func _init(p_world_size: float, world_seed: int) -> void:
	world_size = p_world_size
	cells = int(world_size / CELL_SIZE)
	var n := cells * cells
	water.resize(n)
	water_cap.resize(n)
	nutrients.resize(n)

	var water_noise := FastNoiseLite.new()
	water_noise.seed = world_seed + 11
	water_noise.frequency = 0.045
	var nutrient_noise := FastNoiseLite.new()
	nutrient_noise.seed = world_seed + 23
	nutrient_noise.frequency = 0.09

	for y in cells:
		for x in cells:
			var i := y * cells + x
			var w := clampf(water_noise.get_noise_2d(x, y) * 1.8 + 0.35, 0.05, 1.0)
			water_cap[i] = w * MAX_WATER
			water[i] = water_cap[i]
			var nv := nutrient_noise.get_noise_2d(x, y)
			nutrients[i] = 0.4 + clampf((nv - 0.2) * 5.0, 0.0, 1.0) * (MAX_NUTRIENTS - 0.4)

	image = Image.create(cells, cells, false, Image.FORMAT_RGB8)
	refresh_image()


func index_at(pos: Vector3) -> int:
	var half := world_size * 0.5
	var x := int(floor((pos.x + half) / CELL_SIZE))
	var y := int(floor((pos.z + half) / CELL_SIZE))
	if x < 0 or y < 0 or x >= cells or y >= cells:
		return -1
	return y * cells + x


func cell_center(i: int) -> Vector3:
	var half := world_size * 0.5
	@warning_ignore("integer_division")
	var y := i / cells
	var x := i % cells
	return Vector3(x * CELL_SIZE - half + CELL_SIZE * 0.5, 0.0, y * CELL_SIZE - half + CELL_SIZE * 0.5)


## Pull water and nutrients through roots. `cell_lengths` maps cell index to meters of root in it.
## Takes no more than `water_room` and `nutrient_room`. Returns (water, nutrients) taken.
func absorb(cell_lengths: Dictionary, water_rate: float, nutrient_rate: float, delta: float,
		water_room: float, nutrient_room: float) -> Vector2:
	var want_w := 0.0
	var want_n := 0.0
	for i: int in cell_lengths:
		var meters: float = cell_lengths[i]
		want_w += minf(water[i], water_rate * meters * delta)
		want_n += minf(nutrients[i], nutrient_rate * meters * delta)
	var scale_w := 1.0 if want_w <= water_room else maxf(water_room, 0.0) / want_w
	var scale_n := 1.0 if want_n <= nutrient_room else maxf(nutrient_room, 0.0) / want_n
	var got_w := 0.0
	var got_n := 0.0
	for i: int in cell_lengths:
		var meters: float = cell_lengths[i]
		var tw := minf(water[i], water_rate * meters * delta) * scale_w
		var tn := minf(nutrients[i], nutrient_rate * meters * delta) * scale_n
		water[i] -= tw
		nutrients[i] -= tn
		got_w += tw
		got_n += tn
	return Vector2(got_w, got_n)


func regen(delta: float, raining: bool) -> void:
	var rate := minf((RAIN_REFILL if raining else DRY_REFILL) * delta, 1.0)
	for i in water.size():
		water[i] += (water_cap[i] - water[i]) * rate


func refresh_image() -> void:
	var data := PackedByteArray()
	data.resize(cells * cells * 3)
	for i in water.size():
		data[i * 3] = int(clampf(water[i] / MAX_WATER, 0.0, 1.0) * 255.0)
		data[i * 3 + 1] = int(clampf(nutrients[i] / MAX_NUTRIENTS, 0.0, 1.0) * 255.0)
		data[i * 3 + 2] = int(clampf(water_cap[i] / MAX_WATER, 0.0, 1.0) * 255.0)
	image.set_data(cells, cells, false, Image.FORMAT_RGB8, data)
