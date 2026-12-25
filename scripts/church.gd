class_name Church
extends Node3D
## The church turns on the tree once its roots reach the capital, where the church has its seat.
##
## From then on:
##   - Cleansers walk out of the cathedral close to the roots inside the capital and burn them, one
##     patch after another, as long as roots keep coming into the city.
##     They keep away from roots the tree's wardens stand guard over, and after a band of them is
##     routed the close waits a while before sending more.
##   - Crusades of zealots with torches set out for the trunk itself, along the roads. Most of the
##     way is a journey of a couple of game days, unseen; the last stretch they march down the
##     valley road, then cross to the trunk and set it on fire.
##   - Once a town has sworn itself to the tree, raids of zealots set out to punish it: they march
##     by road to the town and, until driven off, burn roots in its streets and frighten its people
##     back toward the church (enough of that and the town renounces the tree). Its levy, the
##     tree's wardens or rain can stop them.
## The tree fights back with what it already has: rain drowns their torches, Writhe frightens
## them (they are harder to scare than villagers), and the Storm Oak's lightning scatters them.
##
## Bands are not saved: a save keeps only whether the church is roused and when the next crusade
## comes. Zealots are drawn only where the tree can see.

signal message(text: String)
signal banner(text: String)
signal roots_lost(meters: float)

const CHECK_EVERY := 2.0  ## Game seconds between looks for roots in the capital.
const CLEANSE_EVERY := 45.0  ## Game seconds between cleansing bands while roots are in the city.
const CLEANSE_RADIUS := 9.0  ## Meters of root burned around each spot the cleansers reach.
const CLEANSE_SIZE := 4
const CLEANSE_SHY := 50.0  ## Cleansers keep away from roots with a band of wardens or a levy this close.
const CLEANSE_SHAKEN := 135.0  ## Extra wait before the next cleansing after one is routed.
const FIRST_CRUSADE := 160.0  ## Game seconds from the church rousing to the first crusade setting out.
const CRUSADE_EVERY := 1100.0  ## Between crusades (about three and a half game days, so one sets out as the last arrives).
const CRUSADE_SIZE := 6  ## Zealots in the first crusade; each one after brings two more, up to 14.
const JOURNEY := 640.0  ## Game seconds for the unseen part of a crusade's road (two game days; the seen last 1 km takes ~1.4 more).
const NEAR := 1000.0  ## The last meters of the route are marched at WALK, and can be seen.
const WALK := 2.2  ## m/s
const BURN_HURT := 0.3  ## Health per second each zealot's fire takes from the trunk (6 zealots: ~55 s).
const WRITHE_FEAR := 0.25  ## Zealots are fanatics: a villager takes 0.35 from one Writhe.
const ROUT := 0.6  ## A band breaks and runs when its average fear passes this.
const SPACING := 1.7
const RAID_FIRST := 300.0  ## Game seconds from the first town swearing to the tree to the first raid.
const RAID_EVERY := 1000.0  ## Between raids (one at a time).
const RAID_SIZE := 8
const RAID_JOURNEY := 420.0  ## Game seconds for the unseen part of a raid's road.
const RAID_STAY := 240.0  ## Game seconds the raiders ravage a town before going home.
const RAID_TICK := 20.0  ## Every this long while ravaging they burn a patch and preach.
const RAID_BURN := 14.0  ## Meters of root burned round each patch.
const RAID_FAITH := 0.02  ## Faith_base added to the town each tick (they cow and convert).
const RAID_FEAR := 0.05
const GUARD_SIZE := 16  ## Templars holding the cathedral close once the church is roused.
const GUARD_GRIT := 0.35  ## Templars take this share of the fear zealots would (one band of wardens isn't enough).
const GUARD_CALM := 0.01  ## Per second: how fast a templar's fear fades.

var active := false  ## The church has seen the roots in its city.
var crusades := 0  ## Crusades sent so far.
var next_crusade := 0.0  ## Game time the next crusade sets out.
var recruits := 0  ## Extra zealots frightened towns have sent for the next crusade (TownLife).
var bands: Array = []  ## Each a Band.
var fallen := false  ## The tree's wardens took the cathedral close: no more crusades.
var next_raid := -1.0  ## Game time the next raid on a sworn town sets out (-1: none sworn yet).

var _main
var _capital := {}
var _seat := Vector2.ZERO  ## World x, z of the cathedral.
var _close := {}  ## The walled close (world centre, front, size), where the templars stand.
var _check := 0.0
var _cleanse_clock := 0.0
var _log := 0
var _resets := -1
var _reloads := -1
var _route_task := -1
var _route := PackedVector2Array()  ## Capital to trunk, along the roads (built on a worker).
var _route_from := ""  ## The last town a crusade passes before the valley.
var _raid_task := -1
var _raid_town := {}  ## The sworn town the next raid is for (settlement dictionary).
var _raid_route := PackedVector2Array()  ## Cathedral to that town, by road (built on a worker).
var _views: Array = []  ## MeshInstance3D pool for zealots.
var _lights: Array = []  ## One torch light per band.
var _body_mesh: ArrayMesh
var _flame_mesh: ArrayMesh
var _fire := Node3D.new()  ## Flames at the trunk's foot while a crusade burns it.
var _fire_light := OmniLight3D.new()
var _town_fire := Node3D.new()  ## Flames raiders light in a sworn town.
var _rng := RandomNumberGenerator.new()


