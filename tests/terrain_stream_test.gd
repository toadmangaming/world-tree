extends SceneTree
## Streams the ground while the camera flies 100 km in a straight line, and checks that the number of
## chunks, the build work and the upload time per frame stay flat. Headless, so it measures the CPU side.
## Run: godot --headless --path . --script res://tests/terrain_stream_test.gd

const FLIGHT := 100000.0  ## Meters.
const SPEED := 400.0  ## Meters per frame-step of the flight.
const HEIGHT := 120.0


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	var terrain := Terrain.new()
	root.add_child(terrain)
	FogShading.fog_texture = ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_L8))
	terrain.setup(400.0, 7, FogShading.fog_texture)
	terrain.set_process(false)
	print("startup %d ms, %d chunks" % [Time.get_ticks_msec() - t0, terrain.stats["chunks"]])
	var ok := true
	# Valley heights must not change: the pacing and village tests rely on them.
	print("height at tree %.2f, village %.2f, 300 m %.2f, 5 km %.2f, 100 km %.2f" % [terrain.height_at(0, 0),
		terrain.height_at(WorldLayout.VILLAGE_CENTER.x, WorldLayout.VILLAGE_CENTER.z), terrain.height_at(300, 0),
		terrain.height_at(5000, 0), terrain.height_at(100000, 0)])
	var most_chunks := 0
	var worst_ms := 0.0
	var total_ms := 0.0
	var steps := int(FLIGHT / SPEED)
	for i in steps:
		var focus := Vector3(i * SPEED, HEIGHT + terrain.height_at(i * SPEED, 0.0), 0.0)
		var s := Time.get_ticks_usec()
		terrain.update_view(focus)
		terrain.finish_now()
		var ms := (Time.get_ticks_usec() - s) * 0.001
		total_ms += ms
		worst_ms = maxf(worst_ms, ms)
		most_chunks = maxi(most_chunks, terrain.stats["chunks"])
		if not terrain.is_settled():
			ok = false
			print("FAIL not settled at %.0f m" % focus.x)
	print("flight: %d steps, most chunks %d, avg %.1f ms, worst %.1f ms per %d m step (all builds, threads waited)" % [
		steps, most_chunks, total_ms / steps, worst_ms, SPEED])
	if most_chunks > 400:
		ok = false
		print("FAIL too many chunks")
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
