class_name GlobeView
extends CanvasLayer
## The whole planet as a globe. Scroll out past the farthest zoom (or press M) and the view pulls
## back from the trunk to the planet; scroll back in (or M, Esc) to return.
##
## The globe is built from the same seeded world as the ground (WorldHeight's continents, heights
## and climate), as a flat-shaded cube-sphere with heights exaggerated so ranges show. It lives in
## its own small 3D world (a SubViewport, 1 unit = 1 km) so it needs nothing from the floating
## origin, fog or streaming. While the globe fills the screen the ground isn't drawn at all.
##
## On it: your roots (lines), the tree, the capital and the towns you know (coloured by whether
## they're sworn to you or taken), and the bands out in the world: crusades and raids on the march,
## your wardens and levies, traders' wagons. Land the tree knows (around its roots) is bright; the rest is dim.
## The sun follows the game's clock.

const R := WorldHeight.RADIUS / 1000.0  ## Planet radius in globe units (km).
const GRID := 128  ## Quads along each cube face's edge.
const EXAG := 18.0  ## Height exaggeration.
const OPEN_TIME := 1.3  ## Seconds to pull back to the globe (or dive back in).
const START_ALT := 90.0  ## km above the ground where the globe fades in.
const MIN_DIST := R * 1.025
const MAX_DIST := R * 5.0
const HOME_DIST := R * 3.1
const KNOWN_MIN := 250.0  ## km round the tree that's always lit.
const MAX_REALMS := 8  ## Matches the shader.
const REALM_LABELS := R * 1.25  ## Kingdom names too: any farther and they crowd the tree.
const TOWN_LABELS := R * 1.8  ## Names of plain towns and villages show when the camera is closer than this.
const ROOTED_NEAR := 60.0  ## A place's middle counts as reached with a root this close (m).
const MAX_LIGHTS := 64


signal opened
signal closed

var is_open := false  ## Open, or opening.
var ready_mesh := false

var _main
var _vp := SubViewport.new()
var _rect := TextureRect.new()
var _hint := Label.new()
var _cam := Camera3D.new()
var _sun := DirectionalLight3D.new()
var _planet := MeshInstance3D.new()
var _air := MeshInstance3D.new()
var _roots := MeshInstance3D.new()
var _roots_mesh := ImmediateMesh.new()
var _marks := Node3D.new()
var _planet_mat := ShaderMaterial.new()
var _dot_mesh := SphereMesh.new()
var _dot_mats := {}
var _t := 0.0  ## 0 closed .. 1 fully open.
var _dir := Vector3.UP  ## From the planet's centre to the camera.
var _dist := HOME_DIST
var _goal_dist := HOME_DIST
var _user_dist := HOME_DIST
var _home := Vector3.UP  ## Where the camera was looking when the globe opened.
var _task := -1
var _arrays: Array = []
var _roots_version := -1
var _mark_clock := 0.0
var _dots: Array = []  ## [MeshInstance3D, globe position]
var _labels: Array = []
var _age := 0.0
var _press := Vector2.ZERO
var _dragged := 0.0


func setup(main) -> void:
	_main = main
	layer = 0  # Under the HUD.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_vp.own_world_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.size = Vector2i(get_viewport().get_visible_rect().size)
	add_child(_vp)
	get_viewport().size_changed.connect(func(): _vp.size = Vector2i(get_viewport().get_visible_rect().size))
	_rect.texture = _vp.get_texture()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.visible = false
	add_child(_rect)
	_hint.text = "Planet view   Drag to turn it   Scroll to zoom   Click a place to go there   Scroll in or M to go back"
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	_hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.position.y -= 40
	_hint.visible = false
	add_child(_hint)
	_build_world()


