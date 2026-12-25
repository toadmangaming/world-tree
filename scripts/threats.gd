class_name Threats
extends Node3D
## The threat ladder: trouble that comes to the tree long before the church does, a little worse at
## each size, so there is always something to deal with.
##
##   deer        1.5 m to 10 m. One or two deer browse the young leaves: energy and a
##               little health. One Writhe sends them bounding off.
##   gatherers   From 3 m. Strangers off the road hack at the trunk for firewood. Two Writhes.
##   boars       Sapling (4 m). A sounder of boars roots up the soil for grubs, tearing out patches
##               of your roots one after another.
##   bandits     Young Tree (12 m). Outlaws camp by the road beside you, dig a fire pit through your
##               roots and cut your branches for their fire, for days if left alone. Drive them off
##               and they leave their stolen grain to rot into your soil.
##   surveyor    18 m. The lord's surveyor marks your trunk for timber. Frighten him off and he calls
##               you cursed. Let him go and a timber crew of six woodsmen comes a day later.
##   woodsmen    The timber crew: they chop hard and are slow to scare.
##   witch-hunter  Elder Tree (30 m), before the church wakes. A witch-hunter and his followers come
##               with torches to burn you, a taste of what the church will do. Rain puts the fire out.
##
## Only one comes at a time. The first comes about three minutes in; after each one leaves the next
## comes 2.5 to 4 minutes later. A kind the tree hasn't met yet comes first, as soon as it can.
##
## They are fought with what the tree already has: Writhe frightens anyone near the trunk or a root,
## lightning scatters them, and the Church forwards frighten_at / nearest so the evolutions' powers
## and the tree's wardens fight them exactly as they fight zealots. Each band breaks and runs when
## its average fear passes ROUT. Bands aren't saved, only the schedule.

signal message(text: String)
signal banner(text: String)
signal roots_lost(meters: float)

const FIRST := 180.0  ## Game seconds before the first threat can come.
const GAP := Vector2(150.0, 240.0)  ## Game seconds between one leaving and the next arriving.
const ROUT := 0.6
const CALM := 0.004  ## Per second: how fast fear fades while they stay.
const WRITHE_FEAR := 0.35  ## What one Writhe does to a villager; each kind's grit scales it.
const CREW_DELAY := 320.0  ## The timber crew comes a game day after the surveyor goes home unharmed.
const SPACING := 1.6

## Who they are. min_h / max_h: tree heights they come at. grit: how much of each fright they feel.
## stay: game seconds they keep at it. walk: m/s.
const KINDS := {
	"deer": {"name": "Deer", "min_h": 1.5, "max_h": 10.0, "size": [1, 2], "grit": 2.0, "stay": 90.0, "walk": 1.6,
		"animal": true},
	"gatherers": {"name": "Firewood gatherers", "min_h": 3.0, "max_h": INF, "size": [2, 3], "grit": 1.0, "stay": 80.0,
		"walk": 1.3, "animal": false},
	"boars": {"name": "Wild boars", "min_h": 4.0, "max_h": INF, "size": [3, 4], "grit": 0.8, "stay": 120.0, "walk": 1.8,
		"animal": true},
	"bandits": {"name": "Bandits", "min_h": 12.0, "max_h": INF, "size": [5, 6], "grit": 0.5, "stay": 480.0, "walk": 1.4,
		"animal": false},
	"surveyor": {"name": "The lord's surveyor", "min_h": 18.0, "max_h": INF, "size": [3, 3], "grit": 0.8, "stay": 45.0,
		"walk": 1.3, "animal": false},
	"woodsmen": {"name": "Timber crew", "min_h": INF, "max_h": INF, "size": [6, 6], "grit": 0.6, "stay": 220.0, "walk": 1.4,
		"animal": false},
	"hunter": {"name": "Witch-hunter", "min_h": 30.0, "max_h": INF, "size": [5, 5], "grit": 0.55, "stay": 300.0, "walk": 1.5,
		"animal": false},
}
const ORDER := ["deer", "gatherers", "boars", "bandits", "surveyor", "hunter"]  ## The ladder, for first visits.

## What each does while at work, per member per second.
const DEER_EAT := 0.15  ## Energy.
const DEER_HURT := 0.05
const CHOP_HURT := 0.18  ## Gatherers.
const CHOP_SAP := 0.3
const BOAR_EVERY := 12.0  ## Seconds between patches of root torn up.
const BOAR_RADIUS := 2.5
const BOAR_MAX_BITE := 12.0  ## Meters of root one patch may cost; past that they nibble only the tip.
const BANDIT_HURT := 0.05
const BANDIT_PIT := 4.0  ## Meters of root dug out for the fire pit.
const BANDIT_GRAIN := 60.0  ## Nutrients left behind when they're driven off.
const CREW_HURT := 0.16
const HUNTER_BURN := 0.3  ## Like a zealot's torch.

