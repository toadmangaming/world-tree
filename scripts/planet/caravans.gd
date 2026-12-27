class_name Caravans
extends Node3D
## Trade between the towns the tree knows. Every so often each one loads three wagons with what it
## makes and sends them down a real road to a neighbour. What they bring fills the neighbour's
## barns, and the carters talk: a town that loves or fears the tree passes that on, even to places
## the roots haven't reached yet, which then start out feeling that way.
##
## Wagons are walked at their real pace for the ends of the road, where the towns (and the tree's
## roots) are. The empty miles between go by quicker, unseen, as a crusade's do.
##
## Traders from a town that is fond of the tree leave it a share when they pass over its roots.
## Writhe under them tips the wagons over and the tree swallows the lot, but both towns remember.

signal message(text: String)

const CHECK_EVERY := 2.0  ## Game seconds between updates.
const EVERY := 1.5  ## Days between the wagons a town sends out.
const MAX_OUT := 4  ## Caravans on the road at once.
const WAGONS := 3
const GAP := 8.0  ## Meters from one wagon to the next.
const WHEELS := Vector2(0.9, 1.0)  ## Where the wagon's wheels touch the road: this far to each side, front and back.
const HOOVES := Vector2(0.3, 0.7)  ## The same for the ox...
const OX_AHEAD := 3.4  ## ...which walks this far in front of the wagon's middle.
const WALK := 2.2  ## m/s near the towns.
const FAR := 30.0  ## Meters of road covered per game second between them.
const NEAR := 300.0  ## Meters past a town's edge walked at WALK (at most NEAR_MAX from its middle).
const NEAR_MAX := 900.0
const HOME_NEAR := 460.0  ## The whole valley road, past the tree, is walked too.
const MAX_ROAD := 60000.0  ## No one hauls goods farther than this.
const TOUCH := 6.0  ## Roots this close to a wagon can feel it.
const WRECK := 60.0  ## Game seconds the wreck lies in the road.
const FILL := 0.08  ## Food a load brings the town that buys it (twice that for grain and salt fish).
const SOLD := 0.04  ## Food the silver buys the town that sold it.
const NEWS := 0.1  ## How far a town's feelings move toward those of a town its traders come from.
const RUMOUR := 0.35  ## The same for a town that has only heard of the tree.
const HOME_FOOD := 0.5  ## Days of food a load brings Thornwick (twice that for grain and salt fish).
const SHARE := 0.4  ## Part of a load friendly traders leave.

## What towns sell: [name, colour of the bales, water, nutrients, energy in a load, feeds people].
const GOODS := [
	["grain", Color(0.82, 0.66, 0.30), 4.0, 16.0, 8.0, true],
	["wool", Color(0.86, 0.83, 0.76), 4.0, 12.0, 8.0, false],
	["timber", Color(0.45, 0.31, 0.19), 6.0, 14.0, 10.0, false],
	["ale", Color(0.52, 0.30, 0.14), 18.0, 6.0, 8.0, false],
	["salt fish", Color(0.58, 0.64, 0.68), 10.0, 16.0, 4.0, true],
	["cloth", Color(0.45, 0.20, 0.38), 4.0, 10.0, 12.0, false],
	["iron", Color(0.34, 0.35, 0.38), 0.0, 18.0, 10.0, false],
]
const VILLAGE_GOODS := 5  ## Villages sell only the first five; towns may sell any.

var out: Array = []  ## Caravans on the road, each a Dictionary (see _send).
var fame := {}  ## Settlement id -> {love, fear} for places that have heard of the tree but not met it.
var next := {}  ## Town id -> game time it next sends wagons.
var trips := {}  ## Town id -> how many it has sent (they take its roads in turn).
var told := false  ## The first caravan has been explained.

var _main
var _roads: Roads
var _links := {}  ## Town id -> Array of [other settlement, path to it].
var _clock := 0.0
var _task := -1
var _asked := {}
var _found: Array = []
var _views: Array = []  ## One Node3D of WAGONS wagons per caravan slot.
var _wagon_meshes := {}  ## Good -> ArrayMesh.
var _ox: ArrayMesh
var _carter: Array[ArrayMesh] = []  ## The carter in each pose of walking.
var _carter_mat: Material


func setup(main) -> void:
	_main = main
	_roads = main.terrain.heights.roads


## What settlement `s` sells, as an index into GOODS.
static func good_of(s: Dictionary) -> int:
	if s["id"] == Roads.THORNWICK:
		return 1  # Wool, off its own sheep.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s.get("seed", 0)), "goods"])
	rng.randi()
	return rng.randi() % (GOODS.size() if int(s["tier"]) >= Settlements.TOWN else VILLAGE_GOODS)


