class_name VillageBuilder
extends RefCounted
## Meshes for a late-medieval English-style village, after period descriptions of peasant houses
## and open-field farming: timber-framed wattle-and-daub longhouses and one-room cots with steep,
## low-eaved thatched roofs and no chimneys (smoke left through the thatch), a stone church with a
## west tower, the lord's stone manor and barn, a smithy, an alehouse with its ale-stake, wattle
## fences around the crofts, and great open fields ploughed in long strips (ridge and furrow).
## Every building is one vertex-coloured mesh sharing a single material, to keep draw calls low.
## The buildings and the well are modelled in Blender (tools/blender/buildings.py). Their
## `plain_` twins are the simple meshes generated towns show from a distance.

const DAUB := [Color(0.80, 0.74, 0.60), Color(0.74, 0.66, 0.52), Color(0.84, 0.79, 0.68), Color(0.70, 0.62, 0.50)]
const TIMBER := Color(0.27, 0.19, 0.13)
const THATCH := [Color(0.66, 0.55, 0.33), Color(0.58, 0.48, 0.29), Color(0.52, 0.45, 0.30), Color(0.62, 0.53, 0.36)]
const STONE := Color(0.60, 0.58, 0.54)
const STONE_DARK := Color(0.48, 0.46, 0.43)
const SLATE := Color(0.36, 0.35, 0.36)
const TILE := Color(0.52, 0.33, 0.24)
const WATTLE := Color(0.42, 0.33, 0.22)
const DOOR := Color(0.22, 0.15, 0.10)
const LIGHT_PAST := 70.0  ## Past this a building is drawn in its light version.

static var _shared: ShaderMaterial


## The one material all village buildings use. It darkens where the tree can't perceive.
static func shared() -> ShaderMaterial:
	if _shared == null:
		_shared = FogShading.make(Color.WHITE, 0.95)
	return _shared


## A kit whose faces vary a little in shade, so walls and roofs look hand-made rather than flat.
static func _kit() -> MeshKit:
	var kit := MeshKit.new()
	kit.jitter = 0.035
	return kit


static func _finish(kit: MeshKit) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = kit.commit()
	mi.material_override = shared()
	return mi


## Timber posts and rails on a wall from a to b (both at ground level), with daub between.
static func _framed_wall(kit: MeshKit, a: Vector3, b: Vector3, h: float, daub: Color, rng: RandomNumberGenerator) -> void:
	var dir := b - a
	var length := dir.length()
	var n := Vector3(-dir.z, 0, dir.x).normalized()  # Outward for counter-clockwise walls.
	var out := n * 0.03
	# Posts every ~1.4 m, sill and wall plate.
	var posts := maxi(int(length / 1.4), 1)
	for i in posts + 1:
		var p := a.lerp(b, float(i) / posts) + out
		kit.quad(p - dir.normalized() * 0.07, p + dir.normalized() * 0.07,
			p + dir.normalized() * 0.07 + Vector3(0, h, 0), p - dir.normalized() * 0.07 + Vector3(0, h, 0), TIMBER)
	for y: float in [0.0, h - 0.14]:
		kit.quad(a + out + Vector3(0, y, 0), b + out + Vector3(0, y, 0), b + out + Vector3(0, y + 0.14, 0),
			a + out + Vector3(0, y + 0.14, 0), TIMBER)
	if rng.randf() < 0.5 and length > 3.0:
		# A brace in one bay.
		var p0 := a.lerp(b, 0.0) + out * 1.2
		var p1 := a.lerp(b, 1.0 / posts) + out * 1.2
		kit.quad(p0 + Vector3(0, 0.3, 0), p0 + Vector3(0, 0.1, 0), p1 + Vector3(0, h - 0.3, 0), p1 + Vector3(0, h - 0.1, 0), TIMBER)
	kit.quad(a, b, b + Vector3(0, h, 0), a + Vector3(0, h, 0), daub)


## Walls of a w (x) by d (z) building with framed daub, centred on the origin.
static func _walls(kit: MeshKit, w: float, d: float, h: float, daub: Color, rng: RandomNumberGenerator) -> void:
	var c := [Vector3(-w / 2, 0, d / 2), Vector3(w / 2, 0, d / 2), Vector3(w / 2, 0, -d / 2), Vector3(-w / 2, 0, -d / 2)]
	for i in 4:
		_framed_wall(kit, c[i], c[(i + 1) % 4], h, daub, rng)


