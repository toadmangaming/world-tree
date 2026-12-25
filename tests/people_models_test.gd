extends SceneTree
## Every job has its Blender bodies, full and light, they stand on the ground at a person's height,
## and each person's colours go on them. The story's figures load the same way.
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
	print("people models: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


func _count(mesh: Mesh) -> int:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", what)
