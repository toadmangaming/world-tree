class_name Finds
extends Node3D
## Things buried in the soil, dug up when a root runs through them, so every new root is a small
## gamble. Within the tree's sight a find shows in the root view as a faint shimmer: the player
## sees that something is there, but not what.
##
## Where they lie and what they are comes from the seed (one possible find per SPACING square), so
## the planet is full of them at no cost and a save only lists the ones already dug up. They thin
## out away from home, where one long root would otherwise pass hundreds.

signal message(text: String)

const SPACING := 8.0  ## One possible find in each square this wide.
const MARGIN := 1.6  ## Finds keep this far inside their square, so a root only has to check its own.
const CATCH := 1.3  ## A root this close digs it up.
const CLEAR := 3.5  ## None right under the trunk.
const DENSITY := [[60.0, 0.35], [300.0, 0.12], [INF, 0.03]]  ## [Within this many meters of home, chance per square].
## What the first roots can reach, so every game opens with a find or two. Square -> kind.
const FIRST := {Vector2i(0, 0): "bones", Vector2i(-1, -1): "amber"}

const SPRING_FLOW := 0.2  ## Water per second from each spring a root still reaches.
const IRON_GUARD := 0.03  ## Share of all harm each iron vein takes off.
const IRON_MAX := 6
const OLD_ROOT_REACH := 0.02  ## Extra reach from each piece of the older tree.
const OLD_ROOT_MAX := 10
const SPIRIT_RANGE := 60.0
const SPIRIT_HEAL := 30.0
const HINT_RANGE := 80.0  ## Shimmers are drawn this far around the middle of the view.
const HINT_MAX := 128

## weight: how common. Bursts are shares of the tree's stores, so they matter at every size.
const KINDS := {
	"bones": {"weight": 30, "color": Color(0.98, 0.8, 0.35)},
	"amber": {"weight": 22, "color": Color(1.0, 0.6, 0.2)},
	"spring": {"weight": 18, "color": Color(0.4, 0.75, 1.0)},
	"iron": {"weight": 11, "color": Color(0.8, 0.82, 0.88)},
	"spirit": {"weight": 7, "color": Color(0.6, 1.0, 0.75)},
	"shrine": {"weight": 6, "color": Color(0.85, 0.65, 1.0)},
	"old_root": {"weight": 6, "color": Color(0.75, 1.0, 0.45)},
}

## Read in order, one for each piece of the older tree.
const LORE := [
	"There was a tree here before you. Its wood is black and still warm.",
	"The old tree remembers a village under its branches. It had no name for them. They had many for it.",
	"The old tree's roots ran under the sea. It could feel the ships.",
	"In its last century it stopped flowering. The people below blamed each other.",
	"They came with axes in spring, and it let them, because they were hungry and cold.",
	"The stump burned for eleven years.",
	"One seed was carried off by a bird. The old tree felt it land.",
	"It is your voice in the wood. It has been your voice all along.",
]

var found := {}  ## Square -> true.
var count := 0  ## Finds dug up this game.
var spirits := 0  ## Woken spirits waiting to be let loose (9).
var springs: Array = []  ## Soil cell ids where a root touches a spring.
var iron := 0
var old_roots := 0

var _main
var _seed := 0
var _seen := 0  ## Root points already checked.
var _weights := 0
var _hints := MultiMeshInstance3D.new()
var _hint_mat := StandardMaterial3D.new()
var _hint_clock := 0.0


func setup(main, world_seed: int) -> void:
	_main = main
	_seed = world_seed
	for k in KINDS:
		_weights += int(KINDS[k]["weight"])
	var gem := QuadMesh.new()  # A soft round glow lying on the ground.
	gem.size = Vector2(2.0, 2.0)
	gem.orientation = PlaneMesh.FACE_Y
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.18, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.75), Color(1, 1, 1, 0)])
	var glow := GradientTexture2D.new()
	glow.gradient = fade
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	_hint_mat.albedo_texture = glow
	_hint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hint_mat.no_depth_test = true
	_hint_mat.render_priority = 1  # Over the soil, under the roots.
	gem.material = _hint_mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = gem
	mm.instance_count = HINT_MAX
	mm.visible_instance_count = 0
	_hints.multimesh = mm
	_hints.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hints.custom_aabb = AABB(Vector3.ONE * -HINT_RANGE * 2.0, Vector3.ONE * HINT_RANGE * 4.0)
	add_child(_hints)


