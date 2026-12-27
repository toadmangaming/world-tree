class_name Seasons
extends Node3D
## The year: four seasons of four days each, starting in spring. Every season changes what the tree
## has too much or too little of, and what the villagers do.
##   spring  growing taller costs less.
##   summer  strong sun, half the rain, thirsty soil, and grass fires that burn roots.
##   autumn  fallen leaves feed the soil, gifts count double, and Thornwick holds a harvest feast.
##   winter  weak sun and snow. Nothing grows in the fields, so the village lives on its stores.
## The numbers follow the tree's home. What the land looks like follows the climate under the camera:
## no snow in the tropics, and the south has its winter while the north has its summer.

signal message(text: String)
signal banner(text: String)
signal roots_lost(meters: float)

const NAMES := ["Spring", "Summer", "Autumn", "Winter"]
const SPRING := 0
const SUMMER := 1
const AUTUMN := 2
const WINTER := 3
const DAYS := 4  ## Days in a season.
## Multipliers per season: light, how often it rains, water seeping back into soil, minerals drawn
## by roots, cost of growing taller, the tree's thirst, food from the fields, gifts.
const EFFECTS := [
	{"light": 1.0, "rain": 1.0, "soil": 1.0, "minerals": 1.0, "growth": 0.95, "thirst": 1.0, "crops": 1.0, "gifts": 1.0},
	{"light": 1.12, "rain": 0.5, "soil": 0.6, "minerals": 1.0, "growth": 1.0, "thirst": 1.2, "crops": 1.1, "gifts": 1.0},
	{"light": 0.95, "rain": 1.0, "soil": 1.0, "minerals": 1.3, "growth": 1.0, "thirst": 1.0, "crops": 1.6, "gifts": 2.0},
	{"light": 0.7, "rain": 0.8, "soil": 0.9, "minerals": 0.9, "growth": 1.0, "thirst": 0.6, "crops": 0.0, "gifts": 1.0},
]
const COMING := [
	"Spring\nGrowing taller costs you less until summer.",
	"Summer\nThe sun is strong and rain is rare. Watch for grass fires near your roots.",
	"Autumn\nFallen leaves feed your roots, and gifts count double.",
	"Winter\nThe sun is weak and the fields are bare. The village lives on what it stored.",
]
const FIRST_FIRE := 60.0  ## Seconds into summer before the first grass fire can start.
const FIRE_GAP := Vector2(200.0, 340.0)
const FIRE_TIME := 55.0  ## Seconds from the first smoke to the roots burning.
const FIRE_RADIUS := 8.0
const FIRE_MIN_ROOTS := 40.0  ## Meters of root before fires bother with the tree.
const FEAST_DAY := 1  ## Day of autumn (from 0) Thornwick holds its feast.
const FEAST_LOVE := 0.35
const FEAST_GUESTS := 6
const FLAMES := 16

var fire := {}  ## The grass fire burning now: {at: Vector3, left: seconds}.
var fires_out := 0
var next_fire := -1.0
var feast_year := -1  ## Last year the feast was held.
var _index := -1
var _clock := 0.0
var _main
var _rng := RandomNumberGenerator.new()
var _flames := Node3D.new()
var _glow := OmniLight3D.new()
var _look := Vector2(-1.0, -1.0)  ## Autumn colour and snow on the materials now, 0..1 each.


func setup(main, world_seed: int) -> void:
	_main = main
	_rng.seed = world_seed + 1717
	for i in FLAMES:
		var f := MeshInstance3D.new()
		f.mesh = Church._flame()
		f.material_override = Church._flame_material()
		f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_flames.add_child(f)
	_glow.light_color = Color(1.0, 0.55, 0.2)
	_glow.omni_range = 16.0
	_flames.add_child(_glow)
	_flames.visible = false
	add_child(_flames)


# --- The calendar -----------------------------------------------------------------------------

## Days since the game began, with midnight-to-midnight days counted from the first dawn.
func _days() -> float:
	return _main.sim_time / _main.DAY_LENGTH


func index() -> int:
	return int(_days() / DAYS) % 4


func year() -> int:
	return int(_days() / (DAYS * 4))


## 0 for the season's first day.
func day_of() -> int:
	return int(_days()) % DAYS


