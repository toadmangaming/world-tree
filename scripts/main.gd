extends Node3D
## World Tree, Phase 1: a seed in the wild grows by steering its roots toward water and
## nutrients, then discovers the village of Thornwick. Builds the whole scene in code.

const WORLD_SIZE := WorldLayout.WORLD_SIZE
var world_seed := Legacy.FIRST_SEED  ## The current tree's world (Legacy).
const DAY_LENGTH := 320.0  ## Seconds for a full day and night.
const RAIN_EVERY := 100.0
const RAIN_DURATION := 16.0
const ROOT_COST_PER_M := 1.2  ## Energy per meter of new root.
const MAX_STROKE := 10.0  ## Longest root you can grow in one drag, in meters.
const WATER_RATE := 0.06  ## Water per meter of root per second.
const NUTRIENT_RATE := 0.03
const FRUIT_COST := Vector2(25.0, 4.0)  ## Energy, water.
const HEAL_COST := 20.0
const WRITHE_COST := 15.0
const POWER_COOLDOWN := 6.0
const OFFSHOOT_COST := Vector2(50.0, 8.0)  ## Energy, nutrients.
const DIE_BACK_ROOTS := 0.2  ## Share of root length that withers when the tree dies back.
const OFFSHOOT_FAR := 10000.0  ## An offshoot this far from the trunk costs twice the base.
## Tyler chose that reaching the capital (46 km) should take about 3 game hours, not 1.4
## (tests/capital_reach_test.gd). Offshoots take OFFSHOOT_GROW seconds to take root near home,
## and that much again every OFFSHOOT_GROW_FAR meters farther out.
const OFFSHOOT_GROW := 10.0
const OFFSHOOT_GROW_FAR := 2400.0
const OFFSHOOT_SPACING := 12.0  ## Meters an offshoot must be from the trunk and other offshoots.
const OFFSHOOT_SIGHT := 9.0
const RAIN_CALL_COST := 30.0
const BLOOM_COST := 35.0
const WHISPER_COST := 12.0
const AGE_CARD_WAIT := 3.0  ## Real seconds between an Age ending and its card.
const SPEEDS := [0, 1, 2, 4, 8, 10]  ## Game speed choices. 0 is paused.
const SOIL_REFILL_EVERY := 0.5  ## Seconds of game time between soil refills (cheaper than every tick).
## Seconds of game time between root drinks. Drinking visits every root cell, so at 60 ticks a
## second (and 10 per frame at 10x) doing it each tick was most of the game's CPU time.
const ABSORB_EVERY := 0.1
const ABSORB_EVERY_MAX := 0.4
const ABSORB_CELLS := 30000.0  ## Root cells per second of interval between drinks (past ABSORB_EVERY).

var soil: Soil
var tree: TreeState
var terrain: Terrain
var forest: ForestStreamer  ## Wild forest beyond the valley, streamed around the camera.
var towns: TownStreamer  ## Generated hamlets, villages, towns and cities, streamed around the camera.
var road_view: RoadStreamer  ## The roads between them.
var crowds: Crowds  ## People in their streets and on the roads.
var roots: RootNetwork
var tree_visual: TreeVisual
var rig: CameraRig
var hud: Hud
var village: Village
var perception: Perception
var skill_panel: SkillPanel
var rot: Perception  ## Land rotted by the Death Tree.
var evolution: Evolution
var _last_evolution := ""
var _sight_signature := ""
var _speed_before_panel := 1
var dieback_count := 0  ## Times the tree has died back this game.
var offshoots: Array[Vector3] = []  ## Extra trunks sprouted from roots. Each sees and grows roots.
var _offshoot_views: Array[Node3D] = []
var _offshoot_ready: Array[float] = []  ## Game time each offshoot takes root (gets its reach).
var _perceived_points := 0  ## Root points already added to perception.
var _trunk_sight := 0.0
var _rain_left := 0.0  ## Seconds of called rain still to fall.
var root_view := false
var sim_time := 0.0
var raining := false

var _sun := DirectionalLight3D.new()
var _env := Environment.new()
var _rain := CPUParticles3D.new()
var _drop: BoxMesh
var _flake: BoxMesh
var _snowing := false
var _soil_texture: ImageTexture
var _soil_refresh := 0.0
var _drag_from := -1
var _overlay := MeshInstance3D.new()
var _overlay_mesh := ImmediateMesh.new()
var _overlay_material := StandardMaterial3D.new()
var _power_cooldown := 0.0
var speed := 1  ## Simulation steps per physics tick.
var low_graphics := false
var _soil_refill_time := 0.0
var _absorb_time := 0.0
var _mouse_view := []  ## Mouse position and camera when the ground under the mouse was last found.
var _mouse_ground: Variant = null
var _rings_mesh := ArrayMesh.new()
var _rings_view := MeshInstance3D.new()
var _rings_sig := []
var _rings := {}  ## Vector3(x, z, reach) -> reach circle points, for the root view.
var _follow := false
var _biome_check := 0.0
var hazards: Hazards
var church: Church  ## Turns on the tree once its roots reach the capital.
var threats: Threats  ## Trouble that comes long before the church: deer, boars, bandits, woodsmen...
var finds: Finds  ## Things buried in the soil for the roots to dig up.
var seasons: Seasons  ## Spring to winter, and what each does.
var stars: Starfall  ## Falling stars, for quiet nights.
var weather_time := 0.0  ## The clock natural rain runs on: slower in dry seasons.
var petitions: Petitions  ## What people pray to the tree for.
var ages := Ages.new()  ## The run's chapters, and the gifts chosen between them.
var age_card: AgeCard
var seed_panel: SeedPanel
var _age_wait := 0.0  ## Seconds until a waiting card opens, so the banner before it can be read.
var goals := Goals.new()  ## The three goals on screen.
var feedback: Feedback  ## Rising words and the reward bell.
var town_life: TownLife  ## How the generated towns feel about the tree.
var houses: Houses  ## The lords who hold those towns, and what they think of the tree.
var lords_panel: LordsPanel
var realms: Realms  ## The kingdoms: whose land is whose, what each crown thinks of the tree, their wars.
var caravans: Caravans  ## Trade between the towns the tree knows.
var wardens: Wardens  ## The tree's bands of root wardens.
var globe: GlobeView  ## The whole planet (M, or scroll out past the farthest zoom).
var seeking := SeekingRoots.new()  ## Roots that grow on their own (the Seeking Roots skill).


