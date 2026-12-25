extends SceneTree
## Headless check of tree health: wounds slow growth, and at 0 health the tree dies back (loses some
## height and its outermost roots, keeps its stage) and recovers with part of its health.
## Run: godot --headless --path . --script res://tests/health_test.gd

const Bot := preload("res://tests/bot.gd")

var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	var main = _main
	var tree: TreeState = main.tree
	var roots: RootNetwork = main.roots
	var ok := true
	for i in 9000:  # 15 minutes: a Sapling with a spread of roots.
		main.sim_step(0.1)
		if i % 40 == 0:
			Bot.maybe_grow_root(main, tree, main.soil, roots)
	tree.height = 6.0  # Comfortably above the Sapling line, so height can be lost.
	var stage := tree.stage
	var length := roots.total_length
	var count := roots.points.size()

	tree.health = 30.0
	if not is_equal_approx(tree.health_factor(), 30.0 / 80.0):
		print("FAIL: health factor %.2f" % tree.health_factor())
		ok = false

	tree.hurt(1000.0)
	main.sim_step(0.1)
	var lost := 1.0 - roots.total_length / length
	print("die back: height 6.0 -> %.2f, roots %.0f m -> %.0f m (%.0f%%, %d -> %d points), health %.0f, stage %d -> %d" % [
		tree.height, length, roots.total_length, lost * 100.0, count, roots.points.size(), tree.health, stage, tree.stage])
	ok = ok and tree.height < 5.5 and tree.height >= 4.0 and lost > 0.12 and lost < 0.4
	ok = ok and tree.health > 30.0 and tree.stage == stage and main.dieback_count == 1
	for i in range(1, roots.points.size()):  # Every root still hangs off an earlier one.
		if roots.parents[i] < 0 or roots.parents[i] >= i:
			print("FAIL: broken root parent at %d" % i)
			ok = false
			break
	var before := tree.health
	tree.hurt(50.0)
	if tree.health != before:
		print("FAIL: hurt during the grace after dying back")
		ok = false
	# It keeps living and growing afterwards.
	var h := tree.height
	for i in 3000:
		main.sim_step(0.1)
	print("after 5 min: height %.2f, health %.0f" % [tree.height, tree.health])
	ok = ok and tree.height > h and main.dieback_count == 1
	# Drained soil and stores fuller than their (shrunken) size must not break the numbers.
	var none: Vector2 = main.soil.absorb(roots.cell_lengths, 0.0, 0.0, 0.1, 5.0, -1.0)
	if none != Vector2.ZERO:
		print("FAIL: drinking with overfull stores gave %s" % none)
		ok = false
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
