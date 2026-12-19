extends Node3D
## World Tree, Phase 1: a seed in the wild grows by steering its roots toward water and
## nutrients, then discovers the village of Thornwick. Builds the whole scene in code.

const WORLD_SIZE := WorldLayout.WORLD_SIZE
const WORLD_SEED := 1337
const DAY_LENGTH := 240.0  ## Seconds for a full day and night.
const RAIN_EVERY := 80.0
const RAIN_DURATION := 16.0
const ROOT_COST_PER_M := 1.2  ## Energy per meter of new root.
const MAX_STROKE := 10.0  ## Longest root you can grow in one drag, in meters.
const WATER_RATE := 0.06  ## Water per meter of root per second.
const NUTRIENT_RATE := 0.03
const FRUIT_COST := Vector2(25.0, 4.0)  ## Energy, water.
const HEAL_COST := 20.0
const WRITHE_COST := 15.0
const POWER_COOLDOWN := 6.0
const SPEEDS := [0, 1, 2, 4, 8, 10]  ## Game speed choices. 0 is paused.
const SOIL_REFILL_EVERY := 0.5  ## Seconds of game time between soil refills (cheaper than every tick).

var soil: Soil
var tree: TreeState
var terrain: Terrain
var roots: RootNetwork
var tree_visual: TreeVisual
var rig: CameraRig
var hud: Hud
var village: Village
var root_view := false
var sim_time := 0.0
var raining := false

var _sun := DirectionalLight3D.new()
var _env := Environment.new()
var _rain := CPUParticles3D.new()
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
var _follow := false


func _ready() -> void:
	soil = Soil.new(WORLD_SIZE, WORLD_SEED)
	_soil_texture = ImageTexture.create_from_image(soil.image)
	tree = TreeState.new()
	tree.stage_changed.connect(_on_stage_changed)

	terrain = Terrain.new()
	add_child(terrain)
	terrain.setup(WORLD_SIZE, WORLD_SEED, _soil_texture)
	var height_at := Callable(terrain, "height_at")

	var decor := Decor.new()
	add_child(decor)
	decor.build(height_at, WORLD_SEED, terrain.water_level)

	tree_visual = TreeVisual.new()
	add_child(tree_visual)
	tree_visual.position.y = terrain.height_at(0, 0) - 0.05

	roots = RootNetwork.new()
	add_child(roots)
	roots.setup(soil, height_at)

	village = Village.new()
	add_child(village)
	village.setup(self, soil, tree, roots, height_at, WORLD_SEED)
	village.discovered_village.connect(_on_village_discovered)
	village.message.connect(func(text: String): hud.add_message(text))
	village.announce.connect(func(text: String): hud.show_banner(text))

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

	_setup_environment()
	_setup_rain()
	hud = Hud.new()
	add_child(hud)
	hud.speed_chosen.connect(set_speed)
	hud.show_speed(speed)
	set_root_view(false)
	hud.show_banner("A seed takes root")


func _physics_process(delta: float) -> void:
	# Speed-up runs the simulation several times per tick instead of using Engine.time_scale,
	# so 10x stays exact and the camera keeps moving at normal speed.
	for i in speed:
		sim_step(delta)


## Low graphics: render at 75% resolution and skip depth-of-field blur. Much faster on laptops.
func set_low_graphics(enabled: bool) -> void:
	low_graphics = enabled
	get_viewport().scaling_3d_scale = 0.75 if enabled else 1.0
	rig.set_depth_of_field(not enabled)
	hud.add_message("Graphics: %s (F3 to switch)" % ("low" if enabled else "high"))


func set_speed(value: int) -> void:
	speed = value
	hud.show_speed(speed)


## One simulation tick. Separate from rendering so tests can run it fast.
func sim_step(delta: float) -> void:
	sim_time += delta
	var cycle := fmod(sim_time, RAIN_EVERY)
	raining = cycle > RAIN_EVERY - RAIN_DURATION
	var taken := soil.absorb(roots.cell_lengths, WATER_RATE, NUTRIENT_RATE, delta,
		tree.water_cap() - tree.water, tree.nutrient_cap() - tree.nutrients)
	tree.water += taken.x
	tree.nutrients += taken.y
	_soil_refill_time += delta
	if _soil_refill_time >= SOIL_REFILL_EVERY:
		soil.regen(_soil_refill_time, raining)
		_soil_refill_time = 0.0
	village.sim_step(delta, sim_time, hour(), raining)
	tree.step(delta, daylight())
	_power_cooldown -= delta


## Time of day, 0 to 24. The game starts at dawn.
func hour() -> float:
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)
	return fmod(phase * 24.0 + 6.0, 24.0)


## 0 at night, 1 at noon. Rain dims it.
func daylight() -> float:
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)  # start at dawn
	var light := clampf(sin(phase * TAU) * 1.3 + 0.45, 0.0, 1.0)
	return light * (0.6 if raining else 1.0)