class Band:
	var kind := "cleanse"  ## "cleanse" (in the capital), "crusade" (at the trunk), "raid" (a sworn town), "guard".
	var route := PackedVector2Array()
	var cum := PackedFloat32Array()
	var s := 0.0  ## Meters along the route.
	var state := "go"  ## go, burn, home
	var fear := PackedFloat32Array()  ## One per zealot.
	var burning := 0.0  ## Seconds spent burning the trunk.
	var said := {}  ## Warnings already given.
	var town := {}  ## A raid's town (settlement dictionary).
	var clock := 0.0  ## A raid: seconds spent ravaging; till the next tick.
	var tick := 0.0

	func length() -> float:
		return cum[cum.size() - 1]

	func size() -> int:
		return fear.size()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 404
	var st: Settlements = main.terrain.heights.settlements
	_capital = st.capital
	var plan := TownPlan.make(_capital, main.terrain.heights) if not _capital.is_empty() else null
	var c: Vector2 = _capital.get("pos", Vector2.ZERO)
	_seat = c + (plan.seat.get("pos", Vector2.ZERO) if plan != null else Vector2.ZERO)
	if plan != null and not plan.seat.is_empty():
		_close = {"centre": c + plan.seat["centre"], "front": plan.seat["front"], "size": plan.seat["size"]}
	_body_mesh = _zealot_mesh()
	_flame_mesh = _flame()
	add_child(_fire)
	_fire.visible = false
	for k in 6:
		var f := MeshInstance3D.new()
		f.mesh = _flame_mesh
		f.material_override = _flame_material()
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fire.add_child(f)
	add_child(_town_fire)
	for k in 8:
		var f := MeshInstance3D.new()
		f.mesh = _flame_mesh
		f.material_override = _flame_material()
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		f.visible = false
		_town_fire.add_child(f)
	_fire_light.light_color = Color(1.0, 0.55, 0.2)
	_fire_light.omni_range = 18.0
	_fire_light.light_energy = 4.0
	_fire.add_child(_fire_light)


# --- Simulation ------------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	if _capital.is_empty():
		return
	var t: float = _main.sim_time
	if not active:
		_check += delta
		if _check >= CHECK_EVERY:
			_check = 0.0
			if _roots_in_city():
				rouse()
		return
	if fallen:  # Only the bands already out, going home.
		for b: Band in bands.duplicate():
			_step_band(b, delta)
		return
	if not _has_band("guard") and not _close.is_empty():
		var g := Band.new()
		g.kind = "guard"
		g.state = "hold"
		g.route = PackedVector2Array([_seat, _seat + Vector2(1, 0)])
		g.cum = Crowds._running(g.route)
		g.fear.resize(GUARD_SIZE)
		bands.append(g)
	# Cleansers, while roots are in the city.
	_cleanse_clock += delta
	if _cleanse_clock >= CLEANSE_EVERY:
		_cleanse_clock = 0.0
		var target := _city_root()
		if target != Vector2.INF and not _has_band("cleanse"):
			_send_cleansers(target)
	# Crusades.
	if t >= next_crusade and not _has_band("crusade") and _route_ready():
		_send_crusade()
	_raids(t)
	for b: Band in bands.duplicate():
		_step_band(b, delta)


## Raids on towns sworn to the tree: one at a time, the first RAID_FIRST after a town first
## swears, then every RAID_EVERY. Picks the sworn town with no wardens or levy standing in it, the
## nearest to the capital first.
func _raids(t: float) -> void:
	var life: TownLife = _main.town_life
	if life == null:
		return
	var sworn := []
	for id in life.towns:
		if life.towns[id]["rule"] == "sworn":
			sworn.append(life.towns[id]["s"])
	if sworn.is_empty():
		return
	if next_raid < 0.0:
		next_raid = t + RAID_FIRST
		return
	if _raid_task >= 0:
		if not WorkerThreadPool.is_task_completed(_raid_task):
			return
		WorkerThreadPool.wait_for_task_completion(_raid_task)
		_raid_task = -1
		if not _raid_route.is_empty() and life.towns.get(_raid_town["id"], {}).get("rule", "") == "sworn":
			_send_raid()
		return
	if t < next_raid or _has_band("raid"):
		return
	var c: Vector2 = _capital["pos"]
	sworn.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ga: bool = life.guarded.has(a["id"]) or _main.wardens.levy_of(a["id"]) >= 0
		var gb: bool = life.guarded.has(b["id"]) or _main.wardens.levy_of(b["id"]) >= 0
		if ga != gb:
			return gb  # Unguarded first.
		return (a["pos"] as Vector2).distance_to(c) < (b["pos"] as Vector2).distance_to(c))
	_raid_town = sworn[0]
	_raid_route = PackedVector2Array()
	next_raid = t + RAID_EVERY
	_raid_task = WorkerThreadPool.add_task(_build_raid_route)


