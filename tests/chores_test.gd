extends SceneTree
## Headless check of villagers' daily work. Plays a week of village life (no tree powers) and
## reports which chores each trade did, what they said about them, and whether anyone got stuck,
## walked into water or skipped Sunday mass. Watering has to put water back into the fields.
## Run: godot --headless --path . --script res://tests/chores_test.gd

const DT := 0.1
const DAYS := 7.2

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
	var village: Village = main.village
	var tasks_by_job := {}
	var lines := {}
	var stuck := 0
	var wet := 0
	var last_pos := {}
	var still_for := {}
	var mass_goers := {}
	var tended := 0
	var waterings := 0
	var steps := int(DAYS * main.DAY_LENGTH / DT)
	var sim_usec := 0
	for s in steps:
		var t0 := Time.get_ticks_usec()
		main.sim_step(DT)
		sim_usec += Time.get_ticks_usec() - t0
		if s % 10 != 0:
			continue
		for v: Villager in village.villagers:
			if v.task != "":
				var job := v.job_name()
				if not tasks_by_job.has(job):
					tasks_by_job[job] = {}
				tasks_by_job[job][v.task] = int(tasks_by_job[job].get(v.task, 0)) + 1
				if v.task == "mass":
					mass_goers[v.id] = true
				if v.task == "tend_sick" and v.doing:
					tended += 1
				if v.task == "water_crops" and v.pose == "pour":
					waterings += 1
			if v.bubble_time > 4.4 and v.bubble != "":
				lines[v.bubble] = v.job_name() + "/" + v.task
			if not v.inside and v.activity not in ["away", "caravan"] and v.pos.y < Village.WATER_LEVEL:
				wet += 1
			# Stuck: on a chore, not doing it, and not moving for half a day.
			var moved: bool = not last_pos.has(v.id) or v.pos.distance_to(last_pos[v.id]) > 0.01
			last_pos[v.id] = v.pos
			if v.task != "" and not v.doing and not moved:
				still_for[v.id] = float(still_for.get(v.id, 0.0)) + DT * 10.0
				if still_for[v.id] > main.DAY_LENGTH * 0.5:
					stuck += 1
					still_for[v.id] = -INF
			else:
				still_for[v.id] = 0.0
	for job in tasks_by_job:
		var counts: Dictionary = tasks_by_job[job]
		var parts := []
		for k in counts:
			parts.append("%s %d" % [k, counts[k]])
		print("%-10s %s" % [job, ", ".join(parts)])
	print("\nSome of what was said while working:")
	var n := 0
	for text in lines:
		if str(lines[text]).contains("/") and not str(lines[text]).ends_with("/"):
			print("  [%s] %s" % [lines[text], text])
			n += 1
			if n >= 30:
				break
	var adults := village.villagers.filter(func(v): return v.job not in [Villager.Job.MERCHANT, Villager.Job.GUARD] \
		and v.activity != "away").size()
	print("\nmass attendance: %d of %d   herbalist visits: %d   bucket pours: %d   stuck: %d   in water: %d" % [
		mass_goers.size(), adults, tended, waterings, stuck, wet])
	print("food: %.1f days   fields: %s" % [village.days_of_food(),
		",".join(village.fields.map(func(f): return "%.2f" % f["health"]))])
	print("average sim step: %.3f ms" % (sim_usec / 1000.0 / steps))
	var farm: Dictionary = tasks_by_job.get("farmer", {})
	var ok: bool = farm.has("water_crops") and farm.has("hoe") and tasks_by_job.get("woodcutter", {}).has("fell") \
		and tasks_by_job.get("smith", {}).has("hammer") and tasks_by_job.get("child", {}).has("play") \
		and mass_goers.size() > adults * 0.6 and stuck == 0 and wet == 0 and waterings > 0
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
