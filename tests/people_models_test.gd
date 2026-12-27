extends SceneTree
## Every job has its Blender bodies, full and light, they stand on the ground at a person's height,
## and each person's colours go on them. The story's figures and the
## animals load the same way.
## Run: godot --headless --path . --script res://tests/people_models_test.gd

var _failed := 0


func _initialize() -> void:
	for job in Villager.JOB_NAMES.size():
		for female: bool in [false, true]:
			for second: bool in [false, true]:
				var name := PeopleModels.model_name(job, female, second)
				var tris := []
				for light: bool in [false, true]:
					var skin := Color(0.9, 0.1, 0.1)
					var mesh := PeopleModels.mesh(name, skin, Color(0.1, 0.9, 0.1), Color(0.1, 0.1, 0.9), light)
					var box := mesh.get_aabb()
					var colors: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
					var red := 0
					for c in colors:
						if c.r > 0.4 and c.g < c.r * 0.35 and c.b < c.r * 0.35:
							red += 1
					_check(absf(box.position.y) < 0.03, "%s feet on the ground (%.2f)" % [name, box.position.y])
					_check(box.end.y > 1.35 and box.end.y < 2.2, "%s height (%.2f)" % [name, box.end.y])
					_check(red > 30, "%s takes the person's skin colour (%d)" % [name, red])
					tris.append(colors.size())
				_check(tris[1] * 2 < tris[0], "%s light version is under half the size" % name)
	for name: String in ["zealot", "levy", "warden", "gatherer", "bandit", "surveyor", "woodsman", "witch_hunter"]:
		var near := PeopleModels.figure(name, VillagerView.shared_material())
		var far: MeshInstance3D = near.get_child(0)
		var box := near.mesh.get_aabb()
		_check(absf(box.position.y) < 0.03, "%s feet on the ground (%.2f)" % [name, box.position.y])
		_check(box.end.y > 1.35 and box.end.y < 2.8, "%s height (%.2f)" % [name, box.end.y])
		_check(near.visibility_range_end == far.visibility_range_begin, "%s hands over to its light version" % name)
		_check(_count(far.mesh) * 2 < _count(near.mesh), "%s light version is under half the size" % name)
		near.free()
	_walking()
	_animals()
	print("people models: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


## Legs swing as someone is moved about, their light model with them, and keep still while they stand.
func _walking() -> void:
	var body := PeopleModels.figure("levy", PeopleModels.gait_material())
	PeopleModels.pace(body, Vector3.ZERO)
	var still: Vector4 = body.get_instance_shader_parameter("gait")
	for i in 20:
		PeopleModels.pace(body, Vector3(0, 0, 0.02 * (i + 1)))
	var walking: Vector4 = body.get_instance_shader_parameter("gait")
	_check(still.y == 0.0 and walking.y == 1.0, "standing still, then a full stride")
	_check(absf(fposmod(walking.x - still.x, 1.0) - 0.4 / PeopleModels.STRIDE) < 0.001, "the stride follows the ground covered")
	_check((body.get_child(0) as MeshInstance3D).get_instance_shader_parameter("gait") == walking, "the light model walks in step")
	body.free()


func _animals() -> void:
	for name: String in ["deer", "boar", "wolf"]:
		var near := PeopleModels.animal(name, VillagerView.shared_material())
		var far: MeshInstance3D = near.get_child(0)
		var box := near.mesh.get_aabb()
		_check(absf(box.position.y) < 0.03, "%s feet on the ground (%.2f)" % [name, box.position.y])
		_check(box.end.y > 0.6 and box.end.y < 1.8, "%s height (%.2f)" % [name, box.end.y])
		_check(near.visibility_range_end == far.visibility_range_begin, "%s hands over to its light version" % name)
		_check(_count(far.mesh) < _count(near.mesh) * 0.7, "%s light version is lighter" % name)
		near.free()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var spots := [Vector3(100, 2, 50), Vector3(110, 3, 56), Vector3(104, 2, 62)]
	var flock := VillageBuilder.sheep(spots, rng)
	_check(flock.get_child_count() == 2, "a flock has a full and a light mesh")
	var near: MeshInstance3D = flock.get_child(0)
	var box := near.mesh.get_aabb()
	box.position += near.position
	_check(absf(box.position.y - 2.0) < 0.05 and box.position.x < 100.0 and box.end.x > 110.0,
		"the sheep stand on their spots (%s)" % box)
	_check(_count((flock.get_child(1) as MeshInstance3D).mesh) < _count(near.mesh) * 0.5, "far sheep are lighter")
	flock.free()
	for light: bool in [false, true]:
		var wagon := VillageBuilder.wagon(light)
		var mesh: Mesh = (wagon.get_child(0) as MeshInstance3D).mesh
		_check(mesh.get_surface_count() == 2, "the wagon has its ox")
		_check(mesh.get_aabb().end.z > 4.5 and mesh.get_aabb().position.y > -0.05, "the ox leads, on the ground")
		wagon.free()


func _count(mesh: Mesh) -> int:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", what)
