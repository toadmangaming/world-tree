class_name Evolution
extends Node3D
## What the tree becomes at Sapling, if the player chooses: the Death Tree (rot and the risen
## dead), the Storm Oak (rain and lightning), the Sun Tree (light and healing) or the Spore Mother
## (a fungal web that enthralls). An Elder Tree can be two of them, which blend (Skills.BLENDS). Holds each one's world effects, its power (key 7, and 0 for the second path) and visuals.

const POWER_COOLDOWN := 20.0
const RAISE_COST := 40.0
const LIGHTNING_COST := 40.0
const SANCTUARY_COST := 45.0
const SANCTUARY_HEAL := 40.0  ## Health Sanctuary restores to the Sun Tree itself.
const SPORE_COST := 35.0
const THRALL_SPEED := 0.9
## Against the church's zealots (Church.frighten_at; ROUT is 0.6 average fear):
const THRALL_HUNT_RANGE := 60.0  ## The dead go after zealots this close to them.
const THRALL_ZEALOT_FEAR := 0.25  ## Per second, to the zealots one of the dead is clawing at.
const SANCTUARY_REACH := 30.0  ## Plus the tree's height: zealots this close are blinded.
const SANCTUARY_FEAR := 0.45
const SPORE_ZEALOT_RADIUS := 12.0
const SPORE_FEAR := 0.4
const ZEALOT_STRIKE_EVERY := 20.0  ## Storm Oak: a 50% chance of a bolt among nearby zealots this often.
const ZEALOT_STRIKE_RANGE := 600.0
const THRALL_CARRY := Vector2(2.5, 1.5)  ## Nutrients, energy each delivery.
const MAX_MUSHROOMS := 500

var rot: Perception  ## How rotten the land is, 0..1. Only grows for the Death Tree.
var thralls: Array = []  ## [{pos, target, state, timer, view}]
var cooldown := 0.0
var cooldown_second := 0.0  ## For the second path's power.
var scars: Array[Vector3] = []  ## Where a Blight Storm has struck: rot away from the roots.
var strikes_absorbed := 0  ## Lightning strikes that fed the Storm Oak.
var spore_age := 0.0  ## Seconds since becoming the Spore Mother; the fungus spreads with time.

const FUNGUS_EAT_RATE := 0.0006  ## Nutrients a fungus cell eats per second.
const FUNGUS_MAX_GAIN := 1.2  ## Most nutrients per second the fungus can feed you.
const FUNGUS_DIGEST := 4.0  ## Energy the fungus gives for each nutrient it eats.
const BLEND_DEAD := 4  ## More dead a Blight Storm or a Grave Garden can hold.
const GRAVE_EVERY := 90.0  ## Grave Garden: seconds between the dead it raises.
const MAX_SCARS := 60
const SCAR_RADIUS := 5.0
const GARDEN_CELLS := 1500.0  ## Golden Garden: fungus cells that give all of GARDEN_LIGHT.
const GARDEN_LIGHT := 0.2
const STRIKE_HEAL := 10.0  ## Health a strike on the Storm Oak restores.
const STRIKE_REWARD := Vector3(15.0, 4.0, 4.0)  ## Energy, nutrients, water from a strike on the tree.

var _main: Node
var _tree: TreeState
var _rng := RandomNumberGenerator.new()
var _rotted_points := 0
var _fear_tick := 0.0
var _zealot_strike_timer := 0.0
var _thrall_mesh: Mesh
var _effects: Array = []  ## [{node, time, total, kind}]
var _mushrooms := MultiMeshInstance3D.new()
var _mushroom_count := -1
var _fungus_radius := 0.0
var _fungus_cells := PackedInt32Array()
var _fungus_dirty := false
var _fungus_timer := 0.0
var _eat_timer := 0.0
var _strike_timer := 4.0
var _grave_timer := GRAVE_EVERY
var _spore_rain_timer := 0.0


