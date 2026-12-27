class_name Village
extends Node3D
## Thornwick: houses, fields and about 60 villagers with daily routines and feelings about the tree.
## Hidden from the player until the tree senses it. When the tree reaches 4 m, a merchant caravan
## passes on the road, stops to stare, and carries the tale to the village.

signal discovered_village
signal message(text: String)
signal prayed(id: int)  ## Someone who walked out to pray has knelt at the trunk (see Petitions).
signal announce(text: String)  ## Big on-screen banner.

const WALK_SPEED := 1.4
const RUN_SPEED := 3.2
const FOOD_PER_PERSON_PER_DAY := 1.0
const CROP_WATER_RATE := 0.012  ## Water a field cell's crops take per second.
const FOOD_PER_WATER := 0.55
const BARN_DAYS := 6.0  ## Days of food the barns hold. The fields' surplus past that is lost, so winter bites.
const OFFERING_WATER := 6.0
const OFFERING_NUTRIENTS := 4.0
const CHOP_DRAIN := 0.8  ## Energy (sap) per second lost while someone chops the tree.
const CHOP_HURT := 0.9  ## Health per second an axe takes from the tree.
const MAX_TRIPS := 3  ## Villagers on the way to the tree at once.
const WATER_LEVEL := -0.6  ## Matches Terrain.water_level; people keep their feet above it.
const CARAVAN_SPEED := 1.3
const CARAVAN_STOP := 45.0  ## Seconds the caravan stops to look at the tree.
const CARAVAN_STAGE := 2
const BUCKET_WATER := 6.0  ## Soil water one bucket adds around where it's poured.  ## Tree stage (Sapling, 4 m) that brings the caravan.

var villagers: Array[Villager] = []
var views: Array[VillagerView] = []
var houses: Array = []  ## [{pos, door, node}]
var fields: Array = []  ## [{center, size, cells, node, health}]
var well_pos := Vector3.ZERO
var forge_pos := Vector3.ZERO
var alehouse_pos := Vector3.ZERO
var pond_pos := Vector3(INF, 0, INF)
var church_pos := Vector3.ZERO
var manor_pos := Vector3.ZERO
var barn_door := Vector3.ZERO
var woods_pos := Vector3.ZERO  ## Where the woodcutters fell timber.
var sheep_spots: Array = []
var structures: Array = []  ## [{node, points}] shown once any point is perceived.
var offerings_made := 0
var food := 0.0
var discovered := false
var knows_tree := false  ## The village has heard of the tree.
var caravan_state := "waiting"  ## waiting, traveling, stopped, arrived
var caravan_s := 0.0  ## Meters along the road.
var caravan_stop_left := CARAVAN_STOP
var caravan_members: Array[int] = []
var _wagon: Node3D
var selected := -1
## Game seconds between villager updates (0: every tick). Main raises it at high speeds.
var villager_step := 0.0
var _villager_dt := 0.0

var _rng := RandomNumberGenerator.new()
var _soil: Soil
var _tree: TreeState
var _roots: RootNetwork
var _height_at: Callable
var _main: Node
var _perception: Perception
var _rot: Perception
var _feeling_skills := false  ## Any skill that changes how people near the tree feel.
var _view_refresh := 0.0
var _time := 0.0
var _crop_time := 0.0
const CROP_EVERY := 0.2  ## Seconds of game time between crop waterings.
var _was_raining := false
var _fields_hurt_reported := -1000.0
var _raining := false
var _bell_day := -1


func setup(main: Node, soil: Soil, tree: TreeState, roots: RootNetwork, height_at: Callable, world_seed: int,
		perception: Perception) -> void:
	_main = main
	_perception = perception
	_rot = main.rot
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
# Modelled on a late-medieval English nucleated village: one street lined with houses, each in its
# toft with a long fenced croft behind; a green with the well and pond; the parish church; the
# lord's manor and barn; a smithy and an alehouse; then three great open fields, one left fallow.

