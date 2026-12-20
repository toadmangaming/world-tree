extends SceneTree
## Checks that the fog window drawn by sliding the old pixels over when the camera moves (and
## drawing only the strip that came into view) matches a window redrawn from scratch, at every
## level of detail, and that sliding is cheaper.
## Run: godot --headless --path . --script res://tests/perception_test.gd

var _fails := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		_fails += 1


func _initialize() -> void:
	var p := Perception.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 60:
		p.add_circle(Vector3(rng.randf_range(-3000, 3000), 0, rng.randf_range(-3000, 3000)), rng.randf_range(20, 400))
	p.flush()
	var slid_us := 0
	var full_us := 0
	var bad := 0
	var at := Vector3.ZERO
	for step in 120:
		var level := (step / 30) % 3
		at += Vector3(rng.randf_range(-300, 300), 0, rng.randf_range(-300, 300))
		if step % 7 == 3:  # Something new comes into sight while moving.
			p.add_circle(at + Vector3(rng.randf_range(-400, 400), 0, rng.randf_range(-400, 400)), 60.0)
		p.follow(at, level)
		var t0 := Time.get_ticks_usec()
		p.flush()
		slid_us += Time.get_ticks_usec() - t0
		var slid := p.image.get_data()
		p._all_dirty = true
		t0 = Time.get_ticks_usec()
		p.flush()
		full_us += Time.get_ticks_usec() - t0
		if slid != p.image.get_data():
			bad += 1
	_check(bad == 0, "sliding the window matches redrawing it (%d of 120 differ)" % bad)
	print("flush: sliding %.2f ms, redrawing %.2f ms on average" % [slid_us / 120000.0, full_us / 120000.0])
	_check(slid_us < full_us, "sliding is cheaper than redrawing")
	print("RESULT: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit()
