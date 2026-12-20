extends SceneTree
## Headless check of the ambient townsfolk and road travellers: the capital's streets fill up by
## day, people move with the clock and are back in the same spot for the same time, nobody shows
## where the tree can't see, carts travel the roads, and an update stays cheap.
## Run: godot --headless --path . --script res://tests/crowds_test.gd

var _main: Node
var _fails := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var heights: WorldHeight = _main.terrain.heights
	var crowds: Crowds = _main.crowds
	var cap: Dictionary = heights.settlements.capital
	var cp: Vector2 = cap["pos"]
	var at := Vector3(cp.x + 60.0, 0.0, cp.y + 40.0)
	_main.towns.finish_now(at)
	_main.rig.target_x = at.x  # Looking at the market from 200 m.
	_main.rig.target_z = at.z
	_main.rig.distance = 200.0
	_main.sim_time = _main.DAY_LENGTH * 0.25  # Midday.
	print("hour %.1f" % _main.hour())

	# Unseen: nobody shows.
	crowds.refresh(at, _main.sim_time)
	_check(crowds.stats["walkers"] == 0, "nobody shows where the tree can't see (%d)" % crowds.stats["walkers"])

	_main.perception.add_circle(Vector3(cp.x, 0, cp.y), 2500.0)
	var t0 := Time.get_ticks_usec()
	crowds.refresh(at, _main.sim_time)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("capital by day: %d walkers, %d carts, %d towns, %d roads (%.1f ms)" % [crowds.stats["walkers"],
		crowds.stats["carts"], crowds.stats["towns"], crowds.stats["roads"], ms])
	_check(crowds.stats["walkers"] >= 100, "the capital's streets are busy by day")
	var a := _positions(crowds)
	crowds.refresh(at, _main.sim_time)
	_check(a == _positions(crowds), "the same time puts everyone in the same place")
	var day: int = crowds.stats["walkers"]
	crowds.refresh(at, _main.sim_time + 10.0)
	var b := _positions(crowds)
	t0 = Time.get_ticks_usec()
	for i in 20:  # As in play: a tenth of a second at a time.
		crowds.refresh(at, _main.sim_time + 10.0 + i * 0.1)
	ms = (Time.get_ticks_usec() - t0) / 20000.0
	print("towns, roads, drawing (us): %s" % [crowds.stats["us"]])
	var moved := 0
	for i in mini(a.size(), b.size()):
		if a[i].distance_to(b[i]) > 3.0:
			moved += 1
	_check(moved > a.size() / 2, "people walk on as time passes (%d of %d moved)" % [moved, a.size()])
	_check(ms < 3.0, "an update takes %.1f ms" % ms)

	_main.sim_time = _main.DAY_LENGTH * 0.75 + 30.0  # The middle of the night.
	crowds.refresh(at, _main.sim_time)
	print("capital at night (%.1f h): %d walkers" % [_main.hour(), crowds.stats["walkers"]])
	_check(crowds.stats["walkers"] < day * 0.3, "the streets empty at night")

	# Out on a country road between two towns.
	_main.sim_time = _main.DAY_LENGTH * 0.25
	var road: Array = []
	for l in heights.roads.links_of(cap):
		if l[0]["tier"] >= Settlements.TOWN:
			road = l
			break
	var path: PackedVector2Array = road[1]
	var mid := path[path.size() / 2]
	var out := Vector3(mid.x, 0, mid.y)
	_main.towns.finish_now(out)
	_main.perception.add_circle(out, 2000.0)
	crowds.refresh(out, _main.sim_time)
	print("road to %s by day: %d walkers, %d carts on %d roads" % [road[0]["name"], crowds.stats["walkers"],
		crowds.stats["carts"], crowds.stats["roads"]])
	_check(crowds.stats["walkers"] + crowds.stats["carts"] >= 2, "travellers are out on the roads")

	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	return true


## Everyone's position, from the buffers handed to the MultiMeshes (headless has no renderer to ask).
func _positions(crowds: Crowds) -> Array:
	var out := []
	var bufs: Array = crowds._bufs.duplicate()
	bufs.append(crowds._cart_buf)
	for buf: PackedFloat32Array in bufs:
		for i in range(0, buf.size(), 12):
			out.append(Vector3(buf[i + 3], buf[i + 7], buf[i + 11]))
	return out