func _build_layout() -> void:
	var d := WorldLayout.STREET_DIR
	var north := WorldLayout.street_side()
	var fence_segments := []

	# The green, its well and pond.
	well_pos = ground(WorldLayout.village_point(-3.0, 8.0))
	_place(VillageBuilder.well(), well_pos, Basis.IDENTITY, 1.5)
	pond_pos = ground(WorldLayout.village_point(2.5, 15.0))
	_place(VillageBuilder.pond(1.9), pond_pos, Basis.IDENTITY, 2.5)

	# Homes along the street. North doors face south onto the street, south doors face north.
	var slots := []
	for u: float in [-36.0, -27.0, -18.0, -9.0, 9.0, 18.0, 27.0]:
		slots.append([u, 1.0, "home"])
	for u: float in [-36.0, -27.0, -18.0, 18.0, 27.0]:
		slots.append([u, -1.0, "home"])
	slots.append([9.0, -1.0, "alehouse"])
	for slot in slots:
		var u: float = slot[0]
		var side: float = slot[1]
		var kind: String = slot[2]
		var node: Node3D
		if kind == "alehouse":
			node = VillageBuilder.alehouse(_rng)
		else:
			node = VillageBuilder.house(_rng, _rng.randf() < 0.65)
		var size: Vector2 = node.get_meta("size")
		var front := -north * side  # Toward the street.
		var basis := Basis(d * side, Vector3.UP, front)
		var pos := ground(WorldLayout.village_point(u + _rng.randf_range(-0.6, 0.6), side * (5.0 + size.y * 0.5)))
		_place(node, pos, basis, size.x * 0.5)
		var door := ground(pos + front * float(node.get_meta("door_offset")))
		houses.append({"pos": pos, "door": door, "node": node})
		if kind == "alehouse":
			alehouse_pos = door
			continue
		# The croft behind the house: wattle-fenced, with a vegetable patch.
		var back := side * 21.0
		var near := side * (5.0 + size.y + 0.8)
		var a := WorldLayout.village_point(u - 4.2, side * 5.0)
		var b := WorldLayout.village_point(u - 4.2, back)
		var c := WorldLayout.village_point(u + 4.2, back)
		var e := WorldLayout.village_point(u + 4.2, side * 5.0)
		fence_segments.append_array([[a, b], [b, c], [c, e]])
		var garden := VillageBuilder.garden(Vector2(6.0, 5.0), _rng)
		var garden_at := ground(WorldLayout.village_point(u, (near + back) * 0.5 - side * 3.0))
		_place(garden, garden_at, Basis(d, Vector3.UP, -north), 3.0)
		houses[houses.size() - 1]["garden"] = garden_at

	# The smithy, on the south side of the street.
	var smithy := VillageBuilder.smithy(_rng)
	var smithy_at := ground(WorldLayout.village_point(-9.0, -7.0))
	_place(smithy, smithy_at, Basis(-d, Vector3.UP, north), 3.0)
	forge_pos = ground(smithy_at + north * 2.6)

	# The church, up a lane from the green, in its walled churchyard.
	var church_at := ground(WorldLayout.village_point(-1.0, 29.0))
	church_pos = ground(church_at - north * 6.0)
	_place(VillageBuilder.church(), church_at, Basis(d, Vector3.UP, -north), 10.0)
	_place(VillageBuilder.churchyard(Vector2(25.0, 12.0), _rng), church_at, Basis(d, Vector3.UP, -north), 12.0)

	# The lord's manor and his great barn, south down a lane.
	var manor_at := ground(WorldLayout.village_point(6.0, -27.0))
	manor_pos = ground(manor_at + north * 5.2)  # Clear of the porch steps.
	_place(VillageBuilder.manor(), manor_at, Basis(-d, Vector3.UP, north), 8.0)
	var barn_at := ground(WorldLayout.village_point(-14.0, -30.0))
	_place(VillageBuilder.barn(_rng), barn_at, Basis(-d, Vector3.UP, north), 7.0)
	barn_door = ground(barn_at + north * 4.8)
	woods_pos = ground(WorldLayout.village_point(-10.0, 66.0))
	_place(_lane([WorldLayout.village_point(0.0, 0.0), WorldLayout.village_point(1.5, -22.0)]), Vector3.ZERO,
		Basis.IDENTITY, 0.0, [WorldLayout.village_point(0.5, -11.0)])
	_place(_lane([WorldLayout.village_point(0.0, 0.0), WorldLayout.village_point(-2.0, 23.0)]), Vector3.ZERO,
		Basis.IDENTITY, 0.0, [WorldLayout.village_point(-1.0, 11.0)])

	var fences := VillageBuilder.fences(fence_segments, _height_at)
	var fence_points := []
	for seg in fence_segments:
		fence_points.append(seg[0].lerp(seg[1], 0.5))
	_place(fences, Vector3.ZERO, Basis.IDENTITY, 0.0, fence_points)

	# The three open fields, ploughed in strips. Crops one year, beans the next, then fallow.
	_add_field(-46.0, 23.0, Vector2(31.0, 18.0), 1.0, false)
	_add_field(13.0, 23.0, Vector2(27.0, 18.0), 1.0, false)
	_add_field(-46.0, -23.0, Vector2(25.0, 19.0), -1.0, true)
	# Hay meadow with stacks, south-east.
	var stacks := []
	for i in 5:
		stacks.append(ground(WorldLayout.village_point(_rng.randf_range(16.0, 34.0), -_rng.randf_range(25.0, 38.0))))
	_place(VillageBuilder.haystacks(stacks), Vector3.ZERO, Basis.IDENTITY, 0.0, stacks)