# --- Simulation ------------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	_clock = 0.0
	_learn_roads()
	var now: float = _main.sim_time
	for id: String in _main.town_life.places():
		if not next.has(id):  # The first wagons a while after the roots arrive, not all at once.
			next[id] = now + float(_main.DAY_LENGTH) * (0.3 + 0.2 * (next.size() % 5))
		elif out.size() < MAX_OUT and now >= float(next[id]) and _links.has(id) and trades(id):
			next[id] = now + float(_main.DAY_LENGTH) * EVERY
			_send(id)
	for i in range(out.size() - 1, -1, -1):
		var c: Dictionary = out[i]
		if c["wreck"] >= 0.0:
			if now - float(c["wreck"]) > WRECK:
				out.remove_at(i)
		elif now >= float(c["start"]) + float(c["days"]):
			out.remove_at(i)
			_arrive(c)
		elif not c["paid"]:
			_maybe_share(c)


## A town living in fear of the tree has nobody willing to come or go.
func trades(id: String) -> bool:
	var towns: Dictionary = _main.town_life.towns
	return not towns.has(id) or towns[id]["rule"] != "taken"


## Looks up the roads of one town at a time on a worker thread (new ground can take seconds).
func _learn_roads() -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		finish()
	for id: String in _main.town_life.places():
		if not _links.has(id):
			_asked = _settlement(id)
			_task = WorkerThreadPool.add_task(_look.bind(_asked), false, "trade roads")
			return


## Settlement `id` as the roads know it (Thornwick's is the west end of the valley road).
func _settlement(id: String) -> Dictionary:
	return _roads.thornwick if id == Roads.THORNWICK else _main.town_life.towns[id]["s"]


func _look(s: Dictionary) -> void:
	var list := []
	for l in _roads.links_of(s):
		var path: PackedVector2Array = l[1]
		if path.size() < 2:
			continue
		if s["id"] == Roads.THORNWICK:
			var valley := valley_road()
			valley.reverse()
			valley.append_array(path.slice(1))
			path = valley
		elif l[0]["id"] == Roads.THORNWICK:
			path = path.slice(0, path.size() - 1)
			path.append_array(valley_road())
		var cum := Crowds._running(path)
		if cum[cum.size() - 1] <= MAX_ROAD:
			list.append([l[0], path, cum])
	_found = list


## The valley road, from its west end past the tree to Thornwick's green.
static func valley_road() -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in WorldLayout.ROAD.size() - 1:
		out.append(Vector2(WorldLayout.ROAD[i].x, WorldLayout.ROAD[i].z))
	out.append(Vector2(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z))
	return out


## Waits for the running lookup and takes its answer.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_links[_asked["id"]] = _found


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Loads the wagons of town `id` and sends them down its next road.
func _send(id: String) -> void:
	var links: Array = _links[id]
	var n := int(trips.get(id, 0))
	for k in links.size():
		var l: Array = links[(n + k) % links.size()]
		if not trades(l[0]["id"]) or _main.realms.road_closed(_settlement(id)["pos"], l[0]["pos"]):
			continue
		trips[id] = n + k + 1
		var s := _settlement(id)
		var to: Dictionary = l[0]
		var path: PackedVector2Array = l[1]
		var cum: PackedFloat32Array = l[2]
		if id == Roads.THORNWICK and n % 2 == 1 and _main.town_life.place(to["id"]).is_empty():
			# Its neighbour isn't known yet, so nothing else would send that place's wagons here.
			to = s
			s = l[0]
			path = path.duplicate()
			path.reverse()
			cum = Crowds._running(path)
		var c := {"from": s, "to": to, "good": good_of(s), "path": path, "cum": cum, "start": _main.sim_time,
			"near": near_ends(s, to, cum[cum.size() - 1]), "paid": false, "wreck": -1.0, "at": 0.0}
		c["days"] = travel_time(c)
		out.append(c)
		if not told:
			told = true
			message.emit("Traders set out from %s with %s for %s. If your roots are under them, Writhe (3) tips the wagons and the load is yours, but both towns will remember it." % [
				s["name"], GOODS[c["good"]][0], to["name"]])
		return


## How many meters at each end of a road `length` long are walked at WALK.
static func near_ends(a: Dictionary, b: Dictionary, length: float) -> Vector2:
	return Vector2(minf(_near(a), length * 0.5), minf(_near(b), length * 0.5))


