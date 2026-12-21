class_name Wardens
extends Node3D
## The tree's own army: bands of root wardens, wooden soldiers grown at the trunk, that travel
## underground through the roots and come up anywhere the roots reach.
##
## Press 8 to grow a band at the trunk (it costs energy and nutrients, more as the tree grows).
## Click a band to take it in hand, then right-click: it sinks into the nearest root, runs along
## the root network to the root nearest the spot (TRAVEL m/s, seen as a green glow moving along
## the roots), comes up and walks the last few meters. Up on the ground a band
##   - fights zealots and cleansers near it (they lose heart, the band loses wardens), and goes
##     after any it sees close by,
##   - keeps a taken town afraid (it won't rise while guarded),
##   - keeps the church's preachers out of a sworn town.
## The tree can keep one band, plus one for each town that is its own, up to MAX_BANDS.
##
## Towns sworn to the tree also raise levies: a band of their own men and women with spears and
## green tabards, mustered in the market each morning when the town has none out (TownLife asks).
## Levies are ordered like wardens and the roots carry them too, but they're only people: they
## scare zealots less and fall faster, they don't count against the cap, and they don't guard
## towns. If a levy is cut down its town grieves and needs LEVY_DAYS to raise another; if the town
## leaves the tree its levy goes home.

signal message(text: String)

const SIZE := 6  ## Wardens in a new band.
const MAX_BANDS := 6
const TRAVEL := 50.0  ## m/s through the roots.
const WALK := 3.0  ## m/s on the ground.
const SURFACE_REACH := 60.0  ## They come up only this close to a root.
const FIGHT_RANGE := 18.0
const CHASE_RANGE := 70.0
const PRESS := 4.0  ## In a fight, they close to within this of the nearest zealot still standing.  ## An idle band goes after zealots this close.
const FEAR_PER_WARDEN := 0.025  ## Per second, to each zealot in range.
const LOSS_PER_ZEALOT := 0.025  ## Wardens lost per second for each zealot in range.
const COST := Vector2(80.0, 40.0)  ## Energy, nutrients; times (1 + stage).
const MIN_STAGE := 2  ## Sapling.
const SPACING := 1.6
const LEVY_FEAR := 0.015  ## Per second per levy man: less frightening than a warden.
const LEVY_LOSS := 0.035  ## Levy lost per second for each zealot in range.
const LEVY_MIN := 6
const LEVY_MAX := 12

## One band.
class Band:
	var count := float(SIZE)
	var pos := Vector3.ZERO  ## World position (on the ground when up).
	var state := "up"  ## up, travel (underground), walk
	var path := PackedVector3Array()  ## Travel: root points to run along. Walk: [goal].
	var s := 0.0  ## Meters along `path` while travelling.
	var cum := PackedFloat32Array()
	var face := Vector2(0, 1)
	var then := Vector3.INF  ## Where to go through the roots once they've walked to one.
	var kind := "warden"  ## warden, or levy (raised by a sworn town).
	var town := ""  ## A levy's town id.
	var town_name := ""

	func alive() -> int:
		return ceili(count - 0.001)

var bands: Array = []
var selected := -1

var _main
var _mesh: ArrayMesh
var _views: Array = []
var _levy_mesh: ArrayMesh
var _lviews: Array = []
var _glows: Array = []
var _glow_mesh := SphereMesh.new()
var _glow_mat := StandardMaterial3D.new()
var _ring := MeshInstance3D.new()
var _clock := 0.0


func setup(main) -> void:
	_main = main
	_mesh = _warden_mesh()
	_levy_mesh = _levy_soldier_mesh()
	_glow_mesh.radius = 0.9
	_glow_mesh.height = 1.8
	_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow_mat.albedo_color = Color(0.55, 1.0, 0.45)
	_glow_mat.no_depth_test = true  # Seen through the ground: they're under it.
	var torus := TorusMesh.new()
	torus.inner_radius = 3.2
	torus.outer_radius = 3.6
	_ring.mesh = torus
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color(0.5, 1.0, 0.4)
	_ring.material_override = rm
	_ring.visible = false
	add_child(_ring)