## Adds a building or prop and remembers where it is, so it only shows once the tree perceives it.
func _place(node: Node3D, pos: Vector3, basis: Basis, radius: float, points: Array = []) -> void:
	node.transform = Transform3D(basis, pos)
	add_child(node)
	var pts := points.duplicate()
	if pts.is_empty():
		pts.append(pos)
		if radius > 0.0:
			for a in 4:
				pts.append(pos + Vector3(cos(a * PI * 0.5), 0, sin(a * PI * 0.5)) * radius)
	structures.append({"node": node, "points": pts})


func _add_field(u0: float, v0: float, size: Vector2, side: float, fallow: bool) -> void:
	var u := WorldLayout.STREET_DIR
	var v := WorldLayout.street_side() * side
	var origin := WorldLayout.VILLAGE_CENTER + u * u0 + WorldLayout.street_side() * v0
	var built := VillageBuilder.open_field(origin, u, v, size, fallow, _height_at, WATER_LEVEL, _rng)
	var pts := []
	var cells := {}
	for gx in range(0, int(size.x) + 1, 4):
		for gz in range(0, int(size.y) + 1, 4):
			var p := origin + u * gx + v * gz
			if gx % 8 == 0 and gz % 8 == 0:
				pts.append(p)
			var cell := _soil.index_at(p)
			if cell >= 0:
				cells[cell] = true
	_place(built["node"], Vector3.ZERO, Basis.IDENTITY, 0.0, pts)
	var center := ground(origin + u * size.x * 0.5 + v * size.y * 0.5)
	if fallow:
		var flock := []
		for i in 9:
			flock.append(ground(origin + u * _rng.randf_range(2.0, size.x - 2.0) + v * _rng.randf_range(2.0, size.y - 2.0)))
		_place(VillageBuilder.sheep(flock, _rng), Vector3.ZERO, Basis.IDENTITY, 0.0, flock)
		sheep_spots = flock
		return
	fields.append({"center": center, "origin": origin, "u": u, "v": v, "size": size, "cells": cells.keys(),
		"node": built["node"], "material": built["material"], "health": 1.0})


## A trodden dirt lane between points, following the ground.
func _lane(points: Array) -> MeshInstance3D:
	var kit := MeshKit.new()
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		var dir := (b - a).normalized()
		var side := Vector3(-dir.z, 0, dir.x) * 0.9
		var steps := maxi(int(WorldLayout.flat_distance(a, b) / 2.0), 1)
		for j in steps:
			var p0 := a.lerp(b, float(j) / steps)
			var p1 := a.lerp(b, float(j + 1) / steps)
			var q := [p0 + side, p0 - side, p1 - side, p1 + side]
			for k in 4:
				q[k].y = _height_at.call(q[k].x, q[k].z) + 0.22
			kit.quad_up(q[0], q[1], q[2], q[3], Color(0.50, 0.42, 0.30))
	var mi := MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = VillageBuilder.shared()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _water_capacity_around(p: Vector3, radius: float) -> float:
	var total := 0.0
	for dx in range(-2, 3):
		for dz in range(-2, 3):
			var cell := _soil.index_at(p + Vector3(dx, 0, dz) * radius * 0.5)
			total += _soil.water_cap(cell)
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
	if int(sim_time * 2.0) != int((sim_time - delta) * 2.0):
		_check_discovery()
	_update_caravan(delta)
	_crop_time += delta
	if _crop_time >= CROP_EVERY - 1e-6:  # Every field cell drinks, so not every tick.
		_grow_crops(_crop_time)
		_crop_time = 0.0
	_eat(delta)
	if raining and not _was_raining:
		broadcast("rain", Vector3.ZERO, INF, "")
	_was_raining = raining
	_raining = raining
	var sk := _tree.skills
	_feeling_skills = sk.has("kindly_shade") or sk.has("dread_presence") or sk.has("evo_sun") or sk.has("evo_death")
	# At high game speeds the villagers move in a few longer steps per frame instead of many short
	# ones (the main cost of the village at 10x); see villager_step.
	_villager_dt += delta
	if _villager_dt + 1e-6 < villager_step:
		return
	var vd := _villager_dt
	_villager_dt = 0.0
	var trips := 0
	for v in villagers:
		if v.activity in ["to_tree", "at_tree", "chop"]:
			trips += 1
	for v in villagers:
		v.heard = _perception.sees(v.pos)
		v.bubble_time -= vd
		v.speak_cooldown -= vd
		v.think_time -= vd
		_drift_feelings(v, vd)
		if v.think_time <= 0.0:
			v.think_time = _rng.randf_range(2.0, 4.0)
			trips += _think(v, hour, trips)
		_act(v, vd)


