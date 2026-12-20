class_name Crowds
extends Node3D
## Ambient life in the generated settlements and on the roads between them: townsfolk walking the
## streets of towns near the camera, and travellers on foot and carts on the country roads.
##
## Nobody here is simulated. Each person is a number: their street or road, where they started
## and how fast they walk all come from a hash, and where they are now comes from the game clock.
## So they cost nothing when nobody is looking and are in the same place whenever you come back.
## Drawn as one MultiMesh per body (a handful of looks) plus one for carts, around an anchor near
## the camera (so the floating origin only moves that node), and only where the tree can see:
## they never show through the fog.

const UPDATE := 0.1  ## Seconds between moves (10 a second; they walk about 13 cm in between).
const TOWN_RANGE := 260.0  ## Streets this close to the camera have people in them (farther they are specks).
const ROAD_RANGE := 1500.0  ## Road travellers are drawn this close to the camera.
const MAX_WALKERS := 260  ## Each costs about 10 microseconds an update in GDScript.
const MAX_CARTS := 60
const LOOKS := 12
const PER_METER := [1.0 / 60.0, 1.0 / 25.0, 1.0 / 7.0, 1.0 / 5.0]  ## People per meter of street by day, by tier.
const PER_KM := [0.6, 1.2, 2.5, 4.0]  ## Travellers per km of road, by the smaller end's tier.
const CART_SHARE := 0.3  ## Share of road travellers with a cart.
const STREET_STREAMS := 3  ## Paces of townsfolk on each street.
const WALK := Vector2(1.0, 1.5)  ## m/s
const CART := Vector2(1.6, 2.4)
const LIFT := 0.42  ## Streets and roads are drawn this far above the ground.

var stats := {"walkers": 0, "carts": 0, "towns": 0, "roads": 0}

var _main
var _perception: Perception
var _heights: WorldHeight
var _clock := 0.0
var _body_mm: Array[MultiMeshInstance3D] = []
var _cart_mm: MultiMeshInstance3D
var _bufs: Array = []  ## One PackedFloat32Array per look, filled each update.
var _cart_buf := PackedFloat32Array()
var _road_scan := Vector3(INF, INF, INF)
var _streets := {}  ## Settlement id -> per street [running lengths, centre (local), radius].
var _ground := {}  ## Vector2i (2 m cells) -> ground height, reused while people walk over it.
var _roads: Array = []  ## Roads near the camera, looked up again when it has moved 300 m.
var _scan_task := -1  ## The road lookup runs on a worker thread (it can take seconds on new ground).
var _scan_out: Array = []
var _running_cache := {}  ## Road key -> running lengths along its path (long roads have thousands of points).
var _cache_mutex := Mutex.new()
## Tests and screenshots set this so a refresh waits for the road lookup instead of drawing the
## roads it had before.
var wait_for_scan := false

## Who was put where on the last update, so a click can find them: world position, seed, and an
## index into `_ctxs` (the town they walk in, or the road and which way they're going).
var _who_pos := PackedVector3Array()
var _who_seed := PackedInt64Array()
var _who_ctx := PackedInt32Array()
var _ctxs: Array = []

## The person the player clicked on (their seed), or -1. Followed from update to update while
## they stay in view; dropped once they walk out of it.
var selected := -1
var selected_pos := Vector3.ZERO
var selected_ctx := {}
var _ring := MeshInstance3D.new()


