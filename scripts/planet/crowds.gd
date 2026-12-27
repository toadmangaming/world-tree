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
const ITEM_PEOPLE := 24  ## Townsfolk worked out per piece of an update (keeps each piece short).
const NO_K := -0x7fffffff
const FRAME_BUDGET_US := 600.0  ## Least main-thread time per frame for working out the next move.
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
var _n_who_pos := PackedVector3Array()  ## The update being worked out (see _begin).
var _n_who_seed := PackedInt64Array()
var _n_who_ctx := PackedInt32Array()
var _who_si := PackedInt32Array()  ## Street index each was walking (-1 on a road).
var _n_who_si := PackedInt32Array()
var _place_si := -1
var _job := {}
var _last_total_us := 0.0  ## How long the last update's work took, all slices together.

## The person the player clicked on (their seed), or -1. Followed from update to update while
## they stay in view; dropped once they walk out of it.
var selected := -1
var selected_pos := Vector3.ZERO
var selected_ctx := {}
var selected_si := -1  ## The street they walk (-1 for a traveller on a road).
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
	var wagon: Node3D = VillageBuilder.wagon(true)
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
	if _main == null:
		return
	_clock += delta
	if _job.is_empty():
		if _clock < UPDATE:
			return
		var cam := get_viewport().get_camera_3d()
		if cam == null:
			return
		_clock = 0.0
		# Worked out over the next few frames for the game time they'll be shown at.
		var ahead: float = UPDATE * maxf(float(_main.speed), 0.0)
		_begin(FloatingOrigin.to_world(cam.global_position), _main.sim_time + ahead)
	# A slice of the work each frame, sized to finish in about four frames; more if it's late.
	var budget := maxf(FRAME_BUDGET_US, _last_total_us / 4.0) * (1.0 if _clock < UPDATE else 2.0)
	if _work(budget) and _clock >= UPDATE:
		_finish()


## Puts everyone where they are at game time `t`, around the camera at world position `focus`,
## all at once (tests and screenshots; in play the same work is spread over a few frames).
func refresh(focus: Vector3, t: float) -> void:
	_begin(focus, t)
	_work(INF)
	_finish()


## Starts an update: decides which streets (nearest first) and roads to fill. The people are
## worked out by _work, a street at a time, into new buffers that _finish shows.
func _begin(focus: Vector3, t: float) -> void:
	var anchor := Vector3(snappedf(focus.x, 256.0), 0.0, snappedf(focus.z, 256.0))
	var bufs := []
	for b in LOOKS:
		bufs.append(PackedFloat32Array())
	_n_who_pos = PackedVector3Array()
	_n_who_seed = PackedInt64Array()
	_n_who_ctx = PackedInt32Array()
	_n_who_si = PackedInt32Array()
	var f2 := Vector2(focus.x, focus.z)
	var capital_name: String = _heights.settlements.capital.get("name", "the capital") if _heights.settlements != null else "the capital"
	if _main.get("realms") != null:
		capital_name = _main.realms.capital_name(f2)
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
	_job = {"t": t, "anchor": anchor, "f2": f2, "look": look, "town_range": town_range, "town_cap": town_cap,
		"busy": _busy(_main.hour() if _main.has_method("hour") else 12.0), "capital": capital_name,
		"bufs": bufs, "cart_buf": PackedFloat32Array(), "ctxs": [], "walkers": 0, "carts": 0, "towns": 0,
		"items": [], "next": 0, "us": [0, 0], "runs": {}}
	var items: Array = _job["items"]
	var ctxs: Array = _job["ctxs"]
	for t_obj in _main.towns.loaded_towns():
		var info: Dictionary = t_obj.info
		var plan: TownPlan = t_obj.plan
		if look.distance_to(info["pos"]) > town_range + float(info["radius"]):
			continue
		_job["towns"] += 1
		var ctx_i := ctxs.size()
		ctxs.append({"id": info["id"], "town": info["name"], "capital": capital_name, "in_capital": info.get("capital", false),
			"tier": info["tier"]})
		var c: Vector2 = info["pos"]
		var cache: Array = _street_cache(info, plan)
		var order := []
		for si in plan.streets.size():
			var sc: Array = cache[si]
			var gap := look.distance_to(c + sc[1]) - float(sc[2])
			if gap < town_range:
				order.append([gap, si])
		order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		for o in order:
			for stream in STREET_STREAMS:
				items.append([info, plan, cache, ctx_i, o[1], stream, 0, NO_K])
	# Then the travellers, a road at a time (picking up the latest road lookup first).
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
	_job["roads"] = _roads
	for ri in _roads.size():
		items.append([ri])