## Waits for a raid's road to be worked out (tests).
func finish_raid_route() -> void:
	if _raid_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_raid_task)
		_raid_task = -1
		if not _raid_route.is_empty():
			_send_raid()


func _send_raid() -> void:
	var b := Band.new()
	b.kind = "raid"
	b.town = _raid_town
	b.route = _raid_route
	b.cum = Crowds._running(_raid_route)
	b.fear.resize(RAID_SIZE + mini(crusades, 6))
	bands.append(b)
	var days := (RAID_JOURNEY + NEAR / WALK) / float(_main.DAY_LENGTH)
	message.emit("The archbishop sends %d zealots to punish %s for swearing to you. They will be there in about %s." % [
		b.size(), b.town["name"], "a day" if days < 1.5 else "%d days" % roundi(days)])


## The church sees the roots in its city: cleansers go out at once, the first crusade soon after.
func rouse() -> void:
	active = true
	next_crusade = _main.sim_time + FIRST_CRUSADE
	_cleanse_clock = CLEANSE_EVERY
	_start_route()
	banner.emit("The church has seen your roots in %s" % _capital.get("name", "the capital"))
	message.emit("Bells ring in %s. The archbishop names you a demon and calls for fire." % _capital.get("name", "the capital"))


func _step_band(b: Band, delta: float) -> void:
	var tree: TreeState = _main.tree
	var raining: bool = _main.raining
	match b.state:
		"hold":
			for i in b.size():
				b.fear[i] = maxf(b.fear[i] - GUARD_CALM * delta, 0.0)
		"go":
			var speed := WALK
			if b.kind == "crusade" and b.s < b.length() - NEAR:
				speed = maxf((b.length() - NEAR) / JOURNEY, WALK)
			elif b.kind == "raid" and b.s < b.length() - NEAR:
				speed = maxf((b.length() - NEAR) / RAID_JOURNEY, WALK)
			if b.kind == "raid":
				var left_r := b.length() - b.s
				if left_r < NEAR and not b.said.has("near"):
					b.said["near"] = true
					banner.emit("Zealots are coming to %s" % b.town["name"])
					message.emit("%d zealots are on the road into %s, with torches and the archbishop's writ." % [b.size(), b.town["name"]])
				if raining and left_r < NEAR * 2.0:
					_go_home(b, "Rain drowned the raiders' torches on the road to %s. They turn back." % b.town["name"])
					return
			b.s = minf(b.s + speed * delta, b.length())
			if b.kind == "crusade":
				var left := b.length() - b.s
				if left < NEAR and not b.said.has("near"):
					b.said["near"] = true
					banner.emit("Zealots are coming from %s" % _route_from)
					message.emit("You feel torches on the road from %s: %d zealots of the church are coming for your trunk." % [_route_from, b.size()])
				if raining and left < NEAR * 2.0:
					_go_home(b, "The rain drowned the zealots' torches. They turn back, cursing.")
					return
			if b.s >= b.length():
				_arrive(b)
		"ravage":
			if raining:
				_go_home(b, "The rain put out the raiders' fires in %s. They slink home." % b.town["name"])
				return
			_ravage(b, delta)
		"burn":
			if raining:
				_go_home(b, "The rain put out the fire at your trunk. The zealots fall back.")
				return
			var bark := 1.0 - 0.4 * tree.skills.level("ironbark")
			tree.hurt(BURN_HURT * _standing(b) * bark * delta)
			b.burning += delta
			if tree.health <= 1.0 or tree.broken:
				_go_home(b, "The zealots cheer as your bark blackens, and march home singing.")
		"home":
			b.s -= WALK * delta
			var gone := b.s <= 0.0 or (b.kind in ["crusade", "raid"] and b.s < b.length() - NEAR * 1.5)
			if gone:
				bands.erase(b)


