extends SceneTree
## Saves a game with touched soil, loads it back, and checks the soil, roots and tree survive.
## Run: godot --headless --path . --script res://tests/save_test.gd

const Bot := preload("res://tests/bot.gd")

var _main: Node
var _frame := 0


func _initialize() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)


func _process(_delta: float) -> bool:
	_frame += 1
	if _frame < 3:
		return false
	_main.process_mode = Node.PROCESS_MODE_DISABLED
	for i in 3000:
		_main.sim_step(0.1)
		if i % 40 == 0:
			Bot.maybe_grow_root(_main, _main.tree, _main.soil, _main.roots)
	var soil: Soil = _main.soil
	var probe := soil.index_at(Vector3(1.0, 0, 1.0))
	var before := [soil.water(probe), soil.nutrients(probe), _main.roots.points.size(), _main.tree.height]
	var saved_chunks: int = soil.chunks.size()
	var path := "user://save_test.json"
	SaveGame.save(_main, path)
	soil.set_water(probe, 0.0)
	soil.set_nutrients(probe, 0.0)
	SaveGame.load_into(_main, path)
	var after := [soil.water(probe), soil.nutrients(probe), _main.roots.points.size(), _main.tree.height]
	var size := FileAccess.get_file_as_bytes(path).size()
	print("before %s\nafter  %s\nsoil chunks saved: %d, save file %d KB" % [before, after, saved_chunks, size / 1024])
	var ok: bool = absf(before[0] - after[0]) < 0.01 and absf(before[1] - after[1]) < 0.01 and before[2] == after[2] \
		and absf(before[3] - after[3]) < 0.01
	print("RESULT: %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
	return true