## Works through the update for up to `budget_us` microseconds. Returns true when it's all done.
func _work(budget_us: float) -> bool:
	if _job.is_empty():
		return true
	var items: Array = _job["items"]
	var us0 := Time.get_ticks_usec()
	while _job["next"] < items.size():
		var it: Array = items[_job["next"]]
		var a := Time.get_ticks_usec()
		if it.size() == 1:
			_road_step(_job["roads"][it[0]])
			_job["next"] += 1
			_job["us"][1] += Time.get_ticks_usec() - a
		else:
			if _street_step(it):
				_job["next"] += 1
			_job["us"][0] += Time.get_ticks_usec() - a
		stats["item_max"] = maxi(stats.get("item_max", 0), Time.get_ticks_usec() - a)  ## Longest piece of work (us).
		if Time.get_ticks_usec() - us0 >= budget_us:
			break
	return _job["next"] >= items.size()


## Shows the finished update.
func _finish() -> void:
	if _job.is_empty():
		return
	var us2 := Time.get_ticks_usec()
	var anchor: Vector3 = _job["anchor"]
	position = anchor
	_bufs = _job["bufs"]
	_cart_buf = _job["cart_buf"]
	_ctxs = _job["ctxs"]
	_who_pos = _n_who_pos
	_who_seed = _n_who_seed
	_who_ctx = _n_who_ctx
	_who_si = _n_who_si
	_track_selected(anchor)
	for b in _bufs.size():
		_fill(_body_mm[b].multimesh, _bufs[b])
	_fill(_cart_mm.multimesh, _cart_buf)
	stats["walkers"] = _job["walkers"]
	stats["carts"] = _job["carts"]
	stats["towns"] = _job["towns"]
	stats["roads"] = _roads.size()
	stats["us"] = [_job["us"][0], _job["us"][1], Time.get_ticks_usec() - us2]  ## Microseconds: towns, roads, drawing.
	_last_total_us = float(_job["us"][0] + _job["us"][1])
	_job = {}