## A Blender building: the full model up close and, as its child, the light one farther off.
## Towns take only the light one (meta "light").
static func _model(full: ArrayMesh, light: ArrayMesh, fit: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var near := MeshInstance3D.new()
	near.mesh = full
	near.material_override = shared()
	near.scale = fit
	near.visibility_range_end = LIGHT_PAST
	near.set_meta("light", light)
	var far := MeshInstance3D.new()
	far.mesh = light
	far.material_override = shared()
	far.visibility_range_begin = LIGHT_PAST
	near.add_child(far)
	return near


static func _built(name: String) -> MeshInstance3D:
	return _model(PeopleModels.figure_mesh(name, false, PeopleModels.BUILDINGS),
		PeopleModels.figure_mesh(name, true, PeopleModels.BUILDINGS))


static func _holder(model: MeshInstance3D) -> Node3D:
	var root := Node3D.new()
	root.add_child(model)
	return root


## A peasant house: a three-bay longhouse (people at one end, beasts at the other) or a small cot.
## Long side along x, door on +z. Meta "door_offset" is how far in front of the centre the door is.
## Each is stretched a little and has its own daub and thatch. `model` builds it from another
## model of the same size (the alehouse).
static func house(rng: RandomNumberGenerator, longhouse: bool, model: String = "") -> Node3D:
	# The same draws in the same order as `plain_house`: the village is rolled after these.
	var w := rng.randf_range(7.2, 8.4) if longhouse else rng.randf_range(4.6, 5.4)
	var d := rng.randf_range(4.2, 4.8) if longhouse else rng.randf_range(3.4, 3.9)
	var h := rng.randf_range(1.7, 2.0)
	var daub: Color = DAUB[rng.randi() % DAUB.size()].lerp(Color(0.6, 0.55, 0.45), rng.randf() * 0.2)
	for i in 4:
		rng.randf()
	var thatch: Color = THATCH[rng.randi() % THATCH.size()]
	thatch = thatch.darkened(rng.randf() * 0.15)
	rng.randf_range(0.0, 1.0)
	rng.randi()
	var name := model if model != "" else ("longhouse" if longhouse else "cottage")
	var fit := Vector3(w / 7.8, h / 1.85, d / 4.5) if longhouse else Vector3(w / 5.0, h / 1.85, d / 3.65)
	daub = Color(daub.r * 1.15, daub.g * 1.15, daub.b * 1.15)  # The model's shading takes some back.
	thatch = Color(thatch.r * 1.18, thatch.g * 1.18, thatch.b * 1.18)
	var meshes: Array[ArrayMesh] = []
	for light: bool in [false, true]:
		meshes.append(PeopleModels.mesh(name, Color.WHITE, thatch, daub, light, PeopleModels.BUILDINGS))
	var root := _holder(_model(meshes[0], meshes[1], fit))
	root.set_meta("door_offset", d * 0.5 + 0.9)
	root.set_meta("size", Vector2(w, d))
	return root


static func plain_house(rng: RandomNumberGenerator, longhouse: bool) -> Node3D:
	var kit := _kit()
	var w := rng.randf_range(7.2, 8.4) if longhouse else rng.randf_range(4.6, 5.4)
	var d := rng.randf_range(4.2, 4.8) if longhouse else rng.randf_range(3.4, 3.9)
	var h := rng.randf_range(1.7, 2.0)  # Low eaves: the thatch comes down close to the ground.
	var daub: Color = DAUB[rng.randi() % DAUB.size()].lerp(Color(0.6, 0.55, 0.45), rng.randf() * 0.2)
	_walls(kit, w, d, h, daub, rng)
	kit.box(Vector3(0, 0.12, 0), Vector3(w + 0.16, 0.24, d + 0.16), STONE_DARK)  # Rubble footing.
	var thatch: Color = THATCH[rng.randi() % THATCH.size()]
	thatch = thatch.darkened(rng.randf() * 0.15)  # Older thatch weathers grey-brown.
	var roof_h := rng.randf_range(2.6, 3.2) if longhouse else rng.randf_range(2.1, 2.5)
	var eaves := Vector2(w + 1.1, d + 1.2)
	kit.hip_roof(Vector3.ZERO, eaves, h - 0.15, roof_h, thatch, 0.85, 3)
	kit.eave_band(Vector3.ZERO, eaves, h - 0.15, 0.22, thatch.darkened(0.18))  # Thick thatch edge.
	# Ridge binding and a smoke-blackened patch where the hearth smoke seeps out.
	kit.box(Vector3(0, h - 0.15 + roof_h, 0), Vector3(maxf(w - d * 0.85, 0.3) + 0.3, 0.16, 0.3), thatch.darkened(0.25))
	kit.box(Vector3(-w * 0.15, h - 0.1 + roof_h * 0.82, d * 0.16), Vector3(0.7, 0.05, 0.5), Color(0.2, 0.18, 0.16))
	# Door to the cross passage, and for a longhouse a wide byre door at the animal end.
	var door_x := -w * 0.12 if longhouse else 0.0
	kit.box(Vector3(door_x, 0.85, d / 2 + 0.05), Vector3(0.95, 1.7, 0.08), DOOR)
	if longhouse:
		kit.box(Vector3(w * 0.33, 0.8, d / 2 + 0.05), Vector3(1.5, 1.6, 0.08), DOOR.lightened(0.08))
		kit.box(Vector3(door_x, 0.85, -d / 2 - 0.05), Vector3(0.95, 1.7, 0.08), DOOR)
	kit.box(Vector3(door_x, 1.75, d / 2 + 0.08), Vector3(1.25, 0.12, 0.1), TIMBER)  # Lintel.
	kit.box(Vector3(door_x, 0.06, d / 2 + 0.35), Vector3(1.0, 0.12, 0.45), STONE)  # Doorstep.
	# A small window or two, with an open shutter hanging beside it.
	for x: float in ([-w * 0.32] if longhouse else [w * 0.25]):
		kit.box(Vector3(x, 1.25, d / 2 + 0.05), Vector3(0.5, 0.45, 0.06), Color(0.12, 0.1, 0.08))
		kit.box(Vector3(x + 0.42, 1.25, d / 2 + 0.09), Vector3(0.3, 0.48, 0.04), TIMBER.lightened(0.12))
	# Life around the house: a log pile, a water butt or a bench, by chance.
	var extra := rng.randi() % 3
	if extra == 0:
		for i in 5:
			var lx := -w / 2 - 0.45
			var ly := 0.14 + (i / 3) * 0.24
			var lz := -0.6 + (i % 3) * 0.26 + (0.13 if i >= 3 else 0.0)
			kit.xf = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(lx, ly, lz))
			kit.cylinder(Vector3(0, -0.7, 0), 0.12, 1.4, Color(0.48, 0.36, 0.22), 6)
		kit.xf = Transform3D.IDENTITY
	elif extra == 1:
		kit.cylinder(Vector3(w / 2 - 0.6, 0, d / 2 + 0.5), 0.32, 0.75, Color(0.42, 0.3, 0.18), 8)
		kit.cylinder(Vector3(w / 2 - 0.6, 0.62, d / 2 + 0.5), 0.33, 0.05, Color(0.25, 0.25, 0.27), 8)
	else:
		kit.box(Vector3(door_x + 1.3, 0.25, d / 2 + 0.45), Vector3(1.2, 0.07, 0.32), TIMBER.lightened(0.1))
		for bx: float in [-0.45, 0.45]:
			kit.box(Vector3(door_x + 1.3 + bx, 0.11, d / 2 + 0.45), Vector3(0.08, 0.22, 0.28), TIMBER)
	var mi := _finish(kit)
	var root := Node3D.new()
	root.add_child(mi)
	root.set_meta("door_offset", d * 0.5 + 0.9)
	root.set_meta("size", Vector2(w, d))
	return root