func setup(main: Node, p_rot: Perception) -> void:
	_main = main
	_tree = main.tree
	_rng.seed = 4242
	rot = p_rot
	_thrall_mesh = _build_thrall_mesh()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _build_mushroom_mesh()
	_mushrooms.multimesh = mm
	var shroom_mat := FogShading.make(Color.WHITE, 0.9)
	shroom_mat.set_shader_parameter("blight_strength", 0.0)  # The fungus grows them; it does not tint them.
	_mushrooms.material_override = shroom_mat
	_mushrooms.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mushrooms)


func chosen() -> String:
	return _tree.skills.evolution()


## Rain comes this often (seconds) for the current evolution.
func rain_every(base: float) -> float:
	if not _tree.skills.has("evo_storm"):
		return base
	return 45.0 if _tree.skills.has("thunderhead") else 60.0


## How long each rain lasts.
func rain_duration(base: float) -> float:
	var d := base * 1.4 if _tree.skills.has("evo_storm") else base
	return d * (1.0 + 0.25 * _tree.skills.level("rain_song"))


## Multiplier on water and nutrients drawn by roots: (water, nutrients).
func absorb_mult(raining: bool) -> Vector2:
	var m := Vector2.ONE
	if _tree.skills.has("evo_storm"):
		m.x *= 1.3
		if raining and _tree.skills.has("static_roots"):
			m.x *= 2.0
	if _tree.skills.has("evo_death"):
		m.y *= 1.5
	return m


func root_cost_mult() -> float:
	return 0.7 if _tree.skills.has("evo_spore") else 1.0


func offshoot_cost_mult() -> float:
	return 0.5 if _tree.skills.has("mycelium") else 1.0


func rot_radius() -> float:
	if _tree.skills.has("blight_wind"):
		return 9.0
	return 6.0 if _tree.skills.has("rot_bloom") else 3.0


## How far the Spore Mother's fungus has crept out from each root. It keeps growing.
func fungus_radius() -> float:
	var most := 20.0 if _tree.skills.has("mycelium") else 14.0
	if _tree.skills.is_blend("Spore Rain"):
		most += 6.0
	var speed := 0.05 if _tree.skills.has("hyphal_net") else 0.025
	return minf(3.0 + spore_age * speed, most)


## How much of the land the fungus covers, in cells (2 x 2 m).
func fungus_cells() -> int:
	return _fungus_cells.size()


## Called after evolving, buying skills or loading: redo the rot map and the tree's look.
func refresh() -> void:
	rot.clear()
	_rotted_points = 0
	_fungus_radius = 0.0
	_spread_rot()
	rot.flush()
	for s in scars:
		rot.add_circle(s, SCAR_RADIUS)
	var look := _tree.skills.look()
	var blight := Color(0.62, 0.32, 0.78) if _tree.skills.has("evo_spore") else Color(0.52, 0.43, 0.43)
	match _tree.skills.title():
		"Grave Garden":
			blight = Color(0.5, 0.24, 0.42)
		"Golden Garden":
			blight = Color(1.0, 0.78, 0.3)
		"Pale Sun":
			blight = Color(0.8, 0.77, 0.66)
	FogShading.set_blight_color(blight)
	_main.tree_visual.set_look(look)
	for v in _main.offshoot_views():
		v.set_look(look)
	_mushroom_count = -1


func _spread_rot() -> void:
	var roots: RootNetwork = _main.roots
	if _tree.skills.has("evo_death") and not _tree.skills.has("evo_spore"):
		var r := rot_radius()
		for i in range(_rotted_points, roots.points.size()):
			rot.add_circle(roots.points[i], r)
		_rotted_points = roots.points.size()
	elif _tree.skills.has("evo_spore"):
		var r := fungus_radius()
		if _tree.skills.has("evo_death"):  # Rot and fungus are one thing now, as wide as the wider.
			r = maxf(r, rot_radius())
		if r >= _fungus_radius + 0.5:
			# The fungus has crept farther: widen it around every root.
			_fungus_radius = r
			_rotted_points = 0
		for i in range(_rotted_points, roots.points.size()):
			rot.add_circle(roots.points[i], _fungus_radius)
			_fungus_dirty = true
		_rotted_points = roots.points.size()


