class_name SaveGame
extends RefCounted
## Saves and loads the whole Phase 1 world to user://save.json.

const PATH := "user://save.json"


static func save(main) -> bool:
	var tree: TreeState = main.tree
	var roots: RootNetwork = main.roots
	var soil: Soil = main.soil
	var pts := []
	for p in roots.points:
		pts.append([p.x, p.y, p.z])
	var data := {
		"version": 2,
		"sim_time": main.sim_time,
		"tree": {"height": tree.height, "health": tree.health, "energy": tree.energy, "water": tree.water,
			"nutrients": tree.nutrients, "stage": tree.stage, "auto_grow": tree.auto_grow},
		"roots": {"points": pts, "parents": Array(roots.parents)},
		"soil": {"water": Array(soil.water), "nutrients": Array(soil.nutrients)},
		"village": main.village.to_dict(),
		"skills": tree.skills.to_dict(),
		"evolution": main.evolution.to_dict(),
		"offshoots": main.offshoots.map(func(o: Vector3): return [o.x, o.z]),
	}
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	return true


static func load_into(main) -> bool:
	if not FileAccess.file_exists(PATH):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var data: Dictionary = parsed
	main.sim_time = float(data.get("sim_time", 0.0))
	var t: Dictionary = data.get("tree", {})
	var tree: TreeState = main.tree
	tree.height = float(t.get("height", tree.height))
	tree.health = float(t.get("health", TreeState.HEALTH_CAP))
	tree.energy = float(t.get("energy", tree.energy))
	tree.water = float(t.get("water", tree.water))
	tree.nutrients = float(t.get("nutrients", tree.nutrients))
	tree.stage = int(t.get("stage", tree.stage))
	tree.auto_grow = bool(t.get("auto_grow", true))
	var s: Dictionary = data.get("soil", {})
	var soil: Soil = main.soil
	if s.has("water"):
		soil.water = PackedFloat32Array(s["water"])
		soil.nutrients = PackedFloat32Array(s["nutrients"])
	var r: Dictionary = data.get("roots", {})
	if r.has("points"):
		var pts := PackedVector3Array()
		for p in r["points"]:
			pts.append(Vector3(p[0], p[1], p[2]))
		var parents := PackedInt32Array()
		for p in r["parents"]:
			parents.append(int(p))
		main.roots.load_points(pts, parents)
	main.village.from_dict(data.get("village", {}))
	# Older saves have no skills: points for height already grown are handed out again.
	tree.skills.from_dict(data.get("skills", {}))
	var shoots := []
	for o in data.get("offshoots", []):
		shoots.append(Vector3(float(o[0]), 0.0, float(o[1])))
	main.set_offshoots(shoots)
	main.evolution.from_dict(data.get("evolution", {}))
	return true
