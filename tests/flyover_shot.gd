extends SceneTree
## Screenshots of the streamed ground at noon, from the valley out to 100 km away, and one from high above.
## Run: xvfb-run godot --path . --rendering-driver opengl3 --script res://tests/flyover_shot.gd -- <outdir> [reveal] [biomes]
## "biomes" adds a shot of the nearest stretch of each far biome.
## "towns" shows the capital, a town, a village and a hamlet from high up and close in.
## "far" shows close-ups 1,000 and 5,000 km out, where the ground would shake without the floating origin.

var _main: Node
var _frame := 0
var _shots := [
	["valley", Vector3(0, 0, 0), 120.0],
	["valley_high", Vector3(0, 0, 0), 600.0],
	["near_20km", Vector3(20000, 0, 3000), 900.0],
	["far_100km", Vector3(100000, 0, 0), 2500.0],
	["coast_high", Vector3(0, 0, 0), 120000.0],
]
var _wait := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	if _frame == 3:
		_main.process_mode = Node.PROCESS_MODE_DISABLED
		_main.sim_time = _main.DAY_LENGTH * 0.23  # Late morning.
		_main.sim_step(0.01)
		_main._process(0.016)  # Moves the sun to the new time (the main node is paused).
		_main.rig.bounds = INF
		_main.terrain.process_mode = Node.PROCESS_MODE_ALWAYS
		_main.rig.process_mode = Node.PROCESS_MODE_ALWAYS
		_main.forest.process_mode = Node.PROCESS_MODE_ALWAYS
		if "reveal" in OS.get_cmdline_user_args():
			# Preview only: show the land as if the tree could see it all.
			var white := Image.create(1, 1, false, Image.FORMAT_L8)
			white.fill(Color.WHITE)
			var tex := ImageTexture.create_from_image(white)
			for m in FogShading._made:
				m.set_shader_parameter("fog_map", tex)
		if "biomes" in OS.get_cmdline_user_args():
			_shots.clear()  # Only the biome shots.
			_add_biome_shots()
		if "towns" in OS.get_cmdline_user_args():
			_shots = _town_shots()
		if "church" in OS.get_cmdline_user_args():
			_shots = _church_shots()
		if "moods" in OS.get_cmdline_user_args():
			_shots = _mood_shots()
		if "wardens" in OS.get_cmdline_user_args():
			_shots = _warden_shots()
		if "storm" in OS.get_cmdline_user_args():
			_shots = _storm_shots()
		if "threats" in OS.get_cmdline_user_args():
			_shots = _threat_shots()
		if "realms" in OS.get_cmdline_user_args():
			_shots = _realm_shots()
		if "trade" in OS.get_cmdline_user_args():
			_shots = _trade_shots()
		if "lords" in OS.get_cmdline_user_args():
			_shots = _lord_shots()
		if "globe" in OS.get_cmdline_user_args():
			var gr := GlobeView.R
			_shots = [["globe_far", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.5, gr * 3.1],
				["globe_morning", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.3, gr * 2.2],
				["globe_home", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.5, gr + 1800.0],
				["globe_night", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.75, gr * 2.0],
				["globe_cities", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.3, gr * 1.3]]
		if "far" in OS.get_cmdline_user_args():
			_shots = [["far_1000km_close", Vector3(825336, 0, 564643), 25.0],
				["far_1000km", Vector3(825336, 0, 564643), 150.0],
				["far_5000km_close", Vector3(4952014, 0, 3387855), 25.0],
				["home_close", Vector3(6, 0, 4), 25.0]]
	if OS.get_environment("FLY_ONLY") != "" and _wait == 0:  # Only the shots whose name has this in it.
		_shots = _shots.filter(func(sh: Array) -> bool: return OS.get_environment("FLY_ONLY") in sh[0])
	if _shots.is_empty():
		return true
	var shot: Array = _shots[0]
	if _wait == 0 and shot[0].begins_with("threat_"):
		shot[1] = _stage_threat(shot[0].trim_prefix("threat_").get_slice("_", 0))
	if _wait == 0:
		_main.rig.target = shot[1]
		_main.lords_panel.visible = shot[0] in ["lords_panel", "realm_panel"]
		_main.rig.distance = shot[2]
		_main.rig.set("_distance_goal", shot[2])
		_main.rig._apply()
		_main.update_origin()
		var cam_world := FloatingOrigin.to_world(_main.rig.camera.global_position)
		_main.terrain.update_view(cam_world)
		_main.terrain.finish_now()
		if _main.perception.follow(shot[1], Perception.level_for(shot[2])):
			FogShading.set_window(_main.perception.window_origin, _main.perception.window_size())
		if "reveal" in OS.get_cmdline_user_args():
			FogShading.set_window(Vector2(-1e7, -1e7), 2e7)  # The white map covers the whole planet.
			if "towns" in OS.get_cmdline_user_args():
				_main.perception.add_circle(shot[1], 1500.0)  # So the townsfolk and travellers show.
				_main.sim_time = _main.DAY_LENGTH * 0.2  # Late morning: busy streets.
		_main.forest.finish_now(cam_world)
		_main.towns.finish_now(cam_world)
		_main.road_view.finish_now(cam_world)
		_main.crowds.wait_for_scan = true
		_main.crowds.refresh(cam_world, _main.sim_time)
		print("people: %s" % _main.crowds.stats)
		if shot[0].begins_with("listen"):  # Click whoever is nearest the middle and show what they say.
			_main.crowds.pick(shot[1], 60.0)
			if _main.crowds.selected >= 0:
				_main.rig.target = _main.crowds.selected_pos
				_main.rig._apply()
				_main.crowds.refresh(FloatingOrigin.to_world(_main.rig.camera.global_position), _main.sim_time)
			var info: Dictionary = _main.crowds.describe(_main.sim_time + 40.0, _main.hour())
			print("listening to: %s (seed %d, t %.0f, hour %.1f)" % [info, _main.crowds.selected, _main.sim_time + 40.0, _main.hour()])
			_main.hud.show_stranger(info)
		if "globe" in shot[0]:
			_main.globe.finish_build()
			_main.globe.open_now(shot[4])
			_main.globe._refresh_marks()
		if shot[0].begins_with("banner_") or shot[0].begins_with("raid") or shot[0].begins_with("globe"):
			_main.hud.show_banner("")  # The start banner would cover the flag.
		if shot.size() > 3:  # A time of day for this shot.
			_main.sim_time = shot[3]
			if shot[0] == "trade_wreck":
				_main.caravans.out[0]["at"] = _main.caravans._meters(_main.caravans.out[0])
				_main.caravans.out[0]["wreck"] = shot[3] - 10.0
			_main._process(0.016)
		print("trees around: %d" % _main.forest.tree_count())
		_main._env.fog_density = 0.0009 * minf(1.0, 150.0 / shot[2])
	_wait += 1
	if _wait < 8:
		return false
	_wait = 0
	var dir: String = OS.get_cmdline_user_args()[0] if OS.get_cmdline_user_args().size() > 0 else "/tmp"
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, shot[0]])
	print("saved %s: %d chunks" % [shot[0], _main.terrain.stats["chunks"]])
	_shots.pop_front()
	return _shots.is_empty()