func _collect_fungus_cells() -> void:
	_fungus_cells.clear()
	var soil: Soil = _main.soil
	for p in rot.positions_above(0.5):
		var i := soil.index_at(p)
		if i >= 0:
			_fungus_cells.append(i)


func sim_step(delta: float, taken_nutrients: float, raining: bool = false) -> void:
	cooldown -= delta
	cooldown_second -= delta
	_blend_step(delta, raining)
	if _tree.skills.has("evo_spore"):
		spore_age += delta * (4.0 if raining and _tree.skills.is_blend("Spore Rain") else 1.0)
		_fungus_timer -= delta
		if _fungus_timer <= 0.0:
			_fungus_timer = 4.0
			_spread_rot()
			if _fungus_dirty:
				_fungus_dirty = false
				_collect_fungus_cells()
		_eat_timer -= delta
		if _eat_timer <= 0.0:
			_eat_timer = 1.0
			_fungus_eat(1.0)
	else:
		_spread_rot()
	if _tree.skills.has("evo_storm") and raining:
		_strike_timer -= delta
		if _strike_timer <= 0.0:
			_strike_timer = _rng.randf_range(4.0, 8.0) if _tree.skills.has("thunderhead") else _rng.randf_range(7.0, 12.0)
			_natural_strike()
	elif _tree.skills.has("evo_storm") and _main.church != null and (not _main.church.bands.is_empty() or _main.threats.busy()):
		# The sky keeps watch for the Storm Oak: bolts find zealots near it even without rain.
		_zealot_strike_timer -= delta
		if _zealot_strike_timer <= 0.0:
			_zealot_strike_timer = ZEALOT_STRIKE_EVERY * (0.6 if _tree.skills.has("thunderhead") else 1.0)
			var z: Vector3 = _main.church.nearest_zealot(Vector3.ZERO, ZEALOT_STRIKE_RANGE)
			if z != Vector3.INF and _rng.randf() < 0.5:
				strike(z + Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-2, 2)))
	if _tree.skills.has("evo_death"):  # Rot drawn up through the roots feeds the Death Tree's growth.
		_tree.energy = minf(_tree.energy + taken_nutrients * 1.5, _tree.energy_cap())
	if _tree.skills.has("rot_bloom"):
		_tree.energy = minf(_tree.energy + taken_nutrients * 3.0, _tree.energy_cap())
	if _tree.skills.has("fruiting_bodies"):
		var roots_m: float = _main.roots.total_length
		var puff := 2.0 if _tree.skills.has("puffballs") else 1.0
		_tree.nutrients = minf(_tree.nutrients + roots_m * 0.0004 * puff * delta, _tree.nutrient_cap())
		var village: Village = _main.village
		if _main.perception.sees(WorldLayout.VILLAGE_CENTER):
			village.food += 0.05 * puff * delta
	_step_thralls(delta)


## What two evolutions do together that neither does alone.
func _blend_step(delta: float, raining: bool) -> void:
	var sk := _tree.skills
	_tree.garden_light = 1.0
	match sk.title():
		"Grave Garden":
			_grave_timer -= delta
			if _grave_timer <= 0.0:
				_grave_timer = GRAVE_EVERY
				if thralls.size() < dead_cap():
					_add_thrall(_random_root_point())
		"Spore Rain":
			_spore_rain_timer -= delta
			if raining and _spore_rain_timer <= 0.0:
				_spore_rain_timer = 5.0
				_main.village.soothe(Vector3.ZERO, INF, 0.015, 0.0, false)
		"Golden Garden":
			_tree.garden_light = 1.0 + GARDEN_LIGHT * minf(_fungus_cells.size() / GARDEN_CELLS, 1.0)


## How many of the dead can serve at once.
func dead_cap() -> int:
	var cap := 8 if _tree.skills.has("legion") else (3 if _tree.skills.has("grave_call") else 0)
	return cap + (BLEND_DEAD if _tree.skills.is_blend("Blight Storm") or _tree.skills.is_blend("Grave Garden") else 0)


