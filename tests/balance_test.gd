extends SceneTree
## Compares the evolutions: a bot grows the same tree to Sapling, picks one evolution (or none), then
## keeps playing for 8 minutes. Prints the height each reaches. PASS if no evolution is far ahead of
## the rest (at most 25% taller than the average evolved tree).
## Run: godot --headless --path . --script res://tests/balance_test.gd

const Bot := preload("res://tests/bot.gd")
const AFTER := 480.0

var _choices := ["", "evo_death", "evo_storm", "evo_sun", "evo_spore"]
var _results := {}
var _main: Node


func _process(_delta: float) -> bool:
	if _main == null:
		if _choices.is_empty():
			_report()
			return true
		_main = load("res://scenes/main.tscn").instantiate()
		root.add_child(_main)
		return false
	if _main.tree == null:
		return false
	var evo: String = _choices.pop_front()
	_results[evo] = _play(_main, evo)
	_main.queue_free()
	_main = null
	return false


func _play(main, evo: String) -> float:
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var tree: TreeState = main.tree
	var t := 0.0
	var next_root := 0.0
	while tree.stage < 2 and t < 1500.0:
		main.sim_step(0.1)
		t += 0.1
		if t >= next_root:
			next_root = t + 4.0
			Bot.maybe_grow_root(main, tree, main.soil, main.roots)
	var start := tree.height
	if evo != "":
		tree.skills.stage = tree.stage
		tree.skills.points = maxi(tree.skills.points, 2)
		if not tree.skills.buy(evo):
			print("could not buy ", evo, ": ", tree.skills.blocker(evo))
	var end_t := t + AFTER
	while t < end_t:
		main.sim_step(0.1)
		t += 0.1
		if t >= next_root:
			next_root = t + 4.0
			Bot.maybe_grow_root(main, tree, main.soil, main.roots)
	print("%-10s sapling at %4.0f s (%.1f m) -> %.2f m after %d s  E=%.0f W=%.0f N=%.0f  evo=%s" % [evo if evo != "" else "none", t - AFTER, start,
		tree.height, AFTER, tree.energy, tree.water, tree.nutrients, tree.skills.evolution()])
	return tree.height


func _report() -> void:
	var evolved := 0.0
	for e in _results:
		if e != "":
			evolved += _results[e]
	var avg := evolved / 4.0
	var ok := true
	for e in _results:
		if e != "" and _results[e] > avg * 1.25:
			print("FAIL: %s is %.0f%% above the evolved average" % [e, (_results[e] / avg - 1.0) * 100.0])
			ok = false
	print("RESULT: %s (evolved average %.2f m)" % ["PASS" if ok else "FAIL", avg])
	quit(0 if ok else 1)