func _ready() -> void:
	FloatingOrigin.reset()  # Static, so it would outlive a reloaded scene.
	Districts.forget()
	Legacy.prepare(self)
	world_seed = Legacy.tree()["seed"]
	# What the tree perceives darkens everything else; materials need the map before they are built.
	perception = Perception.new(WORLD_SIZE)
	rot = Perception.new(WORLD_SIZE)
	FogShading.use_maps(perception.texture, rot.texture)
	FogShading.set_window(perception.window_origin, Perception.WINDOW)
	soil = Soil.new(WORLD_SIZE, world_seed)
	_soil_texture = ImageTexture.create_from_image(soil.image)
	tree = TreeState.new()
	tree.stage_changed.connect(_on_stage_changed)

	terrain = Terrain.new()
	add_child(terrain)
	terrain.setup(WORLD_SIZE, world_seed, _soil_texture)
	soil.heights = terrain.heights
	var height_at := Callable(terrain, "height_at")

	var decor := Decor.new()
	add_child(decor)
	decor.build(height_at, world_seed, terrain.water_level)
	forest = ForestStreamer.new()
	add_child(forest)
	forest.setup(terrain.heights, world_seed)
	forest.finish_now(Vector3(0, 10, 0))
	towns = TownStreamer.new()
	add_child(towns)
	towns.setup(terrain.heights)
	road_view = RoadStreamer.new()
	add_child(road_view)
	road_view.setup(terrain.heights)
	crowds = Crowds.new()
	add_child(crowds)
	crowds.setup(self, terrain.heights)

	tree_visual = TreeVisual.new()
	add_child(tree_visual)
	tree_visual.position.y = terrain.height_at(0, 0) - 0.05

	roots = RootNetwork.new()
	add_child(roots)
	roots.setup(soil, height_at)

	village = Village.new()
	add_child(village)
	village.setup(self, soil, tree, roots, height_at, world_seed, perception)
	village.discovered_village.connect(_on_village_discovered)
	village.message.connect(func(text: String): hud.add_message(text))
	village.announce.connect(func(text: String): hud.show_banner(text))

	hazards = Hazards.new()
	hazards.setup(self, world_seed)
	seeking.setup(self, world_seed)
	hazards.message.connect(func(text: String): if hud != null: hud.add_message(text))
	hazards.roots_lost.connect(func(_m: float):
		_sight_signature = ""
		rebuild_perception()
		evolution.refresh())

	church = Church.new()
	add_child(church)
	church.setup(self, world_seed)
	church.message.connect(func(text: String): if hud != null: hud.add_message(text))
	church.banner.connect(func(text: String):
		if hud != null:
			hud.show_banner(text)
		if speed > 1:
			set_speed(1))  # Give the player time to answer.
	church.roots_lost.connect(func(_m: float):
		_sight_signature = ""
		rebuild_perception()
		evolution.refresh())

	threats = Threats.new()
	add_child(threats)
	threats.setup(self, world_seed)
	threats.message.connect(func(text: String): if hud != null: hud.add_message(text))
	threats.banner.connect(func(text: String):
		if hud != null:
			hud.show_banner(text)
		if speed > 1:
			set_speed(1))  # Give the player time to answer.
	threats.roots_lost.connect(func(_m: float):
		_sight_signature = ""
		rebuild_perception()
		evolution.refresh())

	feedback = Feedback.new()
	add_child(feedback)
	feedback.setup(self)
	finds = Finds.new()
	add_child(finds)
	finds.setup(self, world_seed)
	finds.message.connect(func(text: String): if hud != null: hud.add_message(text))

	town_life = TownLife.new()
	add_child(town_life)
	town_life.setup(self)
	town_life.message.connect(func(text: String): if hud != null: hud.add_message(text))
	houses = Houses.new()
	add_child(houses)
	houses.setup(self)
	houses.message.connect(func(text: String): if hud != null: hud.add_message(text))
	houses.roots_lost.connect(func(_m: float):
		_sight_signature = ""
		rebuild_perception()
		evolution.refresh())
	realms = Realms.new()
	add_child(realms)
	realms.setup(self, world_seed)
	realms.message.connect(func(text: String): if hud != null: hud.add_message(text))
	realms.banner.connect(func(text: String): if hud != null: hud.show_banner(text))
	caravans = Caravans.new()
	add_child(caravans)
	caravans.setup(self)
	caravans.message.connect(func(text: String): if hud != null: hud.add_message(text))
	wardens = Wardens.new()
	add_child(wardens)
	wardens.setup(self)
	wardens.message.connect(func(text: String): if hud != null: hud.add_message(text))

	stars = Starfall.new()
	add_child(stars)
	stars.setup(self, world_seed)
	stars.message.connect(func(text: String): if hud != null: hud.add_message(text))
	seasons = Seasons.new()
	add_child(seasons)
	seasons.setup(self, world_seed)
	seasons.message.connect(func(text: String): if hud != null: hud.add_message(text))
	seasons.banner.connect(func(text: String): if hud != null: hud.show_banner(text))
	seasons.roots_lost.connect(func(_m: float):
		_sight_signature = ""
		rebuild_perception()
		evolution.refresh())
	petitions = Petitions.new()
	add_child(petitions)
	petitions.setup(self, world_seed)
	petitions.message.connect(func(text: String): if hud != null: hud.add_message(text))
	ages.setup(self, world_seed)
	ages.message.connect(func(text: String): if hud != null: hud.add_message(text))
	goals.setup(self, world_seed)
	goals.message.connect(func(text: String): if hud != null: hud.add_message(text))
	for source in [threats, finds, petitions, seasons, stars, goals]:
		source.message.connect(func(_text: String): stars.news())

	evolution = Evolution.new()
	add_child(evolution)
	evolution.setup(self, rot)

	rig = CameraRig.new()
	rig.height_at = height_at
	add_child(rig)

	_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_material.vertex_color_use_as_albedo = true
	_overlay_material.no_depth_test = true
	_overlay_material.render_priority = 3
	_overlay.mesh = _overlay_mesh
	_overlay.material_override = _overlay_material
	add_child(_overlay)
	_rings_view.mesh = _rings_mesh
	_rings_view.material_override = _overlay_material
	_overlay.add_child(_rings_view)

	_setup_environment()
	_setup_rain()
	hud = Hud.new()
	add_child(hud)
	hud.speed_chosen.connect(set_speed)
	hud.show_speed(speed)
	globe = GlobeView.new()
	add_child(globe)
	globe.setup(self)
	lords_panel = LordsPanel.new()
	hud.add_child(lords_panel)
	lords_panel.setup(self)
	hud.lords_pressed.connect(lords_panel.toggle)
	skill_panel = SkillPanel.new()
	hud.add_child(skill_panel)
	skill_panel.setup(tree.skills)
	skill_panel.visible = false
	skill_panel.close_requested.connect(func(): toggle_skill_panel(false))
	hud.skills_pressed.connect(func(): toggle_skill_panel(not skill_panel.visible))
	tree.skills.changed.connect(_on_skills_changed)
	age_card = AgeCard.new()
	hud.add_child(age_card)
	age_card.chosen.connect(func(gift: String):
		ages.choose(gift)
		Legacy.note(self)
		set_speed(_speed_before_panel)
		hud.show_banner("The %s begins\n%s" % [ages.title(), Ages.AGES[ages.age]["until"]]))
	age_card.closed.connect(func(): set_speed(_speed_before_panel))
	seed_panel = SeedPanel.new()
	hud.add_child(seed_panel)
	seed_panel.closed.connect(func(): set_speed(_speed_before_panel))
	seed_panel.planted.connect(func(land: String, traits: Array, hardships: Array):
		_leave_world(Legacy.plant(self, land, traits, hardships)))
	seed_panel.returned.connect(func(i: int): _leave_world(Legacy.go_back(self, i)))
	hud.seeds_pressed.connect(open_seeds)
	rebuild_perception()
	perception.flush()
	set_root_view(false)
	hud.show_banner("A seed takes root" if Legacy.current == 0 else "A seed takes root\n%s" % Legacy.LANDS[Legacy.tree()["land"]]["name"])
	Legacy.arrive(self)