## The fungus eats whatever lies under it and feeds the tree.
func _fungus_eat(seconds: float) -> void:
	var soil: Soil = _main.soil
	var want := FUNGUS_EAT_RATE * seconds * (1.5 if _tree.skills.has("hyphal_net") else 1.0)
	var total := 0.0
	var room := FUNGUS_MAX_GAIN * seconds
	for c in _fungus_cells:
		var t := minf(soil.nutrients(c), want)
		soil.set_nutrients(c, soil.nutrients(c) - t)
		total += t
		if total >= room:
			break
	_tree.nutrients = minf(_tree.nutrients + total, _tree.nutrient_cap())
	_tree.energy = minf(_tree.energy + total * FUNGUS_DIGEST, _tree.energy_cap())  # Digesting it feeds you too.


## Storm Oak: lightning falls on its own during rain, often on the tree itself, which drinks it in.
func _natural_strike() -> void:
	var roll := _rng.randf()
	var at: Vector3
	if roll < 0.4:
		at = Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1))
	elif roll < 0.75:
		at = _random_root_point()
	else:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(8.0, _tree.trunk_sight() + 25.0)
		at = Vector3(cos(a) * r, 0, sin(a) * r)
	strike(at)


## A lightning strike at `at`. Feeds and heals the Storm Oak when it hits the tree or its roots.
## Returns how many people saw it up close.
func strike(at: Vector3) -> int:
	var ball := _tree.skills.has("ball_lightning")
	var gain := _strike_gain(at)
	var kind := gain > 0.0 and _tree.skills.is_blend("Sunstorm")
	var n: int = 0 if kind else _main.village.lightning(at, 20.0 if ball else 10.0)
	if kind:
		_main.village.soothe(Vector3.ZERO, INF, 0.02, 0.05, true)
	if _main.church != null:
		_main.church.lightning(at, 20.0 if ball else 10.0)
	if _main.town_life != null:
		_main.town_life.lightning(at)
	if _main.petitions != null:
		_main.petitions.lightning(at)
	_enrich_soil(at, 3.0, 9.0 if ball else 3.0)
	_flash_bolt(at)
	if _tree.skills.is_blend("Blight Storm"):
		scars.append(at)
		if scars.size() > MAX_SCARS:
			scars.pop_front()  # Fades the next time the rot is drawn again.
		rot.add_circle(at, SCAR_RADIUS)
		if thralls.size() < dead_cap():
			_add_thrall(at)
	if gain > 0.0:
		if _tree.skills.has("eye_of_storm"):
			gain *= 2.0
		_tree.energy = minf(_tree.energy + STRIKE_REWARD.x * gain, _tree.energy_cap())
		_tree.nutrients = minf(_tree.nutrients + STRIKE_REWARD.y * gain, _tree.nutrient_cap())
		_tree.water = minf(_tree.water + STRIKE_REWARD.z * gain, _tree.water_cap())
		_tree.heal(STRIKE_HEAL * gain)
		strikes_absorbed += 1
	return n


## How much of a strike at `at` the tree drinks: all of it on a trunk, some on a root.
func _strike_gain(at: Vector3) -> float:
	for o in _main.origins():
		if WorldLayout.flat_distance(at, o[0]) < 6.0:
			return 1.0
	return 0.35 if _main.roots.nearest_point(at, 3.0) >= 0 else 0.0


# --- Powers ------------------------------------------------------------------------------------