func setup(main, heights: WorldHeight) -> void:
	_main = main
	_perception = main.perception
	_heights = heights
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	for i in LOOKS:
		var v := Villager.new()
		var jobs := [Villager.Job.FARMER, Villager.Job.MERCHANT, Villager.Job.SMITH, Villager.Job.WOODCUTTER,
			Villager.Job.HERBALIST, Villager.Job.GUARD, Villager.Job.ELDER, Villager.Job.CHILD]
		v.job = jobs[i % jobs.size()]
		v.first_name = Names.FEMALE[i % Names.FEMALE.size()] if i % 2 == 1 else Names.MALE[i % Names.MALE.size()]
		_body_mm.append(_new_mm(VillagerView.build_body(v, rng), VillagerView.shared_material()))
		_bufs.append(PackedFloat32Array())
	var wagon: Node3D = VillageBuilder.wagon()
	var wagon_mesh: Mesh = null
	var wagon_mat: Material = null
	for c in wagon.get_children():
		if c is MeshInstance3D:
			wagon_mesh = c.mesh
			wagon_mat = c.material_override
			break
	if wagon_mesh == null and wagon is MeshInstance3D:
		wagon_mesh = (wagon as MeshInstance3D).mesh
		wagon_mat = (wagon as MeshInstance3D).material_override
	wagon.free()
	_cart_mm = _new_mm(wagon_mesh, wagon_mat)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.42
	ring.outer_radius = 0.52
	ring.rings = 24
	ring.ring_segments = 4
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(1.0, 0.9, 0.4)
	ring.material = ring_mat
	_ring.mesh = ring
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)


func _new_mm(mesh: Mesh, mat: Material) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi


func _process(delta: float) -> void:
	_clock += delta
	if _clock < UPDATE or _main == null:
		return
	_clock = 0.0
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	refresh(FloatingOrigin.to_world(cam.global_position), _main.sim_time)


