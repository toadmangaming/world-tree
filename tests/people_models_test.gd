extends SceneTree
## Every job has its Blender bodies, full and light, they stand on the ground at a person's height,
## and each person's colours go on them.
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
	print("people models: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", what)