## Uses the evolution's power (or the second one's) at `target`, the ground under the mouse. Returns a
## message.
func use_power(target, of_second := false) -> String:
	var evo := _tree.skills.second() if of_second else chosen()
	if of_second and evo == "":
		return "An Elder Tree (30 m) can take a second path in the skill tree (K), and use its power with 0."
	if evo == "":
		return "Choose an evolution in the skill tree first (K). It opens at Sapling, 4 m."
	var power: String = {"evo_death": "grave_call", "evo_storm": "lightning", "evo_sun": "sanctuary",
		"evo_spore": "spore_cloud"}[evo]
	if not _tree.skills.has(power):
		return "Learn %s in the skill tree first (K)" % Skills.DEFS[power]["name"]
	var wait := cooldown_second if of_second else cooldown
	if wait > 0.0:
		return "Your power is gathering... %d s" % ceili(wait)
	var village: Village = _main.village
	var perception: Perception = _main.perception
	var msg := ""
	match power:
		"grave_call":
			var cap := dead_cap()
			if thralls.size() >= cap:
				return "You already command %d dead. That is all you can hold." % cap
			if _tree.energy < RAISE_COST:
				return "Raising the dead needs %d energy" % RAISE_COST
			_tree.energy -= RAISE_COST
			var at_church := perception.sees(village.church_pos)
			var n := mini(3, cap - thralls.size())
			for i in n:
				var p: Vector3
				if at_church:
					p = village.church_pos + Vector3(_rng.randf_range(-5, 5), 0, _rng.randf_range(-5, 5))
				else:
					p = _random_root_point()
				_add_thrall(p)
			if at_church:
				village.broadcast("dead_walk", village.church_pos, 40.0, "")
				if not _tree.skills.is_blend("Pale Sun"):
					village.scare_near(village.church_pos, 25.0, 0.4)
				msg = "The churchyard earth splits. %d dead climb out to serve you." % n
			else:
				msg = "The rotten ground heaves. %d dead claw their way up along your roots." % n
		"lightning":
			if target == null or not perception.sees(target):
				return "Point at a place you can see to strike it"
			if _tree.energy < LIGHTNING_COST:
				return "Lightning needs %d energy" % LIGHTNING_COST
			_tree.energy -= LIGHTNING_COST
			var hit: Vector3 = target
			var n := strike(hit)
			msg = "Lightning splits the sky! %d people saw it strike." % n if n > 0 else "Lightning splits the sky."
		"sanctuary":
			if _tree.energy < SANCTUARY_COST:
				return "Sanctuary needs %d energy" % SANCTUARY_COST
			_tree.energy -= SANCTUARY_COST
			var n := village.sanctuary()
			_tree.heal(SANCTUARY_HEAL)
			_flash_light(Vector3(0, 2.0 + _tree.height * 0.7, 0), Color(1.0, 0.85, 0.4), 6.0, 40.0, 2.5)
			msg = "You blaze with golden light. %d people are healed and blessed." % n
			# The light blinds the church's zealots near the trunk; they took it for their god's.
			var z: int = _church_fear(Vector3.ZERO, SANCTUARY_REACH + _tree.height, SANCTUARY_FEAR)
			if z > 0:
				msg = ("You blaze with golden light. %d zealots fall to their knees, blinded." % z) if n == 0 \
					else msg + (" %d zealots fall to their knees, blinded." % z)
		"spore_cloud":
			if target == null or not perception.sees(target):
				return "Point at a place you can see to release spores there"
			if _tree.energy < SPORE_COST:
				return "A spore cloud needs %d energy" % SPORE_COST
			_tree.energy -= SPORE_COST
			var at: Vector3 = target
			var n := village.spore_cloud(at, 9.0)
			_puff(at)
			msg = "A violet cloud bursts from the ground. %d people breathe it in and turn toward you." % n \
				if n > 0 else "A violet cloud bursts from the ground, but no one is there."
			var z: int = _church_fear(at, SPORE_ZEALOT_RADIUS, SPORE_FEAR)
			if z > 0:
				msg = ("A violet cloud bursts from the ground. %d zealots choke on it and drop their torches." % z) if n == 0 \
					else msg + (" %d zealots choke on it and drop their torches." % z)
	var cd := POWER_COOLDOWN * (1.0 - 0.25 * _tree.skills.level("patience"))
	if power == "lightning" and _tree.skills.has("static_roots"):
		cd *= 0.5
	if of_second:
		cooldown_second = cd
	else:
		cooldown = cd
	return msg


