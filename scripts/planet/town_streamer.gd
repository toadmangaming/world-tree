class_name TownStreamer
extends Node3D
## Draws the generated settlements near the camera and drops them again when it moves on.
##
## Each settlement is planned (TownPlan) on a worker thread when the camera comes within range,
## then drawn as one node placed at its centre, with everything inside in local coordinates (so the
## floating origin only moves that node):
## - its ground marks: streets, the market place or green, and the fields, laid over the terrain;
## - one MultiMesh per building variant for the buildings near the camera, in full detail;
## - one MultiMesh per simple shape for the rest, drawn as boxes with roofs.
## Buildings are grouped in CELL-sized squares; a square switches between detailed and simple as
## the camera comes within DETAIL_RANGE of it, and loses its small parts past FULL_RANGE. A city of 5,000 buildings is about forty draw calls.

const CELL := 64.0
const DETAIL_RANGE := 420.0  ## Camera distance (m) within which a square of buildings is detailed.
## Within this distance buildings are drawn in full; beyond it, up to DETAIL_RANGE, without their
## windows, doors and timbers (TownKit.mid), which over a city is most of the triangles.
const FULL_RANGE := 100.0
## Detailed squares this close to the camera cast shadows. Shadows end 90 m from the camera, so the
## rest only cost time drawing into the shadow map (in a city, most of all the triangles drawn).
const SHADOW_RANGE := 160.0
const SHOW := [3500.0, 5000.0, 9000.0, 16000.0]  ## How far (beyond its edge) each size is drawn.
const KEEP := 1.25  ## Dropped again only past this share of SHOW, so it doesn't flicker.
const MAX_JOBS := 2
const LIFT := 0.14  ## Ground marks sit this far above the ground.
const STREET_COLORS := [Color(0.50, 0.42, 0.30), Color(0.52, 0.49, 0.44)]
const SQUARE_COLORS := [Color(0.40, 0.54, 0.25), Color(0.56, 0.52, 0.45)]
const CROPS := [Color(0.78, 0.66, 0.34), Color(0.70, 0.64, 0.38), Color(0.48, 0.58, 0.26),
	Color(0.36, 0.48, 0.22), Color(0.55, 0.43, 0.29)]
const FALLOW := Color(0.40, 0.52, 0.24)
const FIELD_STEP := 8.0

var stats := {"towns": 0, "buildings": 0, "detailed": 0, "jobs": 0}

var _heights: WorldHeight
var _towns := {}  ## Settlement id -> Town.
var _jobs := {}  ## Settlement id -> WorkerThreadPool task id.
var _done: Array = []  ## Finished jobs waiting for the main thread: [id, settlement, result].
var _mutex := Mutex.new()
var _last_scan := Vector3(INF, INF, INF)
var _ground_material: ShaderMaterial
var seat_fallen := false  ## The tree holds the cathedral close (Church.fallen).
var _rules := {}  ## Settlement id -> "sworn" or "taken": towns flying the tree's banners.


class Town:
	var info: Dictionary
	var node: Node3D
	var plan: TownPlan
	var districts: Districts  ## Made with the plan on the worker thread.
	var cells: Dictionary  ## Vector2i -> [Dictionary variant -> PackedFloat32Array, Array of far buffers, centre Vector3]
	var detailed := {}  ## Cells drawn in detail now.
	var detail_mm := {}  ## [variant, casts shadows, plainer] -> MultiMeshInstance3D.
	var far_mm: Array = []  ## Per far shape.
	var last_cam := Vector3(INF, INF, INF)
	var drawn := false


func setup(heights: WorldHeight) -> void:
	_heights = heights
	TownKit.build()
	_ground_material = FogShading.make(Color.WHITE, 1.0, true)
	_ground_material.set_shader_parameter("depth_pull", 0.004)


func _exit_tree() -> void:
	for id in _jobs:
		if _jobs[id] >= 0:
			WorkerThreadPool.wait_for_task_completion(_jobs[id])
	_jobs.clear()


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _heights == null:
		return
	update_view(FloatingOrigin.to_world(cam.global_position))
	_collect()