## One band of trouble.
class Band:
	var kind := ""
	var route := PackedVector2Array()  ## From where they come in to where they work.
	var cum := PackedFloat32Array()
	var s := 0.0
	var state := "go"  ## go, work, home
	var fear := PackedFloat32Array()
	var clock := 0.0  ## Seconds at work.
	var tick := 0.0
	var spot := Vector2.ZERO  ## Where they work (boars move it from root to root).
	var routed := false
	var said := {}

	func length() -> float:
		return cum[cum.size() - 1]

	func size() -> int:
		return fear.size()

var bands: Array = []
var next_at := FIRST  ## Game time the next threat may come.
var met := {}  ## Kinds the tree has already met.
var crew_at := -1.0  ## Game time the timber crew comes (-1: none due).
var last_kind := ""
var driven_off := 0  ## Bands that broke and ran, for the goals.

var _main
var _rng := RandomNumberGenerator.new()
var _meshes := {}  ## kind -> ArrayMesh
var _views := {}  ## kind -> Array of MeshInstance3D
var _fire := MeshInstance3D.new()  ## The bandits' campfire, or the witch-hunter's fire at the trunk.
var _fire_light := OmniLight3D.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 777
	for k in KINDS:
		_meshes[k] = _mesh_for(k)
		_views[k] = []
	_fire.mesh = Church._flame()
	_fire.material_override = Church._flame_material()
	_fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fire.visible = false
	add_child(_fire)
	_fire_light.light_color = Color(1.0, 0.55, 0.2)
	_fire_light.omni_range = 14.0
	_fire_light.visible = false
	add_child(_fire_light)


# --- Schedule --------------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	var t: float = _main.sim_time
	for b: Band in bands.duplicate():
		_step_band(b, delta)
	if crew_at >= 0.0 and t >= crew_at and bands.is_empty():
		crew_at = -1.0
		_send("woodsmen")
		return
	if not bands.is_empty() or t < next_at:
		return
	var kind := pick_kind()
	if kind == "":
		next_at = t + 20.0  # Nothing can come yet; look again soon.
		return
	_send(kind)


## The kind of trouble that comes next: the first rung of the ladder the tree hasn't met yet, if it
## is tall enough for it; otherwise any it is tall enough for, not the same as last time if possible.
func pick_kind() -> String:
	var h: float = _main.tree.height
	var open := []
	for k in ORDER:
		if not _can_come(k, h):
			continue
		if not met.has(k):
			return k
		open.append(k)
	if open.is_empty():
		return ""
	if open.size() > 1:
		open.erase(last_kind)
	if open.has("gatherers") and _main.seasons.index() == Seasons.WINTER and _rng.randf() < 0.5:
		return "gatherers"  # Cold hearths send people out for wood.
	return open[_rng.randi() % open.size()]


func _can_come(kind: String, h: float) -> bool:
	var d: Dictionary = KINDS[kind]
	if h < float(d["min_h"]) or h >= float(d["max_h"]):
		return false
	if kind == "hunter" and _main.church != null and _main.church.active:
		return false  # The church itself is at war with the tree now.
	if kind == "surveyor" and crew_at >= 0.0:
		return false
	return true


## Sends a band of `kind` (also used by tests).
func send(kind: String) -> Band:
	return _send(kind)


func _send(kind: String) -> Band:
	var d: Dictionary = KINDS[kind]
	var b := Band.new()
	b.kind = kind
	var sz: Array = d["size"]
	b.fear.resize(_rng.randi_range(int(sz[0]), int(sz[1])))
	b.route = _route_for(b)
	b.cum = Crowds._running(b.route)
	bands.append(b)
	last_kind = kind
	var first := not met.has(kind)
	met[kind] = true
	var tell := _coming_text(b)
	if first and kind != "deer":
		banner.emit(tell[0])
	message.emit(tell[1])
	return b