## Starts building the planet mesh on a worker (once). Waits a few seconds after the game starts
## so it doesn't compete with the first terrain and towns streaming in.
func _start_build() -> void:
	if _task < 0 and not ready_mesh and _arrays.is_empty() and _planet.mesh == null:
		_task = WorkerThreadPool.add_task(_build.bind(_main.terrain.heights))


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = _stars_shader()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.42, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	_sun.light_energy = 1.5
	_sun.light_color = Color(1.0, 0.96, 0.88)
	_vp.add_child(_sun)
	_cam.fov = 38.0
	_cam.near = 1.0
	_cam.far = MAX_DIST * 2.0
	_vp.add_child(_cam)
	_cam.current = true
	_planet_mat.shader = _planet_shader()
	_planet.material_override = _planet_mat
	_vp.add_child(_planet)
	var air := SphereMesh.new()
	air.radius = R * 1.035
	air.height = R * 2.07
	air.radial_segments = 96
	air.rings = 48
	_air.mesh = air
	var air_mat := ShaderMaterial.new()
	air_mat.shader = _air_shader()
	_air.material_override = air_mat
	_air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vp.add_child(_air)
	_roots.mesh = _roots_mesh
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(0.6, 1.0, 0.45)
	_roots.material_override = rm
	_vp.add_child(_roots)
	_vp.add_child(_marks)
	_dot_mesh.radius = 1.0
	_dot_mesh.height = 2.0
	_dot_mesh.radial_segments = 12
	_dot_mesh.rings = 6


# --- Opening and closing ---------------------------------------------------------------------------

## Pulls back from where the camera is looking to the globe.
func open() -> void:
	if is_open:
		return
	is_open = true
	if not ready_mesh:
		finish_build()  # Opened in the first seconds: build it now.
	_home = WorldHeight._direction(_main.rig.target_x, _main.rig.target_z)
	_dir = _home
	_dist = R + START_ALT
	_goal_dist = _user_dist
	_rect.visible = true
	_hint.visible = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_main.rig.frozen = true
	if _main.hud != null:
		_main.hud.set_globe(true)
	_roots_version = -1
	_set_lights()
	_place_camera()
	_refresh_marks()
	opened.emit()


## Dives back down to where the camera was looking.
func close() -> void:
	if not is_open:
		return
	is_open = false
	_user_dist = clampf(_goal_dist, MIN_DIST * 1.2, MAX_DIST)
	get_viewport().disable_3d = false
	_hint.visible = false
	if _main.hud != null:
		_main.hud.set_globe(false)


## Opens or closes at once, with no animation (tests, screenshots).
func open_now(dist: float = HOME_DIST) -> void:
	open()
	_t = 1.0
	_dist = dist
	_goal_dist = dist
	_place_camera()


func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func _process(delta: float) -> void:
	if _main == null:
		return
	_age += delta
	if _age > 6.0:
		_start_build()
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _task < 0 and not ready_mesh and not _arrays.is_empty():
		_upload_face()
	if not is_open and _t <= 0.0:
		return
	var was := _t
	_t = clampf(_t + (delta if is_open else -delta) / OPEN_TIME, 0.0, 1.0)
	var e := _t * _t * (3.0 - 2.0 * _t)
	if is_open:
		if was < 1.0:  # Pulling back: out from the ground, fast, then easing.
			_dist = R + exp(lerpf(log(START_ALT), log(_goal_dist - R), e))
		else:
			_dist = lerpf(_dist, _goal_dist, clampf(delta * 6.0, 0.0, 1.0))
	else:  # Diving in: turn back toward home and drop toward it.
		_dir = _dir.slerp(_home, clampf(delta * 5.0, 0.0, 1.0)).normalized()
		_dist = R + exp(lerpf(log(START_ALT), log(_user_dist - R), e))
	_rect.modulate.a = smoothstep(0.0, 0.35, _t)
	if _t >= 1.0 and is_open:
		get_viewport().disable_3d = true  # The globe covers everything: don't draw the ground.
	if _t <= 0.0 and not is_open:
		_rect.visible = false
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_main.rig.frozen = false
		closed.emit()
		return
	_place_camera()
	_mark_clock += delta
	if _mark_clock >= 0.5:
		_mark_clock = 0.0
		_refresh_marks()
	_scale_marks()


