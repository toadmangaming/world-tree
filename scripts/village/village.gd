class_name Village
extends Node3D
## Thornwick: houses, fields and about 60 villagers with daily routines and feelings about the tree.
## Hidden from the player until the tree senses it. When the tree reaches 4 m, a merchant caravan
## passes on the road, stops to stare, and carries the tale to the village.

signal discovered_village
signal message(text: String)
signal announce(text: String)  ## Big on-screen banner.

const WALK_SPEED := 1.4
const RUN_SPEED := 3.2
const FOOD_PER_PERSON_PER_DAY := 1.0
const CROP_WATER_RATE := 0.03  ## Water a field cell's crops take per second.
const FOOD_PER_WATER := 0.45
const OFFERING_WATER := 6.0
const OFFERING_NUTRIENTS := 4.0
const CHOP_DRAIN := 1.6  ## Energy per second lost while someone chops the tree.
const MAX_TRIPS := 3  ## Villagers on the way to the tree at once.
const WATER_LEVEL := -0.6  ## Matches Terrain.water_level; people keep their feet above it.
const CARAVAN_SPEED := 1.3
const CARAVAN_STOP := 25.0  ## Seconds the caravan stops to look at the tree.
const CARAVAN_STAGE := 2  ## Tree stage (Sapling, 4 m) that brings the caravan.

var villagers: Array[Villager] = []
var views: Array[VillagerView] = []
var houses: Array = []  ## [{pos, door, node}]
var fields: Array = []  ## [{center, size, cells, node, health}]
var well_pos := Vector3.ZERO
var forge_pos := Vector3.ZERO
var food := 0.0
var discovered := false
var knows_tree := false  ## The village has heard of the tree.
var caravan_state := "waiting"  ## waiting, traveling, stopped, arrived
var caravan_s := 0.0  ## Meters along the road.
var caravan_stop_left := CARAVAN_STOP
var caravan_members: Array[int] = []
var _wagon: Node3D
var selected := -1

var _rng := RandomNumberGenerator.new()
var _soil: Soil
var _tree: TreeState
var _roots: RootNetwork
var _height_at: Callable
var _main: Node
var _time := 0.0
var _was_raining := false
var _fields_hurt_reported := -1000.0


func setup(main: Node, soil: Soil, tree: TreeState, roots: RootNetwork, height_at: Callable, world_seed: int) -> void:
	_main = main
	_soil = soil
	_tree = tree
	_roots = roots
	_height_at = height_at
	_rng.seed = world_seed + 77
	_build_layout()
	_populate()
	food = villagers.size() * 3.0
	for v in villagers:
		var view := VillagerView.new()
		add_child(view)
		view.setup(v, _rng)
		view.position = v.pos
		views.append(view)


func ground(p: Vector3) -> Vector3:
	return Vector3(p.x, _height_at.call(p.x, p.z), p.z)


func tree_base() -> Vector3:
	return ground(Vector3.ZERO)


# --- Layout -----------------------------------------------------------------------------------