func _coming_text(b: Band) -> Array:
	var n := b.size()
	match b.kind:
		"deer":
			return ["Deer", "%s out of the trees, nosing toward your tender leaves." % ("A deer steps" if n == 1 else "Two deer step")]
		"gatherers":
			return ["Firewood gatherers", "%d strangers leave the road with hatchets and sacks. They want your branches for their fires." % n]
		"boars":
			return ["Wild boars", "You feel snuffling in the earth: %d wild boars are coming to root up the soil for grubs, and your roots with it." % n]
		"bandits":
			return ["Bandits on the road", "%d bandits are making camp on the road beside you. They'll want firewood, and they'll dig a fire pit right through your roots." % n]
		"surveyor":
			return ["The lord's surveyor", "A surveyor and two guards are coming from the road with a measuring rod. The lord wants to know how much timber you are."]
		"woodsmen":
			return ["The timber crew", "The surveyor's mark has brought a timber crew: six woodsmen with felling axes and a saw, coming for your trunk."]
		"hunter":
			return ["A witch-hunter", "A witch-hunter in a black hat comes with %d followers and torches. He has heard what you are." % (n - 1)]
	return ["", ""]


## Where a band comes in from and where it works.
func _route_for(b: Band) -> PackedVector2Array:
	var tree_r := _ring_radius()
	var line := PackedVector2Array()
	if KINDS[b.kind]["animal"]:
		var target := Vector2.ZERO
		if b.kind == "boars":
			target = _root_spot(Vector2.ZERO, 40.0)
		var a := _rng.randf() * TAU
		var from := target + Vector2(cos(a), sin(a)) * 110.0
		var end := target
		if b.kind == "deer":
			end = (from - target).normalized() * (tree_r + 0.8)  # At the leaves, not in the trunk.
		b.spot = target
		line.append(from)
		line.append(end)
		return line
	# People come along the road from one end or the other, then cross to the tree.
	var s0 := WorldLayout.road_closest_s(Vector3.ZERO)
	var dir := 1.0 if _rng.randf() < 0.5 else -1.0
	var far := clampf(s0 + dir * 90.0, 0.0, WorldLayout.road_length())
	var near := WorldLayout.road_point(s0)
	var from3 := WorldLayout.road_point(far)
	line.append(Vector2(from3.x, from3.z))
	line.append(Vector2(near.x, near.z))
	var n2 := Vector2(near.x, near.z)
	if b.kind == "bandits":  # Camp just off the road, on the tree's side.
		var camp := n2 + (-n2).normalized() * 8.0
		b.spot = camp
		line.append(camp)
	else:
		b.spot = Vector2.ZERO
		line.append(n2.normalized() * (tree_r + 1.5))
	return line


func _ring_radius() -> float:
	return maxf(2.5, _main.tree.height * 0.08 + 2.0)


## A root tip (a point nothing grows from) within `radius` of `c` where tearing up BOAR_RADIUS of
## earth loses the least root, so boars chew the ends of roots rather than cutting a main root and
## everything beyond it. `c` itself if there are no roots there.
func _root_spot(c: Vector2, radius: float) -> Vector2:
	var roots: RootNetwork = _main.roots
	var n := roots.points.size()
	if n <= 1:
		return c
	var parent_of := PackedByteArray()
	parent_of.resize(n)
	for i in range(1, n):
		parent_of[roots.parents[i]] = 1
	var best := c
	var best_loss := INF
	var tried := 0
	for attempt in 60:
		var i := 1 + _rng.randi() % (n - 1)
		var p: Vector3 = roots.points[i]
		var q := Vector2(p.x, p.z)
		if parent_of[i] == 1 or q.distance_to(c) > radius or q.length() <= BOAR_RADIUS + 2.0:
			continue
		var loss := loss_if_cut(q, BOAR_RADIUS)
		if loss < best_loss:
			best_loss = loss
			best = q
		tried += 1
		if tried >= 8:
			break
	return best


## Meters of root RootNetwork.cut_area would remove at `center` (the same rule, without cutting).
func loss_if_cut(center: Vector2, radius: float) -> float:
	var roots: RootNetwork = _main.roots
	var n := roots.points.size()
	var removed := PackedByteArray()
	removed.resize(n)
	var lost := 0.0
	for i in range(1, n):
		var p := roots.points[i]
		if Vector2(p.x - center.x, p.z - center.y).length() < radius or removed[roots.parents[i]] == 1:
			removed[i] = 1
			lost += roots.points[roots.parents[i]].distance_to(p)
	return lost


# --- Bands -----------------------------------------------------------------------------------------