## Loads and drops settlements around `focus` (world position of the camera) and switches
## squares of buildings between detailed and simple.
func update_view(focus: Vector3) -> void:
	if focus.distance_to(_last_scan) > 150.0:
		_last_scan = focus
		_scan(focus)
	for id in _towns:
		var t: Town = _towns[id]
		if focus.distance_to(t.last_cam) > 24.0:
			t.last_cam = focus
			_refresh(t, focus)


## Finishes every pending job and draws it (tests and screenshots).
func finish_now(focus: Vector3) -> void:
	for round in 200:
		_last_scan = Vector3(INF, INF, INF)
		update_view(focus)
		if _jobs.is_empty():
			break
		for id in _jobs.keys():
			WorkerThreadPool.wait_for_task_completion(_jobs[id])
			_jobs[id] = -1  # Waited for already.
		_collect()
	for id in _towns:
		_towns[id].last_cam = Vector3(INF, INF, INF)
	update_view(focus)


## The towns drawn now (each has .info, the settlement, and .plan).
func loaded_towns() -> Array:
	return _towns.values()


func town_count() -> int:
	return _towns.size()


func _scan(focus: Vector3) -> void:
	var far: float = SHOW[Settlements.CITY] * KEEP
	var flat := Vector2(focus.x, focus.z)
	var near := _heights.settlements.in_rect(Rect2(flat - Vector2(far, far), Vector2(far, far) * 2.0))
	var wanted := {}
	for s in near:
		var gap := flat.distance_to(s["pos"]) - float(s["radius"])
		var show: float = SHOW[s["tier"]]
		if gap < show:
			wanted[s["id"]] = s
		elif gap < show * KEEP and (_towns.has(s["id"]) or _jobs.has(s["id"])):
			wanted[s["id"]] = s
	for id in _towns.keys():
		if not wanted.has(id):
			_towns[id].node.queue_free()
			_towns.erase(id)
	# Nearest first, a couple at a time.
	var order := wanted.values()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return flat.distance_squared_to(a["pos"]) < flat.distance_squared_to(b["pos"]))
	for s in order:
		if _jobs.size() >= MAX_JOBS:
			break
		if not _towns.has(s["id"]) and not _jobs.has(s["id"]):
			_jobs[s["id"]] = WorkerThreadPool.add_task(_job.bind(s))
	stats["towns"] = _towns.size()
	stats["jobs"] = _jobs.size()


func _job(s: Dictionary) -> void:
	var result := build_town(s, _heights)
	result["districts"] = Districts.make(s, result["plan"])  # Here, off the main thread (~20-45 ms for the capital).
	_mutex.lock()
	_done.append([s["id"], s, result])
	_mutex.unlock()


func _collect() -> void:
	_mutex.lock()
	var done := _done
	_done = []
	_mutex.unlock()
	for entry in done:
		var id: String = entry[0]
		if _jobs.has(id):
			if _jobs[id] >= 0:
				WorkerThreadPool.wait_for_task_completion(_jobs[id])
			_jobs.erase(id)
		var s: Dictionary = entry[1]
		var flat := Vector2(_last_scan.x, _last_scan.z)
		if flat.distance_to(s["pos"]) - float(s["radius"]) > SHOW[s["tier"]] * KEEP:
			continue  # The camera left while it was being planned.
		_add_town(s, entry[2])
	if not done.is_empty():
		_last_scan = Vector3(INF, INF, INF)  # Start the next jobs.


# --- Building a town (worker thread) ---------------------------------------------------------------