## The alehouse: a longhouse with an ale-stake (a pole with a bush on it) over the door.
static func alehouse(rng: RandomNumberGenerator) -> Node3D:
	return house(rng, true, "alehouse")


static func plain_alehouse(rng: RandomNumberGenerator) -> Node3D:
	var root := plain_house(rng, true)
	var kit := _kit()
	var d: float = root.get_meta("size").y
	kit.xf = Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(-1.5, 2.0, d / 2 + 0.2))
	kit.box(Vector3(0, 0, 1.0), Vector3(0.09, 0.09, 2.2), TIMBER)
	kit.xf = Transform3D.IDENTITY
	kit.cylinder(Vector3(-1.5, 2.15, d / 2 + 2.0), 0.12, 0.45, Color(0.25, 0.38, 0.18), 7, 0.45)
	kit.cylinder(Vector3(-1.5, 2.6, d / 2 + 2.0), 0.45, 0.45, Color(0.25, 0.38, 0.18), 7, 0.12)
	# Benches outside.
	kit.box(Vector3(1.2, 0.25, d / 2 + 0.7), Vector3(1.8, 0.08, 0.35), TIMBER)
	kit.box(Vector3(1.2, 0.12, d / 2 + 0.7), Vector3(1.6, 0.24, 0.1), TIMBER)
	root.add_child(_finish(kit))
	return root


## Stone parish church: nave and chancel with a square west tower. Nave along x, tower at -x.
static func church() -> Node3D:
	return _holder(_built("church"))