## Frightens the church's zealots, if there are any. Returns how many.
func _church_fear(at: Vector3, radius: float, amount: float) -> int:
	if _main.church == null:
		return 0
	return _main.church.frighten_at(at, radius, amount)


func _random_root_point() -> Vector3:
	var roots: RootNetwork = _main.roots
	var p := roots.points[_rng.randi() % roots.points.size()]
	return Vector3(p.x, 0, p.z)


func _enrich_soil(center: Vector3, radius: float, amount: float) -> void:
	var soil: Soil = _main.soil
	for dx in range(-int(radius), int(radius) + 1, 2):
		for dz in range(-int(radius), int(radius) + 1, 2):
			var cell := soil.index_at(center + Vector3(dx, 0, dz))
			soil.set_nutrients(cell, soil.nutrients(cell) + amount)


# --- The risen dead ----------------------------------------------------------------------------

func _add_thrall(p: Vector3) -> void:
	var view := MeshInstance3D.new()
	view.mesh = _thrall_mesh
	view.material_override = VillageBuilder.shared()
	add_child(view)
	var g: Vector3 = _main.village.ground(p)
	view.position = g
	thralls.append({"pos": g, "target": g, "state": "wander", "timer": _rng.randf_range(10.0, 30.0), "view": view})


func _step_thralls(delta: float) -> void:
	if thralls.is_empty():
		return
	var village: Village = _main.village
	var hunting: Villager = null
	if _tree.skills.has("legion"):
		for v in village.villagers:
			if v.activity == "chop" or (v.activity == "to_tree" and v.errand == "chop"):
				hunting = v
				break
	var church = _main.church
	var zealots: bool = church != null and (not church.bands.is_empty() or _main.threats.busy())
	for t in thralls:
		t["timer"] -= delta
		# The dead go for zealots first: anyone with a torch near them or the trunk.
		var z: Vector3 = church.nearest_zealot(t["pos"], THRALL_HUNT_RANGE) if zealots else Vector3.INF
		if z != Vector3.INF and t["state"] != "carry":
			t["state"] = "hunt_zealot"
			t["target"] = z
		elif hunting != null and t["state"] != "carry":
			t["state"] = "hunt"
			t["target"] = hunting.pos
		elif t["state"] in ["hunt", "hunt_zealot"]:
			t["state"] = "wander"
			t["target"] = t["pos"]
		var pos: Vector3 = t["pos"]
		var to: Vector3 = t["target"] - pos
		var flat := Vector2(to.x, to.z)
		var speed := THRALL_SPEED * (2.0 if t["state"] in ["hunt", "hunt_zealot"] else 1.0)
		if t["state"] == "hunt_zealot" and flat.length() < 1.6:
			church.frighten_at(t["target"], 1.6, THRALL_ZEALOT_FEAR * delta)  # Clawing at them.
			continue
		if flat.length() > 0.1:
			var stepv := flat.limit_length(speed * delta)
			t["pos"] = village.ground(pos + Vector3(stepv.x, 0, stepv.y))
			if t["state"] == "hunt" and flat.length() < 1.6:
				village.scare_off(hunting)
			continue
		match t["state"]:
			"carry":
				var haul := 2.0 if _tree.skills.has("bone_harvest") else 1.0
				if _tree.skills.is_blend("Grave Garden"):
					haul *= 2.0
				_tree.nutrients = minf(_tree.nutrients + THRALL_CARRY.x * haul, _tree.nutrient_cap())
				_tree.energy = minf(_tree.energy + THRALL_CARRY.y, _tree.energy_cap())
				t["state"] = "wander"
				t["timer"] = _rng.randf_range(35.0, 50.0)
				t["target"] = village.ground(_random_root_point())
			_:
				if t["timer"] <= 0.0:
					t["state"] = "carry"
					var dir := Vector3(pos.x, 0, pos.z).normalized()
					t["target"] = village.ground(dir * (1.5 + _tree.height * 0.08))
				else:
					t["target"] = village.ground(_random_root_point() + Vector3(_rng.randf_range(-2, 2), 0, _rng.randf_range(-2, 2)))
	_fear_tick -= delta
	if _fear_tick <= 0.0:
		_fear_tick = 1.0
		for t in thralls:
			if _tree.skills.is_blend("Pale Sun"):
				village.soothe(t["pos"], 9.0, 0.006, 0.02, true)
			else:
				village.scare_near(t["pos"], 7.0, 0.03, "dead_walk")
			if zealots:
				church.frighten_at(t["pos"], 7.0, 0.02)  # Even zealots blanch at the walking dead.