## Plans a settlement and prepares everything that can be made off the main thread: the instance
## buffers for each square of buildings and the arrays for its ground marks.
static func build_town(s: Dictionary, heights: WorldHeight) -> Dictionary:
	var plan := TownPlan.make(s, heights)
	var cells := {}
	for i in plan.ids.size():
		var id := plan.ids[i]
		var spot := plan.spots[i]
		var key := Vector2i(floori(spot.x / CELL), floori(spot.z / CELL))
		if not cells.has(key):
			cells[key] = [{}, _far_buffers(), Vector3((key.x + 0.5) * CELL, spot.y, (key.y + 0.5) * CELL)]
		var cell: Array = cells[key]
		# Scale in the building's own axes (stretching a wall section along itself), then turn it.
		var turn := Basis(Vector3.UP, plan.yaws[i])
		var basis := turn * Basis.from_scale(Vector3(plan.stretch[i], 1.0, 1.0))
		var off: Vector2 = TownKit.offsets[id]
		var o := spot - basis * Vector3(off.x, 0.0, off.y)
		var shade := 0.9 + fposmod(spot.x * 0.37 + spot.z * 0.61, 0.1)
		var detail: Dictionary = cell[0]
		if not detail.has(id):
			detail[id] = PackedFloat32Array()
		_append(detail[id], basis, o, Color(shade, shade, shade))
		# The simple far shape, scaled to the building and coloured like its roof.
		var fs: Vector3 = TownKit.far_size[id] * Vector3(plan.stretch[i], 1.0, 1.0)
		var far_basis := turn * Basis.from_scale(fs)
		var roof: Color = TownKit.far_color[id]
		var far_c := Color(roof.r * shade, roof.g * shade, roof.b * shade)
		var far_bufs: Array = cell[1]
		_append(far_bufs[TownKit.far_shape[id]], far_basis, spot, far_c)
	var bridge_kit := MeshKit.new()
	var ground := _ground_arrays(plan, heights, bridge_kit)
	return {"plan": plan, "cells": cells, "ground": ground,
		"bridges": bridge_kit.st.commit_to_arrays() if bridge_kit._count > 0 else []}


## The bridges on drawn towns' streets at or beside `p` (as Bridges.find gives them).
func bridges_near(p: Vector2) -> Array:
	var out := []
	for t: Town in _towns.values():
		if not t.plan.decks.is_empty() and p.distance_to(t.plan.center) < float(t.info["radius"]) * 1.5:
			out.append_array(Bridges.near(t.plan.decks.map(func(d: Array) -> Array: return d[0]), p))
	return out


## An empty instance buffer for each far shape.
static func _far_buffers() -> Array:
	var out := []
	for shape in TownKit.shapes.size():
		out.append(PackedFloat32Array())
	return out


static func _append(buf: PackedFloat32Array, b: Basis, o: Vector3, c: Color) -> void:
	buf.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, o.x, b.x.y, b.y.y, b.z.y, o.y, b.x.z, b.y.z, b.z.z, o.z,
		c.r, c.g, c.b, 1.0]))


## Streets, squares and fields as one draped mesh (arrays, made into a mesh on the main thread).
static func _ground_arrays(plan: TownPlan, heights: WorldHeight, bridge_kit: MeshKit) -> Array:
	var kit := MeshKit.new()
	var cx := plan.center.x
	var cz := plan.center.y
	var h := func(p: Vector2) -> float: return maxf(heights.height_at(cx + p.x, cz + p.y), heights.water_level + 0.05)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(plan.name)
	var kit_arrays := _field_arrays(plan, h, rng)
	# Squares: the village green or the cobbled market place.
	for sq in plan.squares:
		var c: Vector2 = sq[0]
		var r: float = sq[1]
		var col: Color = SQUARE_COLORS[sq[2]]
		var rings := maxi(int(r / 4.0), 1)
		var sides := clampi(int(TAU * r / 5.0), 16, 64)
		for ri in rings:
			var r0 := r * ri / rings
			var r1 := r * (ri + 1) / rings
			for k in sides:
				var a0 := TAU * k / sides
				var a1 := TAU * (k + 1) / sides
				var q := [c + Vector2.from_angle(a0) * r0, c + Vector2.from_angle(a0) * r1,
					c + Vector2.from_angle(a1) * r1, c + Vector2.from_angle(a1) * r0]
				var p := []
				for pt: Vector2 in q:
					p.append(Vector3(pt.x, h.call(pt) + LIFT * 2.0, pt.y))
				kit.quad_up(p[0], p[3], p[2], p[1], col)
	# Streets: ribbons following the ground.
	for st in plan.streets:
		var line: PackedVector2Array = st[0]
		var hw: float = st[1] * 0.5
		var col: Color = STREET_COLORS[st[2]]
		# Bridges where the street crosses a river (stone on the main roads, timber elsewhere).
		var world := PackedVector2Array()
		for q in line:
			world.append(q + plan.center)
		var bridges := Bridges.find(heights, world)
		for br in bridges:
			Bridges.add(bridge_kit, br[0], br[1], br[2], br[3], st[1], st[1] >= Roads.WIDTH[Settlements.TOWN], plan.center,
				br[5], br[6], LIFT * 3.0)
		var skip := Callable()
		if not bridges.is_empty():
			var centre := plan.center
			skip = func(p0: Vector2, p1: Vector2) -> bool: return Bridges.covers(bridges, p0 + centre, hw + 1.0) and Bridges.covers(bridges, p1 + centre, hw + 1.0)
		Ribbon.add(kit, line, hw, 4.0, h, LIFT * 3.0, col, Vector2.ZERO, skip)
	return [kit.st.commit_to_arrays() if kit._count > 0 else [], kit_arrays]