## Raiders in a sworn town: every RAID_TICK they burn a patch of roots and preach; the town grows
## afraid and its faith creeps back. They leave after RAID_STAY.
func _ravage(b: Band, delta: float) -> void:
	b.clock += delta
	b.tick += delta
	var id: String = b.town["id"]
	var life: TownLife = _main.town_life
	var rec: Dictionary = life.towns.get(id, {}) if life != null else {}
	if rec.is_empty() or rec["rule"] != "sworn":
		_go_home(b, "Their work in %s done, the raiders march home." % b.town["name"])
		return
	if b.tick >= RAID_TICK:
		b.tick = 0.0
		var c: Vector2 = b.town["pos"]
		var a := _rng.randf() * TAU
		var at := c + Vector2(cos(a), sin(a)) * _rng.randf() * float(b.town["radius"]) * 0.6
		var lost: float = _main.roots.cut_area(Vector3(at.x, 0, at.y), RAID_BURN, _main.offshoots)
		if lost > 0.0:
			roots_lost.emit(lost)
		var k := float(_standing(b)) / maxf(b.size(), 1.0)
		rec["faith_base"] = minf(float(rec["faith_base"]) + RAID_FAITH * k, 1.0)
		rec["fear"] = minf(float(rec["fear"]) + RAID_FEAR * k, 1.0)
		if lost > 0.5:
			message.emit("Raiders burned %.0f m of your roots in %s and preached in its market." % [lost, b.town["name"]])
	if b.clock >= RAID_STAY:
		_go_home(b, "The raiders leave %s, singing. Its people look at your roots differently now." % b.town["name"])


func _arrive(b: Band) -> void:
	if b.kind == "raid":
		b.state = "ravage"
		b.tick = RAID_TICK * 0.5
		banner.emit("Zealots are burning roots in %s" % b.town["name"])
		message.emit("Raiders are burning your roots in %s. Send its levy or your wardens, or bring rain." % b.town["name"])
		return
	if b.kind == "cleanse":
		var at: Vector2 = b.route[b.route.size() - 1]
		var lost: float = _main.roots.cut_area(Vector3(at.x, 0, at.y), CLEANSE_RADIUS, _main.offshoots)
		if lost > 0.0:
			roots_lost.emit(lost)
		if lost > 0.5:
			message.emit("Zealots burned %.0f m of your roots in %s." % [lost, _capital.get("name", "the capital")])
		b.state = "home"
	else:
		b.state = "burn"
		message.emit("Zealots are setting fire to your trunk! Rain, Writhe or lightning can drive them off.")
		banner.emit("Your trunk is burning!")


func _go_home(b: Band, text: String) -> void:
	if b.state == "home":
		return
	b.state = "home"
	if b.kind in ["crusade", "raid"] and b.s >= b.length():
		b.s = b.length()
	message.emit(text)


## Zealots still standing at the trunk (the frightened ones hang back).
func _standing(b: Band) -> int:
	var n := 0
	for f in b.fear:
		if f < 0.9:
			n += 1
	return n


func _has_band(kind: String) -> bool:
	for b: Band in bands:
		if b.kind == kind:
			return true
	return false


func _send_cleansers(target: Vector2) -> void:
	var b := Band.new()
	b.kind = "cleanse"
	b.route = PackedVector2Array([_seat, target])
	b.cum = Crowds._running(b.route)
	b.fear.resize(CLEANSE_SIZE)
	bands.append(b)


func _send_crusade() -> void:
	var b := Band.new()
	b.kind = "crusade"
	b.route = _route
	b.cum = Crowds._running(_route)
	b.fear.resize(mini(CRUSADE_SIZE + 2 * crusades, 14) + recruits)
	recruits = 0
	bands.append(b)
	crusades += 1
	next_crusade = _main.sim_time + CRUSADE_EVERY
	message.emit("A crusade of %d zealots leaves %s for your trunk. They will reach you in about three days." % [b.size(), _capital.get("name", "the capital")])


## The templars break: the close is the tree's. Crusades and cleansers stop, those out turn home.
func _fall() -> void:
	fallen = true
	for b: Band in bands.duplicate():
		if b.kind == "guard":
			bands.erase(b)
		else:
			b.state = "home"
			if b.kind in ["crusade", "raid"] and b.s >= b.length():
				b.s = b.length()
	var city: String = _capital.get("name", "the capital")
	banner.emit("The cathedral of %s has fallen" % city)
	message.emit("The templars throw down their swords and run. Your wardens hold the cathedral of %s, and no more crusades will come." % city)
	if _main.town_life != null:
		_main.town_life.seat_fell()
	if _main.towns != null:
		_main.towns.set_seat_fallen(true)


## Writhe: zealots near the roots or the trunk lose heart. Returns how many were frightened.
func writhe(reach: float) -> int:
	var n := 0
	for b: Band in bands:
		if b.state == "home":
			continue
		var pos := zealot_positions(b)
		for i in b.size():
			var p: Vector3 = pos[i]
			if WorldLayout.flat_distance(p, Vector3.ZERO) < 20.0 * reach or _main.roots.nearest_point(p, 6.0 * reach) >= 0:
				b.fear[i] = minf(b.fear[i] + WRITHE_FEAR * (1.5 if reach > 1.0 else 1.0), 1.0)
				n += 1
		_maybe_rout(b)
	return n


## Lightning at `at`: zealots within `radius` are struck down or scattered.
func lightning(at: Vector3, radius: float) -> void:
	for b: Band in bands:
		if b.state == "home":
			continue
		var pos := zealot_positions(b)
		var hit := false
		for i in b.size():
			var d := WorldLayout.flat_distance(pos[i], at)
			if d < radius * 2.5:
				b.fear[i] = minf(b.fear[i] + (0.8 if d < radius else 0.35), 1.0)
				hit = true
		if hit:
			_maybe_rout(b)
	if _main.threats != null:
		_main.threats.lightning(at, radius)