static func plain_church() -> Node3D:
	var kit := _kit()
	kit.box(Vector3(0, 2.4, 0), Vector3(12.0, 4.8, 6.2), STONE)
	kit.box(Vector3(0, 0.25, 0), Vector3(12.3, 0.5, 6.5), STONE_DARK)  # Plinth.
	kit.gable_roof(Vector3(0, 0, 0), Vector2(12.4, 7.0), 4.7, 3.4, SLATE, STONE)
	kit.box(Vector3(0, 8.12, 0), Vector3(12.4, 0.12, 0.22), SLATE.darkened(0.2))  # Ridge.
	# Buttresses between the windows, stepping in as they rise.
	for x: float in [-5.25, -1.75, 1.75, 5.25]:
		for z: float in [3.35, -3.35]:
			kit.box(Vector3(x, 1.3, z), Vector3(0.6, 2.6, 0.6), STONE_DARK)
			kit.box(Vector3(x, 3.2, z - signf(z) * 0.1), Vector3(0.5, 1.4, 0.4), STONE_DARK)
	# South porch with its own little gable.
	kit.box(Vector3(-2.0, 1.3, 4.1), Vector3(2.4, 2.6, 2.0), STONE)
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-2.0, 0, 4.1))
	kit.gable_roof(Vector3.ZERO, Vector2(2.4, 2.9), 2.55, 1.3, SLATE, STONE)
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(-2.0, 1.0, 5.11), Vector3(1.0, 2.0, 0.06), DOOR)
	kit.box(Vector3(8.2, 1.9, 0), Vector3(4.6, 3.8, 4.6), STONE)  # Chancel.
	kit.gable_roof(Vector3(8.4, 0, 0), Vector2(4.9, 5.2), 3.7, 2.6, SLATE, STONE)
	kit.box(Vector3(-7.6, 5.5, 0), Vector3(3.6, 11.0, 3.6), STONE_DARK)  # Tower.
	for i in 4:  # Battlements.
		for j in 3:
			var a := TAU * i / 4.0
			var along := (j - 1) * 1.2
			var side := Vector3(cos(a), 0, sin(a)) * 1.7 + Vector3(-sin(a), 0, cos(a)) * along
			kit.box(Vector3(-7.6, 11.25, 0) + side, Vector3(0.5, 0.5, 0.5), STONE_DARK)
	# Lancet windows and the south door.
	for x: float in [-3.5, 0.0, 3.5]:
		for z: float in [3.13, -3.13]:
			kit.box(Vector3(x, 2.8, z), Vector3(0.5, 1.6, 0.05), Color(0.16, 0.17, 0.2))
	# Belfry openings on every face of the tower, and a stone cross on the chancel gable.
	for i in 4:
		var a := TAU * i / 4.0
		var out := Vector3(cos(a), 0, sin(a))
		kit.xf = Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(-7.6, 0, 0) + out * 1.81)
		kit.box(Vector3(0, 9.2, 0), Vector3(0.7, 1.3, 0.05), Color(0.1, 0.1, 0.12))
		kit.box(Vector3(0, 9.95, 0), Vector3(0.9, 0.12, 0.1), STONE)
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(-7.6, 0.4, 0), Vector3(4.0, 0.8, 4.0), STONE_DARK)  # Tower plinth.
	kit.box(Vector3(-7.6, 10.9, 0), Vector3(3.9, 0.2, 3.9), STONE)  # String course under the battlements.
	kit.box(Vector3(10.85, 6.65, 0), Vector3(0.15, 0.9, 0.15), STONE)
	kit.box(Vector3(10.85, 6.8, 0), Vector3(0.15, 0.15, 0.6), STONE)
	var root := Node3D.new()
	root.add_child(_finish(kit))
	return root


## A low drystone wall around a rectangle, with a gap for a gate on the +z side. Plus gravestones.
static func churchyard(size: Vector2, rng: RandomNumberGenerator) -> Node3D:
	var kit := _kit()
	var hx := size.x / 2
	var hz := size.y / 2
	kit.box(Vector3(0, 0.45, -hz), Vector3(size.x, 0.9, 0.5), STONE_DARK)
	kit.box(Vector3(-hx, 0.45, 0), Vector3(0.5, 0.9, size.y), STONE_DARK)
	kit.box(Vector3(hx, 0.45, 0), Vector3(0.5, 0.9, size.y), STONE_DARK)
	var gate := 1.6
	kit.box(Vector3(-(hx + gate) / 2 - 0.3, 0.45, hz), Vector3(hx - gate + 0.6, 0.9, 0.5), STONE_DARK)
	kit.box(Vector3((hx + gate) / 2 + 0.3, 0.45, hz), Vector3(hx - gate + 0.6, 0.9, 0.5), STONE_DARK)
	for i in 14:
		var p := Vector3(rng.randf_range(-hx + 1.5, hx - 1.5), 0, rng.randf_range(-hz + 1.0, -hz + 3.5) if i % 2 == 0 \
			else rng.randf_range(hz - 3.5, hz - 1.5))
		kit.box(p + Vector3(0, 0.35, 0), Vector3(0.45, 0.7, 0.12), Color(0.55, 0.55, 0.52).darkened(rng.randf() * 0.2))
	kit.cylinder(Vector3(hx - 3.0, 0, -hz + 3.0), 0.5, 1.4, Color(0.3, 0.24, 0.16), 6)  # Old yew.
	kit.cylinder(Vector3(hx - 3.0, 1.2, -hz + 3.0), 2.2, 4.0, Color(0.14, 0.24, 0.14), 8, 0.0)
	var root := Node3D.new()
	root.add_child(_finish(kit))
	return root


## The lord's manor: a stone hall with a tiled roof and a stone chimney stack.
static func manor() -> Node3D:
	return _holder(_built("manor"))