## Roots reach the nearest town, which grows fond of the tree; then listen to one of its folk.
func _mood_shots() -> Array:
	var st: Settlements = _main.terrain.heights.settlements
	var town := {}
	for s in st.near(0, 0, 9000.0):
		if not s.get("capital", false) and s["tier"] >= Settlements.VILLAGE:
			town = s
			break
	var c: Vector2 = town["pos"]
	var roots: RootNetwork = _main.roots
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	var link := int(c.length() / 50.0)
	for k in range(1, link + 1):
		var q := c * (float(k) / link)
		pts.append(Vector3(q.x, _main.terrain.height_at(q.x, q.y), q.y))
		parents.append(k - 1)
	roots.load_points(pts, parents)
	_main.town_life.sim_step(TownLife.CHECK_EVERY)
	for i in 6:
		_main.town_life.felt("bloom")
	_main.town_life.felt("fruit")
	if "sworn" in OS.get_cmdline_user_args():  # The town has sworn itself to the tree.
		var rec: Dictionary = _main.town_life.towns.get(town["id"], {})
		if not rec.is_empty():
			rec["rule"] = "sworn"
			rec["faith"] = 0.1
	if "taken" in OS.get_cmdline_user_args():  # Or it has given in out of fear.
		var rec2: Dictionary = _main.town_life.towns.get(town["id"], {})
		if not rec2.is_empty():
			rec2["rule"] = "taken"
			rec2["fear"] = 0.9
	_main.towns.set_rules(_main.town_life.rules())
	var p := Vector3(c.x, 0, c.y)
	if "raid" in OS.get_cmdline_user_args():  # The church's raiders burning roots in the town.
		var ch: Church = _main.church
		ch.process_mode = Node.PROCESS_MODE_ALWAYS
		var b := Church.Band.new()
		b.kind = "raid"
		b.town = Church.with_spot(town, _main.terrain.heights)
		var spot: Vector2 = b.town["spot"]
		b.route = PackedVector2Array([c + Vector2(-500, 0), spot])
		b.cum = Crowds._running(b.route)
		b.s = b.length()
		b.state = "ravage"
		b.clock = 30.0
		b.fear.resize(10)
		ch.bands.append(b)
		_main.perception.add_circle(p, 600.0)
		var sp3 := Vector3(spot.x, 0, spot.y)
		var shots := [["raid_town", sp3, 40.0, _main.DAY_LENGTH * 0.62], ["raid_day", sp3, 35.0, _main.DAY_LENGTH * 0.25]]
		if "levy" in OS.get_cmdline_user_args():
			var w: Wardens = _main.wardens
			w.process_mode = Node.PROCESS_MODE_ALWAYS
			w.muster(town)
			var lv: Wardens.Band = w.bands[w.bands.size() - 1]
			lv.pos = w._ground(spot + Vector2(minf(float(b.town["spot_r"]), 16.0) + 4.0, 2))
			lv.face = Vector2(-1, 0)
			shots.append(["raid_levy", sp3 + Vector3(10, 0, 2), 34.0, _main.DAY_LENGTH * 0.25])
		return shots
	var sq: Array = TownPlan.make(town, _main.terrain.heights).squares
	# The pole stands to one side of the green (TownStreamer._raise_banners); aim at its cloth.
	var flag := p if sq.is_empty() else p + Vector3(sq[0][0].x + float(sq[0][1]) * 0.55 + 4.0, 0, sq[0][0].y)
	return [["listen_town_mood", p + Vector3(10, 0, 10), 45.0], ["banner_close", flag + Vector3(0, 0, -10), 50.0], ["banner_town", flag, 160.0]]