func _exit_tree() -> void:
	soil.finish_tiles()


## Opens the panel where a seed is planted or an old tree gone back to.
func open_seeds() -> void:
	if skill_panel.visible or age_card.visible or seed_panel.visible or globe.is_open:
		return
	if not ages.pending().is_empty():
		hud.add_message("This Age is ending.")
		return
	Legacy.note(self)
	_speed_before_panel = speed
	set_speed(0)
	lords_panel.visible = false
	seed_panel.open(Legacy.ripe(self))


## Starts the world Legacy has just moved to, unless it said why it can't.
func _leave_world(problem: String) -> void:
	if problem != "":
		seed_panel.refuse(problem)
		return
	get_tree().reload_current_scene.call_deferred()


## Loads the current tree's save. False if it has none.
func load_game() -> bool:
	if not SaveGame.load_into(self):
		return false
	_sight_signature = ""
	rebuild_perception()
	evolution.refresh()
	_last_evolution = tree.skills.look()
	Legacy.note(self)  # A save from before seeds may have finished Ages already.
	return true


func _physics_process(delta: float) -> void:
	# Speed-up runs the simulation several times per tick instead of using Engine.time_scale,
	# so 10x stays exact and the camera keeps moving at normal speed.
	# At 8x and 10x villagers take two or three ticks' worth of steps at a time.
	village.villager_step = delta * floorf(speed / 3.0) if speed >= 8 else 0.0
	for i in speed:
		sim_step(delta)


## Low graphics: render at 75% resolution, no sun shadows and no depth-of-field blur. Much faster
## on laptops (shadows alone are a third or more of what the GPU draws near the tree and in towns).
func set_low_graphics(enabled: bool) -> void:
	low_graphics = enabled
	get_viewport().scaling_3d_scale = 0.75 if enabled else 1.0
	_sun.shadow_enabled = not enabled
	rig.set_depth_of_field(not enabled)
	hud.add_message("Graphics: %s (F3 to switch)" % ("low" if enabled else "high"))


func set_speed(value: int) -> void:
	speed = value
	hud.show_speed(speed)


## One simulation tick. Separate from rendering so tests can run it fast.
func sim_step(delta: float) -> void:
	sim_time += delta
	var every := evolution.rain_every(RAIN_EVERY)
	weather_time += delta * seasons.effect("rain")
	var cycle := fmod(weather_time, every)
	_rain_left = maxf(_rain_left - delta, 0.0)
	raining = cycle > every - evolution.rain_duration(RAIN_DURATION) * seasons.effect("rain") or _rain_left > 0.0
	tree.skills.stage = tree.stage
	var deep := 1.0 + 0.25 * tree.skills.level("deep_roots")
	var evo := evolution.absorb_mult(raining)
	evo *= ages.mult("absorb")
	evo.y *= seasons.effect("minerals")
	evo.y *= 1.0 + 0.3 * tree.skills.level("mineral_taste")
	tree.offshoot_count = offshoots.size()
	var taken := Vector2.ZERO
	_absorb_time += delta
	# A big network drinks less often, a longer sip each time: the cost is per root cell per call.
	var drink_every := clampf(roots.cell_lengths.size() / ABSORB_CELLS, ABSORB_EVERY, ABSORB_EVERY_MAX)
	if _absorb_time >= drink_every - 1e-6:
		taken = soil.absorb_roots(roots, WATER_RATE * deep * evo.x, NUTRIENT_RATE * deep * evo.y,
			_absorb_time, tree.water_cap() - tree.water, tree.nutrient_cap() - tree.nutrients)
		_absorb_time = 0.0
	tree.water += taken.x * (1.0 - hazards.frozen_share(daylight()))
	tree.nutrients += taken.y
	if raining and tree.skills.has("dew_catcher"):
		tree.water = minf(tree.water + 0.25 * tree.skills.level("dew_catcher") * sqrt(tree.leaf_area()) * delta,
			tree.water_cap())
	evolution.sim_step(delta, taken.y, raining)
	_soil_refill_time += delta
	if _soil_refill_time >= SOIL_REFILL_EVERY:
		soil.regen(_soil_refill_time * seasons.effect("soil"), raining)
		_soil_refill_time = 0.0
	village.sim_step(delta, sim_time, hour(), raining)
	hazards.sim_step(delta, daylight(), raining)
	church.sim_step(delta)
	threats.sim_step(delta)
	town_life.sim_step(delta)
	houses.sim_step(delta)
	caravans.sim_step(delta)
	realms.sim_step(delta)
	wardens.sim_step(delta)
	tree.step(delta, daylight())
	seeking.sim_step(delta)
	finds.sim_step(delta)
	seasons.sim_step(delta)
	stars.sim_step(delta)
	petitions.sim_step(delta)
	goals.sim_step(delta)
	ages.sim_step(delta)
	if tree.broken:
		_die_back()
	_power_cooldown -= delta
	if tree.trunk_sight() > _trunk_sight + 0.5:
		_trunk_sight = tree.trunk_sight()
		perception.add_circle(Vector3.ZERO, _trunk_sight)
	if tree.skills.award(tree.height, village.offerings_made) > 0 and hud != null:
		hud.add_message("You earned a skill point. Press K to open the skill tree.")