## The fields as one indexed mesh: each strip a row of quads every FIELD_STEP meters along its
## length, following the ground; neighbouring strips get their own edge vertices so each keeps its colour.
static func _field_arrays(plan: TownPlan, h: Callable, rng: RandomNumberGenerator) -> Array:
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var index := PackedInt32Array()
	for f in plan.fields:
		var origin: Vector2 = f[0]
		var u: Vector2 = f[1]
		var v: Vector2 = f[2]
		var size: Vector2 = f[3]
		var crop: int = f[4]
		var strips := maxi(int(size.y / 7.0), 1)
		var segs := maxi(int(size.x / FIELD_STEP), 1)
		# Heights on a shared grid, so neighbouring strips meet without cracks.
		var grid := PackedFloat32Array()
		grid.resize((strips + 1) * (segs + 1))
		for k in strips + 1:
			for j in segs + 1:
				var p := origin + u * (size.x * j / segs) + v * (size.y * k / strips)
				grid[k * (segs + 1) + j] = h.call(p) + LIFT
		for k in strips:
			var base: Color = FALLOW.lerp(FALLOW.lightened(0.1), rng.randf()) if crop < 0 else \
				(CROPS[crop] as Color).lerp(CROPS[(crop + 1 + k % 2) % 5], 0.15 + rng.randf() * 0.2)
			var col := base if k % 2 == 0 else base.darkened(0.1)
			var first := verts.size()
			for row in 2:
				var kk := k + row
				for j in segs + 1:
					var p := origin + u * (size.x * j / segs) + v * (size.y * kk / strips)
					verts.append(Vector3(p.x, grid[kk * (segs + 1) + j], p.y))
					colors.append(col)
					normals.append(Vector3.UP)
			for j in segs:
				var a := first + j
				var b := first + j + 1
				var c := first + segs + 1 + j + 1
				var d := first + segs + 1 + j
				# Wound so the faces point up whichever way u and v turn.
				if u.cross(v) > 0.0:
					index.append_array(PackedInt32Array([a, b, c, a, c, d]))
				else:
					index.append_array(PackedInt32Array([a, c, b, a, d, c]))
	if verts.is_empty():
		return []
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = index
	return arrays


# --- Drawing (main thread) -----------------------------------------------------------------------