static func _near(s: Dictionary) -> float:
	return HOME_NEAR if s["id"] == Roads.THORNWICK else minf(float(s["radius"]) + NEAR, NEAR_MAX)


## Game seconds caravan `c` needs for the whole road.
static func travel_time(c: Dictionary) -> float:
	var cum: PackedFloat32Array = c["cum"]
	var near: Vector2 = c["near"]
	return (near.x + near.y) / WALK + (cum[cum.size() - 1] - near.x - near.y) / FAR


## How far along its road (meters) caravan `c` is at game time `t`.
static func meters_at(c: Dictionary, t: float) -> float:
	var near: Vector2 = c["near"]
	var cum: PackedFloat32Array = c["cum"]
	var length := cum[cum.size() - 1]
	var gone := maxf(t - float(c["start"]), 0.0)
	var first := near.x / WALK
	if gone <= first:
		return gone * WALK
	var middle := (length - near.x - near.y) / FAR
	if gone <= first + middle:
		return near.x + (gone - first) * FAR
	return minf(length - near.y + (gone - first - middle) * WALK, length)


## Whether caravan `c` is walking one of the ends of its road, where it can be seen and touched.
func close_by(c: Dictionary) -> bool:
	var s := _meters(c)
	var near: Vector2 = c["near"]
	var cum: PackedFloat32Array = c["cum"]
	return s <= near.x or s >= cum[cum.size() - 1] - near.y


func _meters(c: Dictionary) -> float:
	return float(c["at"]) if c["wreck"] >= 0.0 else meters_at(c, _main.sim_time)


## [position, direction] of wagon `i` of caravan `c`.
func wagon_at(c: Dictionary, i: int) -> Array:
	return Crowds._at(c["path"], c["cum"], maxf(_meters(c) - i * GAP, 0.0))


## Whether any of the tree's roots lie within TOUCH of one of the wagons.
func over_roots(c: Dictionary) -> bool:
	if not close_by(c):
		return false
	var lengths: Dictionary = _main.roots.cell_lengths
	var soil: Soil = _main.soil
	var r := int(TOUCH / Soil.CELL_SIZE)
	for i in WAGONS:
		var p: Vector2 = wagon_at(c, i)[0]
		for x in range(-r, r + 1):
			for y in range(-r, r + 1):
				if lengths.has(soil.index_at(Vector3(p.x + x * Soil.CELL_SIZE, 0.0, p.y + y * Soil.CELL_SIZE))):
					return true
	return false


## Traders from a town fond of the tree leave it some of their load on the way over its roots.
func _maybe_share(c: Dictionary) -> void:
	var t: Dictionary = _main.town_life.place(c["from"]["id"])
	if t.is_empty() or (t["rule"] != "sworn" and t["love"] < TownLife.OFFER_LOVE) or not over_roots(c):
		return
	c["paid"] = true
	_take(c, SHARE)
	message.emit("Traders from %s stop on the road to %s and leave you a share of their %s." % [
		c["from"]["name"], c["to"]["name"], GOODS[c["good"]][0]])


## Puts `share` of caravan `c`'s load into the tree. Bigger towns send bigger loads.
func _take(c: Dictionary, share: float) -> Vector3:
	var g: Array = GOODS[c["good"]]
	var k := share * (1.0 + 0.6 * int(c["from"]["tier"]))
	var tree: TreeState = _main.tree
	var got := Vector3(g[2], g[3], g[4]) * k
	tree.water = minf(tree.water + got.x, tree.water_cap())
	tree.nutrients = minf(tree.nutrients + got.y, tree.nutrient_cap())
	tree.energy = minf(tree.energy + got.z, tree.energy_cap())
	return got


## The tree writhes: wagons over its roots go into the ditch. Returns how many caravans it caught.
func writhe() -> int:
	var n := 0
	for c in out:
		if c["wreck"] >= 0.0 or not over_roots(c):
			continue
		n += 1
		c["at"] = _meters(c)
		c["wreck"] = _main.sim_time
		var got := _take(c, 1.0)
		for s: Dictionary in [c["from"], c["to"]]:
			var id: String = s["id"]
			if _main.town_life.towns.has(id):
				var t: Dictionary = _main.town_life.towns[id]
				t["love"] = maxf(float(t["love"]) - 0.12, 0.0)
				t["fear"] = minf(float(t["fear"]) + 0.08, 1.0)
				_main.houses.deed(id, "robbed")
			elif id == Roads.THORNWICK:  # Its people saw or heard for themselves.
				_main.houses.deed(id, "robbed")
			else:
				_hear(id, 0.0, 0.6)
		message.emit("The road heaves and the wagons from %s go over. You swallow the %s: %.0f water, %.0f nutrients, %.0f energy." % [
			c["from"]["name"], GOODS[c["good"]][0], got.x, got.y, got.z])
	return n