## Puts everyone where they are at game time `t`, around the camera at world position `focus`.
func refresh(focus: Vector3, t: float) -> void:
	var anchor := Vector3(snappedf(focus.x, 256.0), 0.0, snappedf(focus.z, 256.0))
	position = anchor
	for b in _bufs.size():
		_bufs[b] = PackedFloat32Array()
	_cart_buf = PackedFloat32Array()
	_who_pos.clear()
	_who_seed.clear()
	_who_ctx.clear()
	_ctxs.clear()
	var capital_name: String = _heights.settlements.capital.get("name", "the capital") if _heights.settlements != null else "the capital"
	var walkers := 0
	var carts := 0
	var f2 := Vector2(focus.x, focus.z)
	# Night empties the streets.
	var busy := _busy(_main.hour() if _main.has_method("hour") else 12.0)
	var us0 := Time.get_ticks_usec()
	# Townsfolk fill the streets around where the camera looks, as far as it can make them out: a
	# close camera gets a few busy streets rather than people spread thin over the whole town.
	var town_range := TOWN_RANGE
	var look := f2
	if _main.rig != null:
		look = Vector2(_main.rig.target_x, _main.rig.target_z)
		town_range = clampf(_main.rig.distance * 1.3, 70.0, TOWN_RANGE)
	# From high up they're specks, so fewer of them do (each costs about 10 microseconds).
	var town_cap := MAX_WALKERS
	if _main.rig != null:
		town_cap = int(MAX_WALKERS * lerpf(1.0, 0.65, clampf((_main.rig.distance - 200.0) / 250.0, 0.0, 1.0)))
	# Townsfolk: so many per meter of street, on the streets near the camera, nearest first.
	var towns := 0
	for t_obj in _main.towns.loaded_towns():
		var info: Dictionary = t_obj.info
		var plan: TownPlan = t_obj.plan
		if look.distance_to(info["pos"]) > town_range + float(info["radius"]):
			continue
		towns += 1
		var ctx_i := _ctxs.size()
		_ctxs.append({"town": info["name"], "capital": capital_name, "in_capital": info.get("capital", false),
			"tier": info["tier"]})
		var tier: int = info["tier"]
		var streets := plan.streets
		var c: Vector2 = info["pos"]
		var cache: Array = _street_cache(info, plan)
		var order := []
		for si in streets.size():
			var sc: Array = cache[si]
			var gap := look.distance_to(c + sc[1]) - float(sc[2])
			if gap < town_range:
				order.append([gap, si])
		order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for o in order:
			if walkers >= town_cap:
				break
			var si: int = o[1]
			var st: Array = streets[si]
			var line: PackedVector2Array = st[0]
			var cum: PackedFloat32Array = cache[si][0]
			var length := cum[cum.size() - 1]
			# The stretches of this street near the camera (a ring street can pass by twice):
			# only people on them are worked out.
			var runs := []
			var fl := look - c
			var in_run := false
			var run_lo := 0.0
			var last := 0.0
			for i in line.size():
				if line[i].distance_to(fl) < town_range + 30.0:
					if in_run and cum[i] - last > 60.0:
						runs.append(Vector2(maxf(run_lo - 30.0, 0.0), minf(last + 30.0, length)))
						in_run = false
					if not in_run:
						in_run = true
						run_lo = cum[i]
					last = cum[i]
			if in_run:
				runs.append(Vector2(maxf(run_lo - 30.0, 0.0), minf(last + 30.0, length)))
			if runs.is_empty():
				continue
			var n_all := int(length * PER_METER[tier] * busy + 0.5)
			var street_seed: int = cache[si][3]
			var loop := length * 2.0
			# Townsfolk walk the street up and back (a loop twice its length) in a few steady
			# streams, each at its own pace and spaced about `gap` apart, so only the people on
			# the stretch near the camera need working out.
			for stream in STREET_STREAMS:
				@warning_ignore("integer_division")
				var n := (n_all + STREET_STREAMS - 1 - stream) / STREET_STREAMS
				if n <= 0 or walkers >= town_cap:
					continue
				var gap := loop / n
				var sh := _mix(street_seed + stream * 7919)
				var speed := lerpf(WALK.x, WALK.y, float(sh & 255) / 255.0)
				var base := fmod(speed * t + float((sh >> 8) & 4095) / 4095.0 * loop, loop)
				# Going along the street they're at u = s; coming back, at u = loop - s.
				var spans := []
				for run: Vector2 in runs:
					spans.append(run)
					spans.append(Vector2(loop - run.y, loop - run.x))
				for span: Vector2 in spans:
					var k0 := floori((span.x - base) / gap) - 1
					var k1 := floori((span.y - base) / gap) + 1
					if k1 - k0 + 1 >= n:  # The whole loop: everyone once.
						k0 = 0
						k1 = n - 1
					for kk in range(k0, k1 + 1):
						if walkers >= town_cap:
							break
						var k := posmod(kk, n)
						var h := _mix(sh + k * 0x9E3779B1)
						var u := fposmod(base + k * gap + (float(h & 1023) / 1023.0 - 0.5) * gap * 0.6, loop)
						if u < span.x or u > span.y:
							continue
						var back := u > length
						var s := loop - u if back else u
						var side := (float((h >> 16) & 255) / 255.0 - 0.5) * float(st[1]) * 0.7
						var at := _at(line, cum, s)
						var dir: Vector2 = at[1] * (-1.0 if back else 1.0)
						var p: Vector2 = at[0] + c + Vector2(-dir.y, dir.x) * side
						if look.distance_to(p) > town_range:
							continue
						if _place(_bufs[h % LOOKS], p, dir, anchor, 0.0, h, ctx_i):
							walkers += 1
	var us1 := Time.get_ticks_usec()
	# Travellers on the roads.
	if _scan_task >= 0 and (wait_for_scan or WorkerThreadPool.is_task_completed(_scan_task)):
		WorkerThreadPool.wait_for_task_completion(_scan_task)
		_scan_task = -1
		_roads = _scan_out
	if focus.distance_to(_road_scan) > 300.0 and _scan_task < 0:
		_road_scan = focus
		_scan_task = WorkerThreadPool.add_task(_scan_roads.bind(f2))
		if wait_for_scan:
			WorkerThreadPool.wait_for_task_completion(_scan_task)
			_scan_task = -1
			_roads = _scan_out
	for rd: Array in _roads:
		var r: Array = rd[0]
		var path: PackedVector2Array = r[2]
		var cum: PackedFloat32Array = rd[1]
		var near: Vector2 = rd[2]  # The stretch of this road (meters along it) near the camera.
		var road_seed: int = rd[3]
		var tier := mini(r[0]["tier"], r[1]["tier"])
		var length := cum[cum.size() - 1]
		var hw := Roads.width_of(r[0], r[1]) * 0.25
		# Four steady streams: walkers and carts, each way. Within a stream everyone keeps the same
		# pace, spaced `gap` apart (give or take a little), so only those near the camera are worked out.
		for stream in 4:
			var cart := stream >= 2
			var forward := stream % 2 == 0
			var a: Dictionary = r[0] if forward else r[1]
			var b: Dictionary = r[1] if forward else r[0]
			var ctx_i := _ctxs.size()
			_ctxs.append({"from": a["name"], "to": b["name"], "town": a["name"], "capital": capital_name,
				"cart": cart, "tier": tier})
			var per_km: float = PER_KM[tier] * busy * 0.5 * (CART_SHARE if cart else 1.0 - CART_SHARE)
			if per_km <= 0.0:
				continue
			var gap := 1000.0 / per_km
			var lim := CART if cart else WALK
			var speed := lerpf(lim.x, lim.y, float(_mix(road_seed + stream) & 255) / 255.0)
			var base := fmod(speed * t + float(_mix(road_seed + 7 * stream) & 4095) / 4095.0 * gap, gap)
			var lo := near.x if forward else length - near.y
			var hi := near.y if forward else length - near.x
			var k0 := floori((lo - base) / gap) - 1
			var k1 := floori((hi - base) / gap) + 1
			for k in range(maxi(k0, 0), k1 + 1):
				var h := _mix(road_seed + stream * 7919 + k * 0x9E3779B1)
				var along := base + k * gap + (float(h & 1023) / 1023.0 - 0.5) * gap * 0.6
				if along < 0.0 or along > length:
					continue
				var s := along if forward else length - along
				var at := _at(path, cum, s)
				var p: Vector2 = at[0]
				if f2.distance_to(p) > ROAD_RANGE:
					continue
				var dir: Vector2 = at[1] * (1.0 if forward else -1.0)
				p += Vector2(-dir.y, dir.x) * hw  # Each way keeps to its own side.
				if cart:
					if carts < MAX_CARTS and _place(_cart_buf, p, dir, anchor, 0.0):
						carts += 1
						# The carter walks alongside, a step ahead.
						if walkers < MAX_WALKERS and _place(_bufs[h % LOOKS], p + dir * 2.0 + Vector2(-dir.y, dir.x) * 1.1, dir, anchor, 0.0, h, ctx_i):
							walkers += 1
				elif walkers < MAX_WALKERS and _place(_bufs[h % LOOKS], p, dir, anchor, 0.0, h, ctx_i):
					walkers += 1
	var us2 := Time.get_ticks_usec()
	_track_selected(anchor)
	for b in _bufs.size():
		_fill(_body_mm[b].multimesh, _bufs[b])
	_fill(_cart_mm.multimesh, _cart_buf)
	stats["walkers"] = walkers
	stats["carts"] = carts
	stats["towns"] = towns
	stats["roads"] = _roads.size()
	stats["us"] = [us1 - us0, us2 - us1, Time.get_ticks_usec() - us2]  ## Microseconds: towns, roads, drawing.


