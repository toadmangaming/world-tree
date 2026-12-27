class_name SaveGame
extends RefCounted
## Saves and loads a whole tree and its world. Each tree has its own file (Legacy.save_path).


static func save(main, path: String = Legacy.save_path()) -> bool:
	var tree: TreeState = main.tree
	var roots: RootNetwork = main.roots
	var soil: Soil = main.soil
	var pts := []
	for i in roots.points.size():
		var p := roots.points[i]
		pts.append([p.x + roots.leftovers[i].x, p.y, p.z + roots.leftovers[i].y])
	var data := {
		"version": 3,  # 3: soil saved as touched chunks only.
		"sim_time": main.sim_time,
		"tree": {"height": tree.height, "health": tree.health, "energy": tree.energy, "water": tree.water,
			"nutrients": tree.nutrients, "stage": tree.stage, "auto_grow": tree.auto_grow,
			"seeking_roots": tree.seeking_roots},
		"roots": {"points": pts, "parents": Array(roots.parents)},
		"soil": soil.to_dict(),
		"village": main.village.to_dict(),
		"skills": tree.skills.to_dict(),
		"evolution": main.evolution.to_dict(),
		"church": main.church.to_dict(),
		"threats": main.threats.to_dict(),
		"finds": main.finds.to_dict(),
		"seasons": main.seasons.to_dict(),
		"stars": main.stars.to_dict(),
		"weather": main.weather_time,
		"petitions": main.petitions.to_dict(),
		"ages": main.ages.to_dict(),
		"goals": main.goals.to_dict(),
		"towns": main.town_life.to_dict(),
		"houses": main.houses.to_dict(),
		"caravans": main.caravans.to_dict(),
		"realms": main.realms.to_dict(),
		"wardens": main.wardens.to_dict(),
		"offshoots": main.offshoots.map(func(o: Vector3): return [o.x, o.z]),
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data))
	f.close()
	if f.get_error() != OK:
		return false
	Legacy.linked(path)
	return true


static func load_into(main, path: String = Legacy.save_path()) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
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
	main.rig.max_distance = TreeState.STAGE_VIEW[tree.stage]
	tree.auto_grow = bool(t.get("auto_grow", true))
	tree.seeking_roots = bool(t.get("seeking_roots", true))
	var s: Dictionary = data.get("soil", {})
	var soil: Soil = main.soil
	if not s.is_empty():
		soil.from_dict(s)
	var r: Dictionary = data.get("roots", {})
	if r.has("points"):
		var pts := PackedVector3Array()
		var leftovers := PackedVector2Array()
		for p in r["points"]:
			var v := Vector3(p[0], p[1], p[2])
			pts.append(v)
			leftovers.append(Vector2(p[0] - v.x, p[2] - v.z))
		var parents := PackedInt32Array()
		for p in r["parents"]:
			parents.append(int(p))
		main.roots.load_points(pts, parents, leftovers)
	main.village.from_dict(data.get("village", {}))
	# Older saves have no skills: points for height already grown are handed out again.
	tree.skills.from_dict(data.get("skills", {}))
	var shoots := []
	for o in data.get("offshoots", []):
		shoots.append(Vector3(float(o[0]), 0.0, float(o[1])))
	main.set_offshoots(shoots)
	main.evolution.from_dict(data.get("evolution", {}))
	main.church.from_dict(data.get("church", {}))
	main.threats.from_dict(data.get("threats", {}))
	main.town_life.from_dict(data.get("towns", {}))
	main.houses.from_dict(data.get("houses", {}))
	main.caravans.from_dict(data.get("caravans", {}))
	main.realms.from_dict(data.get("realms", {}))
	main.wardens.from_dict(data.get("wardens", []))
	main.finds.from_dict(data.get("finds", {}))
	main.seasons.from_dict(data.get("seasons", {}))
	main.stars.from_dict(data.get("stars", {}))
	main.weather_time = float(data.get("weather", main.sim_time))
	main.petitions.from_dict(data.get("petitions", {}))
	main.goals.from_dict(data.get("goals", {}))
	main.ages.from_dict(data.get("ages", {}))
	Legacy.linked(path)
	return true
