extends SceneTree
## Trees near the camera are drawn in full, the rest by the light MultiMeshes.
## Run: godot --headless --path . --script res://tests/near_detail_test.gd

var _failed := 0
var _frame := 0


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 2:
		return false
	var near := NearDetail.new()
	near.setup([Decor.pine_mesh(false), Decor.pine_mesh(true), Decor.oak_mesh(), Decor.rock_mesh()],
		func(_x: float, _z: float) -> float: return 0.0, 3)
	root.add_child(near)
	# A line of trees every 10 m east of a group standing far from the world's origin, the kinds in turn.
	var origin := Vector3(5120.0, 0.0, -2048.0)
	var bufs: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]
	for i in 40:
		bufs[i % 4].append_array(PackedFloat32Array([1, 0, 0, i * 10.0, 0, 1, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1]))
	near.add_group("a", origin, Rect2(origin.x, origin.z, 400.0, 400.0), bufs)

	# 20 m up, 70 m of reach goes 67 m along the ground: a circle of 44 m, centred under a camera
	# looking straight down and 34 m ahead of one looking east.
	var eye := origin + Vector3(0, 20, 0)
	near.update_view(eye, Vector3.DOWN)
	_check(near.count() == 5, "looking down, trees at 0..40 m are drawn in full (%d)" % near.count())
	near.update_view(eye, Vector3(1, -0.5, 0))
	_check(near.count() == 8, "looking east, the ones ahead (%d)" % near.count())
	var hole: Vector3 = near.light_material.get_shader_parameter("hole")
	_check(absf(hole.z - sqrt(70.0 * 70.0 - 400.0) * NearDetail.AROUND) < 0.1, "the light ones are hidden there (%s)" % hole)
	near.update_view(eye, Vector3(-1, -0.5, 0))
	_check(near.count() == 2, "none behind, looking west (%d)" % near.count())
	near.update_view(origin + Vector3(200, 300, 0), Vector3.DOWN)
	_check(near.count() == 0, "none from high up (%d)" % near.count())
	_check(near.light_material.get_shader_parameter("hole").z == 0.0, "and nothing is hidden")
	near.update_view(eye, Vector3.DOWN)
	near.remove_group("a")
	near.update_view(eye, Vector3.DOWN)
	_check(near.count() == 0, "a dropped patch takes its trees (%d)" % near.count())

	print("near detail: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)
	return true


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", what)