## Townsfolk of one stream on one street: so many per meter, on the stretches of it near the camera.
## Works out at most ITEM_PEOPLE of them, then returns false and picks up there next time (the
## item keeps which span and which one it was at).
func _street_step(item: Array) -> bool:
	var info: Dictionary = item[0]
	var plan: TownPlan = item[1]
	var cache: Array = item[2]
	var ctx_i: int = item[3]
	var si: int = item[4]
	var stream: int = item[5]
	var town_cap: int = _job["town_cap"]
	_place_si = si
	if _job["walkers"] >= town_cap:
		return true
	var walkers: int = _job["walkers"]
	var look: Vector2 = _job["look"]
	var town_range: float = _job["town_range"]
	var anchor: Vector3 = _job["anchor"]
	var bufs: Array = _job["bufs"]
	var t: float = _job["t"]
	var tier: int = info["tier"]
	var c: Vector2 = info["pos"]
	var st: Array = plan.streets[si]
	var line: PackedVector2Array = st[0]
	var cum: PackedFloat32Array = cache[si][0]
	var length := cum[cum.size() - 1]
	# The stretches of this street near the camera (a ring street can pass by twice): only people
	# on them are worked out.
	var key := ctx_i * 100000 + si
	var runs: Array = _job["runs"].get(key, [])
	if not _job["runs"].has(key):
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
		_job["runs"][key] = runs  # The other streams of this street use them too.
	if runs.is_empty():
		return true
	var n_all := int(length * PER_METER[tier] * float(_job["busy"]) + 0.5)
	var street_seed: int = cache[si][3]
	var loop := length * 2.0
	# Townsfolk walk the street up and back (a loop twice its length) in a few steady streams, each
	# at its own pace and spaced about `gap` apart, so only the people on the stretch near the
	# camera need working out.
	@warning_ignore("integer_division")
	var n := (n_all + STREET_STREAMS - 1 - stream) / STREET_STREAMS
	if n <= 0:
		return true
	var gap := loop / n
	var sh := _mix(street_seed + stream * 7919)
	var speed := lerpf(WALK.x, WALK.y, float(sh & 255) / 255.0)
	var base := fmod(speed * t + float((sh >> 8) & 4095) / 4095.0 * loop, loop)
	# Going along the street they're at u = s; coming back, at u = loop - s.
	var spans := []
	for run: Vector2 in runs:
		spans.append(run)
		spans.append(Vector2(loop - run.y, loop - run.x))
	var left := ITEM_PEOPLE
	while item[6] < spans.size():
		var span: Vector2 = spans[item[6]]
		var k0 := floori((span.x - base) / gap) - 1
		var k1 := floori((span.y - base) / gap) + 1
		if k1 - k0 + 1 >= n:  # The whole loop: everyone once.
			k0 = 0
			k1 = n - 1
		var from: int = k0 if item[7] == NO_K else item[7]
		for kk in range(from, k1 + 1):
			if walkers >= town_cap:
				break
			if left <= 0:
				item[7] = kk  # Carry on from here next time.
				_job["walkers"] = walkers
				return false
			left -= 1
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
			if not _seen(p):
				continue
			var y := _on_road(cache[si][4], cache[si][5], line, cum, s, -side if back else side, st[1] * 0.5, RoadSurface.STREET_STEP, c, p)
			if _place(bufs[h % LOOKS], p, dir, anchor, y, h, ctx_i):
				walkers += 1
		item[6] += 1
		item[7] = NO_K
	_job["walkers"] = walkers
	return true