# --- Visuals -----------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var perception: Perception = _main.perception
	for t in thralls:
		var view: MeshInstance3D = t["view"]
		var pos: Vector3 = t["pos"]
		view.visible = perception.sees(pos)
		var dir := pos - view.position
		if Vector2(dir.x, dir.z).length() > 0.001:
			view.rotation.y = lerp_angle(view.rotation.y, atan2(dir.x, dir.z), clampf(delta * 6.0, 0.0, 1.0))
			view.rotation.z = sin(Time.get_ticks_msec() * 0.006 + pos.x) * 0.08  # A shambling lurch.
		view.position = pos
	rot.flush()
	for e in _effects.duplicate():
		e["time"] -= delta
		var k: float = clampf(e["time"] / e["total"], 0.0, 1.0)
		var node: Node3D = e["node"]
		if node is OmniLight3D:
			node.light_energy = e["energy"] * k
		elif node is MeshInstance3D:
			node.visible = k > 0.3 or fmod(e["time"], 0.1) > 0.05
		if e["time"] <= 0.0:
			node.queue_free()
			_effects.erase(e)
	if _tree.skills.has("evo_spore") and _mushroom_key() != _mushroom_count:
		_rebuild_mushrooms()


func _flash_light(pos: Vector3, color: Color, energy: float, light_range: float, seconds: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.position = pos
	add_child(light)
	_effects.append({"node": light, "time": seconds, "total": seconds, "energy": energy})


func _flash_bolt(at: Vector3) -> void:
	var g: Vector3 = _main.village.ground(at)
	var kit := MeshKit.new()
	var p := g
	for i in 8:  # A jagged bolt from the clouds.
		var q := g + Vector3(_rng.randf_range(-1.5, 1.5), (i + 1) * 6.0, _rng.randf_range(-1.5, 1.5))
		kit.xf = Transform3D(Basis.looking_at((q - p).normalized(), Vector3.FORWARD if absf((q - p).normalized().y) < 0.99 else Vector3.RIGHT), p)
		kit.box(Vector3(0, 0, -(q - p).length() * 0.5), Vector3(0.25, 0.25, (q - p).length()), Color.WHITE)
		p = q
	var bolt := MeshInstance3D.new()
	bolt.mesh = kit.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.9, 1.0)
	bolt.material_override = mat
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bolt)
	_effects.append({"node": bolt, "time": 0.45, "total": 0.45})
	_flash_light(g + Vector3(0, 6, 0), Color(0.75, 0.85, 1.0), 12.0, 45.0, 0.6)


func _puff(at: Vector3) -> void:
	var g: Vector3 = _main.village.ground(at)
	var puff := CPUParticles3D.new()
	var dot := SphereMesh.new()
	dot.radius = 0.35
	dot.height = 0.7
	dot.radial_segments = 6
	dot.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.55, 0.95, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dot.material = mat
	puff.mesh = dot
	puff.amount = 140
	puff.lifetime = 3.5
	puff.one_shot = true
	puff.explosiveness = 0.9
	puff.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	puff.emission_sphere_radius = 2.0
	puff.direction = Vector3.UP
	puff.spread = 80.0
	puff.initial_velocity_min = 1.0
	puff.initial_velocity_max = 3.5
	puff.gravity = Vector3(0, 0.15, 0)
	puff.damping_min = 0.8
	puff.damping_max = 1.4
	puff.scale_amount_min = 1.0
	puff.scale_amount_max = 3.0
	puff.position = g + Vector3(0, 0.5, 0)
	add_child(puff)
	puff.emitting = true
	_effects.append({"node": puff, "time": 4.0, "total": 4.0})


