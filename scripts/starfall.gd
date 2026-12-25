class_name Starfall
extends Node3D
## Falling stars, for quiet nights. When nothing has happened for a while after dark, a star comes
## down near the tree's roots and lies glowing in the soil. A root grown to it before it goes cold
## drinks its light.

signal message(text: String)

const EVERY := 0.5
const QUIET := 65.0  ## Seconds without news before a star falls.
const GAP := 110.0  ## Least seconds between stars.
const LASTS := 130.0
const CATCH := 1.0  ## How near a root must pass, in meters.
const PAY := 0.06  ## Share of the energy and nutrient stores a star gives.
const FALL_TIME := 1.1  ## Seconds its streak shows.

var star := {}  ## The one lying there now: {at: Vector3, left: seconds}.
var caught := 0
var _last_news := 0.0  ## Game time something last happened.
var _last_star := -INF
var _clock := 0.0
var _checked := 0  ## Root points already looked at for this star.
var _fell := INF  ## Real seconds since it started falling, for the streak.
var _main
var _rng := RandomNumberGenerator.new()
var _glow := MeshInstance3D.new()
var _light := OmniLight3D.new()


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 2121
	var mesh := SphereMesh.new()
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.radius = 0.28
	mesh.height = 0.56
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.8, 0.95, 1.0)
	mesh.material = mat
	_glow.mesh = mesh
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	_light.light_color = Color(0.6, 0.85, 1.0)
	_light.omni_range = 9.0
	_glow.add_child(_light)
	_glow.visible = false


## Something else has happened, so the night isn't quiet.
func news() -> void:
	_last_news = _main.sim_time


func sim_step(delta: float) -> void:
	_clock += delta
	if _clock < EVERY:
		return
	var dt := _clock
	_clock = 0.0
	var now: float = _main.sim_time
	if star.is_empty():
		var hour: float = _main.hour()
		if (hour >= 18.0 or hour < 4.5) and now - _last_news >= QUIET and now - _last_star >= GAP:
			fall()
		return
	star["left"] = float(star["left"]) - dt
	if _touched():
		_drink()
	elif star["left"] <= 0.0:
		star = {}


func fall() -> void:
	var roots: RootNetwork = _main.roots
	var from: Vector3 = roots.points[_rng.randi() % roots.points.size()]
	var at := from
	for attempt in 24:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(2.5, 6.0)
		var p := from + Vector3(cos(a) * r, 0.0, sin(a) * r)
		p.y = _main.terrain.height_at(p.x, p.z)
		if p.y > Village.WATER_LEVEL + 0.2 and roots.nearest_point(p, 2.0) < 0 \
				and _main._clamp_to_reach(p, from) == p:
			at = p
			break
	if at == from:
		_last_star = _main.sim_time  # No open ground there. Try somewhere else later.
		return
	star = {"at": at, "left": LASTS}
	_checked = roots.points.size()
	_last_star = _main.sim_time
	_fell = 0.0
	message.emit("A star has come down near your roots. Grow a root to it before it goes cold.")


## Whether any root added since it fell passes by it.
func _touched() -> bool:
	var roots: RootNetwork = _main.roots
	var n := roots.points.size()
	if n < _checked:
		_checked = n  # Roots were cut; only what grows from here on is new.
	var at: Vector3 = star["at"]
	var hit := false
	for i in range(_checked, n):
		if WorldLayout.flat_distance(roots.points[i], at) <= CATCH:
			hit = true
			break
	_checked = n
	return hit


func _drink() -> void:
	var tree: TreeState = _main.tree
	var energy := tree.energy_cap() * PAY
	var food := tree.nutrient_cap() * PAY
	tree.energy = minf(tree.energy + energy, tree.energy_cap())
	tree.nutrients = minf(tree.nutrients + food, tree.nutrient_cap())
	caught += 1
	message.emit("Your root closes around the star and drinks its light.")
	_main.feedback.reward("+%d energy, +%d nutrients" % [maxi(roundi(energy), 1), maxi(roundi(food), 1)],
		star["at"], Color(0.7, 0.92, 1.0))
	star = {}


func _process(delta: float) -> void:
	_glow.visible = not star.is_empty()
	if star.is_empty():
		return
	_fell += delta
	var k := clampf(_fell / FALL_TIME, 0.0, 1.0)
	var up := (1.0 - k) * 26.0
	_glow.position = star["at"] + Vector3(up * 0.7, up + 0.15, -up * 0.4)
	var size := clampf(_main.rig.distance / 22.0, 1.0, 5.0)
	var fade := clampf(float(star["left"]) / 25.0, 0.25, 1.0)
	_glow.scale = Vector3.ONE * size * (0.85 + 0.15 * sin(Time.get_ticks_msec() * 0.004)) * fade
	_light.light_energy = 2.6 * fade


func to_dict() -> Dictionary:
	var out := {"caught": caught, "last": maxf(_last_star, -GAP)}
	if not star.is_empty():
		out["star"] = [star["at"].x, star["at"].y, star["at"].z, star["left"]]
	return out


## Call after the roots are loaded.
func from_dict(d: Dictionary) -> void:
	caught = int(d.get("caught", 0))
	_last_star = float(d.get("last", -GAP))
	_last_news = _main.sim_time
	_checked = _main.roots.points.size()
	var s: Array = d.get("star", [])
	star = {} if s.is_empty() else {"at": Vector3(s[0], s[1], s[2]), "left": float(s[3])}