func _place_camera() -> void:
	var north := _north()
	var up := north - _dir * north.dot(_dir)
	if up.length_squared() < 1e-6:  # Straight over a pole.
		up = Vector3.FORWARD - _dir * _dir.dot(Vector3.FORWARD)
	_cam.position = _dir * _dist
	_cam.look_at(Vector3.ZERO, up.normalized())
	_cam.near = maxf((_dist - R) * 0.05, 0.5)
	# A map light from over the viewer's shoulder keeps the facing side readable; the real sun
	# (round with the clock, overhead at the spawn's meridian at noon) darkens the night side.
	var b := _cam.global_transform.basis
	var shine := (-b.z * 0.8 - b.y * 0.45 + b.x * 0.35).normalized()
	_sun.look_at_from_position(Vector3.ZERO, shine, b.y)
	var hour: float = _main.hour() if _main.has_method("hour") else 12.0
	var sun := _noon_dir().rotated(north, (hour - 12.0) / 24.0 * TAU)
	_planet_mat.set_shader_parameter("sun_dir", sun)
	var known := maxf(KNOWN_MIN, _root_extent() * 1.5)
	_planet_mat.set_shader_parameter("home_dir", Vector3.UP)
	_planet_mat.set_shader_parameter("known_cos", cos(known / R))


func _input(event: InputEvent) -> void:
	if _main == null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M and not _main.skill_panel.visible and not _main.age_card.visible and not _main.seed_panel.visible:
			toggle()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_ESCAPE and is_open:
			close()
			get_viewport().set_input_as_handled()
		return
	if not is_open:
		# Scrolling out past the farthest zoom pulls back to the globe.
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var rig: CameraRig = _main.rig
			var panel: Control = _main.lords_panel  # Under the mouse, it scrolls instead.
			var over: bool = panel.visible and panel.get_global_rect().has_point(event.position)
			if rig.at_max_zoom() and not _main.skill_panel.visible and not over:
				open()
				get_viewport().set_input_as_handled()


## The mouse on the open globe. Unhandled input, so the HUD's buttons (speed, skill tree) get
## their clicks first.
func _unhandled_input(event: InputEvent) -> void:
	if _main == null or not is_open:
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_goal_dist = clampf(_goal_dist * 1.15, MIN_DIST, MAX_DIST)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			if _goal_dist <= MIN_DIST * 1.01 and _t >= 1.0:
				close()
			else:
				_goal_dist = clampf(_goal_dist / 1.15, MIN_DIST, MAX_DIST)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_press = event.position
				_dragged = 0.0
			elif _dragged < 6.0 and _t >= 1.0:  # A click, not a drag: go to the place under it.
				var where := pick(event.position)
				if where != Vector2.INF:
					dive(where)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		if event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
			_dragged += event.relative.length()
			turn(event.relative)
		get_viewport().set_input_as_handled()


## The map position (x, z) of the marker under screen point `at` (the tree, a place the roots
## reached, a band), or INF.
func pick(at: Vector2) -> Vector2:
	var best := 22.0
	var out := Vector2.INF
	var cd := _cam.position.normalized()
	var horizon := R / maxf(_cam.position.length(), R)
	for d in _dots:
		var p: Vector3 = d[1]
		if d[3] == Vector2.INF or _cam.is_position_behind(p) or p.normalized().dot(cd) < horizon:
			continue
		var dd := _cam.unproject_position(p).distance_to(at)
		if dd < best:
			best = dd
			out = d[3]
	return out


## Dives back down to map position `xz` instead of where the camera was looking. For a place, that's
## the root nearest its middle: roots at a big city's edge make it known, but its middle may still
## be out of the tree's senses.
func dive(xz: Vector2) -> void:
	xz = _rooted_spot(xz)
	var rig: CameraRig = _main.rig
	rig.target_x = xz.x
	rig.target_z = xz.y
	_home = WorldHeight._direction(xz.x, xz.y)
	close()


func _rooted_spot(xz: Vector2) -> Vector2:
	var is_place := false
	for t: Dictionary in known():
		is_place = is_place or t["s"]["pos"] == xz
	if not is_place or _main.roots == null:
		return xz
	var roots: RootNetwork = _main.roots
	var i := roots.nearest_point(Vector3(xz.x, 0.0, xz.y), INF)
	if i < 0:
		return xz
	var r := roots.points[i]
	var at := Vector2(r.x, r.z)
	return xz if at.distance_to(xz) < ROOTED_NEAR else at