static func plain_manor() -> Node3D:
	var kit := _kit()
	kit.box(Vector3(0, 2.1, 0), Vector3(11.0, 4.2, 6.5), STONE)
	kit.box(Vector3(0, 0.25, 0), Vector3(11.3, 0.5, 6.8), STONE_DARK)  # Plinth.
	kit.box(Vector3(0, 2.3, 0), Vector3(11.1, 0.14, 6.6), STONE.lightened(0.1))  # String course.
	kit.hip_roof(Vector3.ZERO, Vector2(11.8, 7.3), 4.1, 3.2, TILE, 0.6)
	kit.box(Vector3(0, 7.32, 0), Vector3(6.6, 0.14, 0.24), TILE.darkened(0.25))  # Ridge tiles.
	kit.box(Vector3(6.6, 1.6, 0.5), Vector3(3.0, 3.2, 4.5), STONE)  # Solar wing.
	kit.hip_roof(Vector3(6.8, 0, 0.5), Vector2(3.6, 5.1), 3.1, 2.2, TILE, 0.7)
	kit.box(Vector3(-3.0, 6.3, -1.2), Vector3(0.9, 3.2, 0.9), STONE_DARK)  # Chimney.
	kit.box(Vector3(-3.0, 7.95, -1.2), Vector3(1.1, 0.18, 1.1), STONE)  # Chimney cap.
	for x: float in [-3.6, -1.2, 1.2, 3.6]:
		for y: float in [1.3, 3.1]:
			if y < 2.0 and absf(x) < 1.5:
				continue
			kit.box(Vector3(x, y, 3.26), Vector3(0.7, 1.0, 0.05), Color(0.14, 0.14, 0.16))
			kit.box(Vector3(x, y - 0.55, 3.29), Vector3(0.85, 0.1, 0.12), STONE.lightened(0.1))  # Sill.
	kit.box(Vector3(0.0, 1.2, 3.27), Vector3(1.3, 2.4, 0.06), DOOR)
	kit.box(Vector3(0.0, 2.5, 3.3), Vector3(1.7, 0.2, 0.14), STONE.lightened(0.1))
	kit.box(Vector3(0.0, 0.12, 3.7), Vector3(2.2, 0.24, 0.8), STONE)  # Steps.
	var root := Node3D.new()
	root.add_child(_finish(kit))
	return root


## A great timber tithe barn with a tall thatched roof and big double doors.
static func barn(rng: RandomNumberGenerator) -> Node3D:
	for i in 4:  # The draws `plain_barn` makes for its walls.
		rng.randf()
	return _holder(_built("barn"))


static func plain_barn(rng: RandomNumberGenerator) -> Node3D:
	var kit := _kit()
	_walls(kit, 13.0, 6.0, 3.0, Color(0.46, 0.36, 0.25), rng)
	kit.box(Vector3(0, 0.15, 0), Vector3(13.2, 0.3, 6.2), STONE_DARK)
	kit.gable_roof(Vector3.ZERO, Vector2(13.6, 7.2), 2.9, 4.4, THATCH[1].darkened(0.1), Color(0.42, 0.32, 0.22))
	kit.eave_band(Vector3.ZERO, Vector2(13.6, 7.2), 2.9, 0.22, THATCH[1].darkened(0.28))
	# Big double doors in a projecting porch, with a cart track worn to them.
	kit.box(Vector3(0, 1.5, 3.4), Vector3(3.4, 3.0, 0.8), Color(0.46, 0.36, 0.25))
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, 3.5))
	kit.gable_roof(Vector3.ZERO, Vector2(1.6, 4.2), 2.9, 1.6, THATCH[1].darkened(0.1), Color(0.42, 0.32, 0.22))
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(-0.65, 1.3, 3.82), Vector3(1.2, 2.6, 0.06), DOOR)
	kit.box(Vector3(0.65, 1.3, 3.82), Vector3(1.2, 2.6, 0.06), DOOR.lightened(0.05))
	for x: float in [-4.5, -2.4, 2.4, 4.5]:
		kit.box(Vector3(x, 1.8, 3.04), Vector3(0.14, 0.7, 0.04), Color(0.1, 0.08, 0.06))  # Slit vents.
	var root := Node3D.new()
	root.add_child(_finish(kit))
	return root


## The smithy: an open-fronted timber shed with a stone forge that glows.
static func smithy(rng: RandomNumberGenerator) -> Node3D:
	for i in 2:  # The draws `plain_smithy` makes for its two walls.
		rng.randf()
	var root := _holder(_built("smithy"))
	root.add_child(_forge_glow())
	return root


static func _forge_glow() -> OmniLight3D:
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.light_energy = 1.4
	glow.omni_range = 4.0
	glow.shadow_enabled = false
	glow.position = Vector3(-1.2, 1.3, -0.4)
	return glow