## Grows a root from an existing root point toward `target`. Clamped by reach and energy.
func try_grow_root(from_index: int, target: Vector3) -> float:
	var to := _clamp_to_reach(target)
	var start := roots.points[from_index]
	var dist := Vector2(to.x - start.x, to.z - start.z).length()
	var length := minf(dist, minf(MAX_STROKE, tree.energy / ROOT_COST_PER_M))
	if length < 0.25:
		return 0.0
	var added := roots.add_stroke(from_index, to, length)
	tree.energy -= added * ROOT_COST_PER_M
	return added


func set_root_view(enabled: bool) -> void:
	root_view = enabled
	terrain.set_root_view(enabled)
	roots.visible = enabled
	_overlay.visible = enabled
	for child in get_children():
		if child is Decor:
			child.visible = not enabled
	if enabled:
		soil.refresh_image()
		_soil_texture.update(soil.image)


func _process(delta: float) -> void:
	tree_visual.show_height(tree.height, delta)
	var phase := fmod(sim_time / DAY_LENGTH + 0.02, 1.0)
	# The sun arcs across the sky by day; at night the same light acts as a dim, high moon.
	var elevation := clampf(sin(phase * TAU), 0.0, 1.0)
	_sun.rotation = Vector3(-0.5 - elevation * 0.75, phase * TAU * 0.5 + 0.6, 0)
	var light := daylight()
	_sun.light_energy = 0.12 + light * 1.1
	_sun.light_color = Color(0.55, 0.65, 1.0).lerp(Color(1.0, 0.95, 0.85), clampf(light * 2.0, 0.0, 1.0))
	_env.background_energy_multiplier = 0.25 + light * 0.75
	_env.ambient_light_energy = 0.35 + light * 0.65
	_rain.emitting = raining and not root_view
	_rain.position = rig.target + Vector3(0, 18, 0)
	hud.refresh(tree, root_view, light, raining, roots.total_length)
	hud.refresh_village(village, hour())
	hud.show_villager(village, village.selected)
	village.refresh_views(delta)
	rig.bounds = WORLD_SIZE * 0.47 if village.discovered else maxf(18.0, tree.sense_radius() + 8.0)
	if _follow and village.selected >= 0:
		var v := village.villagers[village.selected]
		rig.target = rig.target.lerp(v.pos, clampf(delta * 4.0, 0.0, 1.0))
	if root_view:
		_soil_refresh -= delta
		if _soil_refresh <= 0.0:
			_soil_refresh = 0.5
			soil.refresh_image()
			_soil_texture.update(soil.image)
		_draw_overlay()
	else:
		hud.show_hint("", Vector2.ZERO, Color.WHITE)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				set_root_view(not root_view)
				get_viewport().set_input_as_handled()
			KEY_G:
				tree.auto_grow = not tree.auto_grow
			KEY_1:
				use_power("fruit")
			KEY_2:
				use_power("heal")
			KEY_3:
				use_power("writhe")
			KEY_F3:
				set_low_graphics(not low_graphics)
			KEY_SPACE:
				set_speed(1 if speed == 0 else 0)
			KEY_EQUAL, KEY_KP_ADD, KEY_PERIOD:
				set_speed(SPEEDS[mini(SPEEDS.find(speed) + 1, SPEEDS.size() - 1)])
			KEY_MINUS, KEY_KP_SUBTRACT, KEY_COMMA:
				set_speed(SPEEDS[maxi(SPEEDS.find(speed) - 1, 1)])
			KEY_F:
				_follow = not _follow and village.selected >= 0
			KEY_ESCAPE:
				village.selected = -1
				_follow = false
			KEY_S:
				if event.ctrl_pressed:
					hud.add_message("Game saved" if SaveGame.save(self) else "Could not save")
			KEY_L:
				if event.ctrl_pressed:
					if SaveGame.load_into(self):
						hud.add_message("Game loaded")
						if village.discovered:
							_on_village_discovered(false)
					else:
						hud.add_message("No save found")
	elif root_view and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var p = rig.screen_to_ground(event.position)
		if event.pressed:
			_drag_from = roots.nearest_point(p, 2.0 + rig.distance * 0.04) if p != null else -1
		else:
			if _drag_from >= 0 and p != null:
				var added := try_grow_root(_drag_from, p)
				if added <= 0.0 and tree.energy < ROOT_COST_PER_M:
					hud.show_banner("Not enough energy for roots")
			_drag_from = -1
	elif not root_view and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var p = rig.screen_to_ground(event.position)
		if p != null:
			village.selected = village.pick(p, 1.0 + rig.distance * 0.03)
			if village.selected < 0:
				_follow = false
	elif root_view and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		_drag_from = -1