## Root wardens: one band standing by the trunk facing a few zealots, one running through the roots.
func _warden_shots() -> Array:
	var tree: TreeState = _main.tree
	tree.height = 13.0
	tree.stage = 3
	tree.energy = 9000.0
	tree.nutrients = 9000.0
	var roots: RootNetwork = _main.roots
	var pts := PackedVector3Array([roots.points[0]])
	var parents := PackedInt32Array([-1])
	for k in range(1, 41):
		pts.append(Vector3(k * 10.0, 0.0, sin(k * 0.4) * 6.0))
		parents.append(k - 1)
	roots.load_points(pts, parents)
	var w: Wardens = _main.wardens
	w.process_mode = Node.PROCESS_MODE_ALWAYS  # Draws them (the main node is paused).
	w.bands.clear()
	_main.town_life.towns["test"] = {"rule": "sworn", "s": {"id": "test", "name": "Test", "pos": Vector2(1e7, 1e7), "radius": 1.0}}
	w.grow()
	w.grow()
	var a: Wardens.Band = w.bands[0]
	a.pos = _main.wardens._ground(Vector2(28, 10))
	a.face = Vector2(1, 0)
	var b: Wardens.Band = w.bands[1]
	w.send(b, Vector3(390, 0, 0))
	w.muster({"id": "test", "name": "Test", "people": 900, "pos": Vector2(20, 2)})  # A levy beside them.
	var lv: Wardens.Band = w.bands[2]
	lv.face = Vector2(1, 0)
	for i in 30:
		w.sim_step(0.1)
	w.selected = 0
	_main.town_life.towns.erase("test")
	_main.perception.add_circle(Vector3(200, 0, 0), 600.0)
	var noon: float = _main.DAY_LENGTH * 0.2
	return [["wardens_up", a.pos, 22.0, noon], ["wardens_travel", b.pos, 110.0, noon],
		["levy_up", lv.pos, 12.0, noon]]


