class_name Houses
extends Node3D
## The noble houses that hold the kingdom. Every walled town and city is the seat of a house, and the
## villages and hamlets around it answer to the nearest seat. A house is known to the tree once its
## roots reach any of its lands; houses it has never touched cost nothing and aren't saved.
##
## Who they are (name, arms, lord, what they want) comes from the seat's seed. What they think of the
## tree is a standing from -1 to 1. It drifts toward how their towns are doing, and jumps with what
## the tree does there: they remember the last few deeds, and weigh them by what they want.
##
##   ally   sends gifts, keeps its people out of the church's crusades, and its towns come round to
##          the tree faster. A lord fond enough, with roots holding the seat, swears fealty; then
##          every town of theirs that the roots hold follows.
##   foe    sends men with axes to cut roots in its towns, and riders to the church once it is at war.
##          Writhe, or a band standing by those roots, sends the axemen home.
##
## A house whose own seat has given in to the tree does nothing more until the seat rises up.

signal message(text: String)
signal roots_lost(meters: float)

const CHECK_EVERY := 2.0  ## Game seconds between updates.
const DRIFT := 0.12  ## Per day: how fast a standing moves toward how the house's towns are doing.
const ALLY := 0.45  ## Standing at which a lord becomes a friend, and the one below which that ends.
const ALLY_ENDS := 0.25
const FOE := -0.4
const FOE_ENDS := -0.2
const FEALTY := 0.8  ## Fond enough to swear, once the roots hold the seat.
const ALLY_SWAY := 1.5  ## How much faster a friendly lord's towns come round to the tree.
const GIFT_DAYS := 3.0
const GIFT := 3.0  ## A lord's gift, in offerings of a fond town the size of the seat.
const CUT_DAYS := 2.0  ## Days between a hostile lord's axemen.
const CUT_SHAKEN := 5.0  ## ...after they were sent running.
const CUT_MARCH := 0.35  ## Days from setting out to the first axe blow.
const CUT_RADIUS := 25.0  ## Meters round the spot whose roots they cut.
const CUT_MEN := 6
const CUT_SHY := 60.0  ## A band of wardens or a levy this close keeps the axemen away.
const MEMORY := 6  ## Deeds a house remembers.
const DEED_REST := 0.4  ## Days before the same deed in the same town counts again.
const FAR := 90000.0  ## Lands farther than this from any seat have no lord.

enum { HARVEST, FAITH, CROWN, PEACE, REALM }
const WANTS := ["full barns", "to please the church", "the crown", "to be left in peace", "to keep the crown"]

const NAME_START := ["Aver", "Cor", "Dray", "Hart", "Mor", "Pell", "Rook", "Sel", "Tarn", "Wulf", "Harc", "Lang"]
const NAME_END := ["ill", "wen", "mond", "ley", "court", "by", "stone"]
const FIELDS := [Color(0.16, 0.27, 0.52), Color(0.55, 0.13, 0.15), Color(0.72, 0.55, 0.16), Color(0.20, 0.42, 0.44),
	Color(0.32, 0.33, 0.37), Color(0.60, 0.33, 0.14)]
const CHARGES := [Color(0.90, 0.87, 0.78), Color(0.90, 0.74, 0.30), Color(0.12, 0.12, 0.14)]