func _step_band(b: Band, delta: float) -> void:
	var d: Dictionary = KINDS[b.kind]
	var tree: TreeState = _main.tree
	match b.state:
		"go":
			b.s = minf(b.s + float(d["walk"]) * delta, b.length())
			if b.s >= b.length():
				_arrive(b)
		"work":
			b.clock += delta
			for i in b.size():
				b.fear[i] = maxf(b.fear[i] - CALM * delta, 0.0)
			_work(b, delta, tree)
			if b.state == "work" and b.clock >= float(d["stay"]):
				_done(b)
		"home":
			var speed := float(d["walk"]) * (2.2 if b.routed else 1.0)
			b.s -= speed * delta
			if b.s <= 0.0:
				bands.erase(b)
				next_at = maxf(next_at, _main.sim_time + _rng.randf_range(GAP.x, GAP.y))


func _arrive(b: Band) -> void:
	b.state = "work"
	b.tick = 0.0
	match b.kind:
		"deer":
			message.emit("The deer are stripping your leaves. Writhe your roots to send them off.")
		"gatherers":
			message.emit("The strangers are hacking at your branches!")
		"boars":
			message.emit("The boars are tearing at the earth over your roots. Writhe to drive them off.")
			b.tick = BOAR_EVERY * 0.5
		"bandits":
			var lost: float = _main.roots.cut_area(Vector3(b.spot.x, 0, b.spot.y), BANDIT_PIT, _main.offshoots)
			if lost > 0.0:
				roots_lost.emit(lost)
			message.emit("The bandits dug a fire pit through %.0f m of your roots and are cutting your branches for it." % lost
				if lost > 0.5 else "The bandits made camp and are cutting your branches for their fire.")
		"surveyor":
			message.emit("The surveyor is measuring your trunk and painting a red ring on your bark. Frighten him off before he goes home with it.")
		"woodsmen":
			banner.emit("Woodsmen are felling you!")
			message.emit("The timber crew has started on your trunk. Writhe, lightning or your wardens can stop them.")
		"hunter":
			banner.emit("The witch-hunter is burning you!")
			message.emit("The witch-hunter's men put their torches to your bark. Rain, Writhe or lightning can drive them off.")


func _work(b: Band, delta: float, tree: TreeState) -> void:
	var n := float(_standing(b))
	if n <= 0.0:
		return
	var bark := 1.0 - 0.4 * tree.skills.level("ironbark")
	match b.kind:
		"deer":
			if tree.height >= float(KINDS["deer"]["max_h"]):
				_done(b)  # Grown out of their reach.
				return
			tree.energy = maxf(tree.energy - DEER_EAT * n * delta, 0.0)
			tree.hurt(DEER_HURT * n * delta)
		"gatherers":
			tree.energy = maxf(tree.energy - CHOP_SAP * n * delta, 0.0)
			tree.hurt(CHOP_HURT * n * bark * delta)
		"boars":
			b.tick += delta
			if b.tick >= BOAR_EVERY:
				b.tick = 0.0
				var r := BOAR_RADIUS * minf(n / 3.0, 1.2)
				if loss_if_cut(b.spot, r) > BOAR_MAX_BITE:
					r = 0.8  # Only the very tip: they won't dig up a main root.
				var lost: float = _main.roots.cut_area(Vector3(b.spot.x, 0, b.spot.y), r, _main.offshoots)
				if lost > 0.0:
					roots_lost.emit(lost)
					if lost > 0.5:
						message.emit("The boars tore up %.0f m of your roots." % lost)
				# On to the next patch: they follow the roots.
				var nxt := _root_spot(b.spot, 14.0)
				if nxt != b.spot:
					b.route = PackedVector2Array([b.route[0], b.spot, nxt])
					b.cum = Crowds._running(b.route)
					b.s = b.length()
					b.spot = nxt
		"bandits":
			tree.hurt(BANDIT_HURT * n * bark * delta)
		"surveyor":
			pass  # He only measures. What matters is whether he goes home.
		"woodsmen":
			tree.hurt(CREW_HURT * n * bark * delta)
			tree.energy = maxf(tree.energy - 0.2 * n * delta, 0.0)
		"hunter":
			if _main.raining:
				_flee(b, "The rain put out the witch-hunter's torches. He curses you and goes, but he'll tell the church.")
				return
			tree.hurt(HUNTER_BURN * n * bark * delta)
	if tree.broken or tree.health <= 1.0:
		_done(b)


## They finish and go home on their own.
func _done(b: Band) -> void:
	if b.state == "home":
		return
	b.state = "home"
	match b.kind:
		"deer":
			message.emit("The deer have eaten their fill and wander back into the trees.")
		"gatherers":
			message.emit("The strangers shoulder their sacks of your branches and walk back to the road.")
		"boars":
			message.emit("The boars trot off, full of grubs.")
		"bandits":
			message.emit("The bandits break camp and move on down the road.")
		"surveyor":
			crew_at = _main.sim_time + CREW_DELAY
			message.emit("The surveyor rolls up his chart and leaves. The lord will send a timber crew within the day.")
		"woodsmen":
			message.emit("The woodsmen give up for now, their axes blunt on your bark.")
		"hunter":
			message.emit("The witch-hunter leaves, swearing to bring the church down on you.")