## Soldiers of a kingdom at war on the road, the crowns in the lords panel, and the borders on the globe.
func _realm_shots() -> Array:
	var realms: Realms = _main.realms
	realms.process_mode = Node.PROCESS_MODE_ALWAYS
	_main.lords_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_trade_shots()
	for r in realms.realms.values():
		realms._meet(r, false)
	realms.realms["capital"]["attitude"] = -0.5
	realms.realms["capital"]["stance"] = "foe"
	realms._judge(realms.realms["crown:0"], 0.3, "You sent them wagons of fruit.")
	realms._judge(realms.realms["crown:1"], 0.2, "You fed their army.")
	realms.declare("capital", "crown:1")
	realms.war["front"] = -0.4
	var noon: float = _main.DAY_LENGTH * 0.2
	var m: Dictionary = _main.caravans.out[0]
	_main.caravans.out.clear()
	m["realm"] = "capital"
	m["days"] = 1e6
	realms.march = m
	var p: Vector2 = Crowds._at(m["path"], m["cum"], float(m["from"]["radius"]) + 54.0)[0]
	var at := Vector3(p.x, 0, p.y)
	var gr := GlobeView.R
	return [["realm_march", at, 20.0, noon], ["realm_panel", at, 40.0, noon],
		["realm_globe", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.4, gr * 1.09],
		["realm_globe_far", Vector3(6, 0, 4), 25.0, _main.DAY_LENGTH * 0.4, gr * 1.5]]


## Wagons on the road out of a village, then the same wagons tipped over.
func _trade_shots() -> Array:
	var trade: Caravans = _main.caravans
	trade.process_mode = Node.PROCESS_MODE_ALWAYS
	var st: Settlements = _main.terrain.heights.settlements
	var noon: float = _main.DAY_LENGTH * 0.2
	for s in st.near(0, 0, 12000.0):
		if s["tier"] >= Settlements.TOWN:
			continue
		_main.town_life.towns[s["id"]] = _main.town_life._new_record(s)
		trade._asked = s
		trade._look(s)
		trade._links[s["id"]] = trade._found
		trade._send(s["id"])
		if not trade.out.is_empty():
			break
	var c: Dictionary = trade.out[0]
	var walked := float(c["from"]["radius"]) + 60.0
	c["start"] = noon - walked / Caravans.WALK
	var p: Vector2 = Crowds._at(c["path"], c["cum"], walked - 6.0)[0]
	var at := Vector3(p.x, 0, p.y)
	_main.perception.add_circle(at, 200.0)
	# And Thornwick's own, passing the tree.
	_main.village.discovered = true
	trade._asked = _main.terrain.heights.roads.thornwick
	trade._look(trade._asked)
	trade._links[Roads.THORNWICK] = trade._found
	trade._send(Roads.THORNWICK)
	var home: Dictionary = trade.out[1]
	home["start"] = noon - 128.0 / Caravans.WALK
	var hp: Vector2 = Crowds._at(home["path"], home["cum"], 122.0)[0]
	_main.perception.add_circle(Vector3(hp.x, 0, hp.y), 60.0)
	return [["trade_road", at, 26.0, noon], ["trade_home", Vector3(hp.x, 0, hp.y), 34.0, noon],
		["trade_wreck", at, 22.0, noon]]