func _arrive(c: Dictionary) -> void:
	var towns: Dictionary = _main.town_life.towns
	var from: Dictionary = _main.town_life.place(c["from"]["id"])
	var id: String = c["to"]["id"]
	if id == Roads.THORNWICK:
		var village: Village = _main.village
		village.food += village.villagers.size() * HOME_FOOD * (2.0 if GOODS[c["good"]][5] else 1.0)
		message.emit("Traders from %s are selling %s on Thornwick's green." % [c["from"]["name"], GOODS[c["good"]][0]])
		if not from.is_empty():
			for v in village.villagers:
				v.love = lerpf(v.love, from["love"], NEWS * 0.5)
		return
	if from.is_empty():
		return
	from["food"] = minf(float(from["food"]) + SOLD, 1.0)
	if towns.has(id):
		var to: Dictionary = towns[id]
		to["food"] = minf(float(to["food"]) + FILL * (2.0 if GOODS[c["good"]][5] else 1.0), 1.0)
		if to["rule"] != "taken":
			to["love"] = lerpf(to["love"], from["love"], NEWS)
			to["fear"] = lerpf(to["fear"], from["fear"], NEWS)
	else:
		var first := not fame.has(id)
		_hear(id, from["love"], from["fear"])
		if first and (from["love"] >= TownLife.OFFER_LOVE or from["fear"] >= TownLife.CALL_FEAR):
			message.emit("Carters from %s are telling %s about you. They %s." % [c["from"]["name"], c["to"]["name"],
				"speak well of you" if from["love"] >= from["fear"] else "tell it with the door barred"])


## A place that hasn't met the tree hears of it from one that loves or fears it this much.
func _hear(id: String, love: float, fear: float) -> void:
	if not fame.has(id):
		fame[id] = {"love": 0.2, "fear": 0.1}
	fame[id]["love"] = lerpf(fame[id]["love"], love, RUMOUR)
	fame[id]["fear"] = lerpf(fame[id]["fear"], fear, RUMOUR)


## The roots have reached a place: it starts out feeling what the traders told it. `t` is its new
## TownLife record. Returns a line about it, or "".
func meet(t: Dictionary) -> String:
	var id: String = t["s"]["id"]
	if not fame.has(id):
		return ""
	t["love"] = fame[id]["love"]
	t["fear"] = fame[id]["fear"]
	fame.erase(id)
	if t["love"] >= 0.3 and t["love"] >= t["fear"]:
		return "The traders told them about you, and they hoped you would come."
	if t["fear"] >= 0.2:
		return "The traders told them about you, and they are afraid."
	return ""


# --- Drawing --------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	if _main == null or (out.is_empty() and _views.is_empty()):
		return
	for k in maxi(out.size(), _views.size()):
		var show_it: bool = k < out.size() and not _main.root_view and close_by(out[k])
		if not show_it:
			if k < _views.size():
				_views[k].visible = false
			continue
		var c: Dictionary = out[k]
		var view := _view(k)
		view.visible = true
		var wrecked: bool = c["wreck"] >= 0.0
		var tip := smoothstep(0.0, 0.8, _main.sim_time - float(c["wreck"])) if wrecked else 0.0
		for i in WAGONS:
			var at := wagon_at(c, i)
			var p: Vector2 = at[0]
			var dir: Vector2 = at[1]
			var along := maxf(_meters(c) - i * GAP, 0.0)
			var pos := Vector3(p.x, 0.0, p.y)
			var seen: bool = _main.perception.sees(pos) and _meters(c) >= i * GAP
			var wagon: MeshInstance3D = view.get_child(i * 3)
			var ox: MeshInstance3D = view.get_child(i * 3 + 1)
			var man: MeshInstance3D = view.get_child(i * 3 + 2)
			wagon.visible = seen
			ox.visible = seen
			man.visible = seen and not wrecked  # They ran.
			if not seen:
				continue
			wagon.mesh = _wagon_mesh(c["good"])
			wagon.transform = _standing(c, along, WHEELS)
			if wrecked:  # Over on its side.
				wagon.transform = wagon.transform * Transform3D(Basis(Vector3.BACK, (1.45 if i % 2 == 0 else -1.45) * tip), Vector3.ZERO)
				wagon.position.y += 0.7 * tip
			ox.transform = _standing(c, along + OX_AHEAD, HOOVES)
			var yaw := atan2(dir.x, dir.y)
			# On the road beside the ox, not on its very edge.
			var beside := minf(1.5, RoadSurface.half_width(c) - 0.4)
			var side := Vector2(-dir.y, dir.x) * beside + dir * 2.5
			var gone := _meters(c)
			var stands: float = _main.road_surface.height(c, along + 2.5, beside)
			man.mesh = _carter[PeopleModels.step(gone, i * 0.37)]
			man.position = Vector3(p.x + side.x, stands + PeopleModels.bob(gone, i * 0.37), p.y + side.y)
			man.rotation.y = yaw