## How many bands the tree can keep: one, plus one per town that is its own.
func cap() -> int:
	var r: Vector2i = _main.town_life.ruled() if _main.town_life != null else Vector2i.ZERO
	return mini(1 + r.x + r.y, MAX_BANDS)


## Bands of wardens (levies don't count).
func warden_count() -> int:
	var n := 0
	for b: Band in bands:
		if b.kind == "warden":
			n += 1
	return n


## Index of the levy raised by town `id`, or -1.
func levy_of(id: String) -> int:
	for i in bands.size():
		if bands[i].kind == "levy" and bands[i].town == id:
			return i
	return -1


## How many a town of `people` sends: 6 for a hamlet up to 12 for a big town.
static func levy_size(people: int) -> int:
	return clampi(roundi(2.0 + 2.5 * log(maxf(float(people), 1.0)) / log(10.0)), LEVY_MIN, LEVY_MAX)


## Musters a levy for the town with settlement dictionary `s`, in its middle. Returns its size.
func muster(s: Dictionary) -> int:
	var b := Band.new()
	b.kind = "levy"
	b.town = s["id"]
	b.town_name = s["name"]
	b.count = float(levy_size(int(s["people"])))
	var c: Vector2 = s["pos"]
	b.pos = _ground(c + Vector2(4.0, 3.0))
	bands.append(b)
	return b.alive()


func cost() -> Vector2:
	return COST * (1.0 + _main.tree.stage)


## Grows a new band at the trunk. Returns "" or why not.
func grow() -> String:
	var tree: TreeState = _main.tree
	if tree.stage < MIN_STAGE:
		return "You must be a %s before you can grow wardens" % TreeState.STAGES[MIN_STAGE]["name"]
	if warden_count() >= cap():
		return "You can keep %d %s. Win towns over or take them to keep more" % [cap(), "band" if cap() == 1 else "bands"]
	var c := cost()
	if tree.energy < c.x or tree.nutrients < c.y:
		return "Growing wardens needs %d energy and %d nutrients" % [c.x, c.y]
	tree.energy -= c.x
	tree.nutrients -= c.y
	var b := Band.new()
	var a := float(bands.size()) * 1.3
	var r := maxf(3.0, tree.height * 0.08 + 3.5)
	b.pos = _ground(Vector2(cos(a), sin(a)) * r)
	bands.append(b)
	selected = bands.size() - 1
	return ""


## The band nearest `at` (world) within `radius`, selected; or -1.
func pick(at: Vector3, radius: float) -> int:
	selected = -1
	var best := radius
	for i in bands.size():
		var b: Band = bands[i]
		if b.state == "travel":
			continue
		var d := WorldLayout.flat_distance(b.pos, at)
		if d < best:
			best = d
			selected = i
	return selected


func deselect() -> void:
	selected = -1


## Sends the selected band to `at` (world) through the roots. Returns "" or why not.
func order(at: Vector3) -> String:
	if selected < 0 or selected >= bands.size():
		return "Click a band of wardens first"
	return send(bands[selected], at)


## Sends band `b` to `at` through the roots. Returns "" or why not.
func send(b: Band, at: Vector3) -> String:
	var roots: RootNetwork = _main.roots
	var end := roots.nearest_point(at, SURFACE_REACH)
	if end < 0:
		return "Your wardens can only come up near your roots"
	var start := roots.nearest_point(b.pos, SURFACE_REACH)
	if start < 0:  # The roots under them are gone: walk to the nearest one first.
		start = roots.nearest_point(b.pos, INF)
		b.state = "walk"
		b.path = PackedVector3Array([_ground(Vector2(roots.points[start].x, roots.points[start].z))])
		b.then = at
		return ""
	b.then = Vector3.INF
	var path := root_path(start, end)
	path.append(_ground(Vector2(at.x, at.z)))
	b.path = path
	b.cum = _running(path)
	b.s = 0.0
	b.state = "travel"
	return ""