## Travellers on one road near the camera: rd is [road, running lengths, near stretch, seed].
func _road_step(rd: Array) -> void:
	_place_si = -1
	var f2: Vector2 = _job["f2"]
	var t: float = _job["t"]
	var anchor: Vector3 = _job["anchor"]
	var bufs: Array = _job["bufs"]
	var cart_buf: PackedFloat32Array = _job["cart_buf"]
	var ctxs: Array = _job["ctxs"]
	var busy: float = _job["busy"]
	var walkers: int = _job["walkers"]
	var carts: int = _job["carts"]
	var r: Array = rd[0]
	var path: PackedVector2Array = r[2]
	var cum: PackedFloat32Array = rd[1]
	var near: Vector2 = rd[2]  # The stretch of this road (meters along it) near the camera.
	var road_seed: int = rd[3]
	var tier := mini(r[0]["tier"], r[1]["tier"])
	var length := cum[cum.size() - 1]
	var hw := Roads.width_of(r[0], r[1]) * 0.25
	var kept: Dictionary = rd[4]
	var decks: Array = _main.road_view.bridges_near(f2, ROAD_RANGE) if _main.get("road_view") != null else []
	# Four steady streams: walkers and carts, each way. Within a stream everyone keeps the same
	# pace, spaced `gap` apart (give or take a little), so only those near the camera are worked out.
	for stream in 4:
		var cart := stream >= 2
		var forward := stream % 2 == 0
		var a: Dictionary = r[0] if forward else r[1]
		var b: Dictionary = r[1] if forward else r[0]
		var ctx_i := ctxs.size()
		ctxs.append({"from": a["name"], "to": b["name"], "town": a["name"], "capital": _job["capital"],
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
			if not _seen(p):
				continue
			var left := 1.0 if forward else -1.0  # Their left is the road's right on the way back.
			var y := _on_road(kept, decks, path, cum, s, hw * left, hw * 2.0, RoadStreamer.STEP, Vector2.ZERO, p)
			if cart:
				if carts < MAX_CARTS and _place(cart_buf, p, dir, anchor, y):
					carts += 1
					# The carter walks alongside, a step ahead.
					var beside := minf(1.1, hw - 0.2)
					if walkers < MAX_WALKERS and _place(bufs[h % LOOKS], p + dir * 2.0 + Vector2(-dir.y, dir.x) * beside, dir, anchor,
							_on_road(kept, decks, path, cum, s + 2.0 * left, (hw + beside) * left, hw * 2.0, RoadStreamer.STEP, Vector2.ZERO, p), h, ctx_i):
						walkers += 1
			elif walkers < MAX_WALKERS and _place(bufs[h % LOOKS], p, dir, anchor, y, h, ctx_i):
				walkers += 1
	_job["cart_buf"] = cart_buf
	_job["walkers"] = walkers
	_job["carts"] = carts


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
			out.append([r, cum, Vector2(lo - Roads.SPACING, hi + Roads.SPACING), hash([r[0]["id"], r[1]["id"]]), {}])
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
			cache.append([_running(line), (lo + hi) * 0.5, (hi - lo).length() * 0.5, hash([info["id"], cache.size()]), {},
				plan.decks.filter(func(d: Array) -> bool: return d[2] == cache.size()).map(func(d: Array) -> Array: return d[0])])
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
	selected_si = _who_si[best]
	_ring.visible = true
	_ring.position = selected_pos - position + Vector3(0.0, 0.05, 0.0)
	return {"seed": selected, "pos": selected_pos, "ctx": selected_ctx}


func deselect() -> void:
	selected = -1
	selected_ctx = {}
	selected_si = -1
	_ring.visible = false


## Who the selected person is and what they're doing, for the panel: {name, job, doing, lines},
## plus home and district lines for townsfolk. `t` is game time and `hour` the hour of day (what
## they say depends on both).
func describe(t: float, hour: float) -> Dictionary:
	if selected < 0:
		return {}
	var ctx := selected_ctx.duplicate()
	if _main != null and _main.church != null and _main.church.fallen:
		ctx["fallen"] = true
	elif _main != null and _main.church != null and _main.church.active:
		ctx["crusade"] = true
	var town: Dictionary = _main.town_life.by_name(ctx["town"]) if _main != null and _main.town_life != null else {}
	if not town.is_empty():
		ctx["mood"] = TownLife.talk_mood(town)
		ctx["good"] = Caravans.GOODS[Caravans.good_of(town["s"])][0]
		ctx.merge(_main.realms.talk(String(town["s"]["id"])))
		var h: Dictionary = _main.houses.holder(String(town["s"]["id"]))
		if not h.is_empty():
			ctx["lord_talk"] = _main.houses.talk(String(town["s"]["id"]))
			ctx["lord"] = h["lord"]
			ctx["house"] = h["name"]
		if _main.wardens != null and _main.wardens.levy_of(String(town["s"]["id"])) >= 0:
			ctx["levy"] = true  # Their own folk are out with the tree's wardens.
		if _main.church != null and _main.church.raiding(String(town["s"]["id"])):
			ctx["raid"] = true  # The church's raiders are in the streets.
	var on_road := ctx.has("to")
	var person := {}
	var districts := districts_of(ctx.get("id", "")) if not on_road else null
	var here_i := -1
	if districts != null:
		person = districts.walker(selected_si, selected)
		var town_pos: Vector2 = _town_pos(ctx["id"])
		here_i = districts.at(Vector2(selected_pos.x, selected_pos.z) - town_pos)
		var here: Dictionary = districts.list[here_i]
		ctx["district"] = here["name"]
		ctx["district_kind"] = Districts.KIND_NAMES[here["kind"]]
		ctx["craft"] = here["craft"]
	if person.is_empty():
		person = StrangerTalk.who(selected, on_road, ctx.get("cart", false))
	var doing := ""
	if on_road:
		doing = ("driving a cart from %s to %s" if ctx.get("cart", false) else "walking from %s to %s") % [ctx["from"], ctx["to"]]
	elif districts != null:
		var where: String = ctx["district"] if districts.list[here_i]["kind"] != Districts.VILLAGE else ctx["town"]
		doing = Districts.doing(person, hour, where, selected)
	elif person["job"] == "child":
		doing = "running about the streets of %s" % ctx["town"]
	else:
		doing = "out in the streets of %s" % ctx["town"]
	person["doing"] = doing
	person["lines"] = StrangerTalk.overheard(selected, person, ctx, t, hour)
	if districts != null:
		person["home"] = districts.home_line(person)
		var home_i: int = districts.home_of[person["house"]]
		var day := int(_main.sim_time / _main.DAY_LENGTH) if _main != null else 0
		var church_on: bool = _main != null and _main.church != null and _main.church.active
		person["district"] = districts.summary(home_i, districts.totals(home_i, town, church_on, day))
	if not town.is_empty():
		person["town_mood"] = "%s is %s. It sells %s." % [ctx["town"], TownLife.mood_words(town), ctx["good"]]
		var lord: String = _main.houses.town_line(String(town["s"]["id"]))
		if lord != "":
			person["lord"] = lord
	return person


## The districts of a loaded town by settlement id, or null if it isn't loaded.
func districts_of(id: String) -> Districts:
	if id == "" or _main == null or _main.towns == null:
		return null
	for t_obj in _main.towns.loaded_towns():
		if t_obj.info["id"] == id and t_obj.plan != null:
			if t_obj.districts != null:
				return t_obj.districts
			return Districts.of(t_obj.info, t_obj.plan)
	return null


func _town_pos(id: String) -> Vector2:
	for t_obj in _main.towns.loaded_towns():
		if t_obj.info["id"] == id:
			return t_obj.info["pos"]
	return Vector2.ZERO


## Moves the selection ring onto the selected person, or lets them go if they weren't placed.
func _track_selected(anchor: Vector3) -> void:
	if selected < 0:
		return
	for i in _who_seed.size():
		if _who_seed[i] == selected:
			selected_pos = _who_pos[i]
			selected_si = _who_si[i]
			_ring.position = selected_pos - anchor + Vector3(0.0, 0.05, 0.0)
			_ring.visible = true
			return
	deselect()  # Walked out of sight (or out of range).


## Adds one instance at world (x, z) facing `dir`, if the tree can see that spot. Returns true if
## added. `seed` and `ctx` (if given) record who it is, so a click can find them.
func _place(buf: PackedFloat32Array, p: Vector2, dir: Vector2, anchor: Vector3, y: float, seed := -1, ctx := -1) -> bool:
	# Turned to face `dir` (a unit vector): the rows of Basis(UP, atan2(dir.x, dir.y)), no trig.
	var n := buf.size()
	buf.resize(n + 12)
	buf[n] = dir.y
	buf[n + 2] = dir.x
	buf[n + 3] = p.x - anchor.x
	buf[n + 5] = 1.0
	buf[n + 7] = y
	buf[n + 8] = -dir.x
	buf[n + 10] = dir.y
	buf[n + 11] = p.y - anchor.z
	if seed >= 0:
		_n_who_pos.append(Vector3(p.x, y, p.y))
		_n_who_seed.append(seed)
		_n_who_ctx.append(ctx)
		_n_who_si.append(_place_si)
	return true


func _seen(p: Vector2) -> bool:
	return _perception == null or _perception.sees(Vector3(p.x, 0.0, p.y))


## Where someone stands at `p`, `s` meters along a street or road and `off` to its left: on its
## surface, or on a bridge of `decks`.
func _on_road(kept: Dictionary, decks: Array, line: PackedVector2Array, cum: PackedFloat32Array, s: float, off: float,
		hw: float, step: float, origin: Vector2, p: Vector2) -> float:
	var y := RoadSurface.ribbon(_heights, kept, line, cum, s, off, hw, step, origin)
	for br in decks:
		var deck := RoadSurface.on_bridge(br, p)
		if not is_nan(deck):
			return maxf(y, deck)
	return y


static func _fill(mm: MultiMesh, buf: PackedFloat32Array) -> void:
	@warning_ignore("integer_division")
	var n := buf.size() / 12
	if mm.instance_count != n:
		mm.instance_count = n
	if n > 0:
		mm.buffer = buf