func _check_discovery() -> void:
	if discovered:
		return
	# Found the moment the tree perceives any house, field or the street itself.
	var near := _perception.sees(WorldLayout.VILLAGE_CENTER)
	if not near:
		for st in structures:
			for p: Vector3 in st["points"]:
				if _perception.sees(p):
					near = true
					break
			if near:
				break
	if near:
		discovered = true
		if not knows_tree:
			knows_tree = true
			for v in villagers:
				v.remember("caravan_tale", _time)
		discovered_village.emit()


func _grow_crops(delta: float) -> void:
	var golden := _tree.skills.is_blend("Golden Garden")
	var rotting := _tree.skills.has("evo_death") or _tree.skills.has("evo_spore")
	for f in fields:
		var taken := 0.0
		var want := 0.0
		for cell: int in f["cells"]:
			var t := _soil.take_water(cell, CROP_WATER_RATE * delta)
			want += CROP_WATER_RATE * delta
			if rotting and _rot.at(_soil.cell_center(cell)) > 0.3:
				t *= 1.33 if golden else 0.1  # Rotting ground grows nothing; golden fungus feeds the wheat.
			taken += t
		if days_of_food() < BARN_DAYS:
			food += taken * FOOD_PER_WATER * _main.seasons.effect("crops")
		var h: float = taken / want if want > 0.0 else 1.0
		f["health"] = lerpf(f["health"], h, clampf(delta * 0.05, 0.0, 1.0))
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
	if not v.inside and _feeling_skills:
		var sk := _tree.skills
		var near_tree := WorldLayout.flat_distance(v.pos, Vector3.ZERO) < _tree.trunk_sight() + 6.0
		if near_tree and sk.has("kindly_shade"):
			v.love = minf(v.love + delta / day * 0.4 * sk.level("kindly_shade"), 1.0)
		if near_tree and sk.has("dread_presence"):
			v.fear = minf(v.fear + delta / day * 0.4 * sk.level("dread_presence"), 1.0)
		if v.heard and sk.has("evo_sun"):
			var glow := 0.5 if sk.has("radiance") else 0.25
			v.love = minf(v.love + delta / day * glow, 1.0)  # The golden glow.
		if v.heard and sk.has("evo_death") and not sk.is_blend("Pale Sun") and _rot.at(v.pos) > 0.5:
			v.fear = minf(v.fear + delta / day * 0.5, 1.0)  # Walking on rot.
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
	var pilgrims := _tree.skills.has("pilgrims")
	if knows_tree and trips < (6 if pilgrims else MAX_TRIPS) and v.job != Villager.Job.CHILD and not gathering:
		var dev := v.devotion()
		if dev > (0.35 if pilgrims else 0.5) and _rng.randf() < 0.02 * dev * (2.5 if pilgrims else 1.0):
			v.errand = "offering"
			v.carrying = "water" if _rng.randf() < 0.6 else "compost"
			_go(v, "to_tree", _spot_near_tree(2.0))
			v.say(Dialogue.line(v, Dialogue.pick_topic(v, self, _time, _rng), self, _rng))
			return 1
		if v.job == Villager.Job.WOODCUTTER and v.love < 0.2 and v.fear < 0.35 and _tree.height > 1.5 \
				and _rng.randf() < 0.01:
			v.errand = "chop"
			_go(v, "to_tree", _spot_near_tree(1.2))
			if _tree.skills.level("tremor_sense") >= 2:
				message.emit("You feel heavy footsteps: %s is coming for you with an axe." % v.first_name)
			return 1
		if ("curious" in v.traits or v.job == Villager.Job.HERBALIST) and _rng.randf() < 0.004:
			v.errand = "visit"
			_go(v, "to_tree", _spot_near_tree(4.0))
			return 1
	if gathering:
		if v.activity != "gather" or v.pos.distance_to(v.target) < 0.3 and _rng.randf() < 0.2:
			var spot := well_pos if hour < 17.0 or v.job == Villager.Job.CHILD else alehouse_pos
			_go(v, "gather", _around(spot, 1.5, 5.0))
		_maybe_talk(v)
		return 0
	if v.activity == "work" and not v.plan.is_empty():
		# Busy. Now and then they say something about it, or about whatever is on their mind.
		if v.doing and v.speak_cooldown <= 0.0 and _rng.randf() < 0.06:
			v.say(Dialogue.line(v, Dialogue.pick_topic(v, self, _time, _rng), self, _rng))
			v.speak_cooldown = 18.0
		elif _rng.randf() < 0.15:
			_maybe_talk(v)
		return 0
	_start_chore(v, hour)
	return 0


func season() -> int:
	return _main.seasons.index()


func day_number() -> int:
	return int(_time / _main.DAY_LENGTH + 0.02)