func _build_layout() -> void:
	var c := WorldLayout.VILLAGE_CENTER
	well_pos = ground(c)
	var well := VillageBuilder.well()
	well.position = well_pos
	add_child(well)

	var to_tree := Vector2(-c.x, -c.z).normalized()
	var tree_angle := atan2(to_tree.y, to_tree.x)
	# Houses in a loose ring, leaving the side facing the tree open for the fields.
	var count := 12
	for i in count:
		var ang := tree_angle + PI * 0.45 + (PI * 1.1) * i / (count - 1) + _rng.randf_range(-0.08, 0.08)
		var r := _rng.randf_range(9.0, 14.0)
		var p := ground(c + Vector3(cos(ang) * r, 0, sin(ang) * r))
		var node := VillageBuilder.house(_rng)
		node.position = p
		node.rotation.y = atan2(c.x - p.x, c.z - p.z)  # door faces the well
		add_child(node)
		var door := p + (c - p).normalized() * float(node.get_meta("door_offset"))
		houses.append({"pos": p, "door": ground(door), "node": node})
		add_child(VillageBuilder.path(ground(door), well_pos))

	forge_pos = ground(c + Vector3(cos(tree_angle + PI) * 5.0, 0, sin(tree_angle + PI) * 5.0))
	var forge := VillageBuilder.forge()
	forge.position = forge_pos
	add_child(forge)

	# Fields on the side toward the tree, placed where the soil holds the most water.
	var candidates := []
	for i in 48:
		var ang := tree_angle + _rng.randf_range(-1.2, 1.2)
		var r := _rng.randf_range(12.0, 19.0)
		var p := c + Vector3(cos(ang) * r, 0, sin(ang) * r)
		candidates.append({"pos": p, "water": _water_capacity_around(p, 4.0)})
	candidates.sort_custom(func(a, b): return a["water"] > b["water"])
	for cand in candidates:
		if fields.size() >= 3:
			break
		var p: Vector3 = cand["pos"]
		var clear := true
		for f in fields:
			if WorldLayout.flat_distance(p, f["center"]) < 9.5:
				clear = false
		if not clear:
			continue
		var size := Vector2(9.0, 7.0)
		var node := VillageBuilder.field(size, _rng)
		node.position = ground(p)
		node.rotation.y = atan2(-p.x, -p.z) + PI * 0.5
		add_child(node)
		var cells := {}
		for gx in range(-4, 5, 2):
			for gz in range(-3, 4, 2):
				var local := node.transform.basis * Vector3(gx, 0, gz)
				var cell := _soil.index_at(p + local)
				if cell >= 0:
					cells[cell] = true
		fields.append({"center": ground(p), "size": size, "cells": cells.keys(), "node": node, "health": 1.0})
		add_child(VillageBuilder.path(ground(p), well_pos))


func _water_capacity_around(p: Vector3, radius: float) -> float:
	var total := 0.0
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var cell := _soil.index_at(p + Vector3(dx, 0, dz) * radius * 0.5)
			if cell >= 0:
				total += _soil.water_cap[cell]
	return total


func _populate() -> void:
	var used_names := {}
	for h in houses.size():
		var family: String = Names.FAMILIES[h % Names.FAMILIES.size()]
		var members: Array[int] = []
		var adults := 2 if _rng.randf() < 0.85 else 1
		var kids := _rng.randi_range(1, 3)
		var has_elder := _rng.randf() < 0.35
		for a in adults:
			var v := _new_villager(family, h, used_names, a == 1)
			v.age = _rng.randi_range(22, 50)
			v.job = [Villager.Job.FARMER, Villager.Job.FARMER, Villager.Job.WOODCUTTER, Villager.Job.HERBALIST,
				Villager.Job.SMITH][_rng.randi() % 5] if a == 0 else \
				[Villager.Job.FARMER, Villager.Job.HERBALIST, Villager.Job.FARMER][_rng.randi() % 3]
			members.append(v.id)
		if adults == 2:
			villagers[members[0]].spouse = members[1]
			villagers[members[1]].spouse = members[0]
		for k in kids:
			var child := _new_villager(family, h, used_names, _rng.randf() < 0.5)
			child.age = _rng.randi_range(4, 14)
			child.job = Villager.Job.CHILD
			for m in members:
				if villagers[m].job != Villager.Job.CHILD:
					villagers[m].children.append(child.id)
					child.parents.append(m)
			members.append(child.id)
		if has_elder:
			var elder := _new_villager(family, h, used_names, _rng.randf() < 0.5)
			elder.age = _rng.randi_range(62, 80)
			elder.job = Villager.Job.ELDER
	_add_caravan(used_names)