## Health reached 0: the tree loses some height and its outermost roots, then recovers.
func _die_back() -> void:
	var lost_h := tree.die_back()
	var lost_roots := 0.0 if tree.skills.has("root_memory") else roots.die_back(DIE_BACK_ROOTS, offshoots)
	_sight_signature = ""
	rebuild_perception()
	evolution.refresh()
	village.tree_died_back()
	dieback_count += 1
	if hud != null:
		hud.show_banner("Your wounds were too deep. You die back.\n%.1f m of height and %.0f m of roots wither away." % [
			lost_h, lost_roots])


## Everything the tree can see and hear: its trunk, offshoots and a circle around every root point.
func rebuild_perception() -> void:
	perception.clear()
	_trunk_sight = tree.trunk_sight()
	perception.add_circle(Vector3.ZERO, _trunk_sight)
	for o in offshoots:
		perception.add_circle(o, OFFSHOOT_SIGHT)
	_perceived_points = 0
	_perceive_new_roots()


func _perceive_new_roots() -> void:
	var r := tree.root_sight()
	for i in range(_perceived_points, roots.points.size()):
		perception.add_circle(roots.points[i], r)
	_perceived_points = roots.points.size()


## Energy per meter of new root ending at `at`: hard ground (frozen, rocky) costs more, sand less.
func root_cost_per_m(at := Vector3.ZERO) -> float:
	return ROOT_COST_PER_M * (1.0 - 0.2 * tree.skills.level("root_runners")) * evolution.root_cost_mult() \
		/ tree.reach_scale() * Biomes.root_cost_mult(biome_at(at))


## The biome at a point; the sea counts as the shore's land for roots.
func biome_at(p: Vector3) -> int:
	if p.x * p.x + p.z * p.z < WorldHeight.HOME_RADIUS * WorldHeight.HOME_RADIUS:
		return WorldHeight.home_biome
	var b := terrain.heights.biome_at(p.x, p.z)
	return Biomes.TEMPERATE if b == Biomes.SEA else b


func max_stroke() -> float:
	return (MAX_STROKE + 3.0 * tree.skills.level("root_runners")) * tree.reach_scale()


func heal_cost() -> float:
	return HEAL_COST * (1.0 - 0.3 * tree.skills.level("soothing_sap"))


func _on_skills_changed() -> void:
	# Only redo sight and rot when a skill that changes them was bought (earning points also lands here).
	var sig := "%.2f/%d/%s/%s" % [tree.root_sight(), tree.skills.level("watchers_eye"), tree.skills.look(),
		tree.skills.has("rot_bloom")]
	if sig == _sight_signature:
		return
	_sight_signature = sig
	rebuild_perception()
	evolution.refresh()
	var evo := tree.skills.look()
	if evo != _last_evolution:
		if Skills.BLENDS.has(evo) and hud != null and sim_time > 0.0:
			hud.show_banner("You have become the %s\n%s" % [Skills.BLENDS[evo]["name"], Skills.BLENDS[evo]["line"]])
			hud.add_message("%s Its own power is on 0." % Skills.BLENDS[evo]["text"])
		elif _last_evolution == "" and hud != null and sim_time > 0.0:
			var line: String = {
				"evo_death": "Your sap turns black. The ground around your roots begins to rot.",
				"evo_storm": "Thunder rolls out of a clear sky. The storms have found you.",
				"evo_sun": "Your leaves turn to gold and the night can't touch you.",
				"evo_spore": "Pale threads spread from your roots. The air tastes of spores.",
			}[evo]
			hud.show_banner("You have become a %s\n%s" % [Skills.DEFS[evo]["name"], line])
		_last_evolution = evo


func toggle_skill_panel(open: bool) -> void:
	if open == skill_panel.visible:
		return
	skill_panel.visible = open
	get_viewport().disable_3d = open  # The panel covers the world, so don't render it underneath.
	if open:
		skill_panel.refresh()
		_speed_before_panel = speed if speed > 0 else 1
		set_speed(0)  # The world waits while you choose.
	else:
		set_speed(_speed_before_panel)


func offshoot_views() -> Array:
	return _offshoot_views


func root_cost_mult() -> float:
	return evolution.root_cost_mult()


## What an offshoot costs at `at`: a little more the farther it is from the trunk.
func offshoot_cost(at := Vector3.ZERO) -> Vector2:
	var far := 1.0 + WorldLayout.flat_distance(at, Vector3.ZERO) / OFFSHOOT_FAR
	return OFFSHOOT_COST * far * (1.0 - 0.2 * tree.skills.level("root_web")) * evolution.offshoot_cost_mult()


## Game seconds a new offshoot at `at` needs to take root before its own roots can grow: a few
## near home, minutes far away. This is what paces a march of offshoots across the land (a big
## tree earns energy far faster than any cost could hold it back).
func offshoot_grow_time(at: Vector3) -> float:
	return OFFSHOOT_GROW * ages.mult("offshoot") * (1.0 + WorldLayout.flat_distance(at, Vector3.ZERO) / OFFSHOOT_GROW_FAR)


## True once the offshoot at index `i` has taken root.
func offshoot_ready(i: int) -> bool:
	return sim_time >= _offshoot_ready[i]


func fruit_cost() -> Vector2:
	return FRUIT_COST * (1.0 - 0.3 * tree.skills.level("heavy_boughs"))


func writhe_cost() -> float:
	return WRITHE_COST * ages.mult("writhe")


func rain_call_cost() -> float:
	return RAIN_CALL_COST * (0.5 if tree.skills.has("thunderhead") else 1.0)

## Time of day, 0 to 24. The game starts at dawn.
func hour() -> float:
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)
	return fmod(phase * 24.0 + 6.0, 24.0)


## 0 at night, 1 at noon. Rain dims it.
func daylight() -> float:
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)  # start at dawn
	var light := clampf(sin(phase * TAU) * 1.3 + 0.45, 0.0, 1.0)
	return light * (0.6 if raining and not tree.skills.is_blend("Sunstorm") else 1.0) * seasons.effect("light")


## Moves the floating origin with the camera so what is drawn stays near (0, 0, 0).
func update_origin() -> void:
	if FloatingOrigin.follow(rig.target_x, rig.target_z):
		position = -FloatingOrigin.offset()
		rig._apply()
		FogShading.origin_moved()
		terrain.origin_moved()


## Grows a root from an existing root point toward `target`. Clamped by reach and energy.
## `leftover` is what rounding `target` to a Vector3 lost (see FloatingOrigin.world_leftover).
func try_grow_root(from_index: int, target: Vector3, leftover := Vector2.ZERO) -> float:
	var start := roots.points[from_index]
	var to := _clamp_to_reach(target, start)
	if to != target:
		leftover = Vector2.ZERO
	var dist := roots.flat_to(from_index, to, leftover).length()
	var cost_per_m := root_cost_per_m(to)
	var length := minf(dist, minf(max_stroke(), tree.energy / cost_per_m))
	if length < 0.25:
		return 0.0
	var added := roots.add_stroke(from_index, to, length, leftover)
	tree.energy -= added * cost_per_m
	_perceive_new_roots()
	return added