## They break and run.
func _flee(b: Band, text: String) -> void:
	if b.state == "home":
		return
	b.state = "home"
	b.routed = true
	driven_off += 1
	message.emit(text)
	var tree: TreeState = _main.tree
	match b.kind:
		"bandits":
			tree.nutrients = minf(tree.nutrients + BANDIT_GRAIN * (1 + tree.stage), tree.nutrient_cap())
			message.emit("They left their stolen grain behind. It rots into the soil and feeds you.")
			if _main.village != null and _main.village.knows_tree:
				_main.village.offerings_made += 2
				message.emit("%s heard you drove the bandits off and leaves you two offerings." % WorldLayout.VILLAGE_NAME)
		"surveyor":
			crew_at = -1.0
		"woodsmen":
			next_at = _main.sim_time + GAP.y * 2.0  # The lord won't find men for a while.


func _rout_text(b: Band) -> String:
	match b.kind:
		"deer":
			return "The deer bolt for the trees!"
		"gatherers":
			return "The strangers drop their hatchets and run for the road!"
		"boars":
			return "The boars squeal and crash off into the undergrowth!"
		"bandits":
			return "The bandits flee their camp, screaming about a demon tree!"
		"surveyor":
			return "The surveyor runs, his chart in the mud. He'll tell the lord you're cursed: no timber crew will come."
		"woodsmen":
			return "The woodsmen throw down their axes and run!"
		"hunter":
			return "The witch-hunter's followers scatter, and he goes after them, cursing your name."
	return "They run!"


func _standing(b: Band) -> int:
	var n := 0
	for f in b.fear:
		if f < 0.9:
			n += 1
	return n


func _maybe_rout(b: Band) -> void:
	if b.state == "home" or b.size() == 0:
		return
	var total := 0.0
	for f in b.fear:
		total += f
	if total / b.size() > ROUT:
		_flee(b, _rout_text(b))


# --- Fighting back (Writhe, lightning, and everything the Church forwards) -------------------------

## Writhe: everyone near the trunk or a root takes a fright. Returns how many.
func writhe(reach: float) -> int:
	var n := 0
	for b: Band in bands:
		if b.state == "home":
			continue
		var grit := float(KINDS[b.kind]["grit"])
		var pos := positions(b)
		for i in b.size():
			var p: Vector3 = pos[i]
			if WorldLayout.flat_distance(p, Vector3.ZERO) < 20.0 * reach or _main.roots.nearest_point(p, 6.0 * reach) >= 0:
				b.fear[i] = minf(b.fear[i] + WRITHE_FEAR * grit * (1.5 if reach > 1.0 else 1.0), 1.0)
				n += 1
		_maybe_rout(b)
	return n


func lightning(at: Vector3, radius: float) -> void:
	for b: Band in bands:
		if b.state == "home":
			continue
		var pos := positions(b)
		var hit := false
		for i in b.size():
			var d := WorldLayout.flat_distance(pos[i], at)
			if d < radius * 2.5:
				b.fear[i] = minf(b.fear[i] + (0.8 if d < radius else 0.35), 1.0)
				hit = true
		if hit:
			_maybe_rout(b)


func frighten_at(at: Vector3, radius: float, amount: float) -> int:
	var n := 0
	for b: Band in bands:
		if b.state == "home":
			continue
		var grit := float(KINDS[b.kind]["grit"])
		var pos := positions(b)
		var hit := false
		for i in b.size():
			if WorldLayout.flat_distance(pos[i], at) < radius:
				if b.fear[i] < 0.9:
					n += 1
				b.fear[i] = minf(b.fear[i] + amount * grit, 1.0)
				hit = true
		if hit:
			_maybe_rout(b)
	return n


func nearest(at: Vector3, max_d: float, unbroken := false) -> Vector3:
	var best := Vector3.INF
	var best_d := max_d
	for b: Band in bands:
		if b.state == "home":
			continue
		var pos := positions(b)
		for i in pos.size():
			if unbroken and b.fear[i] >= 0.9:
				continue
			var d := WorldLayout.flat_distance(pos[i], at)
			if d < best_d:
				best_d = d
				best = pos[i]
	return best