## The arms over a house's seat, and a hostile lord's axemen at the roots with the lords panel open.
func _lord_shots() -> Array:
	var houses: Houses = _main.houses
	var life: TownLife = _main.town_life
	houses.process_mode = Node.PROCESS_MODE_ALWAYS
	var st: Settlements = _main.terrain.heights.settlements
	var first := {}
	for s in st.near(0, 0, 12000.0):
		var seat := Houses.seat_of(st, s)
		houses.of[s["id"]] = seat["id"]
		if not houses.houses.has(seat["id"]):
			houses.houses[seat["id"]] = houses._new_house(seat)
			life.towns[s["id"]] = life._new_record(s)
			if first.is_empty():
				first = {"town": s, "seat": seat}
	var k := 0
	for seat in houses.houses:
		houses.houses[seat]["standing"] = [-0.6, 0.55, 0.1][k % 3]
		houses.houses[seat]["stance"] = ["foe", "ally", ""][k % 3]
		for d in [["writhe", "fruit", "taken"], ["fed", "rain"], ["bloom"]][k % 3]:
			houses.houses[seat]["deeds"].append([0.0, d, houses.houses[seat]["seat"]["name"]])
		k += 1
	var c: Vector2 = first["town"]["pos"]
	var at := c + Vector2(60, 30)
	_main.perception.add_circle(Vector3(at.x, 0, at.y), 200.0)
	houses.cut = {"seat": first["seat"]["id"], "town": first["town"]["id"], "at": at, "from": c, "start": -100.0, "due": 1.0}
	_main.lords_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	var sp: Vector2 = first["seat"]["pos"]
	var noon: float = _main.DAY_LENGTH * 0.2
	return [["lords_men", Vector3(at.x, 0, at.y), 14.0, noon], ["lords_seat", Vector3(sp.x, 0, sp.y), 70.0, noon],
		["lords_gate", Vector3(sp.x, 0, sp.y), 260.0, noon], ["lords_panel", Vector3(at.x, 0, at.y), 40.0, noon]]


## Three bands of wardens fighting the templars in the cathedral close; with "fallen", after.
func _storm_shots() -> Array:
	var church: Church = _main.church
	var w: Wardens = _main.wardens
	w.process_mode = Node.PROCESS_MODE_ALWAYS
	church.process_mode = Node.PROCESS_MODE_ALWAYS
	church.active = true
	church.next_crusade = 1e9
	church.sim_step(0.1)
	var guard: Church.Band = null
	for b: Church.Band in church.bands:
		if b.kind == "guard":
			guard = b
	var mid := Vector3.ZERO
	for p in church.zealot_positions(guard):
		mid += p / guard.size()
	var f: Vector2 = church._close["front"]
	w.bands.clear()
	for k in 3:
		var b := Wardens.Band.new()
		var at := Vector2(mid.x, mid.z) + f * 26.0 + Vector2(f.y, -f.x) * (-14.0 + k * 14.0)
		b.pos = w._ground(at)
		b.face = -f
		w.bands.append(b)
	for i in 50:
		church.sim_step(0.1)
		w.sim_step(0.1)
	_main.perception.add_circle(mid, 400.0)
	var noon: float = _main.DAY_LENGTH * 0.2
	if "fallen" in OS.get_cmdline_user_args():
		for b: Wardens.Band in w.bands:
			b.count = 6.0
		while not church.fallen:
			church.sim_step(0.1)
			w.sim_step(0.1)
		return [["storm_fallen", mid + Vector3(f.x, 0, f.y) * 10.0, 140.0, noon]]
	return [["storm_fight", mid + Vector3(f.x, 0, f.y) * 12.0, 55.0, noon]]


