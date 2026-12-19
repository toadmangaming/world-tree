class_name Decor
extends Node3D
## Grass, rocks and ordinary forest trees, drawn with MultiMesh so thousands cost little.
## The forest trees are much taller than the seed, which gives the player a sense of scale.

var _rng := RandomNumberGenerator.new()
var _village_clearance := 0.0  ## No decor this close to the village center.


func build(height_at: Callable, world_seed: int, water_level: float) -> void:
	_rng.seed = world_seed + 3
	_add_grass(height_at, water_level)
	_add_rocks(height_at, water_level)
	_add_forest(height_at, water_level)


func _make_multimesh(mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


func _material(color: Color, roughness: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true
	m.roughness = roughness
	return m


func _scatter(height_at: Callable, water_level: float, min_r: float, max_r: float) -> Vector3:
	for attempt in 20:
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf_range(min_r * min_r, max_r * max_r))
		var x := cos(a) * r
		var z := sin(a) * r
		var y: float = height_at.call(x, z)
		var keep_out := _village_clearance
		if y > water_level + 0.15 and WorldLayout.village_distance(Vector3(x, 0, z)) > keep_out \
				and (r > 140.0 or WorldLayout.road_distance(Vector3(x, 0, z)) > WorldLayout.ROAD_WIDTH * 0.5 + 1.2):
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
	_village_clearance = 12.0
	var mm := _make_multimesh(blade, count)
	for i in count:
		# Denser near the clearing, where the camera spends the early game.
		var outer := 30.0 if i < count * 0.6 else 110.0
		var p := _scatter(height_at, water_level, 0.6, outer)
		var s := _rng.randf_range(0.6, 1.5)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.7, 1.6), s))
		basis = basis.rotated(Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)).normalized(), _rng.randf_range(0, 0.35))
		mm.set_instance_transform(i, Transform3D(basis, p + Vector3(0, blade.height * 0.5 * s, 0)))
		mm.set_instance_color(i, Color(0.30, 0.46, 0.18).lerp(Color(0.55, 0.58, 0.25), _rng.randf()))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)


func _add_rocks(height_at: Callable, water_level: float) -> void:
	var rock := SphereMesh.new()
	rock.radial_segments = 7
	rock.rings = 4
	rock.material = _material(Color.WHITE, 1.0)
	var count := 600
	_village_clearance = WorldLayout.VILLAGE_RADIUS
	var mm := _make_multimesh(rock, count)
	for i in count:
		var p := _scatter(height_at, water_level, 3.0, 195.0)
		var s := _rng.randf_range(0.15, 1.4)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * 0.55, s * _rng.randf_range(0.7, 1.3)))
		mm.set_instance_transform(i, Transform3D(basis, p))
		var g := _rng.randf_range(0.38, 0.55)
		mm.set_instance_color(i, Color(g, g * 0.97, g * 0.92))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	add_child(inst)


func _add_forest(height_at: Callable, water_level: float) -> void:
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 1.3
	crown.height = 4.0
	crown.radial_segments = 8
	crown.material = _material(Color.WHITE, 0.9)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.18
	trunk.height = 1.6
	trunk.radial_segments = 6
	trunk.material = _material(Color(0.33, 0.24, 0.17), 1.0)
	var count := 1100
	_village_clearance = WorldLayout.VILLAGE_RADIUS + 3.0
	var crowns := _make_multimesh(crown, count)
	var trunks := _make_multimesh(trunk, count)
	for i in count:
		var p := _scatter(height_at, water_level, 22.0, 196.0)
		var s := _rng.randf_range(0.9, 2.2)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s))
		trunks.set_instance_transform(i, Transform3D(basis, p + Vector3(0, 0.8 * s, 0)))
		trunks.set_instance_color(i, Color.WHITE)
		crowns.set_instance_transform(i, Transform3D(basis, p + Vector3(0, (1.6 + 2.0) * s, 0)))
		crowns.set_instance_color(i, Color(0.16, 0.30, 0.16).lerp(Color(0.24, 0.40, 0.18), _rng.randf()))
	for mm in [crowns, trunks]:
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		add_child(inst)