## Turns the globe under the camera by a mouse drag of `px` pixels.
func turn(px: Vector2) -> void:
	var k := 0.0028 * (_dist - R) / R + 0.00004
	var b := _cam.global_transform.basis
	_dir = _dir.rotated(b.y, -px.x * k).rotated(b.x, -px.y * k).normalized()
	_place_camera()


# --- The planet mesh ------------------------------------------------------------------------------

func _build(heights: WorldHeight) -> void:
	_arrays = build_faces(heights, GRID)


## Waits for the planet mesh (tests, or opening before it's ready) and puts it all in place.
func finish_build() -> void:
	_start_build()
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	while not ready_mesh and not _arrays.is_empty():
		_upload_face()


## Hands one cube face to the GPU (a sixth of the planet: a few ms, so no hitch).
func _upload_face() -> void:
	if _arrays.is_empty():
		return
	if _planet.mesh == null:
		_planet.mesh = ArrayMesh.new()
	(_planet.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays.pop_front())
	ready_mesh = _arrays.is_empty()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## The places the tree's roots have reached (TownLife's records: any town, city or the capital).
## Nothing else is shown: the rest of the world is only land and sea until the roots get there.
func known() -> Array:
	var out := []
	if _main.town_life != null:
		for id in _main.town_life.towns:
			out.append(_main.town_life.towns[id])
	return out


## Night lights: the places the roots have reached.
func _set_lights() -> void:
	var lights := []  # A plain Array: lambdas would get a copy of a packed one.
	var add := func(p: Vector2, people: float) -> void:
		if lights.size() < MAX_LIGHTS:
			var d := WorldHeight._direction(p.x, p.y)
			# Angular size of the glow: exaggerated (a city of 20,000 is ~3 km across, a pinprick).
			lights.append(Vector4(d.x, d.y, d.z, (8.0 + 3.0 * log(maxf(people, 1.0)) / log(10.0)) / R))
	for t: Dictionary in known():
		add.call(t["s"]["pos"], float(t["s"]["people"]) * (2.0 if t["s"].get("capital", false) else 1.0))
	var n := lights.size()
	while lights.size() < MAX_LIGHTS:
		lights.append(Vector4(0, 0, 0, 0))
	_planet_mat.set_shader_parameter("lights", PackedVector4Array(lights))
	_planet_mat.set_shader_parameter("light_count", n)
	# The kingdoms the tree has heard of: capital's direction and strength, and colour.
	var where := []
	var colors := []
	if _main.realms != null:
		for r: Dictionary in _main.realms.met():
			if where.size() < MAX_REALMS:
				var cp: Vector2 = r["capital"]["pos"]
				var d := WorldHeight._direction(cp.x, cp.y)
				where.append(Vector4(d.x, d.y, d.z, r["strength"]))
				colors.append(r["color"])
	var count := where.size()
	while where.size() < MAX_REALMS:
		where.append(Vector4.ZERO)
		colors.append(Color.BLACK)
	_planet_mat.set_shader_parameter("realms", PackedVector4Array(where))
	_planet_mat.set_shader_parameter("realm_colors", PackedColorArray(colors))
	_planet_mat.set_shader_parameter("realm_count", count)