func _start_chore(v: Villager, hour: float) -> void:
	var day := day_number()
	var chore := Chores.plan(v, self, hour, day, _raining, _rng)
	var steps: Array = chore["steps"]
	if steps.is_empty():
		return
	if chore["task"] == "mass" and _bell_day != day:
		_bell_day = day
		if discovered:
			message.emit("The church bell is ringing in Thornwick. It's Sunday, and the village is going to mass.")
	_go(v, "work", steps[0]["at"])
	v.task = chore["task"]
	v.task_subject = chore["subject"]
	v.plan = steps
	v.prop = steps[0]["prop"]
	v.doing = false
	# Say what they're off to do, some of the time.
	if v.speak_cooldown <= 0.0 and _rng.randf() < 0.3:
		v.say(Dialogue.line(v, Dialogue.task_topic(v), self, _rng))
		v.speak_cooldown = 14.0


## Works through the current step of a chore once they've walked to it.
func _work_step(v: Villager, delta: float) -> void:
	if v.plan.is_empty():
		v.task = ""
		v.pose = ""
		v.prop = ""
		return
	var step: Dictionary = v.plan[0]
	if not v.doing:
		v.doing = true
		v.pose = step["pose"]
		v.activity_time = step["time"]
		return
	v.activity_time -= delta
	if v.activity_time > 0.0:
		return
	v.doing = false
	v.pose = ""
	_chore_effect(v, step["effect"])
	v.plan.pop_front()
	if v.plan.is_empty():
		v.task = ""
		v.prop = ""
		return
	var next: Dictionary = v.plan[0]
	v.prop = next["prop"]
	v.waypoints = _route(v.pos, next["at"])
	v.target = v.waypoints.pop_front()


## What a finished step changes in the world.
func _chore_effect(v: Villager, effect: String) -> void:
	if effect == "":
		return
	var parts := effect.split(":")
	match parts[0]:
		"water":
			# A bucket soaks the ground around where it's poured.
			var c := _soil.index_at(v.pos)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var i := Soil.neighbor(c, dx, dy)
					_soil.set_water(i, minf(_soil.water(i) + BUCKET_WATER / 9.0, _soil.water_cap(i)))
		"tend":
			var p := villagers[int(parts[1])]
			if p.sick:
				p.health = minf(p.health + 0.2, 1.0)
				if _rng.randf() < 0.3 and not _main.petitions.prayed_for(p.id):
					p.sick = false
					v.say(Dialogue.line(v, "tend_better", self, _rng, p))
			p.remember("tended", _time, v.first_name)
		"herbs":
			v.remember("herbs", _time)


func _update_caravan(delta: float) -> void:
	match caravan_state:
		"waiting":
			if _tree.stage < CARAVAN_STAGE:
				return
			# Start a little way up the road, so the player has time to reach it with a root.
			var near_s := WorldLayout.road_closest_s(Vector3.ZERO)
			caravan_s = maxf(near_s - 55.0, 0.0)
			caravan_state = "traveling"
			for id in caravan_members:
				villagers[id].activity = "caravan"
				villagers[id].inside = false
			_place_caravan()
			for id in caravan_members:
				# They travel with the wagon from the start, not from the village.
				villagers[id].pos = villagers[id].target
				villagers[id].waypoints.clear()
			announce.emit("You feel wheels shake the earth\nA caravan is coming down the road")
			message.emit("Something heavy is rolling along the road to the north. Grow a root toward it to see.")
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
	elif v.task in ["play", "chase_sheep"]:
		speed = RUN_SPEED * 0.8
	elif v.prop in ["bucket", "logs", "sheaf"] and not v.plan.is_empty() and v.plan[0]["pose"] != "draw":
		speed *= 0.8  # Laden.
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
		"work":
			_work_step(v, delta)
		"to_tree":
			_arrive_at_tree(v)
		"at_tree":
			v.activity_time -= delta
			if v.activity_time <= 0.0:
				_leave_tree(v)
		"chop":
			v.activity_time -= delta
			var bark := 1.0 - 0.4 * _tree.skills.level("ironbark")
			_tree.energy = maxf(_tree.energy - CHOP_DRAIN * bark * delta, 0.0)
			_tree.hurt(CHOP_HURT * bark * delta)
			v.fear = minf(v.fear + 0.03 * _tree.skills.level("thornbark") * delta, 1.0)  # Thornbark bites back.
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
				_tree.water = minf(_tree.water + OFFERING_WATER * offering_mult(), _tree.water_cap())
			else:
				_tree.nutrients = minf(_tree.nutrients + OFFERING_NUTRIENTS * offering_mult(), _tree.nutrient_cap())
			message.emit("%s brought you %s" % [v.full_name(), v.carrying])
			offerings_made += 1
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
		"pray":
			v.activity = "at_tree"
			v.activity_time = 16.0
			v.pose = "pray"
			prayed.emit(v.id)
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
	v.pose = ""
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
	if activity != "work":
		v.task = ""
		v.plan.clear()
		v.doing = false
		v.pose = ""
		v.prop = ""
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


# --- Places for chores ------------------------------------------------------------------------