func _add_town(s: Dictionary, result: Dictionary) -> void:
	var t := Town.new()
	t.info = s
	t.plan = result["plan"]
	t.districts = result.get("districts")
	t.cells = result["cells"]
	t.node = Node3D.new()
	t.node.name = "Town_%s" % s["name"]
	t.node.position = Vector3(s["pos"].x, 0.0, s["pos"].y)
	add_child(t.node)
	var ground: Array = result["ground"]
	var mesh := ArrayMesh.new()
	for arrays in ground:
		if not arrays.is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _ground_material
		mi.set_meta("ground", true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t.node.add_child(mi)
	var bridges: Array = result.get("bridges", [])
	if not bridges.is_empty():
		var bmesh := ArrayMesh.new()
		bmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bridges)
		var bmi := MeshInstance3D.new()
		bmi.mesh = bmesh
		bmi.material_override = VillageBuilder.shared()
		bmi.name = "Bridges"
		t.node.add_child(bmi)
		stats["bridges"] = stats.get("bridges", 0) + 1
	for shape in TownKit.shapes.size():
		var mmi := _new_mmi(TownKit.shapes[shape], false)
		t.node.add_child(mmi)
		t.far_mm.append(mmi)
	_towns[s["id"]] = t
	stats["buildings"] += t.plan.building_count()
	if _rules.has(s["id"]):
		_raise_banners(t, _rules[s["id"]])
	else:
		_raise_arms(t)
	if seat_fallen and s["id"] == "capital":
		_seat_banner(t)


## The cathedral close has fallen to the tree: its banner flies over the cathedral.
func set_seat_fallen(v: bool) -> void:
	if v == seat_fallen:
		return
	seat_fallen = v
	var t: Town = _towns.get("capital")
	if t != null:
		_seat_banner(t)


func _seat_banner(t: Town) -> void:
	var old := t.node.get_node_or_null("SeatBanner")
	if old != null:
		t.node.remove_child(old)
		old.queue_free()
	if not seat_fallen or t.plan.seat.is_empty():
		return
	var kit := MeshKit.new()
	var c: Vector2 = t.info["pos"]
	var at: Vector2 = t.plan.seat["centre"] + t.plan.seat["front"] * (t.plan.seat["size"].y * 0.5 - 4.0)
	TownKit.banner(kit, Vector3(at.x, _heights.height_at(c.x + at.x, c.y + at.y), at.y), 30.0, Vector2(12.0, 6.5), true, 0.0)
	var mi := MeshInstance3D.new()
	mi.name = "SeatBanner"
	mi.mesh = kit.commit()
	mi.material_override = VillageBuilder.shared()
	t.node.add_child(mi)


## Which towns are the tree's ({id: "sworn" or "taken"}). Banners go up and come down to match.
func set_rules(rules: Dictionary) -> void:
	if rules == _rules:
		return
	for id in _rules:
		if not rules.has(id) or rules[id] != _rules[id]:
			var t: Town = _towns.get(id)
			if t != null:
				_lower_banners(t)
				if not rules.has(id):
					_raise_arms(t)
	for id in rules:
		if not _rules.has(id) or _rules[id] != rules[id]:
			var t: Town = _towns.get(id)
			if t != null:
				_raise_banners(t, rules[id])
	_rules = rules.duplicate()
	stats["banners"] = _rules.size()


func _lower_banners(t: Town) -> void:
	var old := t.node.get_node_or_null("Banners")
	if old != null:
		t.node.remove_child(old)
		old.queue_free()


## The tree's banners on a town: a tall one where the market or green is (or the middle of a
## hamlet) and one over each gatehouse.
func _raise_banners(t: Town, rule: String) -> void:
	var big := 1.0 if t.plan.tier >= Settlements.TOWN else 0.7
	_fly(t, func(kit: MeshKit, at: Vector3, yaw: float, on_gate: bool) -> void:
		if on_gate:
			TownKit.banner(kit, at, 6.0, Vector2(3.2, 1.9), rule == "sworn", yaw)
		else:
			TownKit.banner(kit, at, 22.0 * big, Vector2(9.0, 5.0) * big, rule == "sworn", yaw))


## A walled town that isn't the tree's flies the arms of the house seated there.
func _raise_arms(t: Town) -> void:
	if t.plan.tier < Settlements.TOWN:
		return
	var h := Houses.identity(t.info)
	_fly(t, func(kit: MeshKit, at: Vector3, yaw: float, on_gate: bool) -> void:
		TownKit.house_banner(kit, at, 6.0 if on_gate else 14.0, Vector2(3.2, 1.9) if on_gate else Vector2(5.6, 3.4),
			h["field"], h["charge"], h["emblem"], yaw))