## Frightens zealots within `radius` of `at` by `amount` (the evolutions' powers). Returns how many.
func frighten_at(at: Vector3, radius: float, amount: float) -> int:
	var n := 0
	for b: Band in bands:
		if b.state == "home" or _far(b):
			continue  # Gone, or still far off on the long road.
		var pos := zealot_positions(b)
		var hit := false
		var grit := GUARD_GRIT if b.kind == "guard" else 1.0
		for i in b.size():
			if WorldLayout.flat_distance(pos[i], at) < radius:
				if b.fear[i] < 0.9:
					n += 1  # Counted only while they still fight.
				b.fear[i] = minf(b.fear[i] + amount * grit, 1.0)
				hit = true
		if hit:
			_maybe_rout(b)
	if _main.threats != null:  # Deer, boars, bandits, woodsmen: the same powers and wardens drive them off.
		n += _main.threats.frighten_at(at, radius, amount)
	return n


## The nearest zealot within `max_d` of `at` that is near enough to be met (on the last stretch
## of road, at the trunk, cleansing, or guarding the close), or Vector3.INF. `unbroken` skips
## those already too frightened to fight.
func nearest_zealot(at: Vector3, max_d: float, unbroken := false) -> Vector3:
	var best := Vector3.INF
	var best_d := max_d
	for b: Band in bands:
		if b.state == "home" or _far(b):
			continue
		var pos := zealot_positions(b)
		for i in pos.size():
			if unbroken and b.fear[i] >= 0.9:
				continue  # Already broken: look past them.
			var p := pos[i]
			var d := WorldLayout.flat_distance(p, at)
			if d < best_d:
				best_d = d
				best = p
	if _main.threats != null:
		var other: Vector3 = _main.threats.nearest(at, best_d, unbroken)
		if other != Vector3.INF:
			best = other
	return best


## Whether raiders are in (or on the last stretch into) town `id`.
func raiding(id: String) -> bool:
	for b: Band in bands:
		if b.kind == "raid" and b.town.get("id", "") == id and b.state != "home" and not _far(b):
			return true
	return false


## Still on the long, unseen part of the road.
static func _far(b: Band) -> bool:
	return b.kind in ["crusade", "raid"] and b.state == "go" and b.s < b.length() - NEAR


func _maybe_rout(b: Band) -> void:
	var total := 0.0
	for f in b.fear:
		total += f
	if b.kind == "guard":
		if b.size() > 0 and total / b.size() > ROUT and not fallen:
			_fall()
		return
	if b.size() > 0 and total / b.size() > ROUT:
		if b.kind == "cleanse":
			if b.state != "home":
				_cleanse_clock = -CLEANSE_SHAKEN  # It takes the close a while to find more brave men.
			_go_home(b, "The cleansers broke and ran back to the cathedral close.")
		else:
			_go_home(b, "The raiders broke and ran from %s!" % b.town["name"] if b.kind == "raid" else "The zealots broke and ran!")


## True if any root has reached the capital (checks only new roots, from the roots' grow log).
func _roots_in_city() -> bool:
	var roots: RootNetwork = _main.roots
	var c: Vector2 = _capital["pos"]
	var r: float = float(_capital["radius"])
	var soil: Soil = _main.soil
	if _resets == -1 or roots.reloads != _reloads:
		# First look (a new game or a loaded save): every root cell.
		_resets = roots.resets
		_reloads = roots.reloads
		_log = roots.grow_log.size()
		for id: int in roots.cell_lengths:
			var p := soil.cell_center(id)
			if Vector2(p.x, p.z).distance_to(c) < r:
				return true
		return false
	if roots.resets != _resets or roots.grow_log.size() < _log:
		# Cut or died back: nothing new reached the city except what grew since.
		_resets = roots.resets
		_log = 0
	var log := roots.grow_log
	for li in range(_log, log.size()):
		var p := soil.cell_center(log[li])
		if Vector2(p.x, p.z).distance_to(c) < r:
			_log = li + 1
			return true
	_log = log.size()
	return false


## The root point in the capital nearest the cathedral that no wardens stand near, or INF.
func _city_root() -> Vector2:
	var c: Vector2 = _capital["pos"]
	var r: float = float(_capital["radius"])
	var best := Vector2.INF
	var best_d := INF
	var pts: PackedVector3Array = _main.roots.points
	var guards := PackedVector2Array()
	if _main.wardens != null:
		for wb in _main.wardens.bands:
			if wb.state != "travel":
				guards.append(Vector2(wb.pos.x, wb.pos.z))
	for i in range(1, pts.size()):
		var q := Vector2(pts[i].x, pts[i].z)
		if q.distance_to(c) < r:
			var guarded := false
			for g in guards:
				if g.distance_to(q) < CLEANSE_SHY:
					guarded = true
					break
			if guarded:
				continue
			var d := q.distance_squared_to(_seat)
			if d < best_d:
				best_d = d
				best = q
	return best