## Every place roots can grow from: the trunk and each offshoot, with how far they reach.
func origins() -> Array:
	var list := [[Vector3.ZERO, tree.root_reach()]]
	for i in offshoots.size():
		if sim_time >= _offshoot_ready[i]:  # Still taking root: no reach yet.
			list.append([offshoots[i], tree.offshoot_reach()])
	return list


## Sprouts an offshoot at the root point nearest `near`. Returns "" on success, or why not.
func plant_offshoot(near: Vector3) -> String:
	if not tree.skills.has("offshoot"):
		return "Learn Offshoot in the skill tree first (K)"
	var i := roots.nearest_point(near, (4.0 + rig.distance * 0.04) if rig != null else 6.0)
	if i < 0:
		return "Point at one of your roots to sprout an offshoot there"
	var p := roots.points[i]
	for o in [Vector3.ZERO] + offshoots:  # Ones still taking root count too.
		if WorldLayout.flat_distance(p, o) < OFFSHOOT_SPACING:
			return "Too close to another trunk (%d m apart at least)" % OFFSHOOT_SPACING
	var cost := offshoot_cost(p)
	if tree.energy < cost.x or tree.nutrients < cost.y:
		return "An offshoot needs %d energy and %d nutrients" % [cost.x, cost.y]
	tree.energy -= cost.x
	tree.nutrients -= cost.y
	_add_offshoot(Vector3(p.x, 0.0, p.z))
	return ""


func _add_offshoot(p: Vector3, ready_at := -1.0) -> void:
	offshoots.append(p)
	_offshoot_ready.append(ready_at if ready_at >= 0.0 else sim_time + offshoot_grow_time(p))
	perception.add_circle(p, OFFSHOOT_SIGHT)
	var view := TreeVisual.new()
	add_child(view)
	view.position = Vector3(p.x, terrain.height_at(p.x, p.z) - 0.05, p.z)
	view.rotation.y = offshoots.size() * 1.7
	view.set_look(tree.skills.look())
	_offshoot_views.append(view)


## Clears offshoots and sets them from a saved list.
func set_offshoots(list: Array) -> void:
	for v in _offshoot_views:
		v.queue_free()
	_offshoot_views.clear()
	offshoots.clear()
	_offshoot_ready.clear()
	for p in list:
		_add_offshoot(p, sim_time)  # Loaded offshoots have taken root already.


func set_root_view(enabled: bool) -> void:
	root_view = enabled
	terrain.set_root_view(enabled)
	roots.visible = enabled
	_overlay.visible = enabled
	for child in get_children():
		if child is Decor or child is ForestStreamer:
			child.visible = not enabled
	if enabled:
		soil.refresh_image(4.0, true)
		_soil_texture.update(soil.image)


func _process(delta: float) -> void:
	update_origin()
	_show_age_card(delta)
	tree_visual.show_height(tree.height, delta)
	for i in _offshoot_views.size():
		var full := minf(1.2 + tree.height * 0.15, 4.0)
		var left := _offshoot_ready[i] - sim_time  # A sprout until it has taken root.
		_offshoot_views[i].show_height(full * (0.3 if left > 0.0 else 1.0), delta)
	# The fog and rot windows follow the camera.
	var fog_level := Perception.level_for(rig.distance)
	if perception.follow(rig.target, fog_level):
		rot.follow(rig.target, fog_level)
		FogShading.set_window(perception.window_origin, perception.window_size())
	if soil.follow(rig.target):
		terrain.set_soil_window(soil.window_origin, Perception.WINDOW)
	perception.flush()
	rot.flush()
	# Thinner haze as the camera pulls back, so far views stay readable.
	_env.fog_density = 0.0009 * minf(1.0, 150.0 / maxf(rig.distance, 1.0))
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)
	# The sun arcs across the sky by day; at night the same light acts as a dim, high moon.
	var elevation := clampf(sin(phase * TAU), 0.0, 1.0)
	_sun.rotation = Vector3(-0.5 - elevation * 0.75, phase * TAU * 0.5 + 0.6, 0)
	var light := daylight()
	if raining and tree.skills.has("evo_storm") and not tree.skills.is_blend("Sunstorm"):
		light *= 0.55  # Storm clouds gather over the Storm Oak.
	_sun.light_energy = 0.12 + light * 1.1
	_sun.light_color = Color(0.55, 0.65, 1.0).lerp(Color(1.0, 0.95, 0.85), clampf(light * 2.0, 0.0, 1.0))
	_env.background_energy_multiplier = 0.25 + light * 0.75
	_env.ambient_light_energy = 0.35 + light * 0.65
	_rain.emitting = raining and not root_view
	# Rain falls from well below the camera, so drops never fill the screen.
	var cam_h: float = rig.camera.global_position.y - rig.target.y
	var rain_h := clampf(cam_h * 0.5, 3.0, 18.0)
	_rain.position = rig.target + Vector3(0, rain_h, 0)
	_set_snowing(seasons.index() == Seasons.WINTER)
	var life := rain_h / (4.0 if _snowing else 20.0) + 0.1
	if absf(_rain.lifetime - life) > 0.15:
		_rain.lifetime = life
	_biome_check -= get_process_delta_time()
	if _biome_check <= 0.0:
		_biome_check = 0.5
		var b := biome_at(rig.target)
		var home := WorldLayout.flat_distance(rig.target, Vector3.ZERO) < WorldHeight.HOME_RADIUS
		var danger := "" if home else Biomes.danger_of(b)  # Home ground is safe (Hazards).
		hud.biome_line = "" if b == Biomes.TEMPERATE else "Here: %s%s" % [Biomes.name_of(b),
			"" if danger == "" else "   ·   danger: " + danger]
		var ruled := town_life.ruled()
		var bits := PackedStringArray()
		if ruled.x > 0:
			bits.append("%d sworn to you" % ruled.x)
		if ruled.y > 0:
			bits.append("%d held by fear" % ruled.y)
		hud.towns_line = "" if bits.is_empty() else "Towns: " + ", ".join(bits)
		hud.age_line = ages.title() if Legacy.current == 0 else "%s   ·   tree %d" % [ages.title(), Legacy.current + 1]
		hud.show_seeds(Legacy.ripe(self))
		hud.season_line = seasons.title()
		hud.fire_line = seasons.status_line()
		hud.threat_line = threats.status_line()
		hud.prayer_lines = petitions.status_lines()
		hud.show_goals(goals.lines())
		hud.spirits_line = "" if finds.spirits == 0 else "%d spirit%s awake (9 to let one loose)" % [finds.spirits, "" if finds.spirits == 1 else "s"]
		towns.set_rules(town_life.rules())
		hud.show_lords_button(not houses.houses.is_empty())
	hud.refresh(tree, root_view, light, raining, roots.total_length)
	hud.refresh_village(village, hour())
	if village.selected < 0 and crowds != null and crowds.selected >= 0:
		hud.show_stranger(crowds.describe(sim_time, hour()))
	else:
		hud.show_villager(village, village.selected)
	village.refresh_views(delta)
	rig.bounds = maxf(18.0, perception.extent + 15.0)
	if _follow and village.selected >= 0:
		var v := village.villagers[village.selected]
		rig.target = rig.target.lerp(v.pos, clampf(delta * 4.0, 0.0, 1.0))
	elif _follow and crowds != null and crowds.selected >= 0:
		rig.target = rig.target.lerp(crowds.selected_pos, clampf(delta * 4.0, 0.0, 1.0))
	elif _follow:
		_follow = false  # The person we followed walked out of sight.
	if root_view:
		_soil_refresh -= delta
		if _soil_refresh <= 0.0 or soil.tiles_pending():
			_soil_refresh = 0.25
			soil.refresh_image(2.0, true)  # A few chunks at a time, so the root view doesn't hitch.
			_soil_texture.update(soil.image)
		_draw_overlay()
	else:
		hud.show_hint("", Vector2.ZERO, Color.WHITE)