func around(center: Vector3, min_r: float, max_r: float) -> Vector3:
	return _around(center, min_r, max_r)


func street_point(u: float) -> Vector3:
	return _around(WorldLayout.village_point(u, 0.0), 0.0, 2.0)


func field_point(fi: int, rng: RandomNumberGenerator) -> Vector3:
	var f: Dictionary = fields[fi]
	var size: Vector2 = f["size"]
	return ground(f["origin"] + f["u"] * rng.randf_range(1.0, size.x - 1.0) + f["v"] * rng.randf_range(1.0, size.y - 1.0))


## The driest of a few spots in the field: where a farmer would pour their bucket.
func dry_point_in_field(fi: int, rng: RandomNumberGenerator) -> Vector3:
	var best := field_point(fi, rng)
	var best_w := INF
	for i in 6:
		var p := field_point(fi, rng)
		var c := _soil.index_at(p)
		if _soil.water(c) < best_w:
			best_w = _soil.water(c)
			best = p
	return best


## 0 when the field's soil is full of water, 1 when it's bone dry.
func field_dryness(fi: int) -> float:
	var f: Dictionary = fields[fi]
	var w := 0.0
	var cap := 0.0
	for cell: int in f["cells"]:
		w += _soil.water(cell)
		cap += _soil.water_cap(cell)
	return 1.0 - w / cap if cap > 0.0 else 0.0


func driest_field() -> int:
	var best := 0
	for i in fields.size():
		if field_dryness(i) > field_dryness(best):
			best = i
	return best


## Where to stand to fill a bucket: at the well, or the pond's edge if that's closer.
func water_spot(p: Vector3) -> Vector3:
	if WorldLayout.flat_distance(p, pond_pos) + 3.0 < WorldLayout.flat_distance(p, well_pos):
		return _around(pond_pos, 3.0, 3.4)
	return _around(well_pos, 1.1, 1.5)


## Herbs grow along the verges of the road west of the village.
func herb_point(rng: RandomNumberGenerator) -> Vector3:
	var length := WorldLayout.road_length()
	return _around(WorldLayout.road_point(rng.randf_range(length * 0.8, length * 0.93)), 2.5, 7.0)


func sheep_point(rng: RandomNumberGenerator) -> Vector3:
	if sheep_spots.is_empty():
		return _around(well_pos, 2.0, 9.0)
	return _around(sheep_spots[rng.randi() % sheep_spots.size()], 0.5, 2.5)


## The sickest person no other herbalist is already seeing to.
func sick_needing_care(healer: Villager) -> Villager:
	var taken := {}
	for o in villagers:
		if o != healer and o.task == "tend_sick":
			taken[o.task_subject] = true
	var best: Villager = null
	for o in villagers:
		if o.sick and o != healer and not taken.has(o.first_name) and o.activity not in ["away", "caravan"]:
			if best == null or o.health < best.health:
				best = o
	return best


func children_on_green() -> int:
	var n := 0
	for o in villagers:
		if o.job == Villager.Job.CHILD and o.task == "play":
			n += 1
	return n


func _around(center: Vector3, min_r: float, max_r: float) -> Vector3:
	var p := ground(center)
	for attempt in 12:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(min_r, max_r)
		p = ground(center + Vector3(cos(a) * r, 0, sin(a) * r))
		if p.y > WATER_LEVEL + 0.2 and WorldLayout.flat_distance(p, pond_pos) > 2.9:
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
	var sweet: float = (1.0 + 0.5 * _tree.skills.level("sweet_fruit")) * _main.ages.mult("fruit")
	food += 25.0 * sweet
	for v in villagers:
		if knows_tree:
			v.love = minf(v.love + (0.14 if v.hunger > 0.5 else 0.07) * sweet, 1.0)
			v.remember("fruit", _time)
			if _tree.skills.has("golden_fruit"):
				v.sick = false
				v.health = 1.0
				v.fear = maxf(v.fear - 0.2, 0.0)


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
	if _tree.skills.level("soothing_sap") >= 2:
		# The sap spreads to everyone standing nearby.
		for o in villagers:
			if o != v and not o.inside and o.pos.distance_to(v.pos) < 6.0:
				o.sick = false
				o.health = 1.0
				o.love = minf(o.love + 0.1, 1.0)
				o.remember("healed", _time)
	return was_sick


func offering_mult() -> float:
	return (2.0 if _tree.skills.has("pilgrims") else 1.0) * _main.seasons.effect("gifts") * _main.ages.mult("gifts")


## Frightens everyone outside within `radius` of `pos`. Returns how many.
func scare_near(pos: Vector3, radius: float, amount: float, memory: String = "") -> int:
	var n := 0
	for v in villagers:
		if v.inside or v.activity in ["away", "caravan"]:
			continue
		if WorldLayout.flat_distance(v.pos, pos) <= radius:
			v.fear = minf(v.fear + amount, 1.0)
			v.love = maxf(v.love - amount * 0.3, 0.0)
			if memory != "" and _rng.randf() < 0.15:
				v.remember(memory, _time)
			n += 1
	return n