## What a deed is worth to each kind of house (in WANTS order), and how it is remembered.
const DEEDS := {
	"fed": [[0.16, 0.06, 0.08, 0.10, 0.06], "You fed %s when its barns were low."],
	"fruit": [[0.06, 0.02, 0.03, 0.04, 0.02], "You sent fruit to %s."],
	"rain": [[0.08, 0.02, 0.03, 0.04, 0.02], "You brought rain to the fields of %s."],
	"bloom": [[0.02, -0.03, 0.03, 0.05, 0.02], "You blossomed, and %s talked of nothing else."],
	"writhe": [[-0.05, -0.08, -0.03, -0.12, -0.08], "The ground heaved under %s."],
	"lightning": [[-0.10, -0.12, -0.05, -0.15, -0.12], "Your lightning fell on %s."],
	"robbed": [[-0.14, -0.08, -0.12, -0.10, -0.14], "You tipped over wagons on the road to %s."],
	"prayer": [[0.08, -0.03, 0.05, 0.08, 0.03], "You answered a prayer in %s."],
	"sworn": [[-0.12, -0.35, -0.08, -0.10, -0.30], "%s swore itself to you behind their back."],
	"taken": [[-0.45, -0.50, -0.30, -0.60, -0.55], "You took %s by fear."],
	"cathedral": [[-0.05, -0.50, 0.40, -0.10, -0.40], "You brought down the cathedral of %s."],
}

const HOME_CUT_HEIGHT := 12.0  ## Meters: a young tree's roots in Thornwick aren't worth a lord's axemen.

var houses := {}  ## Seat id -> record (see _new_house).
var of := {}  ## Settlement id (towns the roots reached) -> seat id, or "" if it has no lord.
var cut := {}  ## Axemen on their way: {seat, town, at, from, start, due}. One party at a time.

var _main
var _settlements: Settlements
var _clock := 0.0
var _task := -1
var _asked: Array = []  ## The settlements the running task is finding seats for.
var _found: Array = []  ## Its answers: a seat settlement (or {}) for each.
var _men: Array[MeshInstance3D] = []
var _men_house := ""  ## Whose colours the men wear now.
var _rng := RandomNumberGenerator.new()


func setup(main) -> void:
	_main = main
	_settlements = main.terrain.heights.settlements
	_rng.seed = 7741


# --- Who they are ---------------------------------------------------------------------------------

## The house seated in settlement `s`: {name, lord, title, want, field, charge, emblem}.
static func identity(s: Dictionary) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(s["seed"]), "house"])
	rng.randi()
	var female := rng.randf() < 0.45
	var royal: bool = s.get("capital", false) or s.get("crown", false)
	var firsts: Array = Names.FEMALE if female else Names.MALE
	var first: String = firsts[rng.randi() % firsts.size()]
	var title := ("Queen" if female else "King") if royal else ("Lady" if female else "Lord")
	# Neighbouring seats never want the same thing: each of a town cell's eight neighbours differs.
	var p: Vector2 = s["pos"]
	var want := posmod(floori(p.x / Settlements.TOWN_CELL) + 2 * floori(p.y / Settlements.TOWN_CELL), REALM)
	return {"name": NAME_START[rng.randi() % NAME_START.size()] + NAME_END[rng.randi() % NAME_END.size()],
		"lord": "%s %s" % [title, first], "want": REALM if royal else want,
		"field": FIELDS[rng.randi() % FIELDS.size()], "charge": CHARGES[rng.randi() % CHARGES.size()],
		"emblem": rng.randi() % 4}


## The seat that settlement `s` answers to: itself if walled, else the nearest one (the king's reach
## is a little longer). An empty dictionary if there is none within FAR. Thread-safe, and slow the
## first time in new country, so it runs on a worker.
static func seat_of(settlements: Settlements, s: Dictionary) -> Dictionary:
	if int(s["tier"]) >= Settlements.TOWN:
		return s
	var p: Vector2 = s["pos"]
	var best := {}
	var best_d := FAR
	var size := Settlements.TOWN_CELL
	var c := Vector2i(floori(p.x / size), floori(p.y / size))
	for ring in 4:
		# A town in this ring is at least this far away: stop once nothing nearer can turn up.
		if best_d < (ring - 1) * size:
			break
		for x in range(-ring, ring + 1):
			for z in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring:
					continue
				var o := settlements.cell(c + Vector2i(x, z), Settlements.TOWN)
				if not o.is_empty() and p.distance_to(o["pos"]) < best_d:
					best_d = p.distance_to(o["pos"])
					best = o
	var city := settlements.cell(Vector2i(floori(p.x / Settlements.CITY_CELL), floori(p.y / Settlements.CITY_CELL)), Settlements.CITY)
	for o: Dictionary in [city] + settlements.capitals():
		if not o.is_empty() and p.distance_to(o["pos"]) / 1.3 < best_d:
			best_d = p.distance_to(o["pos"]) / 1.3
			best = o
	return best