## True while any band is still coming or at work.
func busy() -> bool:
	for b: Band in bands:
		if b.state != "home":
			return true
	return false


## One line for the HUD while trouble is here.
func status_line() -> String:
	for b: Band in bands:
		if b.state == "home":
			continue
		var name: String = KINDS[b.kind]["name"]
		var left := _standing(b)
		var doing := "coming" if b.state == "go" else "here"
		return "Threat: %s, %s (%d of %d still bold)" % [name, doing, left, b.size()]
	if crew_at >= 0.0:
		return "A timber crew is on its way"
	return ""


# --- Where they stand, and drawing them ------------------------------------------------------------

func positions(b: Band) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := b.size()
	if b.state == "work":
		var c := b.spot
		var r := 1.6 + n * 0.35
		if b.kind in ["gatherers", "woodsmen", "hunter", "surveyor", "deer"]:
			c = Vector2.ZERO
			r = _ring_radius() + (0.8 if b.kind == "deer" else 0.6)
		for i in n:
			var a := TAU * i / n + 0.5 + (0.15 * sin(b.clock * 0.3 + i) if KINDS[b.kind]["animal"] else 0.0)
			if b.kind == "deer":
				var toward := b.route[b.route.size() - 1].angle()
				a = toward + (float(i) - (n - 1) * 0.5) * 0.5
			var back := 3.0 if b.fear[i] >= 0.9 else 0.0
			out.append(_ground(c + Vector2(cos(a), sin(a)) * (r + back)))
		return out
	var dir := 1.0 if b.state == "go" else -1.0
	for i in n:
		var s := clampf(b.s - dir * (i / 2) * SPACING, 0.0, b.length())
		var at := Crowds._at(b.route, b.cum, s)
		var side := Vector2(-at[1].y, at[1].x) * (0.6 if i % 2 == 0 else -0.6)
		out.append(_ground(at[0] + side))
	return out


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, _main.terrain.height_at(p.x, p.y), p.y)


func _process(_delta: float) -> void:
	if _main == null:
		return
	var used := {}
	for k in KINDS:
		used[k] = 0
	var t := Time.get_ticks_msec() * 0.001
	var fire_at := Vector3.INF
	for b: Band in bands:
		var pos := positions(b)
		if b.state == "work" and b.kind in ["bandits", "hunter"]:
			fire_at = _ground(b.spot) if b.kind == "bandits" else _ground(Vector2.ZERO)
		for i in b.size():
			var p: Vector3 = pos[i]
			if not _main.perception.sees(p):
				continue
			var v := _view(b.kind, used[b.kind])
			used[b.kind] += 1
			v.visible = true
			v.position = p
			var face := Vector2.ZERO
			if b.state == "work":
				var c := Vector2.ZERO if b.kind != "boars" and b.kind != "bandits" else b.spot
				face = c - Vector2(p.x, p.z)
				if b.fear[i] >= 0.9:
					face = -face
			else:
				var at := Crowds._at(b.route, b.cum, clampf(b.s, 0.0, b.length()))
				face = at[1] * (1.0 if b.state == "go" else -1.0)
			if face.length_squared() > 0.0001:
				v.rotation.y = atan2(face.x, face.y)
			var bob := 0.04 if b.state != "work" else 0.02
			v.position.y += absf(sin(t * (9.0 if KINDS[b.kind]["animal"] else 7.0) + i)) * bob
	for k in _views:
		var pool: Array = _views[k]
		for j in range(used[k], pool.size()):
			pool[j].visible = false
	_fire.visible = fire_at != Vector3.INF and _main.perception.sees(fire_at)
	_fire_light.visible = _fire.visible
	if _fire.visible:
		var sc := 6.0 + sin(t * 9.0) * 1.2
		_fire.position = fire_at
		_fire.scale = Vector3(sc, sc * (1.2 + sin(t * 13.0) * 0.3), sc)
		_fire_light.position = fire_at + Vector3(0, 1.5, 0)
		_fire_light.light_energy = 3.0 + sin(t * 11.0) * 0.6


func _view(kind: String, i: int) -> MeshInstance3D:
	var pool: Array = _views[kind]
	while pool.size() <= i:
		var m := MeshInstance3D.new()
		m.mesh = _meshes[kind]
		m.material_override = VillagerView.shared_material()
		add_child(m)
		pool.append(m)
	return pool[i]