## The Millward merchants, away on the road when the game starts. They live in house 0.
func _add_caravan(used: Dictionary) -> void:
	var specs := [["Tobin", Villager.Job.MERCHANT, 44, false], ["Wenna", Villager.Job.MERCHANT, 40, true],
		["Halden", Villager.Job.GUARD, 30, false], ["Marigold", Villager.Job.CHILD, 9, true]]
	for spec in specs:
		var v := _new_villager("Millward", 0, used, spec[3])
		v.first_name = spec[0]
		v.job = spec[1]
		v.age = spec[2]
		v.activity = "away"
		v.inside = true
		caravan_members.append(v.id)
	var tobin := villagers[caravan_members[0]]
	var wenna := villagers[caravan_members[1]]
	tobin.spouse = wenna.id
	wenna.spouse = tobin.id
	for p in [tobin, wenna]:
		p.children.append(caravan_members[3])
		villagers[caravan_members[3]].parents.append(p.id)
	villagers[caravan_members[2]].traits = PackedStringArray(["brave"])
	_wagon = VillageBuilder.wagon()
	_wagon.name = "Wagon"
	add_child(_wagon)
	_wagon.visible = false


func _new_villager(family: String, home: int, used: Dictionary, female: bool) -> Villager:
	var v := Villager.new()
	v.id = villagers.size()
	v.family_name = family
	v.home = home
	var pool: Array = Names.FEMALE if female else Names.MALE
	for attempt in 10:
		v.first_name = pool[_rng.randi() % pool.size()]
		if not used.has(v.first_name):
			break
	used[v.first_name] = true
	v.traits = PackedStringArray([Names.TRAITS[_rng.randi() % Names.TRAITS.size()]])
	v.love = clampf(0.3 + _rng.randf_range(-0.12, 0.12) + (0.12 if "pious" in v.traits else 0.0) \
		- (0.1 if "skeptical" in v.traits else 0.0), 0.0, 1.0)
	v.fear = clampf(0.08 + (0.1 if "timid" in v.traits else 0.0), 0.0, 1.0)
	v.pos = houses[home]["door"]
	v.target = v.pos
	v.think_time = _rng.randf() * 3.0
	villagers.append(v)
	return v


func random_name(rng: RandomNumberGenerator, not_id: int) -> String:
	var i := rng.randi() % villagers.size()
	if i == not_id:
		i = (i + 1) % villagers.size()
	return villagers[i].first_name


# --- Simulation -------------------------------------------------------------------------------

func sim_step(delta: float, sim_time: float, hour: float, raining: bool) -> void:
	_time = sim_time
	_check_discovery()
	_update_caravan(delta)
	_grow_crops(delta)
	_eat(delta)
	if raining and not _was_raining:
		broadcast("rain", Vector3.ZERO, INF, "")
	_was_raining = raining
	var trips := 0
	for v in villagers:
		if v.activity in ["to_tree", "at_tree", "chop"]:
			trips += 1
	for v in villagers:
		v.bubble_time -= delta
		v.speak_cooldown -= delta
		v.think_time -= delta
		_drift_feelings(v, delta)
		if v.think_time <= 0.0:
			v.think_time = _rng.randf_range(2.0, 4.0)
			trips += _think(v, hour, trips)
		_act(v, delta)


func _check_discovery() -> void:
	if discovered:
		return
	var near := _tree.sense_radius() >= WorldLayout.village_distance(Vector3.ZERO) - WorldLayout.DISCOVER_MARGIN
	if not near:
		var closest := _roots.nearest_point(WorldLayout.VILLAGE_CENTER, WorldLayout.DISCOVER_MARGIN)
		near = closest >= 0
	if near:
		discovered = true
		if not knows_tree:
			knows_tree = true
			for v in villagers:
				v.remember("caravan_tale", _time)
		discovered_village.emit()