## Turns the clock to the start of `season` in this year (tests and pictures).
func jump_to(season: int, day := 0.2) -> void:
	_main.sim_time = (year() * 4 * DAYS + season * DAYS + day) * _main.DAY_LENGTH


func effect(what: String) -> float:
	var v: float = EFFECTS[index()][what]
	var harm: bool = v > 1.0 if what == "thirst" else v < 1.0
	if harm and what != "crops" and _main.ages != null:
		v = lerpf(1.0, v, _main.ages.mult("weather"))
	return v


func title() -> String:
	return "%s, day %d" % [NAMES[index()], day_of() + 1]


# --- Simulation -------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	var now := index()
	if now != _index:
		if _index >= 0:
			_turn(now)
		_index = now
	var tree: TreeState = _main.tree
	tree.season_growth = EFFECTS[now]["growth"]
	tree.season_thirst = effect("thirst")
	_step_fire(delta)
	_clock += delta
	if _clock < 1.0:
		return
	_clock = 0.0
	if now == AUTUMN and day_of() == FEAST_DAY and feast_year != year() and _main.hour() >= 11.0 and _main.hour() < 16.0:
		_feast()


func _turn(now: int) -> void:
	banner.emit(COMING[now])
	message.emit("%s has come." % NAMES[now])
	if now == SUMMER:
		next_fire = _main.sim_time + FIRST_FIRE


## Thornwick's harvest feast: the people fondest of the tree walk out with gifts.
func _feast() -> void:
	var village: Village = _main.village
	if not village.knows_tree:
		return
	feast_year = year()
	if village.average_love() < FEAST_LOVE:
		message.emit("Thornwick holds its harvest feast. Nobody saves a place for you.")
		return
	var n := village.harvest_feast(FEAST_GUESTS)
	message.emit("It's harvest feast in Thornwick. %d people are bringing you a share." % n)
	if _main.feedback != null:
		_main.feedback.bell()


# --- Grass fires ------------------------------------------------------------------------------

func _step_fire(delta: float) -> void:
	if fire.is_empty():
		if index() != SUMMER or _main.raining or _main.roots.total_length < FIRE_MIN_ROOTS:
			return
		if next_fire < 0.0:
			next_fire = _main.sim_time + FIRST_FIRE
		if _main.sim_time >= next_fire:
			start_fire()
		return
	if _main.raining:
		_put_out("Rain puts out the grass fire before it reaches your roots.")
		return
	fire["left"] = float(fire["left"]) - delta
	if fire["left"] > 0.0:
		return
	var lost: float = _main.roots.cut_area(fire["at"], FIRE_RADIUS, _main.offshoots)
	_end_fire()
	message.emit("The grass fire burned %.0f m of your roots." % lost)
	if lost > 0.0:
		roots_lost.emit(lost)


func start_fire() -> void:
	var at := _fire_spot()
	fire = {"at": at, "left": FIRE_TIME}
	message.emit("Dry grass has caught fire %.0f m to the %s. Writhe (3) to smother it, or bring rain." % [
		WorldLayout.flat_distance(at, Vector3.ZERO), _compass(at)])


## A root tip where a fire would hurt, but never more than a small share of the roots.
func _fire_spot() -> Vector3:
	var roots: RootNetwork = _main.roots
	var n := roots.points.size()
	var parent_of := PackedByteArray()
	parent_of.resize(n)
	for i in range(1, n):
		parent_of[roots.parents[i]] = 1
	var most := maxf(12.0, roots.total_length * 0.05)
	var best := roots.points[n - 1]
	var best_loss := -INF
	var tried := 0
	for attempt in 60:
		var i := 1 + _rng.randi() % (n - 1)
		if parent_of[i] == 1:
			continue
		var p := roots.points[i]
		var loss: float = _main.threats.loss_if_cut(Vector2(p.x, p.z), FIRE_RADIUS)
		var worth := loss if loss <= most else -loss  # The most it may take, or the least there is.
		if worth > best_loss:
			best_loss = worth
			best = p
		tried += 1
		if tried >= 5:
			break
	return Vector3(best.x, _main.terrain.height_at(best.x, best.z), best.z)


static func _compass(p: Vector3) -> String:
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	return names[posmod(roundi(atan2(p.z, p.x) / (PI / 4.0)), 8)]