## Root points from `a` to `b` through the network: up to where their lines meet, then down.
func root_path(a: int, b: int) -> PackedVector3Array:
	var roots: RootNetwork = _main.roots
	var up := {}
	var chain_a := PackedInt32Array()
	var i := a
	while i >= 0:
		up[i] = chain_a.size()
		chain_a.append(i)
		i = roots.parents[i]
	var chain_b := PackedInt32Array()
	i = b
	while i >= 0 and not up.has(i):
		chain_b.append(i)
		i = roots.parents[i]
	var out := PackedVector3Array()
	var meet: int = up.get(i, chain_a.size() - 1)
	for k in meet + 1:
		out.append(roots.points[chain_a[k]])
	for k in range(chain_b.size() - 1, -1, -1):
		out.append(roots.points[chain_b[k]])
	return out


func sim_step(delta: float) -> void:
	var church: Church = _main.church
	for i in range(bands.size() - 1, -1, -1):
		var b: Band = bands[i]
		match b.state:
			"travel":
				b.s += TRAVEL * delta
				var length := b.cum[b.cum.size() - 1]
				var under := b.path.size() - 1  # The last point is the spot on the ground.
				if b.s >= b.cum[under - 1] or length <= 0.0:
					b.pos = _ground(Vector2(b.path[under - 1].x, b.path[under - 1].z))
					b.path = PackedVector3Array([b.path[under]])
					b.state = "walk"
				else:
					b.pos = _along(b.path, b.cum, b.s)
			"walk":
				var goal: Vector3 = b.path[0]
				var d := Vector2(goal.x - b.pos.x, goal.z - b.pos.z)
				var step := WALK * delta
				if d.length() <= step:
					b.pos = goal
					b.state = "up"
					if b.then != Vector3.INF:
						var next := b.then
						b.then = Vector3.INF
						send(b, next)
				else:
					b.face = d.normalized()
					var p := Vector2(b.pos.x, b.pos.z) + b.face * step
					b.pos = _ground(p)
		if b.state != "travel" and church != null:
			var levy := b.kind == "levy"
			var n := church.frighten_at(b.pos, FIGHT_RANGE, (LEVY_FEAR if levy else FEAR_PER_WARDEN) * b.count * delta)
			if n > 0:
				b.count -= (LEVY_LOSS if levy else LOSS_PER_ZEALOT) * n * delta
				if b.count <= 0.0:
					_remove(i)
					if levy:
						var wait := 0.0
						if _main.town_life != null:
							wait = _main.town_life.levy_lost(b.town)
						message.emit("The levy of %s has been cut down. The town mourns them and can't raise another for %d days." % [b.town_name, roundi(wait)])
					else:
						message.emit("A band of your wardens has been burned to ash.")
					continue
			if b.state == "up":  # Press on at the nearest who still stand.
				var z := church.nearest_zealot(b.pos, CHASE_RANGE, true)
				if z != Vector3.INF and WorldLayout.flat_distance(z, b.pos) > PRESS:
					b.state = "walk"
					b.path = PackedVector3Array([z])
	_clock += delta
	if _clock >= 1.0:
		_clock = 0.0
		_guard()
		_send_home()


func _remove(i: int) -> void:
	bands.remove_at(i)
	if selected == i:
		selected = -1
	elif selected > i:
		selected -= 1


## Levies of towns that are no longer sworn to the tree go home.
func _send_home() -> void:
	var life: TownLife = _main.town_life
	if life == null:
		return
	var rules := life.rules()
	for i in range(bands.size() - 1, -1, -1):
		var b: Band = bands[i]
		if b.kind == "levy" and rules.get(b.town, "") != "sworn":
			_remove(i)
			message.emit("%s has left you, and its levy throws down its spears and goes home." % b.town_name)


