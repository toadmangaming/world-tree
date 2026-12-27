class_name Decor
extends Node3D
## Grass, rocks and ordinary forest trees, drawn with MultiMesh so thousands cost little.
## The forest trees are much taller than the seed, which gives the player a sense of scale.

var _rng := RandomNumberGenerator.new()
var _village_clearance := 0.0  ## No decor this close to the village center.
var _placed := {}  ## MultiMesh -> Array of [Transform3D, Color] per instance, until cut into squares.


## Square size (m) the decor is cut into, and how far from the camera each kind is still drawn.
## One MultiMesh over the whole valley can't be culled, so every blade of grass was drawn (and every
## tree drawn again into each shadow split) even with the camera 6 km up; squares can be skipped.
const SQUARES := {"Grass": [32.0, 180.0], "Rocks": [64.0, 350.0], "Pines": [96.0, 0.0], "Firs": [96.0, 0.0],
	"Oaks": [96.0, 0.0]}


## Grass colours for each land a seed can start in: from, to.
const GRASS := {
	Biomes.TEMPERATE: [Color(0.30, 0.46, 0.18), Color(0.55, 0.58, 0.25)],
	Biomes.SAVANNA: [Color(0.62, 0.52, 0.24), Color(0.78, 0.68, 0.36)],
	Biomes.BOREAL: [Color(0.27, 0.38, 0.24), Color(0.46, 0.48, 0.32)],
	Biomes.JUNGLE: [Color(0.16, 0.42, 0.13), Color(0.34, 0.56, 0.18)],
}


func build(height_at: Callable, world_seed: int, water_level: float) -> void:
	_rng.seed = world_seed + 3
	_add_grass(height_at, water_level)
	_add_rocks(height_at, water_level)
	_add_forest(height_at, water_level)
	_add_near_detail(height_at)
	_cut_into_squares()


## The MultiMeshes made so far hold the light models; hand their instances to NearDetail, which
## draws the ones by the camera in full.
func _add_near_detail(height_at: Callable) -> void:
	var near := NearDetail.new()
	near.setup([pine_mesh(false), pine_mesh(true), oak_mesh(), rock_mesh()], height_at, 3)
	var bufs: Array = []
	for kind: String in ["Pines", "Firs", "Oaks", "Rocks"]:
		var inst: MultiMeshInstance3D = get_node(kind)
		inst.material_override = near.light_material
		var buf := PackedFloat32Array()
		for item: Array in _placed.get(inst.multimesh, []):
			var t: Transform3D = item[0]
			var c: Color = item[1]
			buf.append_array(PackedFloat32Array([t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x,
				t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y, t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z,
				c.r, c.g, c.b, c.a]))
		bufs.append(buf)
	near.add_group(0, Vector3.ZERO, Rect2(-200.0, -200.0, 400.0, 400.0), bufs)
	add_child(near)


## Splits each MultiMesh into squares (same instances, same order within a square), each culled on
## its own and dropped past its kind's draw distance.
func _cut_into_squares() -> void:
	for c in get_children():
		if not (c is MultiMeshInstance3D) or not SQUARES.has(String(c.name)):
			continue
		var src: MultiMeshInstance3D = c
		var size: float = SQUARES[String(c.name)][0]
		var reach: float = SQUARES[String(c.name)][1]
		var mm := src.multimesh
		var placed: Array = _placed.get(mm, [])
		var squares := {}  ## Vector2i -> Array of [Transform3D, Color]
		for item: Array in placed:
			var o: Vector3 = item[0].origin
			var key := Vector2i(floori(o.x / size), floori(o.z / size))
			if not squares.has(key):
				squares[key] = []
			squares[key].append(item)
		for key: Vector2i in squares:
			var part := _make_multimesh(mm.mesh, squares[key].size())
			for i in squares[key].size():
				part.set_instance_transform(i, squares[key][i][0])
				part.set_instance_color(i, squares[key][i][1])
			var inst := MultiMeshInstance3D.new()
			inst.name = "%s_%d_%d" % [c.name, key.x, key.y]
			inst.multimesh = part
			inst.material_override = src.material_override
			inst.cast_shadow = src.cast_shadow
			inst.visibility_range_end = reach
			inst.visibility_range_end_margin = reach * 0.1
			add_child(inst)
		remove_child(src)
		src.queue_free()
	_placed.clear()