func _new_house(seat: Dictionary) -> Dictionary:
	var h := identity(seat)
	h["seat"] = {"id": seat["id"], "name": seat["name"], "pos": seat["pos"], "people": seat["people"],
		"seed": seat["seed"], "capital": seat.get("capital", false), "crown": seat.get("crown", false)}
	h["standing"] = [0.0, -0.15, 0.05, 0.0, -0.1][h["want"]]
	h["stance"] = ""  # "", "ally" or "foe"
	h["fealty"] = false
	h["deeds"] = []  # Newest last: [game time, kind, town name].
	h["next_gift"] = 0.0
	h["next_cut"] = 0.0
	return h


## The house that holds town `id`, or an empty dictionary.
func holder(id: String) -> Dictionary:
	return houses.get(of.get(id, ""), {})


static func title(h: Dictionary) -> String:
	return "%s of House %s" % [h["lord"], h["name"]]


## Ids of the towns of house `seat` that the roots have reached.
func lands(seat: String) -> PackedStringArray:
	var out := PackedStringArray()
	for id in of:
		if of[id] == seat and not _main.town_life.place(id).is_empty():
			out.append(id)
	return out


# --- Simulation -----------------------------------------------------------------------------------

func sim_step(delta: float) -> void:
	if not cut.is_empty():
		_step_cut()
	_clock += delta
	if _clock < CHECK_EVERY:
		return
	var per_day: float = _clock / _main.DAY_LENGTH
	_clock = 0.0
	_ask()
	for seat in houses:
		_step_house(seat, houses[seat], per_day)


## Finds the lord of any town that has no answer yet, on a worker thread.
func _ask() -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		finish()
	_asked = []
	for id: String in _main.town_life.places():
		if not of.has(id):
			_asked.append(_main.town_life.place(id)["s"])
	if not _asked.is_empty():
		_task = WorkerThreadPool.add_task(_look.bind(_asked), false, "noble houses")


func _look(asked: Array) -> void:
	var out := []
	for s in asked:
		out.append(seat_of(_settlements, s))
	_found = out


## Waits for the running search and takes its answers.
func finish() -> void:
	if _task < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	for i in _asked.size():
		var s: Dictionary = _asked[i]
		var seat: Dictionary = _found[i]
		of[s["id"]] = seat.get("id", "")
		if seat.is_empty() or houses.has(seat["id"]):
			continue
		var h := _new_house(seat)
		h["next_gift"] = _main.sim_time
		h["next_cut"] = _main.sim_time
		houses[seat["id"]] = h
		message.emit("You are on the land of %s, who wants %s. H shows the lords you know." % [title(h), WANTS[h["want"]]])