## A grown tree with one crusade burning its trunk and another coming down the valley road.
func _church_shots() -> Array:
	var tree: TreeState = _main.tree
	tree.height = 9.0
	_main.tree_visual.show_height(tree.height, 1.0)
	var church: Church = _main.church
	church.process_mode = Node.PROCESS_MODE_ALWAYS
	church.rouse()
	church.finish_route()
	church._send_crusade()
	church.bands[0].s = church.bands[0].length()
	church.bands[0].state = "burn"
	church._send_crusade()
	church.bands[1].s = church.bands[1].length() - 45.0
	_main.perception.add_circle(Vector3.ZERO, 400.0)
	if "dead" in OS.get_cmdline_user_args():  # The Death Tree's dead go for the zealots at the trunk.
		tree.skills.levels["evo_death"] = 1
		var evo: Evolution = _main.evolution
		evo.process_mode = Node.PROCESS_MODE_ALWAYS
		var ring := church.zealot_positions(church.bands[0])
		for k in 4:
			evo._add_thrall(ring[(k * 2) % ring.size()] * 1.8)
		for i in 30:
			evo._step_thralls(0.1)
		evo._process(0.1)
		church.bands[0].fear.fill(0.0)  # Keep them standing for the picture.
		church.bands[0].state = "burn"
		return [["church_dead_dusk", Vector3(0, 0, 0), 26.0, (13.0 / 24.0 - 0.02) * _main.DAY_LENGTH]]
	var dusk: float = (13.0 / 24.0 - 0.02) * _main.DAY_LENGTH  # About 7 in the evening.
	var day: float = _main.DAY_LENGTH * 0.23
	var march := Vector3.ZERO
	for p in church.zealot_positions(church.bands[1]):
		march += p / church.bands[1].size()
	return [["church_burn", Vector3(0, 0, 0), 28.0, day], ["church_burn_dusk", Vector3(0, 0, 0), 28.0, dusk],
		["church_march", march, 26.0, day], ["church_march_dusk", march, 26.0, dusk],
		["church_wide_dusk", Vector3(-12, 0, -10), 55.0, dusk]]


## The threat ladder: each kind at work, at the tree size it comes at.
func _threat_shots() -> Array:
	_main.threats.process_mode = Node.PROCESS_MODE_ALWAYS
	_main.tree_visual.process_mode = Node.PROCESS_MODE_ALWAYS
	_main.perception.add_circle(Vector3.ZERO, 120.0)
	var day: float = _main.DAY_LENGTH * 0.23
	var dusk: float = (13.0 / 24.0 - 0.02) * _main.DAY_LENGTH
	return [["threat_deer", Vector3.ZERO, 12.0, day], ["threat_gatherers", Vector3.ZERO, 11.0, day],
		["threat_boars", Vector3.ZERO, 16.0, day], ["threat_bandits", Vector3.ZERO, 30.0, dusk],
		["threat_woodsmen", Vector3.ZERO, 26.0, day], ["threat_hunter", Vector3.ZERO, 30.0, dusk]]


## Grows the tree to the size `kind` comes at, sends a band and walks it to its work. Returns
## where the camera should look.
func _stage_threat(kind: String) -> Vector3:
	var th: Threats = _main.threats
	th.bands.clear()
	var heights := {"deer": 2.2, "gatherers": 3.6, "boars": 5.5, "bandits": 13.0, "woodsmen": 20.0, "hunter": 31.0}
	var tree: TreeState = _main.tree
	tree.height = heights[kind]
	_main.tree_visual.show_height(tree.height, 1.0)
	if kind == "boars":  # Some roots for them to dig up.
		var roots: RootNetwork = _main.roots
		var pts := PackedVector3Array([roots.points[0]])
		var parents := PackedInt32Array([-1])
		for k in 7:
			var a := TAU * k / 7.0 + 0.3
			var prev := 0
			for step in range(1, 8):
				var q := Vector2(cos(a), sin(a)) * step * 2.0
				pts.append(Vector3(q.x, _main.terrain.height_at(q.x, q.y), q.y))
				parents.append(prev)
				prev = pts.size() - 1
		roots.load_points(pts, parents)
	var b := th.send(kind)
	for i in 4000:
		if b.state == "work":
			break
		th._step_band(b, 0.25)
	b.clock = 12.0
	th._process(0.016)
	_main.hud.show_banner("")
	if kind in ["bandits", "boars"]:
		return Vector3(b.spot.x * 0.6, 0, b.spot.y * 0.6)
	if kind == "deer":  # Between the trunk and the deer, so both are in the picture.
		var p: Vector3 = th.positions(b)[0]
		return Vector3(p.x * 0.5, 0, p.z * 0.5)
	return Vector3.ZERO