## Opens the card of an Age that has just ended, once the banner has had its moment and nothing else
## is open. The world waits until a gift is chosen.
func _show_age_card(delta: float) -> void:
	if ages.pending().is_empty() or age_card.visible or skill_panel.visible or seed_panel.visible or globe.is_open:
		_age_wait = AGE_CARD_WAIT
		return
	_age_wait -= delta
	if _age_wait <= 0.0:
		_open_ages(true)


func _open_ages(pick: bool) -> void:
	_speed_before_panel = speed
	set_speed(0)
	lords_panel.visible = false
	age_card.open(ages.cards, pick)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				set_root_view(not root_view)
				get_viewport().set_input_as_handled()
			KEY_G:
				tree.auto_grow = not tree.auto_grow
			KEY_R:
				if not tree.skills.has("seeking_roots"):
					hud.add_message("Learn Seeking Roots in the skill tree first (K)")
				else:
					tree.seeking_roots = not tree.seeking_roots
					hud.add_message("Seeking Roots on. Your roots will find food and water by themselves."
						if tree.seeking_roots else "Seeking Roots off. Your roots will wait for you.")
			KEY_1:
				use_power("fruit")
			KEY_2:
				use_power("heal")
			KEY_3:
				use_power("writhe")
			KEY_4:
				use_power("rain")
			KEY_5:
				use_power("whisper")
			KEY_6:
				use_power("bloom")
			KEY_H:
				lords_panel.toggle()
			KEY_N:
				open_seeds()
			KEY_C:
				if ages.cards.is_empty() or not ages.pending().is_empty():
					hud.add_message("You are still in your first Age. Its story comes when it ends." if ages.cards.is_empty() else "This Age is ending.")
				elif not skill_panel.visible:
					_open_ages(false)
			KEY_K:
				toggle_skill_panel(not skill_panel.visible)
			KEY_8:
				var why := wardens.grow()
				hud.add_message(why if why != "" else "Wardens step out of the bark at your foot. Right-click near your roots to send them through the roots.")
			KEY_9:
				hud.add_message(finds.release_spirit())
			KEY_0:
				hud.add_message(evolution.use_power(rig.screen_to_ground(get_viewport().get_mouse_position()), true))
				petitions.power_used("evolution")
			KEY_7:
				var target = rig.screen_to_ground(get_viewport().get_mouse_position())
				hud.add_message(evolution.use_power(target))
				petitions.power_used("evolution")
			KEY_O:
				var p = rig.screen_to_ground(get_viewport().get_mouse_position())
				if not root_view:
					hud.add_message("Switch to root view (Tab) and point at a root to sprout an offshoot")
				elif p != null:
					var why := plant_offshoot(p)
					if why != "":
						hud.add_message(why)
					else:
						var wait: float = _offshoot_ready[_offshoot_ready.size() - 1] - sim_time
						hud.add_message("A new trunk pushes up from your root. It sees already, and its roots can grow once it takes root in %s." % (
							"%d seconds" % ceili(wait) if wait < 90.0 else "%d minutes" % ceili(wait / 60.0)))
			KEY_F3:
				set_low_graphics(not low_graphics)
			KEY_SPACE:
				set_speed(1 if speed == 0 else 0)
			KEY_EQUAL, KEY_KP_ADD, KEY_PERIOD:
				set_speed(SPEEDS[mini(SPEEDS.find(speed) + 1, SPEEDS.size() - 1)])
			KEY_MINUS, KEY_KP_SUBTRACT, KEY_COMMA:
				set_speed(SPEEDS[maxi(SPEEDS.find(speed) - 1, 1)])
			KEY_F:
				_follow = not _follow and (village.selected >= 0 or crowds.selected >= 0)
			KEY_ESCAPE:
				toggle_skill_panel(false)
				lords_panel.visible = false
				village.selected = -1
				crowds.deselect()
				wardens.deselect()
				_follow = false
			KEY_S:
				if event.ctrl_pressed:
					hud.add_message("Game saved" if SaveGame.save(self) else "Could not save")
			KEY_L:
				if event.ctrl_pressed:
					if load_game():
						hud.add_message("Game loaded")
					else:
						hud.add_message("No save found")
	elif root_view and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var drawn = rig.ground_under(event.position)
		var p = null if drawn == null else FloatingOrigin.to_world(drawn)
		if event.pressed:
			_drag_from = roots.nearest_point(p, 2.0 + rig.distance * 0.04) if p != null else -1
		else:
			if _drag_from >= 0 and p != null:
				var added := try_grow_root(_drag_from, p, FloatingOrigin.world_leftover(drawn))
				if added <= 0.0 and tree.energy < root_cost_per_m():
					hud.show_banner("Not enough energy for roots")
			_drag_from = -1
	elif not root_view and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var p = rig.screen_to_ground(event.position)
		if p != null and wardens.pick(p, 3.0 + rig.distance * 0.03) >= 0:
			village.selected = -1
			crowds.deselect()
			var wb: Wardens.Band = wardens.bands[wardens.selected]
			if wb.kind == "levy":
				hud.add_message("The levy of %s (%d). Right-click near your roots to send them." % [wb.town_name, wb.alive()])
			else:
				hud.add_message("Wardens (%d). Right-click near your roots to send them." % wb.alive())
		elif p != null:
			village.selected = village.pick(p, 1.0 + rig.distance * 0.03)
			crowds.deselect()
			if village.selected < 0:
				crowds.pick(p, 1.5 + rig.distance * 0.03)
			if village.selected < 0 and crowds.selected < 0:
				_follow = false
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_drag_from = -1
		if wardens.selected >= 0:
			var drawn = rig.ground_under(event.position)
			if drawn != null:
				var levy: bool = wardens.bands[wardens.selected].kind == "levy"
				var why := wardens.order(FloatingOrigin.to_world(drawn))
				hud.add_message(why if why != "" else ("The roots open and take your levy down." if levy else "Your wardens sink into the roots."))