# --- The crusade's road -------------------------------------------------------------------------

## A route still being worked out must finish before the game closes (its thread uses the roads).
func _exit_tree() -> void:
	if _route_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_route_task)
		_route_task = -1
	if _raid_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_raid_task)
		_raid_task = -1


func _start_route() -> void:
	if _route_task < 0 and _route.is_empty():
		_route_task = WorkerThreadPool.add_task(_build_route)


func _route_ready() -> bool:
	if _route_task >= 0 and WorkerThreadPool.is_task_completed(_route_task):
		WorkerThreadPool.wait_for_task_completion(_route_task)
		_route_task = -1
	return not _route.is_empty()


## Waits for the road to be worked out (tests).
func finish_route() -> void:
	if _route_task < 0 and _route.is_empty():
		_start_route()
	if _route_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_route_task)
		_route_task = -1


## Shortest way by road from the capital to Thornwick's road, then down the valley road to the
## trunk. Runs on a worker thread (road lookups can roll many settlements).
func _build_route() -> void:
	var found := _road_path(Roads.THORNWICK, _main.terrain.heights.roads.thornwick["pos"])
	var out: PackedVector2Array = found[0]
	if out.is_empty():
		# No road found: march straight across country.
		out = PackedVector2Array([_capital["pos"], Vector2(WorldLayout.ROAD[0].x, WorldLayout.ROAD[0].z)])
		_route_from = "the east"
	else:
		_route_from = found[1]
	out.insert(0, _seat)
	# Down the valley road toward the tree, then across to the trunk.
	for i in range(1, 4):
		var q: Vector3 = WorldLayout.ROAD[i]
		out.append(Vector2(q.x, q.z))
	out.append(Vector2(-4.0, -4.0))
	_route = out


## The road from the cathedral to the town a raid is for, ending in its market (worker thread).
func _build_raid_route() -> void:
	var town := with_spot(_raid_town, _main.terrain.heights)
	var goal: Vector2 = town["spot"]
	var found := _road_path(town["id"], town["pos"])
	var out: PackedVector2Array = found[0]
	if out.is_empty():
		out = PackedVector2Array([_capital["pos"]])
	out.insert(0, _seat)
	if out[out.size() - 1].distance_to(goal) > 1.0:
		out.append(goal)
	_raid_route = out
	_raid_town = town


## A copy of settlement `s` with "spot" (world x, z of its market or green, where raiders gather)
## and "spot_r" (that square's radius).
static func with_spot(s: Dictionary, heights) -> Dictionary:
	var town := s.duplicate()
	var c: Vector2 = s["pos"]
	town["spot"] = c
	town["spot_r"] = 10.0
	var plan := TownPlan.make(s, heights)
	if plan != null and not plan.squares.is_empty():
		town["spot"] = c + (plan.squares[0][0] as Vector2)
		town["spot_r"] = maxf(float(plan.squares[0][1]), 6.0)
	return town


## Shortest way by road (A* over Roads.links_of) from the capital to settlement `goal_id` at
## `goal_pos`: [path, name of the last place passed before it], or [empty, ""] if none.
func _road_path(goal_id: String, goal_pos: Vector2) -> Array:
	var roads: Roads = _main.terrain.heights.roads
	var dist := {_capital["id"]: 0.0}
	var prev := {}  ## id -> [previous settlement, path from it]
	var nodes := {_capital["id"]: _capital}
	var done := {}
	var goal := ""
	for step in 3000:
		var best := ""
		var best_d := INF
		for id in dist:
			if done.has(id):
				continue
			var f: float = dist[id] + (nodes[id]["pos"] as Vector2).distance_to(goal_pos)  # A*: roads never beat a straight line.
			if f < best_d:
				best_d = f
				best = id
		if best == "":
			break
		if best == goal_id:
			goal = best
			break
		best_d = dist[best]
		done[best] = true
		for l in roads.links_of(nodes[best]):
			var o: Dictionary = l[0]
			var path: PackedVector2Array = l[1]
			var d: float = best_d + Crowds._running(path)[path.size() - 1]
			if d < dist.get(o["id"], INF):
				dist[o["id"]] = d
				prev[o["id"]] = [nodes[best], path]
				nodes[o["id"]] = o
	var out := PackedVector2Array()
	var from := ""
	if goal == "":
		return [out, from]
	var chain := []
	var id := goal
	while prev.has(id):
		chain.push_front(prev[id][1])
		if from == "" and prev[id][0]["id"] != goal_id:
			from = prev[id][0]["name"]
		id = prev[id][0]["id"]
	for path: PackedVector2Array in chain:
		for q in path:
			if out.is_empty() or out[out.size() - 1].distance_to(q) > 0.5:
				out.append(q)
	return [out, from]