static func plain_smithy(rng: RandomNumberGenerator) -> Node3D:
	var kit := _kit()
	var w := 5.0
	var d := 3.8
	var h := 2.2
	var c := [Vector3(-w / 2, 0, -d / 2), Vector3(-w / 2, 0, d / 2), Vector3(w / 2, 0, -d / 2)]
	_framed_wall(kit, Vector3(w / 2, 0, -d / 2), c[0], h, Color(0.5, 0.45, 0.38), rng)  # Back.
	_framed_wall(kit, c[0], c[1], h, Color(0.5, 0.45, 0.38), rng)
	for x: float in [-w / 2, 0.0, w / 2]:
		kit.box(Vector3(x, h / 2, d / 2), Vector3(0.18, h, 0.18), TIMBER)
	kit.box(Vector3(w / 2, h / 2, -d / 2), Vector3(0.18, h, 0.18), TIMBER)
	kit.hip_roof(Vector3.ZERO, Vector2(w + 0.9, d + 0.9), h - 0.1, 1.8, Color(0.42, 0.38, 0.34), 0.8)
	kit.box(Vector3(-1.2, 0.5, -0.9), Vector3(1.6, 1.0, 1.4), STONE_DARK)  # Hearth.
	kit.box(Vector3(-1.2, 2.6, -0.9), Vector3(0.6, 2.6, 0.6), STONE_DARK)  # Flue.
	kit.cylinder(Vector3(0.8, 0, 0.6), 0.22, 0.45, Color(0.4, 0.3, 0.2), 7)  # Anvil block.
	kit.box(Vector3(0.8, 0.55, 0.6), Vector3(0.55, 0.2, 0.22), Color(0.2, 0.2, 0.22))  # Anvil.
	kit.xf = Transform3D(Basis(Vector3.FORWARD, -PI * 0.5), Vector3(1.075, 0.6, 0.6))
	kit.cylinder(Vector3.ZERO, 0.09, 0.22, Color(0.2, 0.2, 0.22), 5, 0.0)  # Horn.
	kit.xf = Transform3D.IDENTITY
	kit.cylinder(Vector3(1.8, 0, -0.9), 0.32, 0.7, Color(0.42, 0.3, 0.18), 8)  # Quench tub.
	kit.cylinder(Vector3(1.8, 0.62, -0.9), 0.28, 0.04, Color(0.12, 0.16, 0.2), 8)
	kit.cylinder(Vector3(-1.2, 0.98, -0.9), 0.45, 0.04, Color(0.85, 0.35, 0.1), 6)  # Coals.
	var root := Node3D.new()
	root.add_child(_finish(kit))
	root.add_child(_forge_glow())
	return root


static func well() -> Node3D:
	return _holder(_built("well"))


static func plain_well() -> Node3D:
	var kit := _kit()
	kit.cylinder(Vector3.ZERO, 0.95, 0.8, Color(0.52, 0.50, 0.47), 10)
	kit.cylinder(Vector3(0, 0.79, 0), 0.75, 0.02, Color(0.1, 0.12, 0.14), 10)
	for x: float in [-0.85, 0.85]:
		kit.box(Vector3(x, 1.0, 0), Vector3(0.12, 2.0, 0.12), TIMBER)
	kit.box(Vector3(0, 1.75, 0), Vector3(1.8, 0.1, 0.1), TIMBER)
	kit.gable_roof(Vector3(0, 0, 0), Vector2(2.1, 1.5), 1.95, 0.6, THATCH[2], TIMBER)
	kit.cylinder(Vector3(0, 0.78, 0), 0.98, 0.1, Color(0.58, 0.56, 0.52), 10)  # Coping.
	kit.box(Vector3(0.95, 1.6, 0.0), Vector3(0.06, 0.06, 0.3), TIMBER)  # Crank.
	kit.box(Vector3(0, 1.25, 0), Vector3(0.02, 0.9, 0.02), Color(0.6, 0.5, 0.35))  # Rope.
	kit.cylinder(Vector3(0, 0.62, 0), 0.14, 0.2, Color(0.42, 0.3, 0.18), 7, 0.16)  # Bucket.
	var root := Node3D.new()
	root.add_child(_finish(kit))
	return root


## The village pond on the green.
static func pond(radius: float) -> Node3D:
	var kit := _kit()
	kit.cylinder(Vector3(0, -0.05, 0), radius + 0.5, 0.12, Color(0.38, 0.33, 0.22), 14)
	kit.cylinder(Vector3(0, -0.03, 0), radius, 0.12, Color(0.20, 0.30, 0.34), 14)
	var root := Node3D.new()
	var mi := _finish(kit)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return root


## Wattle fences (woven hazel) along a list of [a, b] segments in world space, as one mesh.
## `height_at` keeps each panel on the ground.
static func fences(segments: Array, height_at: Callable) -> MeshInstance3D:
	var kit := _kit()
	for seg in segments:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var length := WorldLayout.flat_distance(a, b)
		var panels := maxi(int(length / 2.0), 1)
		for i in panels:
			var p0 := a.lerp(b, float(i) / panels)
			var p1 := a.lerp(b, float(i + 1) / panels)
			p0.y = height_at.call(p0.x, p0.z)
			p1.y = height_at.call(p1.x, p1.z)
			var up := Vector3(0, 0.85, 0)
			var col := WATTLE.darkened(0.08 * (i % 2))
			kit.quad(p0, p1, p1 + up, p0 + up, col)
			kit.quad(p1, p0, p0 + up, p1 + up, col)
			kit.box(p0 + Vector3(0, 0.5, 0), Vector3(0.1, 1.0, 0.1), TIMBER)
	var mi := _finish(kit)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Vegetable rows in a croft: a few short dark beds.