## Flat-shaded cube-sphere of the whole planet, `n` quads along each face edge: one mesh-arrays
## per cube face (they're handed to the GPU one a frame). UV.x is the height above the sea in
## meters; UV2 is the climate (temperature, moisture). The shader picks the land type per pixel,
## so coasts and the edges between land types come out smooth.
static func build_faces(heights: WorldHeight, n: int) -> Array:
	var faces := [[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP],
		[Vector3.UP, Vector3.RIGHT, Vector3.BACK], [Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD],
		[Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]
	var out := []
	var wl: float = heights.water_level
	for f: Array in faces:
		var nrm: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var pos := PackedVector3Array()
		var hs := PackedFloat32Array()
		var cls := PackedVector2Array()
		pos.resize((n + 1) * (n + 1))
		hs.resize((n + 1) * (n + 1))
		cls.resize((n + 1) * (n + 1))
		for j in n + 1:
			for i in n + 1:
				var a := 2.0 * i / n - 1.0
				var b := 2.0 * j / n - 1.0
				var dir := _cube_to_sphere(nrm + u * a + v * b)
				# Plus the ground's ridged hills on average (open_height adds (noise + 0.35) * 55 m),
				# so the globe's coasts match where towns really stand.
				var h := heights.continent_height(dir) + 0.35 * 55.0
				var k := j * (n + 1) + i
				# Climate without its small-scale noise: sampled ~80 km apart it would only speckle.
				cls[k] = heights.climate_of(dir, 0.0, 0.0, maxf(h, wl))
				hs[k] = h - wl
				pos[k] = dir * (R + maxf(h - wl, 0.0) * EXAG / 1000.0)
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var uvs := PackedVector2Array()
		var uv2s := PackedVector2Array()
		for j in n:
			for i in n:
				var k00 := j * (n + 1) + i
				var k10 := k00 + 1
				var k01 := k00 + n + 1
				var k11 := k01 + 1
				for tri: Array in [[k00, k01, k11], [k00, k11, k10]]:
					var order: Array = tri
					var p0 := pos[tri[0]]
					var fn := (pos[tri[1]] - p0).cross(pos[tri[2]] - p0).normalized()
					if fn.dot(p0) > 0.0:  # Godot's front faces wind clockwise seen from outside.
						order = [tri[0], tri[2], tri[1]]
					else:
						fn = -fn  # Normals always point outward.
					for q: int in order:
						verts.append(pos[q])
						normals.append(fn)
						uvs.append(Vector2(hs[q], _rise(hs, q, n)))
						uv2s.append(cls[q])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
		out.append(arrays)
	return out


## How much the height changes over one cell round vertex `k` (m): how far the shader's coast noise
## may push the coast, so it only wiggles where the mesh is too coarse to say exactly.
static func _rise(hs: PackedFloat32Array, k: int, n: int) -> float:
	var w := n + 1
	var i := k % w
	var j := k / w
	var lo := hs[k]
	var hi := hs[k]
	for o: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var ii := i + o.x
		var jj := j + o.y
		if ii >= 0 and ii < w and jj >= 0 and jj < w:
			lo = minf(lo, hs[jj * w + ii])
			hi = maxf(hi, hs[jj * w + ii])
	return (hi - lo) * 0.5


## Spreads a cube point onto the sphere evenly (no bunching at the corners).
static func _cube_to_sphere(p: Vector3) -> Vector3:
	var x2 := p.x * p.x
	var y2 := p.y * p.y
	var z2 := p.z * p.z
	return Vector3(p.x * sqrt(1.0 - y2 * 0.5 - z2 * 0.5 + y2 * z2 / 3.0),
		p.y * sqrt(1.0 - z2 * 0.5 - x2 * 0.5 + z2 * x2 / 3.0),
		p.z * sqrt(1.0 - x2 * 0.5 - y2 * 0.5 + x2 * y2 / 3.0)).normalized()


## The planet's north axis (the spawn sits at spawn_latitude north, straight up).
static func _north() -> Vector3:
	var tilt := deg_to_rad(WorldHeight.spawn_latitude)
	return Vector3(0.0, sin(tilt), -cos(tilt))


## Where the sun is overhead at noon: the equator on the spawn's meridian.
static func _noon_dir() -> Vector3:
	var tilt := deg_to_rad(WorldHeight.spawn_latitude)
	return Vector3(0.0, cos(tilt), sin(tilt))


## A point of the flat local map (x, z, meters; height h) on the globe.
static func to_globe(x: float, z: float, lift_km: float = 0.0) -> Vector3:
	return WorldHeight._direction(x, z) * (R + lift_km)


# --- What's on it ---------------------------------------------------------------------------------

## How far from the trunk the tree perceives, in km.
func _root_extent() -> float:
	return float(_main.perception.extent) / 1000.0 if _main.perception != null else 0.0


func _refresh_marks() -> void:
	var roots: RootNetwork = _main.roots
	if roots.version != _roots_version:
		_roots_version = roots.version
		_roots_mesh.clear_surfaces()
		var pts := roots.points
		if pts.size() > 1:
			_roots_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
			for i in range(1, pts.size()):
				var p: int = roots.parents[i]
				if p < 0:
					continue
				_roots_mesh.surface_add_vertex(to_globe(pts[p].x, pts[p].z, 1.5))
				_roots_mesh.surface_add_vertex(to_globe(pts[i].x, pts[i].z, 1.5))
			_roots_mesh.surface_end()
	for d in _dots:
		d[0].queue_free()
	_dots.clear()
	for l in _labels:
		l.queue_free()
	_labels.clear()
	_dot(to_globe(0, 0, 2.0), Color(0.55, 1.0, 0.4), 1.6, "Your tree", Vector2(6, 4))
	var church: Church = _main.church
	var fallen: bool = church != null and church.fallen
	var close := _dist < TOWN_LABELS
	for t: Dictionary in known():
		var st: Dictionary = t["s"]
		var p: Vector2 = st["pos"]
		var big: bool = st.get("capital", false) or int(st["tier"]) == Settlements.CITY
		var c := Color(0.98, 0.86, 0.55)
		var name: String = st["name"]
		var label := name if big or close else ""
		match t["rule"]:
			"sworn":
				c = TownKit.BANNER_GREEN.lightened(0.2)
				label = "%s, sworn" % name
			"taken":
				c = TownKit.BANNER_RED
				label = "%s, taken" % name
		if st.get("capital", false):
			c = Color(0.2, 0.65, 0.25) if fallen else TownKit.CHURCH_PURPLE
			label = "%s%s" % [name, " (yours)" if fallen else ""]
		_dot(to_globe(p.x, p.y, 2.0), c, 1.3 if big else 0.7, label, p)
	if _dist < REALM_LABELS and _main.realms != null:  # Kingdoms by name; their capitals stay unseen until the roots get there.
		for r: Dictionary in _main.realms.met():
			var cp: Vector2 = r["capital"]["pos"]
			_dot(to_globe(cp.x, cp.y, 1.0), r["color"], 0.01, String(r["name"]).to_upper())
	if church != null:
		for b: Church.Band in church.bands:
			if b.kind == "guard" or b.route.size() < 2:
				continue
			var at: Array = Crowds._at(b.route, b.cum, clampf(b.s, 0.0, b.length()))
			var q: Vector2 = at[0]
			_dot(to_globe(q.x, q.y, 3.0), Color(0.75, 0.3, 0.95), 0.9, "", q if not Church._far(b) else Vector2.INF)
	if _main.caravans != null:
		for tc: Dictionary in _main.caravans.out:
			var spot: Vector2 = _main.caravans.wagon_at(tc, 0)[0]
			_dot(to_globe(spot.x, spot.y, 3.0), Color(0.95, 0.72, 0.35), 0.5, "", spot if _main.caravans.close_by(tc) else Vector2.INF)
	var wardens: Wardens = _main.wardens
	if wardens != null:
		for wb: Wardens.Band in wardens.bands:
			_dot(to_globe(wb.pos.x, wb.pos.z, 3.0), Color(0.6, 1.0, 0.45) if wb.kind == "warden" else TownKit.BANNER_GOLD, 0.7, "",
				Vector2(wb.pos.x, wb.pos.z))
	_scale_marks()


func _dot(at: Vector3, color: Color, size: float, label: String, goto := Vector2.INF) -> void:
	var m := MeshInstance3D.new()
	m.mesh = _dot_mesh
	m.material_override = _dot_mat(color)
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = at
	_marks.add_child(m)
	_dots.append([m, at, size, goto])
	if label != "":
		var l := Label3D.new()
		l.text = label
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.fixed_size = true
		l.pixel_size = 0.0007
		l.font_size = 26
		l.outline_size = 8
		l.modulate = Color(1, 1, 1, 0.95)
		l.no_depth_test = true  # Hills would cut the letters; the far side is hidden by hand instead.
		l.render_priority = 2
		l.position = at.normalized() * (at.length() + 4.0)
		l.offset = Vector2(0, -26 if at == to_globe(0, 0, 2.0) else 26)  # The tree's name below it, clear of the capital.
		_marks.add_child(l)
		_labels.append(l)


## Markers stay the same size on screen however far out the camera is; a label that would
## overlap one before it (the tree's first, then the capital's) is hidden.
func _scale_marks() -> void:
	var c := _cam.position
	for d in _dots:
		var m: MeshInstance3D = d[0]
		m.scale = Vector3.ONE * c.distance_to(d[1]) * 0.0045 * float(d[2])
	var placed := PackedVector2Array()
	var horizon := R / maxf(c.length(), R)  # Cosine of the angle to the horizon seen from the camera.
	var cd := c.normalized()
	for l: Label3D in _labels:
		if _cam.is_position_behind(l.position) or l.position.normalized().dot(cd) < horizon:
			l.visible = false  # Round the back of the planet.
			continue
		var sp := _cam.unproject_position(l.position) - Vector2(0, l.offset.y)  # Where the text sits.
		var clear := true
		for q in placed:
			if absf(q.x - sp.x) < 150.0 and absf(q.y - sp.y) < 26.0:
				clear = false
				break
		l.visible = clear
		if clear:
			placed.append(sp)


func _dot_mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _dot_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = color
		_dot_mats[key] = m
	return _dot_mats[key]


# --- Shaders --------------------------------------------------------------------------------------

static func _planet_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode cull_back;
uniform vec3 home_dir = vec3(0.0, 1.0, 0.0);
uniform float known_cos = 0.999;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec4 lights[64];
uniform int light_count = 0;
uniform vec4 realms[8];
uniform vec4 realm_colors[8] : source_color;
uniform int realm_count = 0;
varying vec3 world_dir;
varying float height;
varying float rise;
varying vec2 climate;
float hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x), f.y), f.z) * 2.0 - 1.0;
}
// Coast detail finer than the mesh (its points are ~80 km apart, which drew coasts as steps):
// noise in metres added to the height, up to about how much the ground rises over a cell there,
// so it moves a coast by about a cell at most and can't sprinkle lakes over flat lowland.
float coast_detail(vec3 d, float r) {
	vec3 p = d * 6371.0 / 60.0;  // In 60 km cells.
	float n = vnoise(p) * 0.55 + vnoise(p * 2.3 + 17.0) * 0.3 + vnoise(p * 5.1 + 41.0) * 0.15;
	return n * r * 1.5;
}
// Biomes.classify, per pixel (temperature C, moisture 0-1, height above the sea m).
vec3 biome(float t, float m, float h) {
	vec3 c;
	if (t < -9.0) c = vec3(0.93, 0.95, 0.98);  // ice
	else if (h > 900.0 && t < 4.0) c = vec3(0.55, 0.53, 0.52);  // mountains
	else if (t < -1.0) c = vec3(0.58, 0.56, 0.45);  // tundra
	else if (t < 6.0) c = m > 0.3 ? vec3(0.18, 0.36, 0.22) : vec3(0.58, 0.56, 0.45);  // boreal, tundra
	else if (t < 19.0) {
		if (m < 0.18) c = vec3(0.86, 0.74, 0.46);  // desert
		else if (m < 0.33) c = vec3(0.66, 0.66, 0.42);  // steppe
		else if (m > 0.86 && h < 60.0) c = vec3(0.30, 0.38, 0.30);  // swamp
		else c = vec3(0.40, 0.55, 0.24);  // temperate
	} else {
		if (m < 0.28) c = vec3(0.86, 0.74, 0.46);
		else if (m < 0.52) c = vec3(0.70, 0.64, 0.33);  // savanna
		else if (m > 0.88 && h < 60.0) c = vec3(0.30, 0.38, 0.30);
		else c = vec3(0.10, 0.42, 0.12);  // jungle
	}
	if (h > 2500.0 && t >= -9.0) c = mix(c, vec3(0.92, 0.93, 0.95), smoothstep(2500.0, 4500.0, h));  // snow
	return c;
}
void vertex() {
	world_dir = normalize(VERTEX);
	height = UV.x;
	rise = UV.y;
	climate = UV2;
}
void fragment() {
	float h = height + coast_detail(world_dir, rise);
	vec3 land = pow(biome(climate.x, climate.y, max(h, 1.0)), vec3(2.2)) * 1.3;  // Colours are sRGB.
	vec3 shallow = pow(vec3(0.20, 0.45, 0.66), vec3(2.2));
	vec3 deep = pow(vec3(0.06, 0.16, 0.38), vec3(2.2));
	vec3 sea = mix(shallow, deep, clamp(-h / 3000.0, 0.0, 1.0));
	float is_land = smoothstep(-0.5, 0.5, h / max(fwidth(h), 0.001));
	vec3 c = mix(sea, land, is_land);
	// Land the tree doesn't know is dimmer and greyer (it senses it only faintly).
	float known = smoothstep(known_cos - 0.0006, known_cos + 0.0002, dot(world_dir, home_dir));
	float grey = dot(c, vec3(0.3, 0.55, 0.15));
	c = mix(mix(c, vec3(grey), 0.3) * 0.78, c, known);
	// Kingdoms: each tinted in its colour, with a line where two meet or its reach ends.
	float d1 = 1e9;
	float d2 = 1e9;
	vec3 rc = vec3(0.0);
	for (int i = 0; i < realm_count; i++) {
		float d = length(normalize(world_dir) - realms[i].xyz) * 6371.0 / realms[i].w;
		if (d < d1) { d2 = d1; d1 = d; rc = realm_colors[i].rgb; } else if (d < d2) { d2 = d; }
	}
	d2 = min(d2, 340.0 - d1);  // Past 170 km it's nobody's land.
	if (d1 < 170.0) {
		float edge = d2 - d1;
		float line = 1.0 - smoothstep(0.0, max(fwidth(d1) * 5.0, 3.0), edge);
		vec3 ground = mix(c, vec3(dot(c, vec3(0.3, 0.55, 0.15))), 0.8);  // Greyed, or green land muddies the colour.
		c = mix(c, mix(ground, rc, 0.45 + 0.42 * line), is_land);
	}
	// Night side: darker and bluer, with a soft dusk line.
	float day = smoothstep(-0.15, 0.15, dot(world_dir, sun_dir));
	c = mix(c * vec3(0.55, 0.6, 0.85), c, day);
	ALBEDO = c;
	// Towns and cities glow after dark: a bright core and a soft halo of farms and lanterns.
	float glow = 0.0;
	for (int i = 0; i < light_count; i++) {
		// The chord, not acos of a dot near 1: in 32-bit floats that came out in steps (a square glow).
		float ang = length(normalize(world_dir) - lights[i].xyz);
		float r = lights[i].w;
		glow += smoothstep(r, 0.0, ang) + 0.35 * smoothstep(r * 3.0, 0.0, ang);
	}
	EMISSION = vec3(1.0, 0.72, 0.35) * min(glow, 1.6) * (1.0 - day) * 1.4;
	// Half facets, half round: ranges still catch the light without speckling the plains.
	NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(world_dir, 0.0)).xyz, 0.55));
	ROUGHNESS = mix(0.5, 0.95, is_land);
	SPECULAR = mix(0.3, 0.05, is_land);
}
"""
	return s


static func _air_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_never;
void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = vec3(0.35, 0.6, 1.0) * pow(rim, 3.0) * 1.4;
}
"""
	return s


static func _stars_shader() -> Shader:
	var s := Shader.new()
	s.code = """
shader_type sky;
float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
void sky() {
	vec3 d = EYEDIR;
	float n = hash(floor(d * 380.0));
	float star = step(0.9965, n) * (0.4 + 0.6 * hash(floor(d * 380.0) + 7.0));
	COLOR = vec3(0.006, 0.008, 0.02) + vec3(star);
}
"""
	return s