## Tells TownLife which towns have a band standing in them.
func _guard() -> void:
	var life: TownLife = _main.town_life
	if life == null:
		return
	var g := {}
	for b: Band in bands:
		if b.state == "travel" or b.kind != "warden":  # Levies are only townsfolk: nobody's cowed.
			continue
		var id := life.town_inside(b.pos.x, b.pos.z)
		if id != "":
			g[id] = true
	life.guarded = g


func _process(_delta: float) -> void:
	if _main == null:
		return
	var used := 0
	var lused := 0
	var glows := 0
	var t := Time.get_ticks_msec() * 0.001
	for bi in bands.size():
		var b: Band = bands[bi]
		if b.state == "travel":
			var g := _glow(glows)
			glows += 1
			g.visible = true
			g.position = b.pos + Vector3(0, 0.4, 0)
			g.scale = Vector3.ONE * (1.0 + 0.2 * sin(t * 9.0)) * clampf(_main.rig.distance / 60.0, 1.0, 30.0)
			continue
		if not _main.perception.sees(b.pos):
			continue
		var n := b.alive()
		var side := Vector2(b.face.y, -b.face.x)
		for k in n:
			var row := k / 3
			var col := k % 3 - 1
			var off := side * col * SPACING - b.face * row * SPACING
			var v: MeshInstance3D
			if b.kind == "levy":
				v = _view(lused, _lviews, _levy_mesh)
				lused += 1
			else:
				v = _view(used, _views, _mesh)
				used += 1
			v.visible = true
			v.position = _ground(Vector2(b.pos.x, b.pos.z) + off)
			v.position.y += absf(sin(t * 6.0 + k)) * (0.08 if b.state == "walk" else 0.0)
			v.rotation.y = atan2(b.face.x, b.face.y)
	for k in range(used, _views.size()):
		_views[k].visible = false
	for k in range(lused, _lviews.size()):
		_lviews[k].visible = false
	for k in range(glows, _glows.size()):
		_glows[k].visible = false
	_ring.visible = selected >= 0 and selected < bands.size() and bands[selected].state != "travel"
	if _ring.visible:
		var sb: Band = bands[selected]
		var mid := Vector2(sb.pos.x, sb.pos.z) - sb.face * SPACING * 0.5  # Middle of the two ranks.
		_ring.position = _ground(mid) + Vector3(0, 0.45, 0)


func _view(i: int, pool: Array, mesh: ArrayMesh) -> MeshInstance3D:
	while pool.size() <= i:
		var v := MeshInstance3D.new()
		v.mesh = mesh
		v.material_override = VillagerView.shared_material()
		add_child(v)
		pool.append(v)
	return pool[i]


func _glow(i: int) -> MeshInstance3D:
	while _glows.size() <= i:
		var g := MeshInstance3D.new()
		g.mesh = _glow_mesh
		g.material_override = _glow_mat
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(g)
		_glows.append(g)
	return _glows[i]


## A root warden, about 2.3 m: bark body on root legs, branch arms, a leafy crown, facing +z.
static func _warden_mesh() -> ArrayMesh:
	var kit := MeshKit.new()
	var bark := Color(0.36, 0.25, 0.16)
	var dark := Color(0.24, 0.17, 0.11)
	var leaf := Color(0.30, 0.55, 0.22)
	for x: float in [-0.22, 0.22]:
		kit.box(Vector3(x, 0.45, 0), Vector3(0.22, 0.9, 0.26), dark)
	kit.box(Vector3(0, 1.3, 0), Vector3(0.7, 0.9, 0.42), bark)
	kit.box(Vector3(0, 1.85, 0), Vector3(0.5, 0.3, 0.36), bark)
	for x: float in [-0.48, 0.48]:
		kit.box(Vector3(x, 1.25, 0.05), Vector3(0.18, 0.95, 0.18), dark)
	kit.box(Vector3(0.48, 1.0, 0.45), Vector3(0.1, 0.1, 1.2), dark)  # A sharpened stake.
	kit.box(Vector3(0, 2.05, 0.16), Vector3(0.36, 0.08, 0.06), Color(0.75, 0.95, 0.45))  # Glowing eyes.
	kit.pyramid(Vector3(0, 0, 0), Vector2(0.9, 0.8), 2.0, 0.45, leaf)
	return kit.commit()