## Where something of caravan `c` stands `s` meters along the road on four feet or wheels, `reach`
## from its middle (x to each side, y front and back): tilted with the road under them.
func _standing(c: Dictionary, s: float, reach: Vector2) -> Transform3D:
	var front: Vector2 = Crowds._at(c["path"], c["cum"], s + reach.y)[0]
	var back: Vector2 = Crowds._at(c["path"], c["cum"], maxf(s - reach.y, 0.0))[0]
	var road: RoadSurface = _main.road_surface
	var fl := road.height(c, s + reach.y, reach.x)
	var fr := road.height(c, s + reach.y, -reach.x)
	var bl := road.height(c, s - reach.y, reach.x)
	var br := road.height(c, s - reach.y, -reach.x)
	var dir := (front - back).normalized()
	var z := Vector3(dir.x, (fl + fr - bl - br) / (4.0 * reach.y), dir.y).normalized()
	var x := Vector3(dir.y, (fr + br - fl - bl) / (4.0 * reach.x), -dir.x)  # The model's +x is the road's right.
	var y := z.cross(x).normalized()
	var mid := (front + back) * 0.5
	return Transform3D(Basis(y.cross(z), y, z), Vector3(mid.x, (fl + fr + bl + br) * 0.25, mid.y))


## How far above the ground the road at `p` is drawn: the valley's is painted on the ground.
static func lift(p: Vector2) -> float:
	return Crowds.LIFT * smoothstep(190.0, 200.0, maxf(absf(p.x), absf(p.y)))


func _view(k: int) -> Node3D:
	while _views.size() <= k:
		var n := Node3D.new()
		add_child(n)
		if _carter.is_empty():
			_ox = PeopleModels.figure_mesh("ox", false, PeopleModels.ANIMALS)
			var v := Villager.new()
			v.first_name = Names.MALE[0]
			var rng := RandomNumberGenerator.new()
			rng.seed = 77
			_carter = PeopleModels.walk(VillagerView.build_body(v, rng))
			_carter_mat = VillagerView.shared_material()
		for i in WAGONS:
			var wagon := MeshInstance3D.new()
			wagon.material_override = VillageBuilder.shared()
			n.add_child(wagon)
			var ox := MeshInstance3D.new()
			ox.mesh = _ox
			ox.material_override = VillageBuilder.shared()
			n.add_child(ox)
			var man := MeshInstance3D.new()
			man.mesh = _carter[0]
			man.material_override = _carter_mat
			n.add_child(man)
		_views.append(n)
	return _views[k]


## A wagon (its ox apart, see _view) with bales of good `g` roped on top.
func _wagon_mesh(g: int) -> ArrayMesh:
	if not _wagon_meshes.has(g):
		var kit := MeshKit.new()
		var color: Color = GOODS[g][1]
		for z: float in [-0.75, 0.0, 0.75]:
			kit.box(Vector3(0, 2.3, z - 0.2), Vector3(0.9, 0.42, 0.62), color)
			kit.box(Vector3(0, 2.3, z - 0.2), Vector3(0.94, 0.46, 0.08), Color(0.35, 0.26, 0.16))
		for x: float in [-0.95, 0.95]:
			kit.box(Vector3(x, 1.42, -0.2), Vector3(0.34, 0.5, 1.5), color.darkened(0.12))
		var mesh: ArrayMesh = kit.commit()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
			PeopleModels.figure_mesh("cart", false, PeopleModels.WAGON).surface_get_arrays(0))
		_wagon_meshes[g] = mesh
	return _wagon_meshes[g]


# --- Saving ---------------------------------------------------------------------------------------

## Wagons on the road aren't saved (their towns send more); who has heard what is.
func to_dict() -> Dictionary:
	return {"fame": fame, "next": next, "trips": trips, "told": told}


func from_dict(d: Dictionary) -> void:
	out.clear()
	fame = d.get("fame", {})
	next = d.get("next", {})
	trips = d.get("trips", {})
	told = d.get("told", false)