## Looks up the roads around the camera, each as [road, distance along it at every point, the
## stretch (from, to) in meters along it that comes within ROAD_RANGE].
## Runs on a worker thread; the result goes to `_scan_out` and is picked up on a later refresh.
func _scan_roads(f2: Vector2) -> void:
	var out := []
	var reach := ROAD_RANGE + 300.0
	for r in _heights.roads.in_rect(Rect2(f2 - Vector2(reach, reach), Vector2(reach, reach) * 2.0)):
		var path: PackedVector2Array = r[2]
		var key := "%s:%s" % [r[0]["id"], r[1]["id"]]
		_cache_mutex.lock()
		var cum: Variant = _running_cache.get(key)
		_cache_mutex.unlock()
		if cum == null:
			cum = _running(path)
			_cache_mutex.lock()
			if _running_cache.size() > 256:
				_running_cache.clear()
			_running_cache[key] = cum
			_cache_mutex.unlock()
		var lo := INF
		var hi := -INF
		var i := 0
		var n := path.size()
		while i < n:
			var d := path[i].distance_to(f2)
			if d < reach:
				lo = minf(lo, cum[i])
				hi = maxf(hi, cum[i])
				i += 1
			else:
				# The path can't get back within reach before it has gone (d - reach) farther along.
				i = maxi(i + 1, cum.bsearch(cum[i] + d - reach))
		if lo <= hi:
			out.append([r, cum, Vector2(lo - Roads.SPACING, hi + Roads.SPACING), hash([r[0]["id"], r[1]["id"]])])
	_scan_out = out