## The kinder blends (Skills.BLENDS): everyone the tree can hear within `radius` grows fonder and less
## afraid. `cure` mends the sick too, unless somebody has prayed for them (that's for the player).
func soothe(pos: Vector3, radius: float, love: float, calm: float, cure: bool) -> int:
	var n := 0
	for v in villagers:
		if not v.heard or WorldLayout.flat_distance(v.pos, pos) > radius:
			continue
		v.love = minf(v.love + love, maxf(v.love, 0.85))
		v.fear = maxf(v.fear - calm, 0.0)
		if cure and v.sick and not _main.petitions.prayed_for(v.id):
			v.sick = false
			v.health = 1.0
		n += 1
	return n


## The tree died back: the sound of it splitting sends everyone at the trunk running. Returns how many.
func tree_died_back() -> int:
	var n := 0
	for v in villagers:
		if v.activity in ["to_tree", "at_tree", "chop"]:
			v.fear = minf(v.fear + 0.5, 1.0)
			v.say("It's splitting! It's coming down! Run!")
			_leave_tree(v, true)
			n += 1
	return n


## Sends someone running home in terror (the risen dead caught them).
func scare_off(v: Villager) -> void:
	if v == null or v.activity in ["flee", "away", "caravan"]:
		return
	v.fear = 1.0
	v.remember("dead_walk", _time)
	v.say("The dead! The dead are walking!")
	_leave_tree(v, true)


## Lightning strikes at `pos`. Returns how many people saw it up close.
func lightning(pos: Vector3, radius: float = 10.0) -> int:
	var n := 0
	for v in villagers:
		if v.inside or v.activity in ["away"]:
			continue
		var d := WorldLayout.flat_distance(v.pos, pos)
		if d <= radius:
			v.fear = minf(v.fear + (0.45 if d < 4.0 else 0.25), 1.0)
			v.remember("lightning", _time)
			if v.activity in ["to_tree", "at_tree", "chop"]:
				_leave_tree(v, true)
			elif d < 4.0:
				v.say("Lightning! It came from the tree!")
			n += 1
		elif knows_tree and d < 60.0:
			v.remember("lightning", _time)
	return n


## Sun Tree: heals and blesses everyone the tree can see.
func sanctuary() -> int:
	var n := 0
	for v in villagers:
		if not v.heard:  # The light reaches people indoors too, where the sick are resting.
			continue
		v.sick = false
		v.health = 1.0
		v.hunger = maxf(v.hunger - 0.3, 0.0)
		v.love = minf(v.love + 0.15, 1.0)
		v.fear = maxf(v.fear - 0.2, 0.0)
		v.remember("sanctuary", _time)
		n += 1
	return n


## Spore Mother: everyone near `pos` falls into a dreamy devotion and walks to the tree with gifts.
func spore_cloud(pos: Vector3, radius: float) -> int:
	var n := 0
	for v in villagers:
		if v.inside or v.activity in ["away", "caravan", "chop"]:
			continue
		if WorldLayout.flat_distance(v.pos, pos) > radius:
			continue
		v.love = maxf(v.love, 0.85)
		v.fear *= 0.5
		v.remember("spores", _time)
		if v.job != Villager.Job.CHILD:
			v.errand = "offering"
			v.carrying = "water" if _rng.randf() < 0.5 else "compost"
			_go(v, "to_tree", _spot_near_tree(2.0 + _rng.randf() * 2.0))
		v.say(Dialogue.line(v, "spores", self, _rng))
		n += 1
	return n


## Bloom: everyone who can see the tree, or is near its roots, feels awe.
func bloom() -> int:
	var moved := 0
	for v in villagers:
		if v.inside:
			continue
		if v.heard or WorldLayout.flat_distance(v.pos, Vector3.ZERO) < 30.0 + _tree.height * 2.0:
			v.love = minf(v.love + 0.12, 1.0)
			v.fear = maxf(v.fear - 0.15, 0.0)
			v.remember("bloom", _time)
			moved += 1
	return moved


## Whisper: a voice in the roots calls one person to the tree.
func whisper(index: int) -> void:
	var v := villagers[index]
	v.remember("whisper", _time)
	v.love = minf(v.love + 0.05, 1.0)
	v.fear = maxf(v.fear - 0.05, 0.0)
	if _tree.skills.has("lullaby"):
		v.fear *= 0.25
	if v.activity in ["away", "caravan", "chop"]:
		return
	v.errand = "visit"
	_go(v, "to_tree", _spot_near_tree(3.0))
	v.say(Dialogue.line(v, "whisper", self, _rng))