func _grow_crops(delta: float) -> void:
	for f in fields:
		var taken := 0.0
		var want := 0.0
		for cell: int in f["cells"]:
			var t := minf(_soil.water[cell], CROP_WATER_RATE * delta)
			want += CROP_WATER_RATE * delta
			_soil.water[cell] -= t
			taken += t
		food += taken * FOOD_PER_WATER
		var h: float = taken / want if want > 0.0 else 1.0
		f["health"] = lerpf(f["health"], h, clampf(delta * 0.05, 0.0, 1.0))
		var crops: MultiMeshInstance3D = f["node"].get_node("crops")
		var mat: StandardMaterial3D = crops.get_meta("material")
		mat.albedo_color = Color(0.55, 0.45, 0.22).lerp(Color(0.42, 0.62, 0.22), clampf(f["health"], 0.0, 1.0))
	# Roots in the fields: farmers notice and blame the tree.
	if knows_tree and _time - _fields_hurt_reported > 120.0:
		for f in fields:
			var root_m := 0.0
			for cell: int in f["cells"]:
				root_m += float(_roots.cell_lengths.get(cell, 0.0))
			if root_m > 1.0 and f["health"] < 0.7:
				_fields_hurt_reported = _time
				for v in villagers:
					if v.job == Villager.Job.FARMER or _rng.randf() < 0.3:
						v.remember("roots_in_fields", _time)
						v.love = maxf(v.love - 0.04, 0.0)
						v.fear = minf(v.fear + 0.03, 1.0)
				message.emit("Thornwick's farmers found your roots in their fields")
				break


func _eat(delta: float) -> void:
	var day: float = _main.DAY_LENGTH
	var need := villagers.size() * FOOD_PER_PERSON_PER_DAY * delta / day
	var eaten := minf(need, food)
	food -= eaten
	var fed := eaten / need if need > 0.0 else 1.0
	for v in villagers:
		if fed > 0.99:
			v.hunger = maxf(v.hunger - delta / day * 2.0, 0.05)
		else:
			v.hunger = minf(v.hunger + delta / day * (1.0 - fed) * 1.5, 1.0)


func _drift_feelings(v: Villager, delta: float) -> void:
	var day: float = _main.DAY_LENGTH
	v.fear = move_toward(v.fear, 0.05, delta / day * 0.06)
	v.love = move_toward(v.love, 0.3, delta / day * 0.03)
	if v.hunger > 0.6 and knows_tree:
		v.love = maxf(v.love - delta / day * 0.05, 0.0)
	if v.sick:
		v.health = maxf(v.health - delta / day * 0.15, 0.15)
		if v.health <= 0.15 and _rng.randf() < delta / day * 0.5:
			v.sick = false  # Pulls through, barely.
	else:
		v.health = minf(v.health + delta / day * 0.2, 1.0)
		if v.job != Villager.Job.WANDERER and _rng.randf() < delta / day * 0.012:
			v.sick = true


## Decides what to do next. Returns 1 if the villager just set out for the tree.
func _think(v: Villager, hour: float, trips: int) -> int:
	if v.activity in ["away", "caravan"]:
		return 0
	if v.activity in ["to_tree", "at_tree", "chop", "flee"]:
		return 0
	var home: Dictionary = houses[v.home]
	if v.sick or hour >= 21.0 or hour < 6.0:
		_go(v, "home", home["door"])
		return 0
	var gathering := (hour >= 12.0 and hour < 13.0) or (hour >= 17.0 and hour < 21.0 and v.id % 2 == 0)
	if hour >= 17.0 and not gathering:
		_go(v, "home", home["door"])
		return 0
	# Errands to the tree.
	if knows_tree and trips < MAX_TRIPS and v.job != Villager.Job.CHILD and not gathering:
		var dev := v.devotion()
		if dev > 0.5 and _rng.randf() < 0.02 * dev:
			v.errand = "offering"
			v.carrying = "water" if _rng.randf() < 0.6 else "compost"
			_go(v, "to_tree", _spot_near_tree(2.0))
			v.say(Dialogue.line(v, Dialogue.pick_topic(v, self, _time, _rng), self, _rng))
			return 1
		if v.job == Villager.Job.WOODCUTTER and v.love < 0.2 and v.fear < 0.35 and _tree.height > 1.5 \
				and _rng.randf() < 0.01:
			v.errand = "chop"
			_go(v, "to_tree", _spot_near_tree(1.2))
			return 1
		if ("curious" in v.traits or v.job == Villager.Job.HERBALIST) and _rng.randf() < 0.004:
			v.errand = "visit"
			_go(v, "to_tree", _spot_near_tree(4.0))
			return 1
	if gathering:
		if v.activity != "gather" or v.pos.distance_to(v.target) < 0.3 and _rng.randf() < 0.2:
			_go(v, "gather", _around(well_pos, 2.5, 6.0))
		_maybe_talk(v)
		return 0
	if v.activity != "work" or (v.pos.distance_to(v.target) < 0.3 and _rng.randf() < 0.25):
		_go(v, "work", _work_spot(v))
	elif _rng.randf() < 0.05 and v.speak_cooldown <= 0.0:
		v.say(Dialogue.line(v, Dialogue.pick_topic(v, self, _time, _rng), self, _rng))
		v.speak_cooldown = 20.0
	return 0