func _exit_tree() -> void:
	if _scan_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_scan_task)
		_scan_task = -1


func _street_cache(info: Dictionary, plan: TownPlan) -> Array:
	var cache: Array = _streets.get(info["id"], [])
	if cache.is_empty():
		if _streets.size() > 64:
			_streets.clear()
		for st in plan.streets:
			var line: PackedVector2Array = st[0]
			var lo := line[0]
			var hi := line[0]
			for q in line:
				lo = lo.min(q)
				hi = hi.max(q)
			cache.append([_running(line), (lo + hi) * 0.5, (hi - lo).length() * 0.5, hash([info["id"], cache.size()])])
		_streets[info["id"]] = cache
	return cache


static func _running(line: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	cum.resize(line.size())
	for i in range(1, line.size()):
		cum[i] = cum[i - 1] + line[i - 1].distance_to(line[i])
	return cum


## Point and direction `s` meters along `path`, with its running lengths `cum` (binary search).
static func _at(path: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Array:
	var i := clampi(cum.bsearch(s) - 1, 0, path.size() - 2)
	var seg := cum[i + 1] - cum[i]
	var d := (path[i + 1] - path[i]) / maxf(seg, 0.001)
	return [path[i] + d * (s - cum[i]), d]


## A cheap integer hash (non-negative), for picking each person's look, pace and spot.
static func _mix(x: int) -> int:
	x = (x ^ (x >> 16)) * 0x45d9f3b
	x = (x ^ (x >> 16)) * 0x45d9f3b
	return (x ^ (x >> 16)) & 0x7fffffff


## 1 in the day, fewer at dusk and dawn, a few at night.
static func _busy(hour: float) -> float:
	if hour >= 7.0 and hour <= 19.0:
		return 1.0
	if hour > 19.0 and hour < 22.0:
		return lerpf(1.0, 0.04, (hour - 19.0) / 3.0)
	if hour > 5.0 and hour < 7.0:
		return lerpf(0.04, 1.0, (hour - 5.0) / 2.0)
	return 0.04


## The nearest person within `radius` of world position `at`, selected and returned as
## {seed, pos, ctx}; or an empty dictionary (and nobody selected) if there's no one there.
func pick(at: Vector3, radius: float) -> Dictionary:
	var best := -1
	var best_d := radius * radius
	var a2 := Vector2(at.x, at.z)
	for i in _who_pos.size():
		var q := _who_pos[i]
		var d := a2.distance_squared_to(Vector2(q.x, q.z))
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		deselect()
		return {}
	selected = _who_seed[best]
	selected_pos = _who_pos[best]
	selected_ctx = _ctxs[_who_ctx[best]]
	_ring.visible = true
	_ring.position = selected_pos - position + Vector3(0.0, LIFT * 0.5 + 0.03, 0.0)
	return {"seed": selected, "pos": selected_pos, "ctx": selected_ctx}


func deselect() -> void:
	selected = -1
	selected_ctx = {}
	_ring.visible = false


## Who the selected person is and what they're doing, for the panel: {name, job, doing, lines}.
## `t` is game time and `hour` the hour of day (what they say depends on both).
func describe(t: float, hour: float) -> Dictionary:
	if selected < 0:
		return {}
	var ctx := selected_ctx.duplicate()
	if _main != null and _main.church != null and _main.church.active:
		ctx["crusade"] = true
	var town: Dictionary = _main.town_life.by_name(ctx["town"]) if _main != null and _main.town_life != null else {}
	if not town.is_empty():
		ctx["mood"] = TownLife.talk_mood(town)
	var on_road := ctx.has("to")
	var person := StrangerTalk.who(selected, on_road, ctx.get("cart", false))
	var doing := ""
	if on_road:
		doing = ("driving a cart from %s to %s" if ctx.get("cart", false) else "walking from %s to %s") % [ctx["from"], ctx["to"]]
	elif person["job"] == "child":
		doing = "running about the streets of %s" % ctx["town"]
	else:
		doing = "out in the streets of %s" % ctx["town"]
	person["doing"] = doing
	person["lines"] = StrangerTalk.overheard(selected, person, ctx, t, hour)
	if not town.is_empty():
		person["town_mood"] = "%s is %s." % [ctx["town"], TownLife.mood_words(town)]
	return person


## Moves the selection ring onto the selected person, or lets them go if they weren't placed.
func _track_selected(anchor: Vector3) -> void:
	if selected < 0:
		return
	for i in _who_seed.size():
		if _who_seed[i] == selected:
			selected_pos = _who_pos[i]
			_ring.position = selected_pos - anchor + Vector3(0.0, LIFT * 0.5 + 0.03, 0.0)
			_ring.visible = true
			return
	deselect()  # Walked out of sight (or out of range).


## Adds one instance at world (x, z) facing `dir`, if the tree can see that spot. Returns true if
## added. `seed` and `ctx` (if given) record who it is, so a click can find them.
func _place(buf: PackedFloat32Array, p: Vector2, dir: Vector2, anchor: Vector3, lift: float, seed := -1, ctx := -1) -> bool:
	var world := Vector3(p.x, 0.0, p.y)
	if _perception != null and not _perception.sees(world):
		return false
	var cell := Vector2i(floori(p.x * 0.5), floori(p.y * 0.5))
	var ground: Variant = _ground.get(cell)
	if ground == null:
		if _ground.size() > 40000:
			_ground.clear()
		ground = maxf(_heights.height_at(cell.x * 2.0 + 1.0, cell.y * 2.0 + 1.0), _heights.water_level)
		_ground[cell] = ground
	# Turned to face `dir` (a unit vector): the rows of Basis(UP, atan2(dir.x, dir.y)), no trig.
	var n := buf.size()
	buf.resize(n + 12)
	buf[n] = dir.y
	buf[n + 2] = dir.x
	buf[n + 3] = p.x - anchor.x
	buf[n + 5] = 1.0
	buf[n + 7] = float(ground) + LIFT * 0.5 + lift
	buf[n + 8] = -dir.x
	buf[n + 10] = dir.y
	buf[n + 11] = p.y - anchor.z
	if seed >= 0:
		_who_pos.append(Vector3(p.x, float(ground) + LIFT * 0.5 + lift, p.y))
		_who_seed.append(seed)
		_who_ctx.append(ctx)
	return true


static func _fill(mm: MultiMesh, buf: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var n := buf.size() / 12
	if mm.instance_count != n:
		mm.instance_count = n
	if n > 0:
		mm.buffer = buf