# --- What lies where -------------------------------------------------------------------------------

static func square_of(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / SPACING), floori(z / SPACING))


func _roll(sq: Vector2i, salt: int) -> float:
	return float(Crowds._mix(sq.x * 73856093 ^ sq.y * 19349663 ^ (_seed + salt) * 83492791) % 100000) / 100000.0


## World x, z of the square's find, if it has one.
func spot(sq: Vector2i) -> Vector2:
	var room := SPACING - MARGIN * 2.0
	return Vector2(sq) * SPACING + Vector2(MARGIN + _roll(sq, 1) * room, MARGIN + _roll(sq, 2) * room)


## What is buried in the square, "" for nothing. Finds already dug up still answer here.
func kind_at(sq: Vector2i) -> String:
	if FIRST.has(sq):
		return FIRST[sq]
	var d := spot(sq).length()
	if d < CLEAR:
		return ""
	var chance := 0.0
	for band in DENSITY:
		if d < band[0]:
			chance = band[1]
			break
	if _roll(sq, 3) >= chance:
		return ""
	var w := int(_roll(sq, 4) * _weights)
	for k in KINDS:
		w -= int(KINDS[k]["weight"])
		if w < 0:
			return k
	return "bones"


# --- Digging them up -------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	var roots: RootNetwork = _main.roots
	var n := roots.points.size()
	_seen = mini(_seen, n)  # Roots were cut: what grows back is new.
	while _seen < n:
		_check(_seen)
		_seen += 1
	if not springs.is_empty():
		var tree: TreeState = _main.tree
		var flow := 0
		for cell in springs:
			if roots.cell_lengths.has(cell):
				flow += 1
		tree.water = minf(tree.water + SPRING_FLOW * flow * delta, tree.water_cap())


func _check(i: int) -> void:
	var p: Vector3 = _main.roots.points[i]
	var sq := square_of(p.x, p.z)
	if found.has(sq) or spot(sq).distance_to(Vector2(p.x, p.z)) > CATCH:
		return
	var kind := kind_at(sq)
	if kind != "":
		found[sq] = true
		_dig_up(kind, i)


func _dig_up(kind: String, i: int) -> void:
	var tree: TreeState = _main.tree
	var roots: RootNetwork = _main.roots
	count += 1
	var gain := ""
	match kind:
		"bones":
			var got := tree.nutrient_cap() * 0.25
			tree.nutrients = minf(tree.nutrients + got, tree.nutrient_cap())
			gain = "+%d nutrients" % maxi(roundi(got), 1)
			message.emit("Your root winds through an old bone pit and feeds.")
		"amber":
			var got := tree.energy_cap() * 0.12
			tree.energy = minf(tree.energy + got, tree.energy_cap())
			gain = "+%d energy" % roundi(got)
			message.emit("A lump of amber, with a very old summer still in it.")
		"spring":
			tree.water = tree.water_cap()
			var from := roots.points[maxi(roots.parents[i], 0)]
			springs.append(_main.soil.index_at((from + roots.points[i]) * 0.5))
			gain = "Spring!"
			message.emit("You tap a hidden spring. It will feed you water for as long as a root reaches it.")
		"iron":
			iron += 1
			_apply()
			gain = "Iron"
			message.emit("Iron seeps into your wood. Everything hurts you %d%% less." % roundi(minf(iron, IRON_MAX) * IRON_GUARD * 100.0))
		"spirit":
			spirits += 1
			gain = "A spirit wakes"
			message.emit("Something asleep in the earth opens its eyes. Press 9 to let it loose on whoever is troubling you.")
		"shrine":
			tree.skills.points += 1
			tree.skills.changed.emit()
			gain = "+1 skill point"
			message.emit("Shrine stones, older than the church. You learn from them (1 skill point, K).")
		"old_root":
			old_roots += 1
			_apply()
			gain = "An older tree"
			message.emit(LORE[(old_roots - 1) % LORE.size()] + (" (+2% reach)" if old_roots <= OLD_ROOT_MAX else ""))
	if _main.feedback != null:
		_main.feedback.reward(gain, roots.points[i], KINDS[kind]["color"])


