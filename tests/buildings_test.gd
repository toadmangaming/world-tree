extends SceneTree
## The Blender buildings stand on the ground with a light version for far off, roll the same dice
## as the plain meshes they replaced (so the rest of a village or town comes out the same), and
## towns take the light versions.
## Run: godot --headless --path . --script res://tests/buildings_test.gd

var _failed := 0


func _initialize() -> void:
	for seed_value in [1, 77, 90210]:
		var a := RandomNumberGenerator.new()
		var b := RandomNumberGenerator.new()
		a.seed = seed_value
		b.seed = seed_value
		for longhouse: bool in [false, true, true, false]:
			var new := VillageBuilder.house(a, longhouse)
			var old := VillageBuilder.plain_house(b, longhouse)
			_check(a.state == b.state, "a house rolls the same dice")
			_check(new.get_meta("size") == old.get_meta("size") \
				and new.get_meta("door_offset") == old.get_meta("door_offset"), "same footprint and door")
			_standing(new, "house")
			new.free()
			old.free()
		var smithy := VillageBuilder.smithy(a)
		VillageBuilder.plain_smithy(b).free()
		_check(a.state == b.state, "the smithy rolls the same dice")
		_check(smithy.find_children("*", "OmniLight3D", true, false).size() == 1, "the forge glows")
		_standing(smithy, "smithy")
		smithy.free()
		var barn := VillageBuilder.barn(a)
		VillageBuilder.plain_barn(b).free()
		_check(a.state == b.state, "the barn rolls the same dice")
		_standing(barn, "barn")
		barn.free()
		var alehouse := VillageBuilder.alehouse(a)
		var old := VillageBuilder.plain_alehouse(b)
		_check(a.state == b.state and alehouse.get_meta("size") == old.get_meta("size"), "the alehouse rolls the same dice")
		_standing(alehouse, "alehouse")
		alehouse.free()
		old.free()
	for f: Array in [["church", VillageBuilder.church()], ["well", VillageBuilder.well()], ["manor", VillageBuilder.manor()]]:
		_standing(f[1], f[0])
		(f[1] as Node).free()

	TownKit.build()
	for i in TownKit.meshes.size():
		if TownKit.kinds[i] in [TownKit.COTTAGE, TownKit.LONGHOUSE, TownKit.SMITHY, TownKit.CHURCH, TownKit.WELL,
				TownKit.ALEHOUSE, TownKit.MANOR, TownKit.BARN]:
			var full := _tris(TownKit.meshes[i])
			_check(full > _tris(TownKit.mid[i]) and full < 2000, "town kind %d is light (%d)" % [TownKit.kinds[i], full])
	print("buildings: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


func _standing(node: Node3D, what: String) -> void:
	var near: MeshInstance3D = node.get_child(0)
	var far: MeshInstance3D = near.get_child(0)
	var box := near.transform * near.mesh.get_aabb()
	_check(absf(box.position.y) < 0.05, "%s stands on the ground (%.2f)" % [what, box.position.y])
	_check(box.end.y > 1.9 and box.end.y < 15.0, "%s height (%.2f)" % [what, box.end.y])
	_check(near.visibility_range_end == far.visibility_range_begin, "%s hands over to its light version" % what)
	_check(_tris(far.mesh) * 5 < _tris(near.mesh), "%s light version is much lighter" % what)


func _tris(mesh: Mesh) -> int:
	var a := mesh.surface_get_arrays(0)
	var index: Variant = a[Mesh.ARRAY_INDEX]
	return (index.size() if index != null else a[Mesh.ARRAY_VERTEX].size()) / 3


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL ", what)