## Tree powers. Returns true if the power was used.
func use_power(power: String) -> bool:
	if _power_cooldown > 0.0:
		hud.add_message("Your strength is gathering...")
		return false
	match power:
		"fruit":
			if not village.knows_tree and town_life.towns.is_empty():
				hud.add_message("No one knows about you yet to come for your fruit")
				return false
			if tree.height < 2.0:
				hud.add_message("You are too small to bear fruit (2 m)")
				return false
			var fc := fruit_cost()
			if tree.energy < fc.x or tree.water < fc.y:
				hud.add_message("Bearing fruit needs %d energy and %d water" % [fc.x, fc.y])
				return false
			tree.energy -= fc.x
			tree.water -= fc.y
			if village.knows_tree:
				village.bear_fruit()
			var fed := town_life.felt("fruit")
			if village.knows_tree:
				fed.insert(0, WorldLayout.VILLAGE_NAME)
			hud.add_message("Your branches hang heavy with fruit. %s %s well." % [TownLife._names(fed), "eats" if fed.size() == 1 else "eat"])
		"heal":
			var who := petitions.patient()  # Someone is praying for them.
			if who < 0:
				who = village.selected
			if who < 0:
				hud.add_message("Click a person first, then press 2 to heal them")
				return false
			if tree.energy < heal_cost():
				hud.add_message("Healing needs %d energy" % heal_cost())
				return false
			tree.energy -= heal_cost()
			var v := village.villagers[who]
			var cured := village.heal(who)
			hud.add_message("You drew the sickness out of %s" % v.first_name if cured else "You soothed %s" % v.first_name)
		"writhe":
			if tree.energy < writhe_cost():
				hud.add_message("Writhing needs %d energy" % ceili(writhe_cost()))
				return false
			tree.energy -= writhe_cost()
			var n := village.writhe()
			town_life.felt("writhe")
			houses.writhe()
			caravans.writhe()
			realms.writhe()
			if n > 0:
				houses.deed(Roads.THORNWICK, "writhe")
			var z := church.writhe(1.0 + tree.skills.level("strangling_roots"))
			if z > 0:
				hud.add_message("Your roots heave under %d zealots. Their torches shake." % z)
			seasons.writhe()
			threats.writhe(1.0 + tree.skills.level("strangling_roots"))
			hud.add_message("Your roots heave the earth. %d people saw it." % n if n > 0 else "Your roots heave the earth. No one saw.")
		"rain":
			if not tree.skills.has("call_rain"):
				hud.add_message("Learn Call the Rain in the skill tree first (K)")
				return false
			if raining:
				hud.add_message("It is already raining")
				return false
			if tree.energy < rain_call_cost():
				hud.add_message("Calling rain needs %d energy" % rain_call_cost())
				return false
			tree.energy -= rain_call_cost()
			_rain_left = RAIN_DURATION * 1.5
			var wet := town_life.felt("rain")
			if not wet.is_empty():
				hud.add_message("Rain falls on the fields of %s." % TownLife._names(wet))
			hud.add_message("You drink in the sky. Clouds gather and rain falls.")
		"bloom":
			if not tree.skills.has("bloom"):
				hud.add_message("Learn Bloom in the skill tree first (K)")
				return false
			if tree.energy < BLOOM_COST:
				hud.add_message("Blooming needs %d energy" % BLOOM_COST)
				return false
			tree.energy -= BLOOM_COST
			tree_visual.bloom()
			var moved := village.bloom()
			town_life.felt("bloom")
			hud.add_message("You burst into blossom. %d people are filled with awe." % moved if moved > 0 \
				else "You burst into blossom, though no one was near to see it.")
		"whisper":
			if not tree.skills.has("whisper"):
				hud.add_message("Learn Whisper in the skill tree first (K)")
				return false
			if village.selected < 0:
				hud.add_message("Click a person first, then press 5 to whisper to them")
				return false
			if tree.energy < WHISPER_COST:
				hud.add_message("Whispering needs %d energy" % WHISPER_COST)
				return false
			tree.energy -= WHISPER_COST
			village.whisper(village.selected)
			hud.add_message("You whisper through the roots to %s." % village.villagers[village.selected].first_name)
	petitions.power_used(power)
	_power_cooldown = POWER_COOLDOWN * (1.0 - 0.25 * tree.skills.level("patience"))
	return true


func _on_village_discovered(announce: bool = true) -> void:
	if announce:
		hud.show_banner("Your roots touch the edge of a village\n%s" % WorldLayout.VILLAGE_NAME)
		hud.add_message("Spread roots through Thornwick to see its houses and hear its people.")


## Keeps a root inside the reach of some trunk. If it's outside them all, pulls it back toward
## the trunk or offshoot nearest the root it grows from.
func _clamp_to_reach(target: Vector3, start: Vector3) -> Vector3:
	var best: Array = []
	var best_d := INF
	for o in origins():
		if WorldLayout.flat_distance(target, o[0]) <= o[1]:
			return target
		var d := WorldLayout.flat_distance(start, o[0]) - float(o[1])
		if d < best_d:
			best_d = d
			best = o
	var c: Vector3 = best[0]
	var flat := Vector2(target.x - c.x, target.z - c.z).limit_length(best[1])
	return Vector3(c.x + flat.x, target.y, c.z + flat.y)