## A levy man, about 1.75 m: green tabard with the tree in gold, leather cap, spear and round shield.
static func _levy_soldier_mesh() -> ArrayMesh:
	var kit := MeshKit.new()
	var skin := Color(0.80, 0.62, 0.48)
	var hose := Color(0.33, 0.27, 0.20)
	var green := TownKit.BANNER_GREEN
	var gold := TownKit.BANNER_GOLD
	var leather := Color(0.42, 0.29, 0.17)
	var wood := Color(0.50, 0.36, 0.22)
	for x: float in [-0.12, 0.12]:
		kit.box(Vector3(x, 0.4, 0), Vector3(0.14, 0.8, 0.16), hose)
	kit.box(Vector3(0, 1.08, 0), Vector3(0.46, 0.62, 0.28), green)
	kit.box(Vector3(0, 1.12, 0.145), Vector3(0.1, 0.3, 0.02), gold)  # The tree on the tabard.
	kit.box(Vector3(0, 0.79, 0), Vector3(0.48, 0.06, 0.3), leather)  # Belt.
	kit.box(Vector3(0, 1.52, 0), Vector3(0.24, 0.26, 0.24), skin)
	kit.box(Vector3(0, 1.68, 0), Vector3(0.28, 0.1, 0.28), leather)  # Cap.
	for x: float in [-0.3, 0.3]:
		kit.box(Vector3(x, 1.1, 0.03), Vector3(0.12, 0.55, 0.13), green)
	kit.box(Vector3(0.34, 1.25, 0.12), Vector3(0.05, 2.1, 0.05), wood)  # Spear.
	kit.pyramid(Vector3(0.34, 0, 0.12), Vector2(0.09, 0.05), 2.3, 0.22, Color(0.7, 0.72, 0.74))
	kit.box(Vector3(-0.36, 1.1, 0.1), Vector3(0.06, 0.6, 0.5), wood)  # Shield on the left arm.
	kit.box(Vector3(-0.375, 1.1, 0.1), Vector3(0.03, 0.52, 0.42), green)
	kit.box(Vector3(-0.395, 1.1, 0.1), Vector3(0.02, 0.36, 0.1), gold)
	return kit.commit()


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, _main.terrain.height_at(p.x, p.y), p.y)


static func _running(path: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array([0.0])
	for i in range(1, path.size()):
		out.append(out[i - 1] + WorldLayout.flat_distance(path[i - 1], path[i]))
	return out


func _along(path: PackedVector3Array, cum: PackedFloat32Array, s: float) -> Vector3:
	for i in range(1, cum.size()):
		if s <= cum[i]:
			var f := (s - cum[i - 1]) / maxf(cum[i] - cum[i - 1], 0.001)
			var p := path[i - 1].lerp(path[i], f)
			return Vector3(p.x, _main.terrain.height_at(p.x, p.z), p.z)
	return path[path.size() - 1]


# --- Saving ----------------------------------------------------------------------------------------

func to_dict() -> Array:
	var out := []
	for b: Band in bands:
		var p := b.pos
		if b.state != "up" and not b.path.is_empty():
			p = b.path[b.path.size() - 1]  # Saved where they were going.
		var e := {"count": b.count, "pos": [p.x, p.z]}
		if b.kind == "levy":
			e["kind"] = "levy"
			e["town"] = b.town
			e["town_name"] = b.town_name
		out.append(e)
	return out


func from_dict(d: Array) -> void:
	bands.clear()
	selected = -1
	for e: Dictionary in d:
		var b := Band.new()
		b.count = float(e.get("count", SIZE))
		b.kind = String(e.get("kind", "warden"))
		b.town = String(e.get("town", ""))
		b.town_name = String(e.get("town_name", ""))
		var p: Array = e.get("pos", [0.0, 0.0])
		b.pos = _ground(Vector2(float(p[0]), float(p[1])))
		bands.append(b)
