class_name NearDetail
extends Node3D
## Full-detail trees and boulders close to the camera. The MultiMeshes covering the land draw the light
## models; the ones in a circle of ground ahead of the camera are hidden there by the shader (the
## "hole") and drawn here in full instead, so the swap is tree by tree, not square by square.

const REACH := 70.0  ## From the camera itself: high up, nothing is close enough to need detail.
## The circle sits ahead of the camera, so no triangles are spent behind it: its centre and radius as
## shares of how far REACH goes along the ground.
const AHEAD := 0.5
const AROUND := 0.65
const STEP := 8.0  ## How far the camera moves before the close set is gathered again.
const CELL := 32.0
const FLOATS := 16  ## One instance in a MultiMesh buffer: a 3 x 4 transform, then a colour.

var light_material: ShaderMaterial  ## Give this to the MultiMeshes that draw the light models.

var _insts: Array[MultiMeshInstance3D] = []  ## One per kind.
var _groups := {}  ## Key -> {origin, rect, bufs, cells}.
var _height_at: Callable
var _built := Vector3(INF, INF, 0.0)  ## Centre x, z and radius of the set now drawn.


## `meshes` are the full models, one per kind; groups give their buffers in the same order.
## `rocks` is the index of the kind that casts no shadow.
func setup(meshes: Array, height_at: Callable, rocks: int) -> void:
	name = "NearDetail"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_height_at = height_at
	light_material = FogShading.make(Color.WHITE, 0.9)
	var material := FogShading.make(Color.WHITE, 0.9)
	for k in meshes.size():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = meshes[k]
		var inst := MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = material
		if k == rocks:
			inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.visible = false
		add_child(inst)
		_insts.append(inst)


## Adds the trees of one patch of land: `bufs` are MultiMesh buffers per kind, relative to `origin`,
## and `rect` is the ground (world x, z) they stand on.
func add_group(key: Variant, origin: Vector3, rect: Rect2, bufs: Array) -> void:
	_groups[key] = {"origin": origin, "rect": rect, "bufs": bufs}
	_built = Vector3(INF, INF, 0.0)


func remove_group(key: Variant) -> void:
	if _groups.erase(key):
		_built = Vector3(INF, INF, 0.0)


## How many trees are drawn in full just now.
func count() -> int:
	var n := 0
	for inst in _insts:
		if inst.visible:
			n += inst.multimesh.instance_count
	return n


func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		update_view(FloatingOrigin.to_world(cam.global_position), -cam.global_basis.z)


## `eye` is the camera's place in the world, `forward` the way it looks.
func update_view(eye: Vector3, forward: Vector3 = Vector3.ZERO) -> void:
	var high := maxf(eye.y - float(_height_at.call(eye.x, eye.z)), 0.0)
	var ground := sqrt(maxf(REACH * REACH - high * high, 0.0))
	var radius := ground * AROUND
	var flat := Vector2(eye.x, eye.z) + Vector2(forward.x, forward.z).normalized() * ground * AHEAD
	if flat.distance_to(Vector2(_built.x, _built.y)) > STEP or absf(radius - _built.z) > STEP * 0.5 \
			or (radius == 0.0) != (_built.z == 0.0):
		_gather(flat, radius)
	# The shader sees drawn positions, which shift with the floating origin.
	var drawn := FloatingOrigin.to_render_2d(Vector2(_built.x, _built.y))
	light_material.set_shader_parameter("hole", Vector3(drawn.x, drawn.y, _built.z))


func _gather(centre: Vector2, radius: float) -> void:
	_built = Vector3(centre.x, centre.y, radius)
	var anchor := Vector3(snappedf(centre.x, CELL), 0.0, snappedf(centre.y, CELL))
	var out: Array = []
	for k in _insts.size():
		out.append(PackedFloat32Array())
	if radius > 0.0:
		var around := Rect2(centre - Vector2(radius, radius), Vector2(radius, radius) * 2.0)
		for key in _groups:
			var group: Dictionary = _groups[key]
			if not around.intersects(group["rect"]):
				continue
			if not group.has("cells"):
				group["cells"] = _cells(group)
			var cells: Dictionary = group["cells"]
			var origin: Vector3 = group["origin"]
			var shift := origin - anchor
			for x in range(floori(around.position.x / CELL), floori(around.end.x / CELL) + 1):
				for z in range(floori(around.position.y / CELL), floori(around.end.y / CELL) + 1):
					for code: int in cells.get(Vector2i(x, z), []):
						var k := code & 3
						var at := (code >> 2) * FLOATS
						var buf: PackedFloat32Array = group["bufs"][k]
						# The same test the shader makes, so every tree is drawn exactly once.
						if Vector2(origin.x + buf[at + 3], origin.z + buf[at + 11]).distance_to(centre) >= radius:
							continue
						var one := buf.slice(at, at + FLOATS)
						one[3] += shift.x
						one[7] += shift.y
						one[11] += shift.z
						out[k].append_array(one)
	for k in _insts.size():
		var buf: PackedFloat32Array = out[k]
		var inst := _insts[k]
		inst.visible = not buf.is_empty()
		if buf.is_empty():
			continue
		inst.multimesh.instance_count = buf.size() / FLOATS
		inst.multimesh.buffer = buf
		inst.position = anchor


## Which instances stand in which CELL of ground, each as index * 4 + kind.
func _cells(group: Dictionary) -> Dictionary:
	var cells := {}
	var origin: Vector3 = group["origin"]
	var bufs: Array = group["bufs"]
	for k in bufs.size():
		var buf: PackedFloat32Array = bufs[k]
		for i in buf.size() / FLOATS:
			var key := Vector2i(floori((origin.x + buf[i * FLOATS + 3]) / CELL), floori((origin.z + buf[i * FLOATS + 11]) / CELL))
			if not cells.has(key):
				cells[key] = []
			cells[key].append(i * 4 + k)
	return cells