## Finds the nearest place of each far biome (50 km grid search) and queues a shot there.
func _town_shots() -> Array:
	var st: Settlements = _main.terrain.heights.settlements
	var shots := []
	var cap: Dictionary = st.capital
	var c := Vector3(cap["pos"].x, 0, cap["pos"].y)
	shots.append(["town_capital_high", c, 2200.0])
	var cap_plan := TownPlan.make(cap, _main.terrain.heights)
	for i in cap_plan.ids.size():
		if TownKit.kinds[cap_plan.ids[i]] == TownKit.CASTLE:  # Far enough off to be drawn plain.
			shots.append(["castle_far", c + Vector3(cap_plan.spots[i].x, 0, cap_plan.spots[i].z), 520.0])
			shots.append(["castle_near", c + Vector3(cap_plan.spots[i].x, 0, cap_plan.spots[i].z), 110.0])
	shots.append(["town_capital_centre", c + Vector3(40, 0, 30), 260.0])
	shots.append(["town_capital_street", c + Vector3(120, 0, 60), 70.0])
	shots.append(["listen_capital", c + Vector3(120, 0, 60), 45.0])
	var plan_seat: Dictionary = cap_plan.seat
	if not plan_seat.is_empty():
		var sc: Vector2 = cap["pos"] + plan_seat["centre"]
		shots.append(["seat_close", Vector3(sc.x, 0, sc.y), 150.0])
		shots.append(["seat_close_low", Vector3(sc.x, 0, sc.y) - Vector3(plan_seat["front"].x, 0, plan_seat["front"].y) * 30.0, 70.0])
	shots.append(["town_capital_wall", c + Vector3(cap["core"] * 0.7, 0, cap["core"] * 0.7), 160.0])
	var seen := {}
	for s in st.near(0, 0, 40000.0):
		var key: String = Settlements.TIER_NAMES[s["tier"]].to_lower()
		if seen.has(key) or s["capital"]:
			continue
		seen[key] = true
		var p := Vector3(s["pos"].x, 0, s["pos"].y)
		shots.append(["town_%s_high" % key, p, maxf(float(s["core"]) * 3.0, 250.0)])
		shots.append(["town_%s_close" % key, p + Vector3(15, 0, 10), 60.0])
		# Where its first road leaves its own streets, and out in the country.
		var links: Array = _main.terrain.heights.roads.links_of(s)
		if not links.is_empty():
			var path: PackedVector2Array = links[0][1]
			var ext := Roads.plan_extent(s)
			for q in path:
				if q.distance_to(s["pos"]) >= ext:
					shots.append(["road_%s_join" % key, Vector3(q.x, 0, q.y), 90.0])
					break
			var m := path[path.size() / 2]
			shots.append(["road_%s_country" % key, Vector3(m.x, 0, m.y), 350.0])
	# Thornwick's road leaving the valley, and the first two bridges on roads near home.
	shots.append(["road_thornwick_join", Vector3(-196, 0, -20), 45.0])
	shots.append(["road_thornwick_out", Vector3(-450, 0, 20), 160.0])
	var roads: Roads = _main.terrain.heights.roads
	var found := 0
	for r in roads.in_rect(Rect2(-20000, -20000, 40000, 40000)):
		if found >= 2:
			break
		for br in Bridges.find(_main.terrain.heights, r[2]):
			var bc: Vector2 = (br[0] + br[1]) * 0.5
			var inside := false
			for e in [[r[0], r[1]], [r[1], r[0]]]:
				inside = inside or bc.distance_to(e[0]["pos"]) < roads.inner_end(e[0], e[1]["id"])
			if inside:
				continue
			shots.append(["bridge_%d" % found, Vector3(bc.x, 0, bc.y), 40.0 + br[0].distance_to(br[1]) * 0.6])
			for end: Vector2 in [br[0], br[1]]:  # Close on each end, where the road meets the deck.
				shots.append(["bridge_%d_end_%d" % [found, int(end == br[1])], Vector3(end.x, 0, end.y), 16.0])
			found += 1
			break
	return shots