func _step_house(seat: String, h: Dictionary, per_day: float) -> void:
	var life: TownLife = _main.town_life
	var own := lands(seat)
	if own.is_empty():
		return
	var seat_rule: String = life.towns[seat]["rule"] if life.towns.has(seat) else ""
	if seat_rule == "taken":
		h["stance"] = ""
		h["fealty"] = false
		return  # Nobody gives orders from a town that has given in.
	h["standing"] = move_toward(float(h["standing"]), _leaning(h, own), per_day * DRIFT)
	var st: float = h["standing"]
	match h["stance"]:
		"":
			if st >= ALLY:
				h["stance"] = "ally"
				h["next_gift"] = _main.sim_time
				message.emit("%s calls you a friend. No one from their lands will march against you." % title(h))
			elif st <= FOE:
				h["stance"] = "foe"
				h["next_cut"] = _main.sim_time + 0.3 * float(_main.DAY_LENGTH)
				message.emit("%s has had enough of you, and is handing out axes." % title(h))
		"ally":
			if st < ALLY_ENDS:
				h["stance"] = ""
				h["fealty"] = false
				message.emit("%s no longer calls you a friend." % title(h))
			else:
				_befriend(seat, h, life)
		"foe":
			if st > FOE_ENDS:
				h["stance"] = ""
				message.emit("%s calls the axemen home. There is peace between you, for now." % title(h))
			elif cut.is_empty() and _main.sim_time >= float(h["next_cut"]):
				_send_axes(seat, h, own)


## Where a standing settles if the tree does nothing: how the house's own towns are faring.
func _leaning(h: Dictionary, own: PackedStringArray) -> float:
	var love := 0.0
	var fear := 0.0
	var food := 0.0
	for id in own:
		var t: Dictionary = _main.town_life.place(id)
		love += float(t["love"])
		fear += float(t["fear"])
		food += float(t["food"])
	love /= own.size()
	fear /= own.size()
	food /= own.size()
	var church: Church = _main.church
	var out := 1.2 * (love - 0.25) - 1.1 * maxf(fear - 0.1, 0.0)
	match h["want"]:
		HARVEST:
			out += 1.2 * (food - 0.6)
		FAITH:
			out -= 0.4 if church.active and not church.fallen else 0.2
		CROWN:
			out += 0.35 if church.fallen else (0.15 if church.active else 0.05)
		PEACE:
			out += 0.1 - 0.5 * maxf(fear - 0.1, 0.0)
		REALM:
			out -= 0.3 if church.active else 0.15
	if _main.realms != null:
		out += _main.realms.lean_on_lords(own[0])  # What their king or queen thinks.
	return clampf(out, -1.0, 1.0)


func _befriend(seat: String, h: Dictionary, life: TownLife) -> void:
	if not h["fealty"] and float(h["standing"]) >= FEALTY and life.towns.has(seat) and life.held(life.towns[seat]):
		h["fealty"] = true
		message.emit("%s kneels among your roots in %s and swears fealty. Every town of theirs that your roots hold will follow." % [title(h), h["seat"]["name"]])
	if _main.sim_time < float(h["next_gift"]):
		return
	h["next_gift"] = _main.sim_time + GIFT_DAYS * float(_main.DAY_LENGTH)
	var tree: TreeState = _main.tree
	var k := GIFT * (1.0 + log(maxf(float(h["seat"]["people"]), 1.0)) / log(10.0))
	tree.water = minf(tree.water + TownLife.OFFER_WATER * k, tree.water_cap())
	tree.nutrients = minf(tree.nutrients + TownLife.OFFER_NUTRIENTS * k, tree.nutrient_cap())
	tree.energy = minf(tree.energy + TownLife.OFFER_ENERGY * k, tree.energy_cap())
	message.emit("%s sends wagons of water and dung to your roots: %.0f water, %.0f nutrients, %.0f energy." % [
		title(h), TownLife.OFFER_WATER * k, TownLife.OFFER_NUTRIENTS * k, TownLife.OFFER_ENERGY * k])


# --- What the tree does ---------------------------------------------------------------------------

## The tree did something to town `id` (see DEEDS); its lord hears of it.
func deed(id: String, kind: String) -> void:
	var h := holder(id)
	if h.is_empty():
		return
	if kind == "sworn" and h["fealty"]:
		return  # It was the lord's own word.
	var name: String = _main.town_life.place(id)["s"]["name"]
	var rest: float = DEED_REST * _main.DAY_LENGTH
	for d in h["deeds"]:
		if d[1] == kind and d[2] == name and _main.sim_time - float(d[0]) < rest:
			return
	h["standing"] = clampf(float(h["standing"]) + float(DEEDS[kind][0][h["want"]]), -1.0, 1.0)
	h["deeds"].append([_main.sim_time, kind, name])
	if _main.realms != null:
		_main.realms.deed(id, kind, name)
	if h["deeds"].size() > MEMORY:
		h["deeds"].pop_front()


