extends SceneTree
## Checks that the second wave of skills changes what they say they change.
## Run: godot --headless --path . --script res://tests/skill_effects_test.gd

var _fails := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	# Every skill needs an existing parent, a symbol and a place on the map.
	for id in Skills.DEFS:
		var d: Dictionary = Skills.DEFS[id]
		_check(d["needs"] == "" or Skills.DEFS.has(d["needs"]), "%s has a real parent" % id)
		_check(SkillSymbols.FOR_SKILL.has(id), "%s has a symbol" % id)
		_check(not SkillSymbols.for_skill(id).is_empty(), "%s symbol draws" % id)
	var t := TreeState.new()
	t.height = 6.0
	var energy := t.energy_cap()
	var nutrients := t.nutrient_cap()
	var water_need := t.water_need_per_sec()
	var sight := t.root_sight()
	t.skills.levels = {"sunreach": 2, "root_cellar": 1, "waxy_leaves": 2, "tremor_sense": 1}
	_check(is_equal_approx(t.energy_cap(), energy * 1.5), "Sunreach 2 stores 50% more energy")
	_check(is_equal_approx(t.nutrient_cap(), nutrients * 1.4), "Root Cellar 1 stores 40% more nutrients")
	_check(is_equal_approx(t.water_need_per_sec(), water_need * 0.7), "Waxy Leaves 2 needs 30% less water")
	_check(is_equal_approx(t.root_sight(), sight + 2.0), "Tremor Sense 1 senses 2 m farther")
	# Stage bonus and Old Soul.
	var sk := Skills.new()
	sk.stage = 2
	sk.award(0.5, 0)
	_check(sk.points == 2 * Skills.STAGE_POINTS, "two stages give %d points" % (2 * Skills.STAGE_POINTS))
	sk.levels["old_soul"] = 1
	sk.award(0.5, 6)
	_check(sk.points == 2 * Skills.STAGE_POINTS + 2, "Old Soul: 6 offerings give 2 points")
	# Root Memory halves height lost on die-back.
	var a := TreeState.new()
	a.height = 20.0
	a.stage = 3
	var lost_plain := a.die_back()
	var b := TreeState.new()
	b.height = 20.0
	b.stage = 3
	b.skills.levels["root_memory"] = 1
	var lost_memory := b.die_back()
	_check(is_equal_approx(lost_memory, lost_plain * 0.5), "Root Memory halves the height lost")
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)