# --- Where the zealots are, and drawing them ------------------------------------------------------

## World positions of a band's zealots (y on the ground).
func zealot_positions(b: Band) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := b.size()
	if b.state == "burn":
		var tree: TreeState = _main.tree
		var r := maxf(3.0, tree.height * 0.08 + 2.0)
		for i in n:
			var a := TAU * i / n + 0.4
			var back := 2.5 if b.fear[i] >= 0.9 else 0.0
			out.append(_ground(Vector2(cos(a), sin(a)) * (r + back)))
		return out
	if b.state == "ravage":  # Scattered round the market, torches out; the broken hang back.
		var c: Vector2 = b.town.get("spot", b.town["pos"])
		var sr: float = minf(b.town.get("spot_r", 10.0), 16.0)
		for i in n:
			var a := TAU * float(i) / n + 0.3 * sin(b.clock * 0.2 + i)
			var r := sr * (0.45 + 0.2 * float(i % 3)) + (8.0 if b.fear[i] >= 0.9 else 0.0)
			out.append(_ground(c + Vector2(cos(a), sin(a)) * r))
		return out
	if b.state == "hold":  # Ranks on the cathedral steps, facing the market; the broken shrink aside.
		var f: Vector2 = _close["front"]
		var u := Vector2(f.y, -f.x)
		var c: Vector2 = _close["centre"]
		var cols := 4
		for i in n:
			var col := float(i % cols) - (cols - 1) * 0.5
			var row := float(i / cols)
			var aside := signf(col) * 10.0 if b.fear[i] >= 0.9 else 0.0
			out.append(_ground(c + u * (col * 5.0 + aside) + f * (_close["size"].y * 0.5 + 5.0 + row * 4.0)))
		return out
	var dir := 1.0 if b.state == "go" else -1.0
	for i in n:
		var s := clampf(b.s - dir * (i / 2) * SPACING, 0.0, b.length())
		var at := Crowds._at(b.route, b.cum, s)
		var side := Vector2(-at[1].y, at[1].x) * (0.7 if i % 2 == 0 else -0.7)
		out.append(_ground(at[0] + side))
	return out


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, _main.terrain.height_at(p.x, p.y), p.y)


func _process(_delta: float) -> void:
	if _main == null:
		return
	var used := 0
	var lights := 0
	var t := Time.get_ticks_msec() * 0.001
	var burning := false
	var fires := 0
	for b: Band in bands:
		if _far(b):
			continue  # Still on the long road.
		var holding := b.state == "hold"
		if b.state == "burn":
			burning = true
		var pos := zealot_positions(b)
		if b.state == "ravage":  # Small fires where they've been, round the market.
			for i in mini(b.size(), _town_fire.get_child_count()):
				if b.fear[i] >= 0.9 or not _main.perception.sees(pos[i]):
					continue
				var f: MeshInstance3D = _town_fire.get_child(fires)
				fires += 1
				var sp: Vector2 = b.town.get("spot", b.town["pos"])
				var o := (Vector2(pos[i].x, pos[i].z) - sp).normalized() * 1.6
				f.visible = true
				f.position = _ground(Vector2(pos[i].x, pos[i].z) + o)
				var sc := 7.0 + sin(t * 9.0 + i * 1.7) * 1.5
				f.scale = Vector3(sc, sc * (1.2 + sin(t * 13.0 + i) * 0.3), sc)
		var lit := false
		for i in b.size():
			var p: Vector3 = pos[i]
			if not _main.perception.sees(p):
				continue
			var v := _view(used)
			used += 1
			v.visible = true
			v.position = p
			var ahead: Vector3 = pos[maxi(i - 2, 0)] if b.state != "burn" else Vector3.ZERO
			var face := Vector2(ahead.x - p.x, ahead.z - p.z)
			if holding:
				face = _close["front"]
			elif b.state == "ravage":
				var c: Vector2 = b.town.get("spot", b.town["pos"])
				face = Vector2(p.x - c.x, p.z - c.y)  # Outward, torches to the houses.
			if b.state == "home":
				face = -face
			if face.length_squared() > 0.01:
				v.rotation.y = atan2(face.x, face.y)
			v.position.y += absf(sin(t * 8.0 + i)) * 0.05
			if not lit:
				lit = true
				var l := _light(lights)
				lights += 1
				l.visible = true
				l.position = p + Vector3(0, 2.2, 0)
				l.light_energy = 2.4 + sin(t * 17.0 + i) * 0.4
	for k in range(used, _views.size()):
		_views[k].visible = false
	for k in range(lights, _lights.size()):
		_lights[k].visible = false
	for k in range(fires, _town_fire.get_child_count()):
		_town_fire.get_child(k).visible = false
	_fire.visible = burning and _main.perception.sees(Vector3.ZERO)
	if _fire.visible:
		var r := maxf(1.0, _main.tree.height * 0.05)
		_fire.position = _ground(Vector2.ZERO)
		for k in 6:
			var f: MeshInstance3D = _fire.get_child(k)
			var a := TAU * k / 6.0
			f.position = Vector3(cos(a) * r, 0, sin(a) * r)
			var s := 4.0 + sin(t * 9.0 + k * 1.7) * 1.0
			f.scale = Vector3(s, s * (1.2 + sin(t * 13.0 + k) * 0.3), s)
		_fire_light.position = Vector3(0, 2.0, 0)
		_fire_light.light_energy = 4.0 + sin(t * 11.0) * 1.0