func _update_caravan(delta: float) -> void:
	match caravan_state:
		"waiting":
			if _tree.stage < CARAVAN_STAGE:
				return
			# Start just beyond what the tree can see, so the player watches it roll in.
			var near_s := WorldLayout.road_closest_s(Vector3.ZERO)
			var side := WorldLayout.road_distance(Vector3.ZERO)
			var sense := _tree.sense_radius()
			caravan_s = maxf(near_s - sqrt(maxf(sense * sense - side * side, 0.0)) - 12.0, 0.0)
			caravan_state = "traveling"
			for id in caravan_members:
				villagers[id].activity = "caravan"
				villagers[id].inside = false
			_place_caravan()
			for id in caravan_members:
				# They travel with the wagon from the start, not from the village.
				villagers[id].pos = villagers[id].target
				villagers[id].waypoints.clear()
			announce.emit("Wheels creak on the nearby road\nA caravan is coming")
			message.emit("A merchant caravan is coming along the road")
		"traveling":
			caravan_s += CARAVAN_SPEED * delta
			var near_s := WorldLayout.road_closest_s(Vector3.ZERO)
			if caravan_stop_left > 0.0 and caravan_s >= near_s:
				caravan_s = near_s
				caravan_state = "stopped"
				message.emit("The caravan has stopped to stare at you. Click them to listen in.")
			if caravan_s >= WorldLayout.road_length():
				_caravan_arrives()
				return
			_place_caravan()
			for id in caravan_members:
				var v := villagers[id]
				if v.speak_cooldown <= 0.0 and _rng.randf() < 0.004:
					v.say(Dialogue.line(v, "job_" + v.job_name(), self, _rng))
					v.speak_cooldown = 15.0
		"stopped":
			caravan_stop_left -= delta
			for id in caravan_members:
				var v := villagers[id]
				if v.speak_cooldown <= 0.0 and _rng.randf() < 0.03:
					v.say(Dialogue.line(v, "caravan", self, _rng))
					v.speak_cooldown = 7.0
					v.love = minf(v.love + 0.05, 1.0)
			if caravan_stop_left <= 0.0:
				caravan_state = "traveling"
				villagers[caravan_members[0]].say("Come on. Thornwick will want to hear about this.")


func _place_caravan() -> void:
	var p := ground(WorldLayout.road_point(caravan_s))
	var ahead := WorldLayout.road_point(caravan_s + 1.0)
	_wagon.position = p
	_wagon.rotation.y = atan2(ahead.x - p.x, ahead.z - p.z)
	var offsets := [-3.2, -4.6, 5.2, -6.0]
	var sides := [0.9, -0.9, 0.6, 0.0]
	var dir := Vector2(ahead.x - p.x, ahead.z - p.z).normalized()
	var side := Vector3(-dir.y, 0, dir.x)
	for i in caravan_members.size():
		var v := villagers[caravan_members[i]]
		v.waypoints.clear()
		var spot: Vector3 = WorldLayout.road_point(maxf(caravan_s + offsets[i], 0.0)) + side * sides[i]
		v.target = ground(spot)
		if caravan_state == "stopped":
			# Turn to face the tree.
			v.target = ground(spot + (Vector3.ZERO - spot).normalized() * 0.4)