## Sets an instance's transform and remembers it, for cutting into squares (a MultiMesh's own
## buffer can't be read back everywhere, such as in headless runs).
func _put(mm: MultiMesh, i: int, t: Transform3D) -> void:
	mm.set_instance_transform(i, t)
	if not _placed.has(mm):
		_placed[mm] = []
		_placed[mm].resize(mm.instance_count)
	if _placed[mm][i] == null:
		_placed[mm][i] = [t, Color.WHITE]
	else:
		_placed[mm][i][0] = t


func _tint(mm: MultiMesh, i: int, c: Color) -> void:
	mm.set_instance_color(i, c)
	_placed[mm][i][1] = c


func _make_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _material(color: Color, roughness: float = 0.9) -> ShaderMaterial:
	return FogShading.make(color, roughness)


func _scatter(height_at: Callable, water_level: float, min_r: float, max_r: float) -> Vector3:
	for attempt in 20:
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf_range(min_r * min_r, max_r * max_r))
		var x := cos(a) * r
		var z := sin(a) * r
		var y: float = height_at.call(x, z)
		var keep_out := _village_clearance
		if y > water_level + 0.15 and WorldLayout.village_distance(Vector3(x, 0, z)) > keep_out \
				and (WorldLayout.road_distance(Vector3(x, 0, z)) > WorldLayout.ROAD_WIDTH * 0.5 + 1.2):
			return Vector3(x, y, z)
	return Vector3(0, -1000, 0)


func _add_grass(height_at: Callable, water_level: float) -> void:
	var blade := CylinderMesh.new()
	blade.top_radius = 0.0
	blade.bottom_radius = 0.035
	blade.height = 0.28
	blade.radial_segments = 3
	blade.rings = 1
	blade.material = _material(Color.WHITE, 1.0)
	var count := 24000
	var blades: Array = GRASS.get(WorldHeight.home_biome, GRASS[Biomes.TEMPERATE])
	_village_clearance = 12.0
	var mm := _make_multimesh(blade, count)
	for i in count:
		# Denser near the clearing, where the camera spends the early game.
		var outer := 30.0 if i < count * 0.6 else 110.0
		var p := _scatter(height_at, water_level, 0.6, outer)
		var s := _rng.randf_range(0.6, 1.5)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.6), s))
		basis = basis.rotated(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0, 0.35))
		_put(mm, i, Transform3D(basis, p + Vector3(0, blade.height * 0.5 * s, 0)))
		_tint(mm, i, blades[0].lerp(blades[1], _rng.randf()))
	var inst := MultiMeshInstance3D.new()
	inst.name = "Grass"
	inst.multimesh = mm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)


func _add_rocks(height_at: Callable, water_level: float) -> void:
	var count := 600
	_village_clearance = WorldLayout.VILLAGE_RADIUS + 14.0
	var mm := _make_multimesh(rock_mesh(true), count)
	for i in count:
		var p := _scatter(height_at, water_level, 3.0, 195.0)
		var s := _rng.randf_range(0.15, 1.4)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.45, 0.75), s * _rng.randf_range(0.7, 1.3)))
		_put(mm, i, Transform3D(basis, p - Vector3(0, 0.12 * s, 0)))
		var g := _rng.randf_range(0.8, 1.05)
		_tint(mm, i, Color(g, g * 0.98, g * 0.94))
	var inst := MultiMeshInstance3D.new()
	inst.name = "Rocks"
	inst.multimesh = mm
	add_child(inst)