func _draw_overlay() -> void:
	# Lines are built in drawn coordinates, which stay exact far out.
	_overlay.position = FloatingOrigin.offset()
	_overlay_mesh.clear_surfaces()
	_update_rings()
	# Drag preview.
	var hint := ""
	var mouse := get_viewport().get_mouse_position()
	var view := [mouse, rig.camera.global_transform, FloatingOrigin.offset()]
	if view != _mouse_view:  # Finding the ground under the mouse marches along a ray: only when it moves.
		_mouse_view = view
		_mouse_ground = rig.ground_under(mouse)
	var drawn = _mouse_ground
	var p = null if drawn == null else FloatingOrigin.to_world(drawn)
	if _drag_from >= 0 and p != null:
		var start := roots.points[_drag_from]
		var to := _clamp_to_reach(p, start)
		var flat := roots.flat_to(_drag_from, to, FloatingOrigin.world_leftover(drawn) if to == p else Vector2.ZERO)
		var length := minf(flat.length(), max_stroke())
		var cost := length * root_cost_per_m(to)
		var ok := cost <= tree.energy
		var from := roots.relative_point(_drag_from, FloatingOrigin.x, FloatingOrigin.z)
		var end_xz := Vector2(from.x, from.z) + flat.normalized() * length
		var col := Color(0.5, 1.0, 0.5) if ok else Color(1.0, 0.45, 0.35)
		_overlay_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		_overlay_mesh.surface_set_color(col)
		_overlay_mesh.surface_add_vertex(from + Vector3(0, 0.3, 0))
		_overlay_mesh.surface_set_color(col)
		_overlay_mesh.surface_add_vertex(Vector3(end_xz.x,
			terrain.height_at(end_xz.x + FloatingOrigin.x, end_xz.y + FloatingOrigin.z) + 0.1, end_xz.y))
		_overlay_mesh.surface_end()
		hint = "%.1f m root, %.0f energy" % [length, cost]
		var biome := biome_at(to)
		if biome != Biomes.TEMPERATE:
			hint += "  ·  %s" % Biomes.name_of(biome)
		if not ok:
			hint += " (too costly, will stop short)"
		hud.show_hint(hint, mouse, col)
	elif p != null:
		var cell := soil.index_at(p)
		hint = "water %.1f   nutrients %.1f" % [soil.water(cell), soil.nutrients(cell)]
		hud.show_hint(hint, mouse, Color(1, 1, 1, 0.85))


## The reach circles, one per trunk, as one line mesh redrawn only when a trunk, a reach or the
## floating origin changes (drawing them vertex by vertex each frame cost about half a millisecond).
func _update_rings() -> void:
	var list := origins()
	var sig := [list, FloatingOrigin.offset()]
	if sig == _rings_sig:
		return
	_rings_sig = sig
	var verts := PackedVector3Array()
	for o in list:
		var c: Vector3 = o[0]
		var cx: float = c.x - FloatingOrigin.x
		var cz: float = c.z - FloatingOrigin.z
		var ring := _reach_ring(c, o[1])
		for i in ring.size() - 1:
			for a: int in [i, i + 1]:
				var q: Vector3 = ring[a]
				verts.append(Vector3(cx + q.x, q.y, cz + q.z))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var colors := PackedColorArray()
	colors.resize(verts.size())
	colors.fill(Color(0.9, 0.95, 1.0, 0.6))
	arrays[Mesh.ARRAY_COLOR] = colors
	_rings_mesh.clear_surfaces()
	if not verts.is_empty():
		_rings_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)


## Points of a reach circle on the ground, as offsets from its trunk. The ground's height takes the most time, so each
## circle is kept until its trunk or reach changes.
func _reach_ring(c: Vector3, reach: float) -> Array:
	var key := Vector3(c.x, c.z, reach)
	if _rings.has(key):
		return _rings[key]
	if _rings.size() > 64:
		_rings.clear()
	var segs := 96
	var ring := []
	for a in segs + 1:
		var ang := TAU * a / segs
		var x := c.x + cos(ang) * reach
		var z := c.z + sin(ang) * reach
		ring.append(Vector3(cos(ang) * reach, terrain.height_at(x, z) + 0.05, sin(ang) * reach))  # Offsets: exact far out.
	_rings[key] = ring
	return ring


func _on_stage_changed(stage_index: int) -> void:
	var text := "You are now a %s" % tree.stage_name(stage_index)
	if stage_index == 2:
		text += "\nYou rise above the grass. Your trunk sees farther."
	if stage_index > 0 and TreeState.STAGE_REACH[stage_index] > TreeState.STAGE_REACH[stage_index - 1]:
		text += "\nYour roots can reach %d times farther." % int(TreeState.STAGE_REACH[stage_index] / TreeState.STAGE_REACH[stage_index - 1])
	hud.show_banner(text)
	rig.max_distance = TreeState.STAGE_VIEW[stage_index]
	rig.zoom_to(maxf(rig.distance, tree.height * 3.0 + 6.0))


func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.32, 0.5, 0.75)
	sky_mat.sky_horizon_color = Color(0.72, 0.75, 0.72)
	sky_mat.ground_horizon_color = Color(0.5, 0.5, 0.45)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 6.0
	_env.ssao_enabled = false  # Too costly on integrated graphics for what it adds from above.
	_env.glow_enabled = true
	_env.glow_intensity = 0.4
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.7, 0.75, 0.8)
	_env.fog_density = 0.0009
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 1.1
	var world_env := WorldEnvironment.new()
	world_env.environment = _env
	add_child(world_env)

	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 90.0
	# Two shadow splits, not four: from above, 90 m of shadow needs no more, and every split draws
	# every shadow caster in it again.
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.light_color = Color(1.0, 0.95, 0.85)
	add_child(_sun)


## Rain falls as snow in winter: slow round flakes instead of streaks.
func _set_snowing(on: bool) -> void:
	if on == _snowing:
		return
	_snowing = on
	_rain.mesh = _flake if on else _drop
	_rain.initial_velocity_min = 3.0 if on else 18.0
	_rain.initial_velocity_max = 5.0 if on else 22.0
	_rain.gravity = Vector3(0.6, -0.4, 0.2) if on else Vector3(0, -9.8, 0)
	_rain.spread = 14.0 if on else 3.0


func _setup_rain() -> void:
	var drop := BoxMesh.new()
	drop.size = Vector3(0.015, 0.45, 0.015)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.85, 1.0, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = mat
	_drop = drop
	var snow_mat: StandardMaterial3D = mat.duplicate()
	snow_mat.albedo_color = Color(1, 1, 1, 0.9)
	_flake = BoxMesh.new()
	_flake.size = Vector3(0.07, 0.07, 0.07)
	_flake.material = snow_mat
	_rain.mesh = drop
	_rain.amount = 1800
	_rain.lifetime = 1.0
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(30, 1, 30)
	_rain.direction = Vector3.DOWN
	_rain.spread = 3.0
	_rain.initial_velocity_min = 18.0
	_rain.initial_velocity_max = 22.0
	_rain.gravity = Vector3(0, -9.8, 0)
	_rain.emitting = false
	add_child(_rain)