func _caravan_arrives() -> void:
	caravan_state = "arrived"
	_place_caravan()
	for id in caravan_members:
		villagers[id].activity = "home"
		villagers[id].pos = houses[villagers[id].home]["door"]
		villagers[id].target = villagers[id].pos
	if not knows_tree:
		knows_tree = true
		for v in villagers:
			v.remember("caravan_tale", _time)
	message.emit("The caravan reached a village far down the road. They are telling everyone about you.")


func _act(v: Villager, delta: float) -> void:
	var speed := RUN_SPEED if v.activity == "flee" else WALK_SPEED * (0.7 if v.job == Villager.Job.ELDER else 1.0)
	if v.activity == "caravan":
		speed = CARAVAN_SPEED * 2.5  # Keep up with the wagon.
	var to := v.target - v.pos
	var flat := Vector2(to.x, to.z)
	if flat.length() > 0.05:
		var stepv := flat.limit_length(speed * delta)
		v.pos = ground(v.pos + Vector3(stepv.x, 0, stepv.y))
		return
	# Arrived at this leg; walk the next one if the route has more.
	if not v.waypoints.is_empty():
		v.target = v.waypoints.pop_front()
		return
	match v.activity:
		"home":
			v.inside = true
		"to_tree":
			_arrive_at_tree(v)
		"at_tree":
			v.activity_time -= delta
			if v.activity_time <= 0.0:
				_leave_tree(v)
		"chop":
			v.activity_time -= delta
			_tree.energy = maxf(_tree.energy - CHOP_DRAIN * delta, 0.0)
			if v.fear > 0.4 or v.activity_time <= 0.0:
				if v.fear > 0.4:
					v.say("It's alive! Run!")
				_leave_tree(v, v.fear > 0.4)
		"return", "flee":
			v.activity = "home"
			v.errand = ""


func _arrive_at_tree(v: Villager) -> void:
	match v.errand:
		"offering":
			if v.carrying == "water":
				_tree.water = minf(_tree.water + OFFERING_WATER, _tree.water_cap())
			else:
				_tree.nutrients = minf(_tree.nutrients + OFFERING_NUTRIENTS, _tree.nutrient_cap())
			message.emit("%s brought you %s" % [v.full_name(), v.carrying])
			v.carrying = ""
			v.activity = "at_tree"
			v.activity_time = 6.0
			broadcast("offering_seen", v.pos, 15.0, v.first_name)
		"chop":
			v.activity = "chop"
			v.activity_time = 25.0
			v.say(Dialogue.line(v, "chop", self, _rng))
			message.emit("%s is chopping at your trunk!" % v.full_name())
			broadcast("chop_seen", v.pos, INF, v.first_name)
		_:
			v.activity = "at_tree"
			v.activity_time = 10.0
			if v.speak_cooldown <= 0.0:
				v.say(Dialogue.line(v, Dialogue.pick_topic(v, self, _time, _rng), self, _rng))
				v.speak_cooldown = 15.0
			if _tree.height > 3.0:
				v.love = minf(v.love + 0.03, 1.0)


func _leave_tree(v: Villager, running: bool = false) -> void:
	v.activity = "flee" if running else "return"
	v.waypoints = _route(v.pos, houses[v.home]["door"])
	v.target = v.waypoints.pop_front()


## Long walks follow the road so nobody wades through lakes. Short ones go straight.
func _route(from: Vector3, to: Vector3) -> Array:
	if WorldLayout.flat_distance(from, to) < 40.0:
		return [to]
	var s_from := WorldLayout.road_closest_s(from)
	var s_to := WorldLayout.road_closest_s(to)
	var path: Array = [ground(WorldLayout.road_point(s_from))]
	var step := 6.0 if s_to > s_from else -6.0
	var s := s_from + step
	while (step > 0.0 and s < s_to) or (step < 0.0 and s > s_to):
		path.append(ground(WorldLayout.road_point(s)))
		s += step
	path.append(ground(WorldLayout.road_point(s_to)))
	path.append(to)
	return path