func _add_forest(height_at: Callable, water_level: float) -> void:
	# Three kinds of tree, each one MultiMesh (one draw call) of a flat-shaded, vertex-coloured mesh.
	# These are the light models; NearDetail draws the full ones by the camera.
	# Instance colours tint each tree a little so no two look quite the same.
	var kinds := [["Pines", pine_mesh(false, true), 0.45], ["Firs", pine_mesh(true, true), 0.2],
		["Oaks", oak_mesh(true), 0.35]]
	# Other lands grow what their wild forest does.
	var land: Array = ForestStreamer.GROWTH.get(WorldHeight.home_biome, [])
	var shape := Vector3.ONE
	var land_tint := Color.WHITE
	if not land.is_empty():
		var w: Array = land[1]
		var sum := float(w[0] + w[1] + w[2])
		for k in 3:
			kinds[k][2] = w[k] / sum
		shape = land[2]
		land_tint = land[3]
	var count := int(1100 * minf(land[0] * 1.5, 1.3)) if not land.is_empty() else 1100
	_village_clearance = WorldLayout.VILLAGE_RADIUS + 18.0
	var placed := [[], [], []]
	for i in count:
		var p := _scatter(height_at, water_level, 22.0, 196.0)
		var roll := _rng.randf()
		var k := 0 if roll < kinds[0][2] else (1 if roll < kinds[0][2] + kinds[1][2] else 2)
		var s := _rng.randf_range(0.9, 2.2)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.1), s) * shape)
		var tint := Color(0.9, 0.94, 0.88).lerp(Color(1.0, 1.0, 0.92), _rng.randf()) * land_tint
		placed[k].append([Transform3D(basis, p - Vector3(0, 0.1, 0)), tint])
	for k in kinds.size():
		var mm := _make_multimesh(kinds[k][1], placed[k].size())
		for i in placed[k].size():
			_put(mm, i, placed[k][i][0])
			_tint(mm, i, placed[k][i][1])
		var inst := MultiMeshInstance3D.new()
		inst.name = kinds[k][0]
		inst.multimesh = mm
		add_child(inst)


## The pine, fir, oak and boulder models (tools/blender/nature.py), full or light. `tall` is the fir.
static func pine_mesh(tall: bool, light: bool = false) -> ArrayMesh:
	return PeopleModels.figure_mesh("fir" if tall else "pine", light, PeopleModels.NATURE)


## About 5 m tall at scale 1.
static func oak_mesh(light: bool = false) -> ArrayMesh:
	return PeopleModels.figure_mesh("oak", light, PeopleModels.NATURE)


## A boulder about 1 m across at scale 1.
static func rock_mesh(light: bool = false) -> ArrayMesh:
	return PeopleModels.figure_mesh("rock", light, PeopleModels.NATURE)


## For tests/model_gallery.gd: a few of each decor model on flat ground near `at`.
func gallery(at: Vector3) -> void:
	var flat := func(_x: float, _z: float) -> float: return at.y
	_rng.seed = 11
	_add_forest(flat, -10.0)
	_add_rocks(flat, -10.0)
	var full := {"Pines": pine_mesh(false), "Firs": pine_mesh(true), "Oaks": oak_mesh(), "Rocks": rock_mesh()}
	var material := FogShading.make(Color.WHITE, 0.9)
	for c in get_children():
		if c is MultiMeshInstance3D:
			c.multimesh.mesh = full[String(c.name)]
			c.material_override = material
	var row := 0
	for c in get_children():
		if c is MultiMeshInstance3D:
			var mm: MultiMesh = c.multimesh
			var n := mini(mm.instance_count, 4)
			for i in n:
				var t := mm.get_instance_transform(i)
				t.origin = at + Vector3(i * 6.0 - 9.0, t.origin.y - at.y, row * 6.0 - 6.0)
				mm.set_instance_transform(i, t)
			mm.visible_instance_count = n
			row += 1