static func garden(size: Vector2, rng: RandomNumberGenerator) -> MeshInstance3D:
	var kit := _kit()
	var rows := int(size.x / 1.1)
	for r in rows:
		var x := -size.x / 2 + 0.6 + r * 1.1
		var col := Color(0.33, 0.25, 0.17) if r % 2 == 0 else Color(0.30, 0.42, 0.20).darkened(rng.randf() * 0.2)
		kit.box(Vector3(x, 0.08, 0), Vector3(0.7, 0.16, size.y), col)
	var mi := _finish(kit)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## An open field in world space: a set of furlongs, each ploughed into long strips with
## ridge-and-furrow shading. `corners` are four ground points (counter-clockwise from above).
## Crops are vertex-coloured; the field's own material tint shows crop health.
## Returns {node, material}.
static func open_field(origin: Vector3, u: Vector3, v: Vector3, size: Vector2, fallow: bool,
		height_at: Callable, water_level: float, rng: RandomNumberGenerator) -> Dictionary:
	var kit := _kit()
	var crops := [Color(0.78, 0.66, 0.34), Color(0.70, 0.64, 0.38), Color(0.48, 0.58, 0.26),
		Color(0.36, 0.48, 0.22), Color(0.62, 0.56, 0.30)]
	var furlongs := 3
	for f in furlongs:
		# Each furlong runs its strips the other way from its neighbour, like real open fields.
		var f0 := size.x * f / furlongs
		var f1 := size.x * (f + 1) / furlongs
		var along_u := f % 2 == 0
		var strip_w := 2.4
		var span_a := (f1 - f0) if not along_u else size.y  # Across strips.
		var span_b := size.y if not along_u else (f1 - f0)  # Along strips.
		var strips := maxi(int(span_a / strip_w), 1)
		var seg := 3.0
		var segs := maxi(int(span_b / seg), 1)
		for s in strips:
			var base: Color = Color(0.40, 0.52, 0.24).lerp(Color(0.46, 0.55, 0.27), rng.randf()) if fallow \
				else crops[rng.randi() % crops.size()]
			for k in 3:  # Furrow, ridge, furrow across the strip.
				var a0 := (s + k / 3.0) * span_a / strips
				var a1 := (s + (k + 1) / 3.0) * span_a / strips
				var col := base if k == 1 else base.darkened(0.16)
				for j in segs:
					var b0 := j * span_b / segs
					var b1 := (j + 1) * span_b / segs
					var pts := []
					for q: Vector2 in [Vector2(a0, b0), Vector2(a1, b0), Vector2(a1, b1), Vector2(a0, b1)]:
						var lu: float = f0 + (q.y if along_u else q.x)
						var lv: float = q.x if along_u else q.y
						var p: Vector3 = origin + u * lu + v * lv
						p.y = maxf(height_at.call(p.x, p.z), water_level + 0.05) + (0.12 if k == 1 else 0.06)
						pts.append(p)
					kit.quad_up(pts[0], pts[1], pts[2], pts[3], col)
	var mi := MeshInstance3D.new()
	mi.mesh = kit.commit()
	var mat := FogShading.make(Color.WHITE, 1.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return {"node": mi, "material": mat}


## Haystacks or sheep, scattered in a field. `points` are ground positions.
static func haystacks(points: Array) -> MeshInstance3D:
	var kit := _kit()
	kit.jitter = 0.06
	for p: Vector3 in points:
		kit.cylinder(p, 1.05, 0.9, THATCH[0], 10, 1.1)
		kit.cylinder(p + Vector3(0, 0.9, 0), 1.1, 0.6, THATCH[0].lightened(0.03), 10, 0.85)
		kit.cylinder(p + Vector3(0, 1.5, 0), 0.85, 0.9, THATCH[0].darkened(0.04), 10, 0.0)
		kit.cylinder(p + Vector3(0, 2.25, 0), 0.06, 0.35, TIMBER, 4)  # Stack pole.
	return _finish(kit)


static func sheep(points: Array, rng: RandomNumberGenerator) -> Node3D:
	var turns: Array = []
	var shades: Array = []
	var middle := Vector3.ZERO
	for p: Vector3 in points:
		turns.append(rng.randf() * TAU)
		shades.append(Color.WHITE.darkened(rng.randf() * 0.12))
		for i in 36:  # Draws the old blocky sheep made: the rest of the village is rolled after these.
			rng.randf()
		middle += p / points.size()
	var flock := Node3D.new()
	for light: bool in [false, true]:
		# Each level is one mesh for the whole flock, centred on it so the distance swap is fair.
		var verts := PackedVector3Array()
		var normals := PackedVector3Array()
		var colors := PackedColorArray()
		var index := PackedInt32Array()
		for i in points.size():
			var at: Vector3 = points[i]
			var one := PeopleModels.placed("sheep", light, Transform3D(Basis(Vector3.UP, turns[i]), at - middle), shades[i])
			var first := verts.size()
			for k: int in one[Mesh.ARRAY_INDEX]:
				index.append(first + k)
			verts.append_array(one[Mesh.ARRAY_VERTEX])
			normals.append_array(one[Mesh.ARRAY_NORMAL])
			colors.append_array(one[Mesh.ARRAY_COLOR])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = index
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = shared()
		mi.position = middle
		if light:
			mi.visibility_range_begin = PeopleModels.FULL_DETAIL_RANGE
		else:
			mi.visibility_range_end = PeopleModels.FULL_DETAIL_RANGE
		flock.add_child(mi)
	return flock


## A covered merchant wagon pulled by an ox. Faces +Z. `light_ox` is for wagons seen in numbers.
static func wagon(light_ox: bool = false) -> Node3D:
	var kit := _kit()
	var wood := Color(0.40, 0.28, 0.17)
	var plank := wood.lightened(0.12)
	kit.box(Vector3(0, 0.75, 0), Vector3(1.5, 0.2, 2.8), wood)  # Bed.
	for x: float in [-0.72, 0.72]:
		kit.box(Vector3(x, 1.0, 0), Vector3(0.08, 0.36, 2.8), plank)  # Side boards.
	kit.box(Vector3(0, 1.0, 1.38), Vector3(1.5, 0.36, 0.08), plank)
	kit.box(Vector3(0, 1.0, -1.38), Vector3(1.5, 0.36, 0.08), plank)
	# Canvas tilt over three hoops.
	var canvas := Color(0.88, 0.84, 0.72)
	kit.xf = Transform3D(Basis(Vector3.RIGHT, PI * 0.5).scaled(Vector3(1.0, 1.0, 0.9)), Vector3(0, 1.15, -1.25))
	kit.cylinder(Vector3.ZERO, 0.76, 2.5, canvas, 12)
	for z: float in [0.12, 1.25, 2.38]:
		kit.cylinder(Vector3(0, z, 0), 0.79, 0.08, canvas.darkened(0.25), 12)
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(0, 0.95, -1.26), Vector3(1.0, 0.55, 0.05), Color(0.35, 0.28, 0.2))  # Opening at the back.
	# Spoked wheels.
	for x: float in [-0.84, 0.84]:
		for z: float in [-0.9, 0.9]:
			_wheel(kit, Vector3(x, 0.45, z), 0.45, signf(x), Color(0.30, 0.21, 0.13))
	kit.box(Vector3(0, 0.5, 0.9), Vector3(1.75, 0.08, 0.08), wood.darkened(0.2))  # Axles.
	kit.box(Vector3(0, 0.5, -0.9), Vector3(1.75, 0.08, 0.08), wood.darkened(0.2))
	kit.box(Vector3(0, 0.75, 2.2), Vector3(0.1, 0.1, 1.8), wood)  # Pole.
	kit.box(Vector3(0, 1.0, 1.25), Vector3(1.2, 0.08, 0.35), plank)  # Driver's bench.
	# Crates and a barrel tucked in the back.
	kit.box(Vector3(-0.35, 1.05, -0.8), Vector3(0.5, 0.4, 0.5), Color(0.55, 0.42, 0.26))
	kit.cylinder(Vector3(0.35, 0.85, -0.75), 0.22, 0.55, Color(0.45, 0.32, 0.2), 8)
	var cart := _finish(kit)
	(cart.mesh as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
		PeopleModels.placed("ox", light_ox, Transform3D(Basis.IDENTITY, Vector3(0, 0, 3.4))))
	var root := Node3D.new()
	root.add_child(cart)
	return root


## A spoked cart wheel standing on edge, facing along x (`side` is which way is outward).
static func _wheel(kit: MeshKit, c: Vector3, r: float, side: float, color: Color) -> void:
	var n := 10
	var rim := []
	for i in n:
		var a := TAU * i / n
		rim.append(c + Vector3(0, sin(a) * r, cos(a) * r))
	for i in n:
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[(i + 1) % n]
		kit.tube(a, b, 0.05, 0.05, color, 4, false)
	for i in 6:
		var a := TAU * i / 6.0
		kit.tube(c, c + Vector3(0, sin(a), cos(a)) * r * 0.95, 0.025, 0.025, color.lightened(0.1), 4, false)
	kit.xf = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), c + Vector3(side * 0.06, 0, 0))
	kit.cylinder(Vector3(0, -0.08, 0), 0.08, 0.16, color.darkened(0.2), 6)  # Hub.
	kit.xf = Transform3D.IDENTITY


static func material(color: Color, roughness: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m
