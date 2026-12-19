class_name Terrain
extends Node3D
## Heightmap valley around the tree, with a surface look and a root-view look.

const ROOT_VIEW_SHADER := preload("res://scripts/root_view.gdshader")
const WATER_SHADER := preload("res://scripts/water.gdshader")

var world_size := 400.0
var step := 1.6
var water_level := -0.6
var _noise := FastNoiseLite.new()
var _detail := FastNoiseLite.new()
var _mesh_instance := MeshInstance3D.new()
var _surface_material: ShaderMaterial
var _root_material := ShaderMaterial.new()
var _water: MeshInstance3D
var _plateau := NAN
var _road := MeshInstance3D.new()


func setup(p_world_size: float, world_seed: int, soil_texture: Texture2D) -> void:
	world_size = p_world_size
	_noise.seed = world_seed
	_noise.frequency = 0.018
	_noise.fractal_octaves = 4
	_detail.seed = world_seed + 5
	_detail.frequency = 0.12

	_surface_material = FogShading.make()
	_root_material.shader = ROOT_VIEW_SHADER
	_root_material.set_shader_parameter("fog_map", FogShading.fog_texture)
	_root_material.set_shader_parameter("soil_map", soil_texture)
	_root_material.set_shader_parameter("world_size", world_size)

	_mesh_instance.mesh = _build_mesh()
	_mesh_instance.material_override = _surface_material
	add_child(_mesh_instance)
	_add_water()
	_add_road()


func height_at(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	var dv := Vector2(x - WorldLayout.VILLAGE_CENTER.x, z - WorldLayout.VILLAGE_CENTER.z).length()
	if dv < WorldLayout.VILLAGE_RADIUS + 14.0:
		# Flatten a plateau for the village so houses sit level.
		if is_nan(_plateau):
			_plateau = maxf(_raw_height(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z), water_level + 0.9)
		h = lerpf(_plateau, h, smoothstep(WorldLayout.VILLAGE_RADIUS, WorldLayout.VILLAGE_RADIUS + 14.0, dv))
	if z > -105.0 and z < -10.0 and h < water_level + 0.5:
		# Raise a causeway so the road never runs underwater.
		var dr := WorldLayout.road_distance(Vector3(x, 0, z))
		if dr < 6.0:
			h = lerpf(water_level + 0.5, h, smoothstep(2.0, 6.0, dr))
	return h


func _raw_height(x: float, z: float) -> float:
	var d := Vector2(x, z).length()
	var base := _noise.get_noise_2d(x, z) * 3.2 + _detail.get_noise_2d(x, z) * 0.35
	var flat := smoothstep(4.0, 18.0, d)  # a gentle clearing where the seed lands
	var rim := smoothstep(150.0, 198.0, d) * 18.0
	return lerpf(0.4, base + 0.4, flat) + rim


func set_root_view(enabled: bool) -> void:
	_mesh_instance.material_override = _root_material if enabled else _surface_material
	_water.visible = not enabled
	_road.visible = not enabled


func _build_mesh() -> ArrayMesh:
	var n := int(round(world_size / step)) + 1
	var half := world_size * 0.5
	var heights := PackedFloat32Array()
	heights.resize(n * n)
	for zi in n:
		for xi in n:
			heights[zi * n + xi] = height_at(xi * step - half, zi * step - half)

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(n * n)
	normals.resize(n * n)
	colors.resize(n * n)
	var grass_a := Color(0.32, 0.45, 0.20)
	var grass_b := Color(0.46, 0.52, 0.24)
	var dirt := Color(0.42, 0.33, 0.22)
	var rock := Color(0.48, 0.46, 0.43)
	var sand := Color(0.62, 0.56, 0.40)
	for zi in n:
		for xi in n:
			var i := zi * n + xi
			var h := heights[i]
			var hl := heights[zi * n + maxi(xi - 1, 0)]
			var hr := heights[zi * n + mini(xi + 1, n - 1)]
			var hd := heights[maxi(zi - 1, 0) * n + xi]
			var hu := heights[mini(zi + 1, n - 1) * n + xi]
			var normal := Vector3(hl - hr, 2.0 * step, hd - hu).normalized()
			var x := xi * step - half
			var z := zi * step - half
			verts[i] = Vector3(x, h, z)
			normals[i] = normal
			var slope := 1.0 - normal.y
			var c := grass_a.lerp(grass_b, clampf(_detail.get_noise_2d(x * 0.7, z * 0.7) * 0.5 + 0.5, 0.0, 1.0))
			c = c.lerp(dirt, smoothstep(0.08, 0.25, slope))
			c = c.lerp(rock, smoothstep(0.25, 0.45, slope))
			c = c.lerp(sand, 1.0 - smoothstep(water_level, water_level + 0.5, h))
			# Thornwick's green: short, grazed, brighter grass.
			var green := WorldLayout.flat_distance(Vector3(x, 0, z), WorldLayout.village_point(0.0, 11.0))
			c = c.lerp(Color(0.44, 0.56, 0.26), (1.0 - smoothstep(4.0, 8.0, green)) * 0.7)
			colors[i] = c

	var indices := PackedInt32Array()
	indices.resize((n - 1) * (n - 1) * 6)
	var k := 0
	for zi in n - 1:
		for xi in n - 1:
			var a := zi * n + xi
			var b := a + 1
			var c := a + n
			var d := c + 1
			indices[k] = a
			indices[k + 1] = b
			indices[k + 2] = c
			indices[k + 3] = b
			indices[k + 4] = d
			indices[k + 5] = c
			k += 6

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _add_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(world_size, world_size)
	var mat := ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.set_shader_parameter("fog_map", FogShading.fog_texture)
	mat.set_shader_parameter("world_size", world_size)
	_water = MeshInstance3D.new()
	_water.mesh = plane
	_water.material_override = mat
	_water.position.y = water_level
	_water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water)


## A dirt strip that follows the ground along WorldLayout.ROAD.
func _add_road() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length := WorldLayout.road_length()
	var spacing := 1.5
	var steps := int(length / spacing)
	var half_w := WorldLayout.ROAD_WIDTH * 0.5
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for i in steps + 1:
		var s := minf(i * spacing, length)
		var p := WorldLayout.road_point(s)
		var ahead := WorldLayout.road_point(minf(s + 1.0, length))
		var behind := WorldLayout.road_point(maxf(s - 1.0, 0.0))
		var dir := Vector2(ahead.x - behind.x, ahead.z - behind.z).normalized()
		var side := Vector3(-dir.y, 0, dir.x) * half_w
		var l := p + side
		var r := p - side
		l.y = height_at(l.x, l.z) + 0.28
		r.y = height_at(r.x, r.z) + 0.28
		if i > 0:
			for v in [prev_l, prev_r, l, prev_r, r, l, l, prev_r, prev_l, l, r, prev_r]:
				st.set_color(Color.WHITE)
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
		prev_l = l
		prev_r = r
	var mat := FogShading.make(Color(0.40, 0.33, 0.23), 1.0)
	_road.mesh = st.commit()
	_road.material_override = mat
	_road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_road)