func _add_biome_shots() -> void:
	var heights: WorldHeight = _main.terrain.heights
	var want := [Biomes.BOREAL, Biomes.DESERT, Biomes.SAVANNA, Biomes.JUNGLE, Biomes.ALPINE, Biomes.TUNDRA,
		Biomes.SWAMP, Biomes.STEPPE]
	var found := {}
	for ring in range(1, 60):
		for k in ring * 8:
			var a := TAU * k / (ring * 8)
			var p := Vector2(cos(a), sin(a)) * ring * 50000.0
			var b := heights.biome_at(p.x, p.y)
			if b in want and not found.has(b):
				found[b] = p
	# The wild patches near home (swamp, heath, rocky upland).
	for patch in heights._patches:
		var c: Vector2 = patch[0]
		_shots.append(["patch_" + Biomes.name_of(patch[2]).to_lower().replace(" ", "_"),
			Vector3(c.x, maxf(heights.height_at(c.x, c.y), 0.0), c.y), 420.0])
	# Rivers: the nearest one to the spawn, a frozen one near the tundra, a dried bed near the desert.
	var near_river := _find_river(heights, Vector2.ZERO, -1, 40000.0)
	if near_river != Vector2.INF:
		_shots.append(["river_near", Vector3(near_river.x, heights.height_at(near_river.x, near_river.y), near_river.y), 250.0])
		_shots.append(["river_near_high", Vector3(near_river.x, heights.height_at(near_river.x, near_river.y), near_river.y), 1500.0])
	for pair in [[Biomes.BOREAL, Rivers.FROZEN, "river_frozen"], [Biomes.TUNDRA, Rivers.FROZEN, "river_frozen"],
			[Biomes.DESERT, Rivers.DRY, "river_dry"]]:
		if found.has(pair[0]):
			var at := _find_river(heights, found[pair[0]], pair[1], 150000.0)
			print("%s at %s" % [pair[2], at])
			if at != Vector2.INF and not _shots.any(func(sh): return sh[0] == pair[2]):
				_shots.append([pair[2], Vector3(at.x, heights.height_at(at.x, at.y), at.y), 300.0])
	for b in found:
		var p: Vector2 = found[b]
		print("%s near %.0f, %.0f km" % [Biomes.name_of(b), p.x / 1000.0, p.y / 1000.0])
		_shots.append(["biome_" + Biomes.name_of(b).to_lower().replace(" ", "_"),
			Vector3(p.x, maxf(heights.height_at(p.x, p.y), 0.0), p.y), 300.0])


## A point on a river of `state` (-1: any) within `radius` of `from`, nearest first; INF if none.
func _find_river(heights: WorldHeight, from: Vector2, state: int, radius: float) -> Vector2:
	var step := 2000.0
	for ring in range(0, int(radius / step)):
		for k in maxi(ring * 8, 1):
			var a := TAU * k / maxi(ring * 8, 1)
			var p := from + Vector2(cos(a), sin(a)) * ring * step
			var pieces := heights.rivers.pieces_at(p.x, p.y)
			var i := 0
			while i < pieces.size():
				if (state < 0 or int(pieces[i + 8]) == state) and pieces[i + 6] < 200.0 \
						and Vector2(pieces[i], pieces[i + 1]).length() > 2000.0:
					return Vector2(pieces[i], pieces[i + 1])
				i += Rivers.STRIDE
	return Vector2.INF