## Writhing roots throw earth over the flames.
func writhe() -> void:
	if not fire.is_empty():
		_put_out("Your roots throw earth over the flames. The fire is out.")


func _put_out(text: String) -> void:
	fires_out += 1
	_end_fire()
	message.emit(text)


func _end_fire() -> void:
	fire = {}
	next_fire = _main.sim_time + _rng.randf_range(FIRE_GAP.x, FIRE_GAP.y)


func status_line() -> String:
	if fire.is_empty():
		return ""
	return "Grass fire to the %s: writhe (3) or rain   ·   0:%02d" % [_compass(fire["at"]), maxi(ceili(fire["left"]), 0)]


# --- What it looks like -----------------------------------------------------------------------

## (autumn colour, snow) for a climate `latitude` degrees north and `temp` degrees on average.
## Each season fades into the next over its first and last half day.
func look_at_climate(latitude: float, temp: float) -> Vector2:
	var t := fmod(_days() / DAYS + (0.0 if latitude >= 0.0 else 2.0), 4.0)  # 0 spring, 1 summer, ...
	var fade := 0.6 / DAYS
	var autumn := smoothstep(2.0 - fade, 2.0 + fade, t) * (1.0 - smoothstep(3.4, 3.8, t))
	var snow := smoothstep(3.0 - fade * 0.3, 3.0 + fade, t) * (1.0 - smoothstep(4.0 - fade, 4.0, t))
	var mild := clampf((absf(latitude) - 18.0) / 15.0, 0.0, 1.0)  # The tropics have no seasons to see.
	return Vector2(autumn * mild, snow * mild * clampf((21.0 - temp) / 6.0, 0.0, 1.0))


func _process(_delta: float) -> void:
	if _main == null or _main.rig == null:
		return
	var p: Vector3 = _main.rig.target
	var heights: WorldHeight = _main.terrain.heights
	var look := look_at_climate(WorldHeight.latitude(WorldHeight._direction(p.x, p.z)), heights.climate_at(p.x, p.z, p.y).x)
	if _look.distance_to(look) > 0.004:
		_look = look
		FogShading.set_season(look.x, look.y)
	var home := look_at_climate(WorldHeight.spawn_latitude, heights.climate_at(0.0, 0.0, 0.0).x)
	_main.tree_visual.set_season(home.x, home.y)
	_draw_fire()


func _draw_fire() -> void:
	_flames.visible = not fire.is_empty()
	if fire.is_empty():
		return
	var t := Time.get_ticks_msec() * 0.001
	var grown := 1.0 - float(fire["left"]) / FIRE_TIME
	var at: Vector3 = fire["at"]
	_flames.position = at
	for i in FLAMES:
		var a := i * 2.4
		var r := sqrt(float(i) / FLAMES) * FIRE_RADIUS * 0.75 * grown
		var x := cos(a) * r
		var z := sin(a) * r
		var f: Node3D = _flames.get_child(i)
		f.position = Vector3(x, _main.terrain.height_at(at.x + x, at.z + z) - at.y, z)
		var s := 1.6 + 1.6 * grown + sin(t * 9.0 + i * 1.9) * 0.3
		f.scale = Vector3(s, s * (1.2 + sin(t * 13.0 + i) * 0.3), s)
	_glow.position = Vector3(0, 2.0, 0)
	_glow.light_energy = 2.5 + sin(t * 11.0) * 0.6


# --- Saving -----------------------------------------------------------------------------------

## The date itself is the game's clock, so only what happened this season is kept.
func to_dict() -> Dictionary:
	var out := {"feast": feast_year, "next_fire": next_fire, "fires_out": fires_out}
	if not fire.is_empty():
		out["fire"] = [fire["at"].x, fire["at"].y, fire["at"].z, fire["left"]]
	return out


func from_dict(d: Dictionary) -> void:
	feast_year = int(d.get("feast", -1))
	next_fire = float(d.get("next_fire", -1.0))
	fires_out = int(d.get("fires_out", 0))
	var f: Array = d.get("fire", [])
	fire = {} if f.is_empty() else {"at": Vector3(f[0], f[1], f[2]), "left": float(f[3])}
	_index = index()