func _view(i: int) -> Node3D:
	while _views.size() <= i:
		var root := Node3D.new()
		var body := MeshInstance3D.new()
		body.mesh = _body_mesh
		body.material_override = VillagerView.shared_material()
		root.add_child(body)
		var flame := MeshInstance3D.new()
		flame.mesh = _flame_mesh
		flame.material_override = _flame_material()
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flame.position = Vector3(0.28, 1.72, 0.12)
		flame.scale = Vector3.ONE * 1.6
		root.add_child(flame)
		add_child(root)
		_views.append(root)
	return _views[i]


func _light(i: int) -> OmniLight3D:
	while _lights.size() <= i:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.6, 0.25)
		l.omni_range = 10.0
		l.shadow_enabled = false
		add_child(l)
		_lights.append(l)
	return _lights[i]


## A zealot: a hooded purple robe with a gold cord, the right arm raised with a torch.
static func _zealot_mesh() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.jitter = 0.03
	var robe := TownKit.CHURCH_PURPLE
	var hood := robe.darkened(0.25)
	var skin := Color(0.85, 0.68, 0.55)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for x: float in [-0.08, 0.08]:
		kit.box(Vector3(x, 0.04, 0.03), Vector3(0.11, 0.08, 0.2), Color(0.15, 0.1, 0.07))
	kit.cylinder(Vector3(0, 0.06, 0), 0.24, 1.04, robe, 8, 0.17)
	kit.cylinder(Vector3(0, 0.72, 0), 0.2, 0.05, TownKit.CHURCH_GOLD, 8, 0.19)  # Cord.
	kit.cylinder(Vector3(0, 1.08, 0), 0.17, 0.08, robe.darkened(0.06), 8, 0.1)
	kit.tube(Vector3(-0.2, 1.08, 0), Vector3(-0.25, 0.76, 0.08), 0.06, 0.05, robe.darkened(0.08), 5)
	kit.tube(Vector3(0.2, 1.08, 0), Vector3(0.28, 1.4, 0.12), 0.06, 0.05, robe.darkened(0.08), 5)  # Raised arm.
	kit.tube(Vector3(0.28, 1.25, 0.12), Vector3(0.28, 1.72, 0.12), 0.03, 0.025, Color(0.35, 0.22, 0.12), 5)  # Torch.
	var head := Vector3(0, 1.31, 0)
	kit.ico(head, Vector3(0.12, 0.135, 0.125), skin, rng, 0.03)
	kit.ico(head + Vector3(0, 0.04, -0.03), Vector3(0.16, 0.17, 0.16), hood, rng, 0.04)  # Hood.
	kit.cylinder(Vector3(0, 1.0, -0.12), 0.12, 0.2, hood, 6, 0.16)
	return kit.commit()


static func _flame() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.cylinder(Vector3(0, 0, 0), 0.09, 0.22, Color(1.0, 0.55, 0.12), 6, 0.0)
	kit.cylinder(Vector3(0, 0, 0), 0.05, 0.14, Color(1.0, 0.9, 0.45), 5, 0.0)
	return kit.commit()


static var _flame_mat: StandardMaterial3D
static func _flame_material() -> StandardMaterial3D:
	if _flame_mat == null:
		_flame_mat = StandardMaterial3D.new()
		_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flame_mat.vertex_color_use_as_albedo = true
		_flame_mat.albedo_color = Color(1.6, 1.3, 1.0)
	return _flame_mat


# --- Saving ----------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"active": active, "crusades": crusades, "next": next_crusade - _main.sim_time, "recruits": recruits,
		"fallen": fallen, "next_raid": next_raid - _main.sim_time if next_raid >= 0.0 else -1.0}


func from_dict(d: Dictionary) -> void:
	active = bool(d.get("active", false))
	crusades = int(d.get("crusades", 0))
	recruits = int(d.get("recruits", 0))
	fallen = bool(d.get("fallen", false))
	var nr := float(d.get("next_raid", -1.0))
	next_raid = _main.sim_time + nr if nr >= 0.0 else -1.0
	if _main.towns != null:
		_main.towns.set_seat_fallen(fallen)
	next_crusade = _main.sim_time + float(d.get("next", FIRST_CRUSADE))
	bands.clear()
	_resets = -1  # Look at every root again.
	if active:
		_start_route()
