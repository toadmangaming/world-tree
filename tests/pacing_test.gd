extends SceneTree

const Bot := preload("res://tests/bot.gd")
## Headless balance check: a simple bot plays Phase 0 and reports when each stage is reached.
## Run: godot --headless --path . --script res://tests/pacing_test.gd

const DT := 0.1
const MINUTES := 30.0


var _main: Node


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	if _main.tree == null:
		return false
	_run(_main)
	return true


func _run(main) -> void:
	main.process_mode = Node.PROCESS_MODE_DISABLED
	var tree: TreeState = main.tree
	var soil: Soil = main.soil
	var roots: RootNetwork = main.roots
	var stage_times := {}
	var events: Array[float] = [0.0]
	var note := func(_t: String): events.append(main.sim_time)
	main.finds.message.connect(note)
	main.goals.message.connect(note)
	main.threats.message.connect(note)
	main.petitions.message.connect(note)
	main.seasons.message.connect(note)
	main.stars.message.connect(note)
	var next_report := 0.0
	var next_root := 0.0
	var steps := int(MINUTES * 60.0 / DT)
	for s in steps:
		main.sim_step(DT)
		var t: float = main.sim_time
		if t >= next_root:
			next_root = t + 4.0
			if not Bot.chase_finds(main, tree, roots):
				Bot.maybe_grow_root(main, tree, soil, roots)
			Bot.fight_threats(main, tree)
			Bot.answer_prayers(main, tree)
			Bot.take_gift(main)
		if not stage_times.has(tree.stage):
			stage_times[tree.stage] = t
		if t >= next_report:
			next_report += 60.0
			print("t=%4.0fs  h=%5.2f %-10s E=%5.1f/%4.0f W=%5.1f N=%5.1f hyd=%.2f roots=%5.1fm light=%.2f%s" % [
				t, tree.height, tree.stage_name(), tree.energy, tree.energy_cap(), tree.water, tree.nutrients,
				tree.hydration, roots.total_length, main.daylight(), " rain" if main.raining else ""])
	# Something new to see or decide at least every two minutes: finds, goals and threats arriving.
	var gap := 0.0
	for i in range(1, events.size()):
		gap = maxf(gap, events[i] - events[i - 1])
	print("%d finds, %d goals, %d skill points unspent, %d events, longest quiet spell %.0f s" % [
		main.finds.count, main.goals.done, tree.skills.points, events.size(), gap])
	print("%d stars caught" % main.stars.caught)
	print("%d prayers answered, %d ignored" % [main.petitions.answered, main.petitions.ignored])
	for st in stage_times:
		print("%s reached at %.0f s (%.1f min)" % [tree.stage_name(st), stage_times[st], stage_times[st] / 60.0])
	# Tyler asked for a slower pace twice: Sapling should take 10 to 15 minutes (about 12 now).
	var ok: bool = stage_times.has(TreeState.GOAL_STAGE) and stage_times[TreeState.GOAL_STAGE] < 15.0 * 60.0 \
		and stage_times[TreeState.GOAL_STAGE] > 10.0 * 60.0
	print("RESULT: %s" % ("PASS goal stage in 10-15 min" if ok else "FAIL goal stage not reached in 10-15 min"))
	quit(0 if ok else 1)