func _go(v: Villager, activity: String, dest: Vector3) -> void:
	v.activity = activity
	v.waypoints = _route(v.pos, dest)
	v.target = v.waypoints.pop_front()
	if activity != "home" or v.pos.distance_to(dest) > 0.3:
		v.inside = false


func _maybe_talk(v: Villager) -> void:
	if v.speak_cooldown > 0.0 or _rng.randf() > 0.25:
		return
	for o in villagers:
		if o == v or o.inside or o.speak_cooldown > 0.0:
			continue
		if v.pos.distance_to(o.pos) < 3.0:
			var topic := Dialogue.pick_topic(v, self, _time, _rng)
			var text := Dialogue.line(v, topic, self, _rng, o)
			v.say(text)
			o.log_line(v.first_name, text)
			var answer := Dialogue.reply(o, topic, _rng)
			o.bubble = answer
			o.bubble_time = 4.0
			o.log_line(o.first_name, answer)
			v.log_line(o.first_name, answer)
			# Feelings about the tree spread through talk.
			if topic in ["adore", "fruit", "healed", "healed_other"]:
				o.love = minf(o.love + 0.01, 1.0)
			elif topic in ["afraid", "writhe", "roots_in_fields"]:
				o.fear = minf(o.fear + 0.01, 1.0)
			v.speak_cooldown = 12.0
			o.speak_cooldown = 8.0
			return


func _work_spot(v: Villager) -> Vector3:
	match v.job:
		Villager.Job.FARMER:
			var f: Dictionary = fields[v.id % fields.size()]
			return _around(f["center"], 0.0, 3.5)
		Villager.Job.WOODCUTTER:
			var away := Vector3(WorldLayout.VILLAGE_CENTER.x, 0, WorldLayout.VILLAGE_CENTER.z).normalized()
			return _around(WorldLayout.VILLAGE_CENTER + away * 24.0, 0.0, 12.0)
		Villager.Job.HERBALIST:
			# Herbalists gather along the road west of the village.
			var length := WorldLayout.road_length()
			return _around(WorldLayout.road_point(_rng.randf_range(length * 0.75, length * 0.93)), 2.0, 8.0)
		Villager.Job.SMITH:
			return _around(forge_pos, 1.2, 2.0)
		Villager.Job.ELDER, Villager.Job.MERCHANT:
			return _around(well_pos, 1.5, 3.0)
		Villager.Job.GUARD:
			return _around(WorldLayout.VILLAGE_CENTER, 8.0, 16.0)
		_:
			return _around(well_pos, 2.0, 9.0)


func _around(center: Vector3, min_r: float, max_r: float) -> Vector3:
	var p := ground(center)
	for attempt in 12:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(min_r, max_r)
		p = ground(center + Vector3(cos(a) * r, 0, sin(a) * r))
		if p.y > WATER_LEVEL + 0.2:
			return p
	return ground(center)


func _spot_near_tree(radius: float) -> Vector3:
	var dir := Vector3(WorldLayout.VILLAGE_CENTER.x, 0, WorldLayout.VILLAGE_CENTER.z).normalized()
	var trunk := 0.3 + _tree.height * 0.06
	var side := Vector3(-dir.z, 0, dir.x) * _rng.randf_range(-1.5, 1.5)
	return ground(dir * (radius + trunk) + side)


## Tells villagers within `radius` of `pos` about something that happened.
func broadcast(type: String, pos: Vector3, radius: float, subject: String) -> void:
	for v in villagers:
		if radius == INF or WorldLayout.flat_distance(v.pos, pos) <= radius:
			v.remember(type, _time, subject)


# --- Tree powers ------------------------------------------------------------------------------

func bear_fruit() -> void:
	food += 25.0
	for v in villagers:
		if knows_tree:
			v.love = minf(v.love + (0.14 if v.hunger > 0.5 else 0.07), 1.0)
			v.remember("fruit", _time)