## Puts up banners made by draw(kit, at, yaw, on_gate) at a town's market and atop its gatehouses.
func _fly(t: Town, draw: Callable) -> void:
	_lower_banners(t)
	var kit := MeshKit.new()
	var plan := t.plan
	var c: Vector2 = t.info["pos"]
	var mid := Vector2.ZERO
	if not plan.squares.is_empty():
		var sq: Array = plan.squares[0]
		mid = sq[0] + Vector2(sq[1] * 0.55, 0.0)  # To one side, clear of the market cross.
	elif plan.spots.size() > 0:
		mid = Vector2(plan.spots[0].x, plan.spots[0].z) + Vector2(8.0, 8.0)
	draw.call(kit, Vector3(mid.x, _heights.height_at(c.x + mid.x, c.y + mid.y), mid.y), 0.0, false)
	for i in plan.ids.size():
		if TownKit.kinds[plan.ids[i]] == TownKit.GATEHOUSE:
			var sp := plan.spots[i]
			var fwd := Vector2(sin(plan.yaws[i]), cos(plan.yaws[i]))
			for side: float in [-5.2, 5.2]:  # Atop both towers.
				var q := Vector2(sp.x, sp.z) + Vector2(fwd.y, -fwd.x) * side - fwd * 1.0
				draw.call(kit, Vector3(q.x, sp.y + 16.3, q.y), plan.yaws[i], true)
	var mi := MeshInstance3D.new()
	mi.name = "Banners"
	mi.mesh = kit.commit()
	mi.material_override = VillageBuilder.shared()
	t.node.add_child(mi)


func _new_mmi(mesh: Mesh, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = VillageBuilder.shared()
	if not shadows:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


## Works out which squares of buildings are near enough for detail and, if that changed,
## rebuilds the town's MultiMesh buffers from the prepared per-square buffers.
func _refresh(t: Town, focus: Vector3) -> void:
	var local := focus - t.node.position
	var want := {}
	for key in t.cells:
		var c: Vector3 = t.cells[key][2]
		var d := c.distance_to(local)
		if d < DETAIL_RANGE:
			want[key] = [d < SHADOW_RANGE, d >= FULL_RANGE]  # Casts shadows, drawn plainer.
	if t.drawn and want == t.detailed:
		return
	t.drawn = true
	t.detailed = want
	var detail := {}  ## [variant id, casts shadows, plainer] -> instance buffer.
	var far := _far_buffers()
	for key in t.cells:
		var cell: Array = t.cells[key]
		if want.has(key):
			for id in cell[0]:
				var k := [id, want[key][0], want[key][1]]
				if not detail.has(k):
					detail[k] = PackedFloat32Array()
				detail[k].append_array(cell[0][id])
		else:
			for shape in TownKit.shapes.size():
				far[shape].append_array(cell[1][shape])
	for shape in TownKit.shapes.size():
		_fill(t.far_mm[shape].multimesh, far[shape])
	for id in t.detail_mm.keys():
		if not detail.has(id):
			t.detail_mm[id].queue_free()
			t.detail_mm.erase(id)
	for id in detail:
		if not t.detail_mm.has(id):
			var mmi := _new_mmi(TownKit.mid[id[0]] if id[2] else TownKit.meshes[id[0]], id[1])
			t.node.add_child(mmi)
			t.detail_mm[id] = mmi
		_fill(t.detail_mm[id].multimesh, detail[id])
	var n := 0
	for tt in _towns.values():
		n += _detail_count(tt)
	stats["detailed"] = n


func _detail_count(t: Town) -> int:
	var n := 0
	for id in t.detail_mm:
		n += t.detail_mm[id].multimesh.instance_count
	return n


static func _fill(mm: MultiMesh, buf: PackedFloat32Array) -> void:
	mm.instance_count = buf.size() / 16
	if not buf.is_empty():
		mm.buffer = buf