## The cathedral fell: every lord the tree knows hears of it, wherever they sit.
func seat_fell(capital: String) -> void:
	if _main.realms != null:
		_main.realms.seat_fell(capital)
	for seat in houses:
		var h: Dictionary = houses[seat]
		h["standing"] = clampf(float(h["standing"]) + float(DEEDS["cathedral"][0][h["want"]]), -1.0, 1.0)
		h["deeds"].append([_main.sim_time, "cathedral", capital])
		if h["deeds"].size() > MEMORY:
			h["deeds"].pop_front()


## How fast town `id` comes round to the tree, for its lord's sake.
func sway_mult(id: String) -> float:
	var h := holder(id)
	return ALLY_SWAY if not h.is_empty() and h["stance"] == "ally" else 1.0


## Whether the lord of town `id` has sworn fealty (the town follows once roots hold it).
func follows(id: String) -> bool:
	var h := holder(id)
	return not h.is_empty() and h["fealty"]


## Whether the lord of town `id` keeps its people out of the church's crusades.
func forbids_crusade(id: String) -> bool:
	var h := holder(id)
	return not h.is_empty() and h["stance"] == "ally"


# --- Axemen ---------------------------------------------------------------------------------------

func _send_axes(seat: String, h: Dictionary, own: PackedStringArray) -> void:
	h["next_cut"] = _main.sim_time + CUT_DAYS * float(_main.DAY_LENGTH)
	var church: Church = _main.church
	if church.active and not church.fallen:
		church.recruits = mini(church.recruits + 1, 6)
	# Where the roots are thickest in one of their towns, out of reach of the tree's bands.
	var best := 0.0
	var where := ""
	var at := Vector2.ZERO
	for id in own:
		if id == Roads.THORNWICK and _main.tree.height < HOME_CUT_HEIGHT:
			continue
		for c: int in _main.town_life.cells_in(id):
			var l: float = _main.roots.cell_lengths.get(c, 0.0) * _rng.randf_range(0.5, 1.0)
			if l > best:
				var p: Vector3 = _main.soil.cell_center(c)
				if not _guarded(Vector2(p.x, p.z)):
					best = l
					where = id
					at = Vector2(p.x, p.z)
	if where == "":
		return
	var town: Dictionary = _main.town_life.place(where)["s"]
	var from: Vector2 = town["pos"]
	if from.distance_to(at) < 30.0:
		from = at + Vector2(80.0, 0.0)
	elif from.distance_to(at) > 250.0:
		from = at + (from - at).normalized() * 250.0
	cut = {"seat": seat, "town": where, "at": at, "from": from, "start": _main.sim_time,
		"due": _main.sim_time + CUT_MARCH * float(_main.DAY_LENGTH)}
	message.emit("%s sends men with axes to your roots in %s. Writhe (3) or a band standing there will turn them back." % [title(h), town["name"]])


func _guarded(at: Vector2) -> bool:
	for b: Wardens.Band in _main.wardens.bands:
		if b.state != "travel" and Vector2(b.pos.x, b.pos.z).distance_to(at) < CUT_SHY:
			return true
	return false