## Low-poly bodies, facing +Z, in the game's flat-shaded style.
static func _mesh_for(kind: String) -> ArrayMesh:
	match kind:
		"deer":
			return _beast(Color(0.6, 0.42, 0.26), 1.0, 1.05, true)
		"boars":
			return _beast(Color(0.24, 0.19, 0.16), 0.8, 0.6, false)
		"gatherers":
			return _person(Color(0.52, 0.45, 0.32), Color(0.4, 0.3, 0.2), "hatchet")
		"bandits":
			return _person(Color(0.22, 0.24, 0.2), Color(0.16, 0.16, 0.15), "hood")
		"surveyor":
			return _person(Color(0.62, 0.15, 0.13), Color(0.2, 0.15, 0.1), "rod")
		"woodsmen":
			return _person(Color(0.36, 0.42, 0.25), Color(0.3, 0.22, 0.14), "axe")
		"hunter":
			return _person(Color(0.12, 0.11, 0.12), Color(0.1, 0.1, 0.1), "torch")
	return _person(Color.GRAY, Color.DIM_GRAY, "")


static func _beast(coat: Color, length: float, height: float, antlers: bool) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.jitter = 0.04
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 if antlers else 13
	var leg := coat.darkened(0.35)
	var body_y := height * 0.62
	for x: float in [-0.13, 0.13]:
		for z: float in [-length * 0.32, length * 0.32]:
			kit.tube(Vector3(x, body_y - 0.05, z), Vector3(x, 0.0, z), 0.05, 0.035, leg, 5)
	kit.ico(Vector3(0, body_y, 0), Vector3(0.22, 0.2 if antlers else 0.26, length * 0.5), coat, rng, 0.05)
	if antlers:  # Deer: a long neck, a slim head, ears, small antlers.
		var neck_top := Vector3(0, body_y + 0.42, length * 0.52)
		kit.tube(Vector3(0, body_y + 0.05, length * 0.36), neck_top, 0.09, 0.07, coat, 6)
		kit.ico(neck_top + Vector3(0, 0.02, 0.1), Vector3(0.08, 0.08, 0.16), coat.lightened(0.05), rng, 0.04)
		for x: float in [-0.06, 0.06]:
			kit.tube(neck_top + Vector3(x, 0.06, 0.0), neck_top + Vector3(x * 3.0, 0.3, -0.05), 0.015, 0.01, Color(0.85, 0.8, 0.68), 4)
		kit.ico(Vector3(0, body_y + 0.05, -length * 0.5), Vector3(0.06, 0.06, 0.05), Color(0.95, 0.93, 0.88), rng, 0.02)
	else:  # Boar: a heavy head low at the front, a bristly ridge, tusks.
		var head := Vector3(0, body_y - 0.02, length * 0.55)
		kit.ico(head, Vector3(0.15, 0.16, 0.2), coat.darkened(0.1), rng, 0.05)
		kit.cylinder(head + Vector3(0, -0.04, 0.17), 0.06, 0.06, Color(0.4, 0.3, 0.28), 6)
		for x: float in [-0.07, 0.07]:
			kit.tube(head + Vector3(x, -0.06, 0.16), head + Vector3(x * 1.3, 0.04, 0.24), 0.015, 0.006, Color(0.95, 0.92, 0.82), 4)
		kit.box(Vector3(0, body_y + 0.24, 0), Vector3(0.06, 0.06, length * 0.7), coat.darkened(0.3))
	return kit.commit()