func writhe() -> int:
	var scared := 0
	var reach := 1.0 + _tree.skills.level("strangling_roots")
	for v in villagers:
		var near_tree := WorldLayout.flat_distance(v.pos, Vector3.ZERO) < 20.0 * reach
		var near_root := _roots.nearest_point(v.pos, 6.0 * reach) >= 0
		if near_root and v.activity == "chop" and reach > 1.0:
			v.fear = 1.0  # Strangling roots: this one won't come back with an axe.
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


## Harvest feast: up to `guests` of the people fondest of the tree set out with gifts. Returns how many.
func harvest_feast(guests: int) -> int:
	var able := villagers.filter(func(v: Villager) -> bool:
		return v.job != Villager.Job.CHILD and not v.sick and v.activity in ["home", "work", "gather"])
	able.sort_custom(func(a: Villager, b: Villager) -> bool: return a.love > b.love)
	for v in villagers:
		v.love = minf(v.love + 0.03, 1.0)
		v.remember("feast", _time)
	for v: Villager in able.slice(0, guests):
		v.errand = "offering"
		v.carrying = "water" if _rng.randf() < 0.4 else "compost"
		_go(v, "to_tree", _spot_near_tree(2.0 + _rng.randf() * 2.0))
	return mini(able.size(), guests)


# --- Prayers (Petitions) ----------------------------------------------------------------------

## They stop what they're doing and kneel where they stand, unless they're indoors.
func kneel(v: Villager) -> void:
	if v.activity == "at_tree":
		v.pose = "pray"
	elif not v.inside and v.activity != "to_tree":
		_go(v, "work", v.pos)
		v.task = "pray_tree"
		v.plan = [Chores.step(v.pos, "pray", 14.0)]


func send_to_pray(v: Villager) -> void:
	v.errand = "pray"
	v.carrying = ""
	_go(v, "to_tree", _spot_near_tree(1.5 + _rng.randf()))


## The tree did what `id` asked: they set out with a gift, and everyone thinks better of it.
func prayer_answered(id: int, all_love: float) -> void:
	var v := villagers[id]
	v.love = minf(v.love + 0.25, 1.0)
	v.fear = maxf(v.fear - 0.1, 0.0)
	for o in villagers:
		if o != v:
			o.love = minf(o.love + all_love, 1.0)
			if _rng.randf() < 0.3:
				o.remember("prayer_answered_other", _time, v.first_name)
	v.remember("prayer_answered", _time)
	v.say(Dialogue.line(v, "prayer_answered", self, _rng))
	var hour: float = _main.hour()
	if hour < 6.0 or hour >= 19.0 or v.activity not in ["home", "work", "gather"]:
		return
	v.errand = "offering"
	v.carrying = "water" if _rng.randf() < 0.5 else "compost"
	_go(v, "to_tree", _spot_near_tree(2.0))


## Nobody answered: `id` takes it hard, and the others hear about it.
func prayer_ignored(id: int) -> void:
	var v := villagers[id]
	for o in villagers:
		o.love = maxf(o.love - (0.15 if o == v else 0.03), 0.0)
	v.remember("prayer_ignored", _time)
	v.say(Dialogue.line(v, "prayer_ignored", self, _rng))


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


## The tree only sees and hears people standing near its roots, trunk or offshoots.
func is_visible_to_player(v: Villager) -> bool:
	return _perception.sees(v.pos)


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
	_view_refresh -= delta
	if _view_refresh <= 0.0:
		_view_refresh = 0.25
		for st in structures:
			var node: Node3D = st["node"]
			var seen := false
			for p: Vector3 in st["points"]:
				if _perception.at(p) > 0.05:
					seen = true
					break
			node.visible = seen
		for f in fields:
			var mat: ShaderMaterial = f["material"]
			# Thirsty crops turn pale and brown.
			mat.set_shader_parameter("tint", Color(1.05, 0.82, 0.62).lerp(Color.WHITE, clampf(f["health"], 0.0, 1.0)))
	if caravan_state == "waiting":
		_wagon.visible = false
	else:
		_wagon.visible = _perception.at(_wagon.position) > 0.3 \
			or _perception.at(_wagon.position + _wagon.basis.z * 3.4) > 0.3
	for i in views.size():
		views[i].refresh(delta, is_visible_to_player(villagers[i]), i == selected)


func to_dict() -> Dictionary:
	var vs := []
	for v in villagers:
		vs.append(v.to_dict())
	return {"food": food, "offerings_made": offerings_made, "discovered": discovered, "knows_tree": knows_tree, "caravan_state": caravan_state,
		"caravan_s": caravan_s, "caravan_stop_left": caravan_stop_left, "villagers": vs}


func from_dict(d: Dictionary) -> void:
	food = d.get("food", food)
	offerings_made = int(d.get("offerings_made", 0))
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