func _step_cut() -> void:
	var town: Dictionary = _main.town_life.place(cut["town"])
	var name: String = town["s"]["name"] if not town.is_empty() else ""
	var h: Dictionary = houses.get(cut["seat"], {})
	if name == "" or h.is_empty() or h["stance"] != "foe":
		cut = {}
		return
	if _guarded(cut["at"]):
		h["next_cut"] = _main.sim_time + CUT_SHAKEN * float(_main.DAY_LENGTH)
		cut = {}
		message.emit("The axemen see who is standing over your roots in %s, and go home." % name)
		return
	if _main.sim_time < float(cut["due"]):
		return
	var at: Vector2 = cut["at"]
	cut = {}
	var lost: float = _main.roots.cut_area(Vector3(at.x, 0.0, at.y), CUT_RADIUS, _main.offshoots)
	if lost > 0.0:
		roots_lost.emit(lost)
		message.emit("Axemen of House %s cut %.0f m of your roots in %s." % [h["name"], lost, name])


## The ground heaves: any axemen on their way run for it. Returns true if there were some.
func writhe() -> bool:
	if cut.is_empty():
		return false
	var h: Dictionary = houses.get(cut["seat"], {})
	if not h.is_empty():
		h["next_cut"] = _main.sim_time + CUT_SHAKEN * float(_main.DAY_LENGTH)
		message.emit("The ground opens in front of House %s's axemen. They drop their axes and run." % h["name"])
	cut = {}
	return true


## Where the axemen are now: walking up from the town, then hacking at the roots.
func men_positions() -> PackedVector3Array:
	var out := PackedVector3Array()
	if cut.is_empty():
		return out
	var at: Vector2 = cut["at"]
	var from: Vector2 = cut["from"]
	var f := clampf((_main.sim_time - float(cut["start"])) / maxf(float(cut["due"]) - float(cut["start"]), 0.001) / 0.8, 0.0, 1.0)
	var c := from.lerp(at, f)
	var dir := (at - from).normalized()
	var side := Vector2(-dir.y, dir.x)
	for i in CUT_MEN:
		var row := side * ((i % 2) * 1.6 - 0.8) - dir * (float(i / 2) * 1.8)
		var ring := Vector2.from_angle(TAU * i / CUT_MEN) * 2.4
		var p := c + row.lerp(ring, smoothstep(0.9, 1.0, f))
		out.append(Vector3(p.x, _main.terrain.height_at(p.x, p.y), p.y))
	return out


func _process(_delta: float) -> void:
	if _main == null or (cut.is_empty() and _men.is_empty()):
		return
	var spots := men_positions()
	if not spots.is_empty() and _men_house != cut["seat"]:
		_men_house = cut["seat"]
		var h: Dictionary = houses[_men_house]
		var mesh := _axeman_mesh(h["field"], h["charge"])
		while _men.size() < CUT_MEN:
			var mi := MeshInstance3D.new()
			mi.material_override = VillageBuilder.shared()
			add_child(mi)
			_men.append(mi)
		for mi in _men:
			mi.mesh = mesh
	var show_men: bool = not spots.is_empty() and not _main.root_view
	for i in _men.size():
		var mi := _men[i]
		mi.visible = show_men and _main.perception.sees(spots[i])
		if not mi.visible:
			continue
		var at: Vector2 = cut["at"]
		var to := at - Vector2(spots[i].x, spots[i].z)
		var working := to.length() < 3.0
		var swing := sin(_main.sim_time * 5.0 + i) if working else 0.0
		mi.position = spots[i] + Vector3(0, absf(sin(_main.sim_time * 7.0 + i)) * (0.0 if working else 0.05), 0)
		mi.rotation = Vector3(0.18 * swing + (0.12 if working else 0.0), atan2(to.x, to.y), 0.0)