static func _person(tunic: Color, legs: Color, gear: String) -> ArrayMesh:
	var kit := MeshKit.new()
	kit.jitter = 0.03
	var rng := RandomNumberGenerator.new()
	rng.seed = gear.length() + 3
	var skin := Color(0.85, 0.68, 0.55)
	var wood := Color(0.42, 0.28, 0.16)
	var steel := Color(0.7, 0.72, 0.75)
	for x: float in [-0.08, 0.08]:
		kit.box(Vector3(x, 0.04, 0.03), Vector3(0.11, 0.08, 0.2), Color(0.18, 0.12, 0.08))
		kit.tube(Vector3(x, 0.08, 0), Vector3(x, 0.55, 0), 0.06, 0.07, legs, 5)
	kit.cylinder(Vector3(0, 0.5, 0), 0.2, 0.6, tunic, 8, 0.17)
	kit.cylinder(Vector3(0, 0.74, 0), 0.19, 0.05, Color(0.25, 0.18, 0.1), 8)  # Belt.
	kit.tube(Vector3(-0.2, 1.06, 0), Vector3(-0.24, 0.74, 0.06), 0.055, 0.045, tunic.darkened(0.08), 5)
	var head := Vector3(0, 1.3, 0)
	kit.ico(head, Vector3(0.12, 0.135, 0.125), skin, rng, 0.03)
	match gear:
		"hatchet":
			kit.tube(Vector3(0.2, 1.06, 0), Vector3(0.26, 0.8, 0.12), 0.055, 0.045, tunic.darkened(0.08), 5)
			kit.tube(Vector3(0.26, 0.8, 0.12), Vector3(0.26, 1.15, 0.2), 0.02, 0.02, wood, 4)
			kit.box(Vector3(0.26, 1.12, 0.25), Vector3(0.03, 0.1, 0.1), steel)
			kit.box(Vector3(-0.05, 0.85, -0.2), Vector3(0.3, 0.35, 0.15), Color(0.7, 0.62, 0.45))  # Sack.
		"hood":
			kit.tube(Vector3(0.2, 1.06, 0), Vector3(0.28, 0.85, 0.14), 0.055, 0.045, tunic.darkened(0.08), 5)
			kit.tube(Vector3(0.28, 0.82, 0.14), Vector3(0.28, 1.3, 0.2), 0.012, 0.012, steel, 4)  # Knife up.
			kit.ico(head + Vector3(0, 0.04, -0.03), Vector3(0.16, 0.17, 0.16), tunic.darkened(0.2), rng, 0.04)
			kit.box(Vector3(0, 1.27, 0.1), Vector3(0.2, 0.08, 0.06), Color(0.15, 0.13, 0.12))  # Mask.
		"rod":
			kit.tube(Vector3(0.2, 1.06, 0), Vector3(0.3, 0.86, 0.1), 0.055, 0.045, tunic.darkened(0.08), 5)
			kit.tube(Vector3(0.3, 0.1, 0.12), Vector3(0.3, 1.9, 0.12), 0.02, 0.02, Color(0.9, 0.85, 0.7), 4)
			for k in 4:
				kit.box(Vector3(0.3, 0.4 + k * 0.4, 0.12), Vector3(0.05, 0.08, 0.05), Color(0.75, 0.15, 0.12))
			kit.cylinder(head + Vector3(0, 0.08, 0), 0.2, 0.03, Color(0.15, 0.1, 0.08), 8)  # Hat brim.
			kit.cylinder(head + Vector3(0, 0.1, 0), 0.11, 0.12, Color(0.15, 0.1, 0.08), 8)
		"axe":
			kit.tube(Vector3(0.2, 1.06, 0), Vector3(0.3, 1.4, 0.1), 0.055, 0.045, tunic.darkened(0.08), 5)
			kit.tube(Vector3(0.3, 1.0, 0.1), Vector3(0.3, 1.75, 0.1), 0.025, 0.025, wood, 4)
			kit.box(Vector3(0.3, 1.68, 0.18), Vector3(0.04, 0.16, 0.16), steel)
			kit.ico(head + Vector3(0, 0.07, 0), Vector3(0.13, 0.08, 0.13), Color(0.55, 0.15, 0.12), rng, 0.02)  # Cap.
		"torch":
			kit.tube(Vector3(0.2, 1.06, 0), Vector3(0.28, 1.4, 0.12), 0.055, 0.045, tunic.darkened(0.08), 5)
			kit.tube(Vector3(0.28, 1.25, 0.12), Vector3(0.28, 1.72, 0.12), 0.03, 0.025, wood, 5)
			kit.box(Vector3(0.28, 1.76, 0.12), Vector3(0.09, 0.12, 0.09), Color(1.0, 0.6, 0.15))  # Flame.
			kit.cylinder(head + Vector3(0, 0.08, 0), 0.24, 0.03, tunic, 8)  # Black hat.
			kit.cylinder(head + Vector3(0, 0.1, 0), 0.12, 0.22, tunic, 8, 0.1)
			kit.cylinder(Vector3(0, 0.9, 0), 0.24, 0.5, tunic.lightened(0.05), 8, 0.2)  # Long coat.
	return kit.commit()


# --- Saving ----------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"next": next_at - _main.sim_time, "met": met.keys(), "crew": crew_at - _main.sim_time if crew_at >= 0.0 else -1.0,
		"last": last_kind, "driven_off": driven_off}


func from_dict(d: Dictionary) -> void:
	bands.clear()
	next_at = _main.sim_time + float(d.get("next", FIRST))
	met = {}
	for k in d.get("met", []):
		met[String(k)] = true
	var c := float(d.get("crew", -1.0))
	crew_at = _main.sim_time + c if c >= 0.0 else -1.0
	last_kind = String(d.get("last", ""))
	driven_off = int(d.get("driven_off", 0))