func heal(index: int) -> bool:
	var v := villagers[index]
	var was_sick := v.sick
	v.sick = false
	v.health = 1.0
	v.love = minf(v.love + (0.4 if was_sick else 0.1), 1.0)
	v.remember("healed", _time)
	for o in villagers:
		if o == v:
			continue
		var family := o.spouse == v.id or v.id in o.children or v.id in o.parents
		o.love = minf(o.love + (0.15 if family else 0.04 if was_sick else 0.0), 1.0)
		if was_sick:
			o.remember("healed_other", _time, v.first_name)
	v.say("I... I feel whole again!" if was_sick else "Warmth, from the roots... thank you.")
	return was_sick


func writhe() -> int:
	var scared := 0
	for v in villagers:
		var near_tree := WorldLayout.flat_distance(v.pos, Vector3.ZERO) < 20.0
		var near_root := _roots.nearest_point(v.pos, 6.0) >= 0
		if (near_tree or near_root) and not v.inside:
			v.fear = minf(v.fear + 0.35, 1.0)
			v.love = maxf(v.love - 0.06, 0.0)
			v.remember("writhe", _time)
			v.say("The roots! The roots are moving!")
			if v.activity in ["to_tree", "at_tree", "chop"]:
				_leave_tree(v, true)
			scared += 1
		elif knows_tree:
			v.fear = minf(v.fear + 0.08, 1.0)
			v.remember("writhe", _time)
	return scared


# --- Info, picking and views ------------------------------------------------------------------

func average_love() -> float:
	var t := 0.0
	for v in villagers:
		t += v.love
	return t / villagers.size()


func average_fear() -> float:
	var t := 0.0
	for v in villagers:
		t += v.fear
	return t / villagers.size()


func days_of_food() -> float:
	return food / (villagers.size() * FOOD_PER_PERSON_PER_DAY)


func is_visible_to_player(v: Villager) -> bool:
	return discovered or WorldLayout.flat_distance(v.pos, Vector3.ZERO) <= _tree.sense_radius() + 4.0


func pick(pos: Vector3, radius: float) -> int:
	var best := -1
	var best_d := radius
	for v in villagers:
		if v.inside or not is_visible_to_player(v):
			continue
		var d := WorldLayout.flat_distance(v.pos, pos)
		if d < best_d:
			best_d = d
			best = v.id
	return best


func refresh_views(delta: float) -> void:
	for child in get_children():
		if child is VillagerView or child == _wagon:
			continue
		if child is Node3D:
			child.visible = discovered
	if caravan_state == "waiting":
		_wagon.visible = false
	else:
		_wagon.visible = discovered or WorldLayout.flat_distance(_wagon.position, Vector3.ZERO) <= _tree.sense_radius() + 6.0
	for i in views.size():
		views[i].refresh(delta, is_visible_to_player(villagers[i]), i == selected)


func to_dict() -> Dictionary:
	var vs := []
	for v in villagers:
		vs.append(v.to_dict())
	return {"food": food, "discovered": discovered, "knows_tree": knows_tree, "caravan_state": caravan_state,
		"caravan_s": caravan_s, "caravan_stop_left": caravan_stop_left, "villagers": vs}


func from_dict(d: Dictionary) -> void:
	food = d.get("food", food)
	discovered = d.get("discovered", false)
	knows_tree = d.get("knows_tree", false)
	caravan_state = d.get("caravan_state", "waiting")
	caravan_s = d.get("caravan_s", 0.0)
	caravan_stop_left = d.get("caravan_stop_left", CARAVAN_STOP)
	if caravan_state != "waiting":
		_place_caravan()
	var vs: Array = d.get("villagers", [])
	for i in mini(vs.size(), villagers.size()):
		var v := villagers[i]
		v.from_dict(vs[i])
		views[i].position = v.pos
		# Routes aren't saved; pick the walk back up from where they stand.
		match v.activity:
			"to_tree":
				_go(v, "to_tree", _spot_near_tree(2.0))
			"return", "flee":
				var act := v.activity
				_go(v, act, houses[v.home]["door"])
			"home":
				if not v.inside:
					_go(v, "home", houses[v.home]["door"])