## A man-at-arms in his lord's colours with a felling axe. Front faces +z.
static func _axeman_mesh(field: Color, charge: Color) -> ArrayMesh:
	var kit := MeshKit.new()
	var leather := Color(0.42, 0.29, 0.17)
	var steel := Color(0.62, 0.64, 0.67)
	for x: float in [-0.12, 0.12]:
		kit.box(Vector3(x, 0.4, 0), Vector3(0.14, 0.8, 0.16), Color(0.27, 0.25, 0.24))
	kit.box(Vector3(0, 1.08, 0), Vector3(0.46, 0.62, 0.28), field)
	kit.box(Vector3(0, 1.1, 0.145), Vector3(0.12, 0.5, 0.02), charge)
	kit.box(Vector3(0, 0.79, 0), Vector3(0.48, 0.06, 0.3), leather)
	kit.box(Vector3(0, 1.52, 0), Vector3(0.24, 0.26, 0.24), Color(0.80, 0.62, 0.48))
	kit.box(Vector3(0, 1.67, 0), Vector3(0.3, 0.12, 0.3), steel)  # Kettle hat.
	kit.box(Vector3(0, 1.62, 0), Vector3(0.46, 0.03, 0.46), steel)
	for x: float in [-0.3, 0.3]:
		kit.box(Vector3(x, 1.12, 0.08), Vector3(0.12, 0.5, 0.16), field)
	kit.box(Vector3(0.3, 1.2, 0.26), Vector3(0.05, 1.3, 0.05), Color(0.50, 0.36, 0.22))
	kit.box(Vector3(0.3, 1.78, 0.38), Vector3(0.05, 0.22, 0.24), steel)
	return kit.commit()


# --- Reading it -----------------------------------------------------------------------------------

## A few words on how a lord feels, e.g. "friendly".
static func feeling(h: Dictionary) -> String:
	if h["fealty"]:
		return "sworn to you"
	if h["stance"] == "ally":
		return "your friend"
	if h["stance"] == "foe":
		return "your enemy"
	var st: float = h["standing"]
	if st >= 0.2:
		return "warming to you"
	if st <= -0.2:
		return "turning against you"
	return "undecided about you"


## The line for someone's panel: who holds their town.
func town_line(id: String) -> String:
	var h := holder(id)
	if h.is_empty():
		return ""
	var broken: bool = _main.town_life.towns.has(h["seat"]["id"]) and _main.town_life.towns[h["seat"]["id"]]["rule"] == "taken"
	return "Held by %s, %s." % [title(h), "who has fled the seat" if broken else feeling(h)]


## What a town's folk say about their lord: "lord_ally", "lord_foe" or "lord".
func talk(id: String) -> String:
	var h := holder(id)
	if h.is_empty():
		return ""
	return "lord_" + h["stance"] if h["stance"] != "" else "lord"


# --- Saving ---------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var out := {}
	for seat in houses:
		var h: Dictionary = houses[seat]
		var s: Dictionary = h["seat"]
		out[seat] = {"name": s["name"], "pos": [s["pos"].x, s["pos"].y], "people": s["people"],
			"seed": str(s["seed"]), "capital": s["capital"], "crown": s["crown"], "standing": h["standing"], "stance": h["stance"],
			"fealty": h["fealty"], "deeds": h["deeds"], "gift": h["next_gift"], "cut": h["next_cut"]}
	return {"houses": out, "of": of}


func from_dict(d: Dictionary) -> void:
	finish()
	houses.clear()
	of.clear()
	cut = {}
	var saved: Dictionary = d.get("houses", {})
	for seat in saved:
		var e: Dictionary = saved[seat]
		# The seed goes through text: JSON numbers would round it, and change who the house is.
		var h := _new_house({"id": seat, "name": e["name"], "pos": Vector2(e["pos"][0], e["pos"][1]),
			"people": int(e["people"]), "seed": int(String(e["seed"])), "capital": bool(e["capital"]), "crown": bool(e.get("crown", false))})
		h["standing"] = float(e["standing"])
		h["stance"] = String(e["stance"])
		h["fealty"] = bool(e["fealty"])
		h["deeds"] = e["deeds"]
		h["next_gift"] = float(e["gift"])
		h["next_cut"] = float(e["cut"])
		houses[seat] = h
	var links: Dictionary = d.get("of", {})
	for id in links:
		of[id] = String(links[id])


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