## Tree powers. Returns true if the power was used.
func use_power(power: String) -> bool:
	if _power_cooldown > 0.0:
		hud.add_message("Your strength is gathering...")
		return false
	match power:
		"fruit":
			if not village.discovered:
				hud.add_message("No one is near enough to eat your fruit yet")
				return false
			if tree.height < 2.0:
				hud.add_message("You are too small to bear fruit (2 m)")
				return false
			if tree.energy < FRUIT_COST.x or tree.water < FRUIT_COST.y:
				hud.add_message("Bearing fruit needs %d energy and %d water" % [FRUIT_COST.x, FRUIT_COST.y])
				return false
			tree.energy -= FRUIT_COST.x
			tree.water -= FRUIT_COST.y
			village.bear_fruit()
			hud.add_message("Your branches hang heavy with fruit. Thornwick eats well.")
		"heal":
			if village.selected < 0:
				hud.add_message("Click a person first, then press 2 to heal them")
				return false
			if tree.energy < HEAL_COST:
				hud.add_message("Healing needs %d energy" % HEAL_COST)
				return false
			tree.energy -= HEAL_COST
			var v := village.villagers[village.selected]
			var cured := village.heal(village.selected)
			hud.add_message("You drew the sickness out of %s" % v.first_name if cured else "You soothed %s" % v.first_name)
		"writhe":
			if tree.energy < WRITHE_COST:
				hud.add_message("Writhing needs %d energy" % WRITHE_COST)
				return false
			tree.energy -= WRITHE_COST
			var n := village.writhe()
			hud.add_message("Your roots heave the earth. %d people saw it." % n if n > 0 else "Your roots heave the earth. No one saw.")
	_power_cooldown = POWER_COOLDOWN
	return true


func _on_village_discovered(announce: bool = true) -> void:
	if announce:
		hud.show_banner("You sense voices beyond the trees\nThe village of %s" % WorldLayout.VILLAGE_NAME)
		hud.add_message("Follow the road east to see Thornwick. Click a villager to listen in.")


func _clamp_to_reach(target: Vector3) -> Vector3:
	var flat := Vector2(target.x, target.z).limit_length(tree.root_reach())
	return Vector3(flat.x, target.y, flat.y)


func _draw_overlay() -> void:
	_overlay_mesh.clear_surfaces()
	_overlay_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	# Reach circle.
	var reach := tree.root_reach()
	var segs := 96
	for i in segs:
		for a: int in [i, i + 1]:
			var ang := TAU * a / segs
			var x := cos(ang) * reach
			var z := sin(ang) * reach
			_overlay_mesh.surface_set_color(Color(0.9, 0.95, 1.0, 0.6))
			_overlay_mesh.surface_add_vertex(Vector3(x, terrain.height_at(x, z) + 0.05, z))
	# Drag preview.
	var hint := ""
	var mouse := get_viewport().get_mouse_position()
	var p = rig.screen_to_ground(mouse)
	if _drag_from >= 0 and p != null:
		var start := roots.points[_drag_from]
		var to := _clamp_to_reach(p)
		var dist := Vector2(to.x - start.x, to.z - start.z).length()
		var length := minf(dist, MAX_STROKE)
		var cost := length * ROOT_COST_PER_M
		var ok := cost <= tree.energy
		var dir := Vector2(to.x - start.x, to.z - start.z).normalized()
		var end_xz := Vector2(start.x, start.z) + dir * length
		var col := Color(0.5, 1.0, 0.5) if ok else Color(1.0, 0.45, 0.35)
		_overlay_mesh.surface_set_color(col)
		_overlay_mesh.surface_add_vertex(start + Vector3(0, 0.3, 0))
		_overlay_mesh.surface_set_color(col)
		_overlay_mesh.surface_add_vertex(Vector3(end_xz.x, terrain.height_at(end_xz.x, end_xz.y) + 0.1, end_xz.y))
		hint = "%.1f m root, %.0f energy" % [length, cost]
		if not ok:
			hint += " (too costly, will stop short)"
		hud.show_hint(hint, mouse, col)
	elif p != null:
		var cell := soil.index_at(p)
		if cell >= 0:
			hint = "water %.1f   nutrients %.1f" % [soil.water[cell], soil.nutrients[cell]]
		hud.show_hint(hint, mouse, Color(1, 1, 1, 0.85))
	_overlay_mesh.surface_end()


func _on_stage_changed(stage_index: int) -> void:
	var text := "You are now a %s" % tree.stage_name(stage_index)
	if stage_index == 2:
		text += "\nYou rise above the grass. Your senses stretch far."
	hud.show_banner(text)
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
	_sun.light_color = Color(1.0, 0.95, 0.85)
	add_child(_sun)


func _setup_rain() -> void:
	var drop := BoxMesh.new()
	drop.size = Vector3(0.015, 0.45, 0.015)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.75, 0.85, 1.0, 0.45)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop.material = mat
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