## Changes when the mushrooms need placing again: more roots, a wider fungus, or Fruiting Bodies.
func _mushroom_key() -> int:
	return _main.roots.points.size() * 100 + int(fungus_radius()) * 2 + (1 if _tree.skills.has("fruiting_bodies") else 0)


## Spore Mother grows a sparse scatter of small mushrooms across the fungus; Fruiting Bodies makes
## them big and thick along every root.
func _rebuild_mushrooms() -> void:
	var roots: RootNetwork = _main.roots
	_mushroom_count = _mushroom_key()
	var fruiting := _tree.skills.has("fruiting_bodies")
	var step := 2 if fruiting else 3
	var spread := 0.8 if fruiting else minf(fungus_radius() * 0.6, 6.0)
	var mm := _mushrooms.multimesh
	var n := mini(roots.points.size() / step, MAX_MUSHROOMS)
	mm.instance_count = n
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i in n:
		var p := roots.points[i * step]
		var off := Vector3(rng.randf_range(-spread, spread), 0, rng.randf_range(-spread, spread))
		var g: Vector3 = _main.village.ground(p + off)
		var s := rng.randf_range(0.8, 1.6) if fruiting else rng.randf_range(0.8, 1.4)
		mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), g))


func _build_thrall_mesh() -> Mesh:
	var kit := MeshKit.new()
	var flesh := Color(0.52, 0.56, 0.46)
	var rags := Color(0.24, 0.22, 0.2)
	kit.box(Vector3(-0.1, 0.4, 0), Vector3(0.12, 0.8, 0.14), flesh)  # Legs.
	kit.box(Vector3(0.1, 0.4, 0), Vector3(0.12, 0.8, 0.14), flesh)
	kit.box(Vector3(0, 1.05, 0.04), Vector3(0.42, 0.6, 0.24), rags)  # Torso, hunched.
	kit.box(Vector3(-0.27, 1.1, 0.3), Vector3(0.09, 0.09, 0.6), flesh)  # Arms reaching forward.
	kit.box(Vector3(0.27, 1.1, 0.3), Vector3(0.09, 0.09, 0.6), flesh)
	kit.box(Vector3(0, 1.5, 0.12), Vector3(0.26, 0.28, 0.26), Color(0.72, 0.72, 0.64))  # Skull.
	kit.box(Vector3(-0.06, 1.52, 0.26), Vector3(0.06, 0.05, 0.02), Color(0.8, 1.0, 0.5))  # Eyes.
	kit.box(Vector3(0.06, 1.52, 0.26), Vector3(0.06, 0.05, 0.02), Color(0.8, 1.0, 0.5))
	return kit.commit()


func _build_mushroom_mesh() -> Mesh:
	var kit := MeshKit.new()
	kit.cylinder(Vector3.ZERO, 0.05, 0.22, Color(0.9, 0.88, 0.8), 6)
	kit.cylinder(Vector3(0, 0.2, 0), 0.24, 0.14, Color(0.85, 0.06, 0.5), 7, 0.0)  # Deep magenta, to stand out on violet.
	return kit.commit()


func to_dict() -> Dictionary:
	return {"thralls": thralls.map(func(t): return [t["pos"].x, t["pos"].z]), "cooldown": cooldown,
		"cooldown_second": cooldown_second, "scars": scars.map(func(s): return [s.x, s.z]),
		"spore_age": spore_age}


func from_dict(d: Dictionary) -> void:
	for t in thralls:
		t["view"].queue_free()
	thralls.clear()
	for p in d.get("thralls", []):
		_add_thrall(Vector3(float(p[0]), 0, float(p[1])))
	cooldown = float(d.get("cooldown", 0.0))
	cooldown_second = float(d.get("cooldown_second", 0.0))
	scars.clear()
	for s in d.get("scars", []):
		scars.append(Vector3(float(s[0]), 0, float(s[1])))
	spore_age = float(d.get("spore_age", 0.0))