## The lasting gifts live on the tree, where harm and reach are worked out.
func _apply() -> void:
	_main.tree.toughness = minf(iron, IRON_MAX) * IRON_GUARD
	_main.tree.old_reach = minf(old_roots, OLD_ROOT_MAX) * OLD_ROOT_REACH


## Lets a woken spirit loose. Returns what to tell the player.
func release_spirit() -> String:
	if spirits <= 0:
		return "No spirit is awake. Some sleep in the soil: grow roots into the shimmers in root view (Tab)."
	spirits -= 1
	_main.tree.heal(SPIRIT_HEAL)
	# The church passes this on to the other threats too. 2 is more than anyone's nerve can take.
	var n: int = _main.church.frighten_at(Vector3.ZERO, SPIRIT_RANGE, 2.0)
	return "The spirit howls around your trunk. %d of them won't forget it." % n if n > 0 \
		else "The spirit circles your trunk, closing your wounds, and is gone."


# --- Shimmers in the root view ---------------------------------------------------------------------

func _process(delta: float) -> void:
	if _main == null:
		return
	_hints.visible = _main.root_view
	if not _main.root_view:
		_hint_clock = 0.0
		return
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.003)
	_hint_mat.albedo_color = Color(1.0, 0.97, 0.8, 0.35 + 0.6 * pulse)
	_hint_clock -= delta
	if _hint_clock <= 0.0:
		_hint_clock = 0.5
		refresh_hints()


## Unfound finds the tree can sense around the middle of the view.
func sensed(centre: Vector3, radius: float) -> Array:
	var out := []
	var a := square_of(centre.x - radius, centre.z - radius)
	var b := square_of(centre.x + radius, centre.z + radius)
	for y in range(a.y, b.y + 1):
		for x in range(a.x, b.x + 1):
			var sq := Vector2i(x, y)
			if found.has(sq) or kind_at(sq) == "":
				continue
			var s := spot(sq)
			if _main.perception.sees(Vector3(s.x, 0.0, s.y)):
				out.append(s)
	return out


func refresh_hints() -> void:
	var c: Vector3 = _main.rig.target
	_hints.position = c  # Instances sit relative to it, so they stay exact far from home.
	var size := clampf(_main.rig.distance / 25.0, 1.0, 4.0)
	var mm := _hints.multimesh
	var n := 0
	for s: Vector2 in sensed(c, HINT_RANGE):
		if n >= HINT_MAX:
			break
		var y: float = _main.terrain.height_at(s.x, s.y) + 0.2
		mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * size), Vector3(s.x - c.x, y - c.y, s.y - c.z)))
		n += 1
	mm.visible_instance_count = n


# --- Saving ----------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"found": found.keys().map(func(k: Vector2i): return [k.x, k.y]), "count": count, "spirits": spirits,
		"springs": springs, "iron": iron, "old_roots": old_roots}


## Call after the roots are loaded. A save from before finds existed (an empty `d`) counts whatever
## its roots already run through as dug up, instead of paying it all out at once.
func from_dict(d: Dictionary) -> void:
	found = {}
	for k in d.get("found", []):
		found[Vector2i(int(k[0]), int(k[1]))] = true
	count = int(d.get("count", 0))
	spirits = int(d.get("spirits", 0))
	springs = d.get("springs", []).map(func(c): return int(c))
	iron = int(d.get("iron", 0))
	old_roots = int(d.get("old_roots", 0))
	_apply()
	var pts: PackedVector3Array = _main.roots.points
	if d.is_empty():
		for p in pts:
			var sq := square_of(p.x, p.z)
			if spot(sq).distance_to(Vector2(p.x, p.z)) <= CATCH and kind_at(sq) != "":
				found[sq] = true
	_seen = pts.size()
