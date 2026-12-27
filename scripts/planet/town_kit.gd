class_name TownKit
extends RefCounted
## The building meshes generated towns are made of, built once and shared by every settlement.
##
## Each "variant" is one finished building mesh with a known footprint. A town plan picks variants
## by kind (cottage, town house, church...) and places them; the town streamer draws all copies of
## a variant with one MultiMesh. Every variant faces +z (its door or street front) with its
## footprint centred on the origin, the way Thornwick's buildings are made.
##
## Cottages, longhouses, the alehouse, smithy, church, manor and barn come from Thornwick's
## VillageBuilder so villages match it. Town houses, merchants' houses, the cathedral, castle,
## market hall and town walls are new here.
##
## Far away, every building is drawn as one simple shape (a box with a pitched roof, or a tower),
## scaled to the variant's size and coloured like its roof.

enum { COTTAGE, LONGHOUSE, TOWNHOUSE, MERCHANT, ALEHOUSE, SMITHY, CHURCH, MANOR, BARN, WELL, CATHEDRAL,
	CASTLE, MARKET_HALL, MARKET_CROSS, WALL, TOWER, GATEHOUSE, CLOISTER, PALACE, CLOSE_WALL, GRAVEYARD }

enum { SHAPE_HOUSE, SHAPE_TOWER, SHAPE_CASTLE, SHAPE_CATHEDRAL, SHAPE_PALACE }
## Landmarks, few and big, that keep their own (plain) mesh as their far shape.
const FAR_OWN := {CASTLE: SHAPE_CASTLE, CATHEDRAL: SHAPE_CATHEDRAL, PALACE: SHAPE_PALACE}

const TILE := Color(0.55, 0.30, 0.21)
const TILE_OLD := Color(0.47, 0.31, 0.24)
const SLATE := Color(0.33, 0.33, 0.36)
const LIME := Color(0.86, 0.83, 0.74)
const OCHRE := Color(0.82, 0.70, 0.46)
const ROSE := Color(0.80, 0.64, 0.56)
const WALL_STONE := Color(0.62, 0.59, 0.53)
const WALL_DARK := Color(0.47, 0.45, 0.41)
const WINDOW := Color(0.13, 0.12, 0.12)
const CHURCH_PURPLE := Color(0.40, 0.17, 0.40)  ## The church's colours, on its banners.
const CHURCH_GOLD := Color(0.86, 0.68, 0.25)
const BANNER_GREEN := Color(0.22, 0.52, 0.22)  ## The tree's colours, on the banners of the towns it holds.
const BANNER_GOLD := Color(0.88, 0.76, 0.30)
const BANNER_TRUNK := Color(0.42, 0.29, 0.17)
const BANNER_BLACK := Color(0.11, 0.10, 0.10)
const BANNER_RED := Color(0.60, 0.10, 0.09)
const MID_PART := 1.7  ## Solid parts smaller than this (m, longest side) are left out of the mid meshes.
const MID_THIN := 0.1  ## Parts thinner than this (windows, doors, timbers on walls) keep their faces only,
const MID_SMALLEST := 0.4  ## unless they are shorter than this.
const PART_WINDOW := 12  ## Triangles back to look for the rest of a part (a box is 10 to 12).
const WALL_LENGTH := 10.0  ## A wall section's length before it is stretched to fit.

static var meshes: Array[ArrayMesh] = []
static var sizes: Array[Vector2] = []  ## Footprint: x along the street front, y (z) depth.
static var offsets: Array[Vector2] = []  ## Footprint centre in mesh coordinates.
static var kinds: Array[int] = []
static var far_shape: Array[int] = []
static var far_size: Array[Vector3] = []  ## Width, wall height, depth of the far shape.
static var far_color: Array[Color] = []
static var by_kind := {}  ## Kind -> Array of variant ids.
static var shapes: Array[ArrayMesh] = []  ## By SHAPE_: house and tower as unit meshes, landmarks full size.
static var mid: Array[ArrayMesh] = []  ## Each variant without its small parts, for the middle distance.
static var _plain: Array[ArrayMesh] = []  ## What each mid mesh is made from, and what sets the footprint.


static func ready() -> bool:
	return not meshes.is_empty()


## Builds every variant. Call once, on the main thread, before planning any town.
static func build() -> void:
	if ready():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var twin := RandomNumberGenerator.new()  # Rolls each plain twin with the same dice.
	for i in 5:
		twin.state = rng.state
		_add(COTTAGE, VillageBuilder.house(rng, false), SHAPE_HOUSE, VillageBuilder.THATCH[i % 4],
			VillageBuilder.plain_house(twin, false))
	for i in 5:
		twin.state = rng.state
		_add(LONGHOUSE, VillageBuilder.house(rng, true), SHAPE_HOUSE, VillageBuilder.THATCH[i % 4],
			VillageBuilder.plain_house(twin, true))
	for i in 10:
		_add_mesh(TOWNHOUSE, townhouse(rng, i), SHAPE_HOUSE, Color.WHITE)
	for i in 4:
		_add_mesh(MERCHANT, merchant_house(rng, i), SHAPE_HOUSE, Color.WHITE)
	twin.state = rng.state
	_add(ALEHOUSE, VillageBuilder.alehouse(rng), SHAPE_HOUSE, VillageBuilder.THATCH[0],
		VillageBuilder.plain_alehouse(twin))
	twin.state = rng.state
	_add(SMITHY, VillageBuilder.smithy(rng), SHAPE_HOUSE, VillageBuilder.THATCH[2], VillageBuilder.plain_smithy(twin))
	_add(CHURCH, VillageBuilder.church(), SHAPE_HOUSE, VillageBuilder.SLATE, VillageBuilder.plain_church())
	_add(MANOR, VillageBuilder.manor(), SHAPE_HOUSE, VillageBuilder.SLATE, VillageBuilder.plain_manor())
	for i in 2:
		twin.state = rng.state
		_add(BARN, VillageBuilder.barn(rng), SHAPE_HOUSE, VillageBuilder.THATCH[1], VillageBuilder.plain_barn(twin))
	_add(WELL, VillageBuilder.well(), SHAPE_TOWER, VillageBuilder.STONE, VillageBuilder.plain_well())
	_add_mesh(CATHEDRAL, cathedral(), SHAPE_HOUSE, SLATE)
	_add_mesh(CASTLE, castle(), SHAPE_TOWER, WALL_STONE)
	_add_mesh(MARKET_HALL, market_hall(), SHAPE_HOUSE, TILE)
	_add_mesh(MARKET_CROSS, market_cross(), SHAPE_TOWER, VillageBuilder.STONE)
	_add_mesh(WALL, wall_section(), SHAPE_TOWER, WALL_STONE)
	_add_mesh(TOWER, wall_tower(), SHAPE_TOWER, WALL_STONE)
	_add_mesh(GATEHOUSE, gatehouse(), SHAPE_TOWER, WALL_STONE)
	_add_mesh(CLOISTER, cloister(), SHAPE_HOUSE, SLATE)
	_add_mesh(PALACE, palace(), SHAPE_HOUSE, SLATE)
	_add_mesh(CLOSE_WALL, close_wall(), SHAPE_TOWER, WALL_STONE)
	for i in 2:
		_add_mesh(GRAVEYARD, graveyard(rng), SHAPE_TOWER, VillageBuilder.STONE)
	shapes = [_house_shape(), _tower_shape()]
	for m in _plain:
		mid.append(simplified(m, MID_PART))
	for kind: int in FAR_OWN:  # In the order of the SHAPE_ names.
		var id: int = by_kind[kind][0]
		var st := SurfaceTool.new()
		st.append_from(mid[id], 0, Transform3D(Basis.IDENTITY, Vector3(-offsets[id].x, 0.0, -offsets[id].y)))
		shapes.append(st.commit())


## A copy of `mesh` without its small parts (windows, doors, timbers, chimneys). From a street away
## they are a few pixels, yet in a city they are most of the triangles.
static func simplified(mesh: ArrayMesh, max_part: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var a: Array = mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(verts.size())
			for i in verts.size():
				idx[i] = i
		# Vertices at the same spot (faces are flat shaded, so corners repeat) are one point.
		var point := PackedInt32Array()
		point.resize(verts.size())
		var at := {}
		for i in verts.size():
			var key := Vector3i((verts[i] * 1000.0).round())
			if not at.has(key):
				at[key] = at.size()
			point[i] = at[key]
		# Parts are built one after another, so a part's triangles are neighbours in the list. Join
		# triangles that share a corner with one of the few before them; a post laid against a wall
		# touches the wall's corner too, but was added long after it, so it stays its own part.
		var tris := idx.size() / 3
		var parent := PackedInt32Array()
		parent.resize(tris)
		for t in tris:
			parent[t] = t
			for u in range(maxi(t - PART_WINDOW, 0), t):
				if _touch(point, idx, t, u):
					var ru := _root(parent, u)
					var rt := _root(parent, t)
					if ru != rt:
						parent[rt] = ru
		var lo := {}
		var hi := {}
		for t in tris:
			var r := _root(parent, t)
			for j in 3:
				var v := verts[idx[t * 3 + j]]
				lo[r] = v if not lo.has(r) else (lo[r] as Vector3).min(v)
				hi[r] = v if not hi.has(r) else (hi[r] as Vector3).max(v)
		# Thin parts laid on walls (windows, doors, timbers) keep only their broad faces: the edges
		# are a few centimetres wide. Small solid parts (chimneys, posts) go altogether.
		var centre := Vector3.ZERO
		for v in verts:
			centre += v
		centre /= maxf(verts.size(), 1.0)
		var broadest := {}
		for t in tris:
			var r := _root(parent, t)
			broadest[r] = maxf(broadest.get(r, 0.0), _area(verts, idx, t))
		var keep := PackedInt32Array()
		for t in tris:
			var r := _root(parent, t)
			var size: Vector3 = hi[r] - lo[r]
			var longest := maxf(size.x, maxf(size.y, size.z))
			var thinnest := minf(size.x, minf(size.y, size.z))
			var ok := longest >= max_part and thinnest >= MID_THIN
			if thinnest < MID_THIN and longest >= MID_SMALLEST:
				ok = _area(verts, idx, t) >= float(broadest[r]) * 0.5 and _outward(verts, idx, t, centre)
			if ok:
				keep.append_array([idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]])
		a[Mesh.ARRAY_INDEX] = keep
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	for m in mesh.get_meta_list():
		out.set_meta(m, mesh.get_meta(m))
	return out


static func _area(verts: PackedVector3Array, idx: PackedInt32Array, t: int) -> float:
	var a := verts[idx[t * 3]]
	return (verts[idx[t * 3 + 1]] - a).cross(verts[idx[t * 3 + 2]] - a).length() * 0.5


## Whether triangle t faces away from the building (its back face lies against a wall), or up.
static func _outward(verts: PackedVector3Array, idx: PackedInt32Array, t: int, centre: Vector3) -> bool:
	var a := verts[idx[t * 3]]
	var b := verts[idx[t * 3 + 1]]
	var c := verts[idx[t * 3 + 2]]
	var n := (c - a).cross(b - a)  # Clockwise front faces.
	if absf(n.normalized().y) > 0.7:
		return n.y > 0.0
	var out := (a + b + c) / 3.0 - centre
	return n.x * out.x + n.z * out.z > 0.0


static func _touch(point: PackedInt32Array, idx: PackedInt32Array, t: int, u: int) -> bool:
	for i in 3:
		var p := point[idx[t * 3 + i]]
		for j in 3:
			if p == point[idx[u * 3 + j]]:
				return true
	return false


static func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


static func variants(kind: int) -> Array:
	return by_kind.get(kind, [])


static func pick(kind: int, rng: RandomNumberGenerator) -> int:
	var v: Array = by_kind[kind]
	return v[rng.randi() % v.size()]


## Adds a building made by VillageBuilder (a node tree of meshes) as one merged mesh. A Blender
## building comes with its `plain` twin, which sets the footprint and the distant looks.
static func _add(kind: int, node: Node3D, shape: int, roof: Color, plain: Node3D = null) -> void:
	_add_mesh(kind, _merged(node), shape, roof, null if plain == null else _merged(plain))


static func _merged(node: Node3D) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_append_node(st, node, Transform3D.IDENTITY)
	node.free()
	return st.commit()


static func _append_node(st: SurfaceTool, node: Node, xf: Transform3D) -> void:
	for child in node.get_children():
		var cxf: Transform3D = xf * (child as Node3D).transform if child is Node3D else xf
		if child.has_meta("light"):
			# A Blender building: towns take the light version, unindexed like the rest.
			var light := SurfaceTool.new()
			light.create_from(child.get_meta("light"), 0)
			light.deindex()
			st.append_from(light.commit(), 0, cxf)
			continue
		if child is MeshInstance3D and child.mesh != null:
			for s in child.mesh.get_surface_count():
				st.append_from(child.mesh, s, cxf)
		_append_node(st, child, cxf)


static func _add_mesh(kind: int, mesh: ArrayMesh, shape: int, roof: Color, plain: ArrayMesh = null) -> void:
	if plain == null:
		plain = mesh
	_plain.append(plain)
	var aabb := plain.get_aabb()
	var id := meshes.size()
	meshes.append(mesh)
	kinds.append(kind)
	sizes.append(Vector2(aabb.size.x, aabb.size.z))
	offsets.append(Vector2(aabb.position.x + aabb.size.x * 0.5, aabb.position.z + aabb.size.z * 0.5))
	far_shape.append(shape)
	var wall_h := aabb.size.y if shape == SHAPE_TOWER else aabb.size.y * 0.55
	if kind == CATHEDRAL or kind == CHURCH:
		wall_h = aabb.size.y * 0.3  # The tower or spire is a small part of the footprint.
	far_size.append(Vector3(aabb.size.x * 0.92, wall_h, aabb.size.z * 0.92))
	far_color.append(roof if roof != Color.WHITE else mesh.get_meta("roof", TILE))
	if FAR_OWN.has(kind):
		far_shape[id] = FAR_OWN[kind]
		far_size[id] = Vector3.ONE
		far_color[id] = Color.WHITE
	if not by_kind.has(kind):
		by_kind[kind] = []
	by_kind[kind].append(id)


static func _kit() -> MeshKit:
	var kit := MeshKit.new()
	kit.jitter = 0.035
	return kit


# --- Far shapes -----------------------------------------------------------------------------------

## A unit box (1 x 1 x 1, base at y 0) with a pitched roof rising another 0.8, ridge along x.
static func _house_shape() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.box(Vector3(0, 0.5, 0), Vector3(1, 1, 1), Color(0.72, 0.68, 0.6), false)
	kit.gable_roof(Vector3.ZERO, Vector2(1.04, 1.08), 1.0, 0.8, Color.WHITE, Color(0.72, 0.68, 0.6))
	return kit.commit()


static func _tower_shape() -> ArrayMesh:
	var kit := MeshKit.new()
	kit.box(Vector3(0, 0.5, 0), Vector3(1, 1, 1), Color(0.95, 0.95, 0.95))
	return kit.commit()


# --- Town buildings -------------------------------------------------------------------------------

## A narrow town house, gable end to the street: stone or timber ground floor (often a shop with a
## wide window and a shutter that folds down into a counter), one or two jettied timber storeys
## above, a steep roof of tile, slate or thatch, and a chimney. Front faces +z.
static func townhouse(rng: RandomNumberGenerator, i: int) -> ArrayMesh:
	var kit := _kit()
	var w := rng.randf_range(5.0, 6.8)
	var d := rng.randf_range(8.5, 11.5)
	var storeys := 3 if i % 3 == 0 else (2 if i % 5 != 4 else 1)
	var ground_h := 2.7
	var upper_h := 2.4
	var jetty := 0.45
	var daub: Color = [LIME, OCHRE, ROSE, VillageBuilder.DAUB[i % 4], LIME.darkened(0.08)][i % 5]
	var stone_base := i % 2 == 0
	var base_col := VillageBuilder.STONE if stone_base else daub
	var timber := VillageBuilder.TIMBER.lightened(rng.randf() * 0.08)
	var hw := w * 0.5
	var hd := d * 0.5
	kit.box(Vector3(0, ground_h * 0.5, 0), Vector3(w, ground_h, d), base_col)
	kit.box(Vector3(0, 0.15, 0), Vector3(w + 0.1, 0.3, d + 0.1), VillageBuilder.STONE_DARK)
	# Shop front: wide opening with the counter shutter down, and the door beside it.
	kit.box(Vector3(-hw * 0.3, 1.2, hd + 0.03), Vector3(w * 0.42, 1.1, 0.06), WINDOW)
	kit.box(Vector3(-hw * 0.3, 0.68, hd + 0.35), Vector3(w * 0.44, 0.08, 0.7), timber)
	kit.box(Vector3(hw * 0.55, 1.0, hd + 0.03), Vector3(0.95, 2.0, 0.06), VillageBuilder.DOOR)
	var y := ground_h
	var front := hd
	for s in storeys - 1:
		front += jetty  # Each storey oversails the one below at the front.
		var zc := (front - hd) * 0.5
		var depth := d + (front - hd)
		kit.box(Vector3(0, y + upper_h * 0.5, zc), Vector3(w, upper_h, depth), daub)
		kit.box(Vector3(0, y + 0.08, zc), Vector3(w + 0.06, 0.16, depth + 0.06), timber)  # Bressumer.
		# Timber framing on the street front: posts, a middle rail and a pair of braces.
		var posts := 3 + (i % 2)
		for p in posts:
			var x := -hw + w * p / (posts - 1)
			kit.box(Vector3(clampf(x, -hw + 0.08, hw - 0.08), y + upper_h * 0.5, front + 0.03), Vector3(0.16, upper_h, 0.06), timber)
		kit.box(Vector3(0, y + upper_h * 0.55, front + 0.04), Vector3(w, 0.12, 0.06), timber)
		for x: float in [-hw * 0.5, hw * 0.5]:
			kit.box(Vector3(x, y + upper_h * 0.33, front + 0.05), Vector3(0.75, 0.42, 0.04), WINDOW)
		# Side walls get posts too, so the frame reads from above at an angle.
		for side: float in [-1.0, 1.0]:
			for z in 3:
				var zz := -hd + d * (z + 0.5) / 3.0
				kit.box(Vector3(side * (hw + 0.03), y + upper_h * 0.5, zz), Vector3(0.06, upper_h, 0.16), timber)
		y += upper_h
	# Steep roof, ridge front to back so the gable faces the street.
	var roof_h := w * rng.randf_range(0.75, 0.95)
	var roof_col: Color = [TILE, TILE_OLD, SLATE, VillageBuilder.THATCH[1], TILE.darkened(0.08)][(i * 3) % 5]
	var zc_roof := (front - hd) * 0.5
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, zc_roof))
	kit.gable_roof(Vector3.ZERO, Vector2(d + (front - hd) + 0.5, w + 0.5), y, roof_h, roof_col, daub)
	kit.xf = Transform3D.IDENTITY
	# Timber in the gable and a small attic window.
	kit.box(Vector3(0, y + roof_h * 0.45, front + 0.28), Vector3(0.14, roof_h * 0.9, 0.05), timber)
	kit.box(Vector3(0, y + roof_h * 0.3, front + 0.3), Vector3(0.5, 0.45, 0.04), WINDOW)
	# Chimney stack on one side wall.
	var cx := hw * 0.62 * (1.0 if i % 2 == 0 else -1.0)
	kit.box(Vector3(cx, y + roof_h * 0.55, -hd * 0.3), Vector3(0.6, roof_h * 1.1 + 0.6, 0.6), VillageBuilder.STONE_DARK)
	var mesh := kit.commit()
	mesh.set_meta("roof", roof_col)
	return mesh


## A merchant's stone house: broad front along the street, three storeys, string courses,
## a tile or slate roof with the ridge along the street, chimneys at both ends, and an arched door.
static func merchant_house(rng: RandomNumberGenerator, i: int) -> ArrayMesh:
	var kit := _kit()
	var w := rng.randf_range(8.0, 10.5)
	var d := rng.randf_range(8.5, 10.5)
	var h := 7.6 + (i % 2) * 1.2
	var stone: Color = [VillageBuilder.STONE, Color(0.70, 0.64, 0.52), Color(0.66, 0.62, 0.58), Color(0.74, 0.70, 0.60)][i % 4]
	var hw := w * 0.5
	var hd := d * 0.5
	kit.box(Vector3(0, h * 0.5, 0), Vector3(w, h, d), stone)
	kit.box(Vector3(0, 0.2, 0), Vector3(w + 0.15, 0.4, d + 0.15), stone.darkened(0.2))
	for y: float in [2.9, 5.4]:
		kit.box(Vector3(0, y, 0), Vector3(w + 0.12, 0.16, d + 0.12), stone.darkened(0.12))
	# Arched door and an undercroft opening.
	kit.box(Vector3(0, 1.2, hd + 0.03), Vector3(1.3, 2.4, 0.06), VillageBuilder.DOOR)
	kit.box(Vector3(0, 2.45, hd + 0.04), Vector3(1.6, 0.25, 0.06), stone.darkened(0.15))
	for x: float in [-hw * 0.6, hw * 0.6]:
		kit.box(Vector3(x, 1.3, hd + 0.03), Vector3(1.3, 0.9, 0.06), WINDOW)
	# Rows of windows on the upper floors, front and back.
	for y: float in [4.1, 6.6]:
		if y > h - 0.8:
			continue
		for k in 4:
			var x := -hw + w * (k + 0.5) / 4.0
			kit.box(Vector3(x, y, hd + 0.03), Vector3(0.7, 1.1, 0.06), WINDOW)
			kit.box(Vector3(x, y, -hd - 0.03), Vector3(0.7, 1.1, 0.06), WINDOW)
	var roof_col: Color = [SLATE, TILE, TILE_OLD, SLATE.lightened(0.08)][i % 4]
	var roof_h := d * 0.5
	kit.gable_roof(Vector3.ZERO, Vector2(w + 0.4, d + 0.6), h, roof_h, roof_col, stone)
	kit.box(Vector3(0, h + roof_h, 0), Vector3(w + 0.4, 0.14, 0.26), roof_col.darkened(0.25))
	for x: float in [-hw + 0.5, hw - 0.5]:
		kit.box(Vector3(x, h + roof_h * 0.7, 0), Vector3(0.8, roof_h * 1.4 + 0.4, 0.9), stone.darkened(0.1))
	# A dormer over the door.
	kit.box(Vector3(0, h + 0.7, hd - 0.4), Vector3(1.4, 1.4, 1.2), stone)
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, 0, hd - 0.4))
	kit.gable_roof(Vector3.ZERO, Vector2(1.5, 1.7), h + 1.4, 0.8, roof_col, stone)
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(0, h + 0.7, hd + 0.22), Vector3(0.6, 0.8, 0.05), WINDOW)
	var mesh := kit.commit()
	mesh.set_meta("roof", roof_col)
	return mesh


## A great Gothic cathedral: a long nave with lower aisles and flying buttresses, transepts,
## a crossing tower with a tall spire, two west towers, and a rounded east end. Nave along x,
## west front at -x; the north side (+z) faces the street.
static func cathedral() -> ArrayMesh:
	var kit := _kit()
	var stone := Color(0.72, 0.68, 0.60)
	var dark := stone.darkened(0.18)
	var roof := SLATE.lightened(0.05)
	var nave_l := 58.0
	var nave_w := 11.0
	var nave_h := 19.0
	var aisle_w := 6.0
	var aisle_h := 10.0
	kit.box(Vector3(0, nave_h * 0.5, 0), Vector3(nave_l, nave_h, nave_w), stone)
	kit.gable_roof(Vector3.ZERO, Vector2(nave_l, nave_w + 0.8), nave_h, 7.0, roof, stone)
	for side: float in [-1.0, 1.0]:
		var z := side * (nave_w + aisle_w) * 0.5
		kit.box(Vector3(0, aisle_h * 0.5, z), Vector3(nave_l, aisle_h, aisle_w), stone)
		# Lean-to aisle roof.
		var lo := Vector3(0, aisle_h, side * (nave_w * 0.5 + aisle_w + 0.4))
		var hi := Vector3(0, aisle_h + 3.0, side * nave_w * 0.5)
		var hx := nave_l * 0.5
		if side > 0:
			kit.quad(lo + Vector3(-hx, 0, 0), lo + Vector3(hx, 0, 0), hi + Vector3(hx, 0, 0), hi + Vector3(-hx, 0, 0), roof)
		else:
			kit.quad(lo + Vector3(hx, 0, 0), lo + Vector3(-hx, 0, 0), hi + Vector3(-hx, 0, 0), hi + Vector3(hx, 0, 0), roof)
		# Buttresses with flying arches up to the clerestory, and tall windows between them.
		for k in 9:
			var x := -nave_l * 0.5 + 4.0 + k * 6.25
			var bz := side * (nave_w * 0.5 + aisle_w + 1.0)
			kit.box(Vector3(x, aisle_h * 0.6, bz), Vector3(1.2, aisle_h * 1.2, 2.0), dark)
			kit.box(Vector3(x, aisle_h * 1.25 + 0.8, bz - side * 0.4), Vector3(0.9, 1.6, 1.2), dark)
			kit.pyramid(Vector3(x, 0, bz - side * 0.4), Vector2(1.0, 1.0), aisle_h * 1.25 + 1.6, 1.4, dark)
			kit.tube(Vector3(x, aisle_h * 1.3, bz - side * 0.6), Vector3(x, nave_h - 2.5, side * nave_w * 0.5), 0.35, 0.3, dark, 4)
			if k < 8:
				kit.box(Vector3(x + 3.1, nave_h * 0.66, side * (nave_w * 0.5 + 0.04)), Vector3(1.8, 5.5, 0.08), WINDOW)
				kit.box(Vector3(x + 3.1, aisle_h * 0.5, side * (nave_w * 0.5 + aisle_w + 0.04)), Vector3(1.6, 4.5, 0.08), WINDOW)
	# Transepts crossing at two thirds of the way east.
	var cross_x := nave_l * 0.18
	kit.box(Vector3(cross_x, nave_h * 0.5, 0), Vector3(nave_w + 1.0, nave_h, nave_w * 2 + aisle_w * 2 + 14.0), stone)
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(cross_x, 0, 0))
	kit.gable_roof(Vector3.ZERO, Vector2(nave_w * 2 + aisle_w * 2 + 14.0, nave_w + 1.8), nave_h, 7.0, roof, stone)
	kit.xf = Transform3D.IDENTITY
	for side: float in [-1.0, 1.0]:
		var z := side * (nave_w + aisle_w + 7.0 + 0.05)
		kit.cylinder(Vector3(cross_x, nave_h * 0.6, z), 3.0, 0.1, WINDOW, 12)  # Rose window (flat disc).
		kit.box(Vector3(cross_x, 2.5, z), Vector3(3.0, 5.0, 0.1), VillageBuilder.DOOR)
	# Crossing tower and spire.
	kit.box(Vector3(cross_x, nave_h + 6.0, 0), Vector3(11.5, 12.0, 11.5), stone)
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		kit.pyramid(Vector3(cross_x + cos(a) * 5.4, 0, sin(a) * 5.4), Vector2(1.4, 1.4), nave_h + 12.0, 4.0, dark)
	kit.cylinder(Vector3(cross_x, nave_h + 12.0, 0), 5.0, 34.0, roof.darkened(0.1), 8, 0.0)
	# East end: a rounded apse.
	kit.cylinder(Vector3(nave_l * 0.5, 0, 0), nave_w * 0.5 + 0.2, nave_h, stone, 10)
	kit.cylinder(Vector3(nave_l * 0.5, nave_h, 0), nave_w * 0.5 + 0.8, 6.5, roof, 10, 0.0)
	# West front: two towers with pinnacles and the great door.
	for side: float in [-1.0, 1.0]:
		var c := Vector3(-nave_l * 0.5 - 3.5, 0, side * (nave_w * 0.5 + 3.0))
		kit.box(c + Vector3(0, 17.0, 0), Vector3(8.0, 34.0, 8.0), stone)
		kit.box(c + Vector3(0, 34.3, 0), Vector3(8.4, 0.6, 8.4), dark)
		for k in 4:
			var a := TAU * k / 4.0 + PI * 0.25
			kit.pyramid(c + Vector3(cos(a) * 3.6, 0, sin(a) * 3.6), Vector2(1.2, 1.2), 34.6, 3.5, dark)
		for y: float in [12.0, 24.0]:
			kit.box(c + Vector3(-4.05, y, 0), Vector3(0.08, 5.0, 1.6), WINDOW)
	kit.box(Vector3(-nave_l * 0.5 - 0.05, 4.0, 0), Vector3(0.12, 8.0, 4.5), VillageBuilder.DOOR)
	kit.cylinder(Vector3(-nave_l * 0.5 - 0.1, nave_h * 0.62, 0), 3.4, 0.1, WINDOW, 12)
	kit.box(Vector3(0, 0.3, 0), Vector3(nave_l + 2.0, 0.6, nave_w + aisle_w * 2 + 3.0), dark)
	var mesh := kit.commit()
	mesh.set_meta("roof", roof)
	return mesh


## A stone castle: square keep with corner turrets in a curtain wall with round towers at the
## corners and a gatehouse on the +z side.
static func castle() -> ArrayMesh:
	var kit := _kit()
	var stone := WALL_STONE
	var dark := WALL_DARK
	var half := 26.0
	# Curtain wall.
	for k in 4:
		var a := TAU * k / 4.0
		var out := Vector3(cos(a), 0, sin(a))
		var along := Vector3(-sin(a), 0, cos(a))
		var c := out * half
		kit.xf = Transform3D(Basis(-along, Vector3.UP, out), c)
		kit.box(Vector3(0, 4.5, 0), Vector3(half * 2.0, 9.0, 2.6), stone)
		for j in 18:
			kit.box(Vector3(-half + 1.4 + j * 2.9, 9.4, 1.0), Vector3(1.4, 0.8, 0.6), dark)
		kit.xf = Transform3D.IDENTITY
		var corner := (out + along) * half
		kit.cylinder(corner, 4.2, 12.0, stone, 10)
		kit.cylinder(corner + Vector3(0, 12.0, 0), 4.6, 4.2, SLATE, 10, 0.0)
	# Gatehouse on +z.
	for x: float in [-4.5, 4.5]:
		kit.cylinder(Vector3(x, 0, half), 3.4, 13.0, stone, 10)
		kit.cylinder(Vector3(x, 13.0, half), 3.8, 3.6, SLATE, 10, 0.0)
	kit.box(Vector3(0, 6.5, half), Vector3(6.0, 13.0, 5.0), stone)
	kit.box(Vector3(0, 2.4, half + 2.55), Vector3(3.6, 4.8, 0.1), VillageBuilder.DOOR)
	# The keep.
	kit.box(Vector3(-4.0, 11.0, -4.0), Vector3(18.0, 22.0, 18.0), stone)
	kit.box(Vector3(-4.0, 22.4, -4.0), Vector3(18.6, 0.8, 18.6), dark)
	for k in 4:
		var a := TAU * k / 4.0 + PI * 0.25
		var c := Vector3(-4.0, 0, -4.0) + Vector3(cos(a), 0, sin(a)) * 12.7
		kit.box(c + Vector3(0, 13.0, 0), Vector3(3.4, 26.0, 3.4), stone)
		kit.pyramid(c, Vector2(3.8, 3.8), 26.0, 3.0, SLATE)
	for y: float in [8.0, 14.0, 19.0]:
		for x: float in [-8.0, 0.0]:
			kit.box(Vector3(x, y, 5.05), Vector3(0.6, 1.6, 0.08), WINDOW)
	# Buildings inside the bailey: a hall and stables against the walls.
	kit.box(Vector3(12.0, 3.0, 2.0), Vector3(7.0, 6.0, 20.0), VillageBuilder.STONE)
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(12.0, 0, 2.0))
	kit.gable_roof(Vector3.ZERO, Vector2(20.4, 7.6), 6.0, 3.0, TILE_OLD, VillageBuilder.STONE)
	kit.xf = Transform3D.IDENTITY
	kit.box(Vector3(-8.0, 0.08, 16.0), Vector3(30.0, 0.16, 12.0), Color(0.48, 0.43, 0.36))  # Trodden yard.
	var mesh := kit.commit()
	mesh.set_meta("roof", SLATE)
	return mesh


## The market hall: an open arcade of posts on a stone floor, with a timber-framed room above
## and a tile roof. Front faces +z, long side along x.
static func market_hall() -> ArrayMesh:
	var kit := _kit()
	var w := 15.0
	var d := 7.5
	kit.box(Vector3(0, 0.15, 0), Vector3(w + 0.6, 0.3, d + 0.6), VillageBuilder.STONE)
	for i in 6:
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(-w * 0.5 + 0.3 + i * (w - 0.6) / 5.0, 1.6, side * (d * 0.5 - 0.3)), Vector3(0.35, 2.6, 0.35), VillageBuilder.TIMBER)
	kit.box(Vector3(0, 4.3, 0), Vector3(w + 0.6, 2.8, d + 0.6), LIME)
	kit.box(Vector3(0, 3.0, 0), Vector3(w + 0.7, 0.2, d + 0.7), VillageBuilder.TIMBER)
	for i in 7:
		var x := -w * 0.5 + i * w / 6.0
		for side: float in [-1.0, 1.0]:
			kit.box(Vector3(x, 4.3, side * (d * 0.5 + 0.33)), Vector3(0.18, 2.8, 0.06), VillageBuilder.TIMBER)
	for k in 3:
		kit.box(Vector3(-w * 0.33 + k * w * 0.33, 4.4, d * 0.5 + 0.36), Vector3(1.0, 0.8, 0.05), WINDOW)
	kit.hip_roof(Vector3.ZERO, Vector2(w + 1.4, d + 1.4), 5.7, 3.4, TILE, 0.7)
	kit.box(Vector3(0, 9.6, 0), Vector3(1.2, 1.6, 1.2), VillageBuilder.TIMBER.lightened(0.1))  # Bell cupola.
	kit.pyramid(Vector3(0, 0, 0), Vector2(1.6, 1.6), 10.4, 1.2, SLATE)
	var mesh := kit.commit()
	mesh.set_meta("roof", TILE)
	return mesh


static func market_cross() -> ArrayMesh:
	var kit := _kit()
	for k in 3:
		var s := 4.0 - k * 1.1
		kit.box(Vector3(0, 0.2 + k * 0.4, 0), Vector3(s, 0.4, s), VillageBuilder.STONE.darkened(k * 0.04))
	kit.box(Vector3(0, 3.2, 0), Vector3(0.5, 4.0, 0.5), VillageBuilder.STONE)
	kit.box(Vector3(0, 5.0, 0), Vector3(1.4, 0.35, 0.35), VillageBuilder.STONE)
	return kit.commit()


## The cathedral's cloister: four covered walks round a square lawn with a yew in the middle, and
## an eight-sided chapter house off the east (+x) walk.
static func cloister() -> ArrayMesh:
	var kit := _kit()
	var stone := Color(0.72, 0.68, 0.60)
	var dark := stone.darkened(0.18)
	var roof := SLATE.lightened(0.05)
	var half := 15.0
	var walk := 4.0
	for k in 4:
		kit.xf = Transform3D(Basis(Vector3.UP, k * PI * 0.5), Vector3.ZERO)
		# Outer wall, then the arcade of piers on the lawn side, under a lean-to roof.
		kit.box(Vector3(0, 2.6, -half + 0.4), Vector3(half * 2.0, 5.2, 0.8), stone)
		var inner := -half + walk
		for j in 9:
			var x := -half + walk + j * ((half - walk) * 2.0 / 8.0)
			kit.box(Vector3(x, 1.7, inner), Vector3(0.7, 3.4, 0.7), dark)
		kit.box(Vector3(0, 3.7, inner), Vector3((half - walk) * 2.0 + 0.7, 0.6, 0.8), stone)
		var lo := Vector3(0, 4.0, inner + 0.6)
		var hi := Vector3(0, 5.6, -half)
		kit.quad_up(hi + Vector3(-half, 0, 0), hi + Vector3(half, 0, 0), lo + Vector3(half - walk, 0, 0), lo + Vector3(-half + walk, 0, 0), roof)
		# The walk's floor.
		kit.quad_up(Vector3(-half, 0.12, -half), Vector3(half, 0.12, -half), Vector3(half - walk, 0.12, inner), Vector3(-half + walk, 0.12, inner), VillageBuilder.STONE)
	kit.xf = Transform3D.IDENTITY
	# The lawn (garth) and its yew.
	var g := half - walk
	kit.quad_up(Vector3(-g, 0.1, -g), Vector3(g, 0.1, -g), Vector3(g, 0.1, g), Vector3(-g, 0.1, g), Color(0.36, 0.52, 0.26))
	kit.cylinder(Vector3(0, 0, 0), 0.35, 2.0, Color(0.36, 0.25, 0.17), 6)
	kit.cylinder(Vector3(0, 1.4, 0), 2.4, 6.5, Color(0.16, 0.30, 0.17), 8, 0.0)
	# Chapter house.
	kit.cylinder(Vector3(half + 4.5, 0, 0), 5.2, 8.5, stone, 8)
	kit.cylinder(Vector3(half + 4.5, 8.5, 0), 5.8, 5.0, roof, 8, 0.0)
	for k in 5:
		var a := -PI * 0.5 + PI * (k + 0.5) / 5.0
		kit.box(Vector3(half + 4.5 + cos(a) * 5.2, 4.5, sin(a) * 5.2), Vector3(0.1, 3.5, 1.1), WINDOW)
	var mesh := kit.commit()
	mesh.set_meta("roof", roof)
	return mesh


## The tree's banner on a pole into `kit`: pole foot at `at`, `pole` m tall, a flag `flag` m (long,
## deep) flying from its top. Sworn towns fly green with the tree on it; taken towns fly black
## with a red thorn. `yaw` turns which way the flag streams.
static func banner(kit: MeshKit, at: Vector3, pole: float, flag: Vector2, sworn: bool, yaw: float) -> void:
	var old := kit.xf
	kit.xf = old * Transform3D(Basis(Vector3.UP, yaw), at)
	var wood := Color(0.30, 0.22, 0.15)
	kit.box(Vector3(0, pole * 0.5, 0), Vector3(0.22, pole, 0.22) * Vector3(1.0 + pole / 30.0, 1.0, 1.0 + pole / 30.0), wood)
	kit.box(Vector3(0, pole + 0.25, 0), Vector3(0.5, 0.5, 0.5), BANNER_GOLD if sworn else BANNER_RED)
	var fy := pole - flag.y * 0.5 - 0.3
	var field := BANNER_GREEN if sworn else BANNER_BLACK
	kit.box(Vector3(flag.x * 0.5, fy, 0), Vector3(flag.x, flag.y, 0.12), field, true, true)
	if sworn:  # A tree: trunk and crown, on both faces.
		kit.box(Vector3(flag.x * 0.5, fy - flag.y * 0.18, 0), Vector3(flag.x * 0.08, flag.y * 0.5, 0.16), BANNER_TRUNK)
		kit.box(Vector3(flag.x * 0.5, fy + flag.y * 0.14, 0), Vector3(flag.x * 0.36, flag.y * 0.42, 0.18), BANNER_GOLD)
	else:  # A red thorn slashed across.
		kit.box(Vector3(flag.x * 0.5, fy, 0), Vector3(flag.x * 0.86, flag.y * 0.24, 0.16), BANNER_RED)
		for k in 3:
			kit.box(Vector3(flag.x * (0.25 + k * 0.25), fy + flag.y * 0.18, 0), Vector3(flag.x * 0.09, flag.y * 0.36, 0.17), BANNER_RED)
	kit.xf = old


## A noble house's banner: `field` with one of four simple charges on both faces (0 a stripe down,
## 1 a stripe across, 2 a cross, 3 a square).
static func house_banner(kit: MeshKit, at: Vector3, pole: float, flag: Vector2, field: Color, charge: Color, emblem: int, yaw: float) -> void:
	var old := kit.xf
	kit.xf = old * Transform3D(Basis(Vector3.UP, yaw), at)
	var thick := 0.22 * (1.0 + pole / 30.0)
	kit.box(Vector3(0, pole * 0.5, 0), Vector3(thick, pole, thick), Color(0.30, 0.22, 0.15))
	kit.box(Vector3(0, pole + 0.2, 0), Vector3(0.4, 0.4, 0.4), charge)
	var c := Vector3(flag.x * 0.5, pole - flag.y * 0.5 - 0.3, 0)
	kit.box(c, Vector3(flag.x, flag.y, 0.12), field, true, true)
	if emblem == 0 or emblem == 2:
		kit.box(c, Vector3(flag.x * 0.18, flag.y * 0.98, 0.16), charge)
	if emblem == 1 or emblem == 2:
		kit.box(c, Vector3(flag.x * 0.98, flag.y * 0.24, 0.17), charge)
	if emblem == 3:
		kit.box(c, Vector3(flag.x * 0.36, flag.y * 0.55, 0.16), charge)
	kit.xf = old


## The archbishop's palace, the church's seat beside the cathedral: a long stone hall with a cross
## wing, a tower flying the church's purple and gold, a small chapel behind, and banners on the
## front (+z).
static func palace() -> ArrayMesh:
	var kit := _kit()
	var stone := Color(0.74, 0.70, 0.62)
	var dark := stone.darkened(0.2)
	var roof := SLATE
	# The hall range.
	kit.box(Vector3(0, 5.0, 0), Vector3(30.0, 10.0, 11.0), stone)
	kit.gable_roof(Vector3(0, 0, 0), Vector2(30.4, 11.8), 10.0, 5.5, roof, stone)
	for i in 7:
		var x := -12.0 + i * 4.0
		for y: float in [3.0, 7.2]:
			kit.box(Vector3(x, y, 5.54), Vector3(1.3, 2.2, 0.1), WINDOW)
	kit.box(Vector3(2.0, 1.8, 5.6), Vector3(2.2, 3.6, 0.2), VillageBuilder.DOOR)
	kit.box(Vector3(2.0, 3.9, 6.4), Vector3(4.0, 0.5, 1.8), dark)  # Porch hood.
	for x: float in [-6.0, 10.0]:  # Banners either side of the door.
		kit.box(Vector3(x, 6.0, 5.6), Vector3(1.6, 4.6, 0.12), CHURCH_PURPLE)
		kit.box(Vector3(x, 6.6, 5.68), Vector3(0.4, 3.0, 0.08), CHURCH_GOLD)
		kit.box(Vector3(x, 8.4, 5.7), Vector3(2.0, 0.2, 0.3), dark)
	# Cross wing at the west (-x) end, stepping forward toward the court.
	kit.box(Vector3(-19.0, 6.0, 2.5), Vector3(10.0, 12.0, 21.0), stone)
	kit.xf = Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-19.0, 0, 2.5))
	kit.gable_roof(Vector3.ZERO, Vector2(21.4, 10.8), 12.0, 5.0, roof, stone)
	kit.xf = Transform3D.IDENTITY
	for y: float in [3.0, 7.5]:
		kit.box(Vector3(-19.0, y, 13.04), Vector3(1.6, 2.4, 0.1), WINDOW)
	kit.cylinder(Vector3(-19.0, 10.5, 13.05), 1.4, 0.1, WINDOW, 10)
	# Tower at the east end, with a flag.
	var tc := Vector3(17.5, 0, 2.0)
	kit.box(tc + Vector3(0, 10.0, 0), Vector3(7.0, 20.0, 7.0), stone)
	kit.box(tc + Vector3(0, 20.3, 0), Vector3(7.6, 0.6, 7.6), dark)
	for k in 4:
		for j in 3:
			var off := -2.6 + j * 2.6
			var p: Vector3 = [Vector3(off, 0, 3.4), Vector3(off, 0, -3.4), Vector3(3.4, 0, off), Vector3(-3.4, 0, off)][k]
			kit.box(tc + p + Vector3(0, 21.1, 0), Vector3(1.0, 1.0, 1.0), dark)
	kit.pyramid(tc + Vector3(0, 0, 0), Vector2(5.6, 5.6), 20.6, 6.0, roof)
	for y: float in [8.0, 14.0]:
		kit.box(tc + Vector3(0, y, 3.54), Vector3(1.0, 1.8, 0.1), WINDOW)
	kit.box(tc + Vector3(0, 28.5, 0), Vector3(0.18, 5.0, 0.18), dark)  # Flagpole and flag.
	kit.box(tc + Vector3(1.6, 30.0, 0), Vector3(3.0, 1.8, 0.08), CHURCH_PURPLE)
	kit.box(tc + Vector3(1.6, 30.0, 0), Vector3(0.6, 1.8, 0.12), CHURCH_GOLD)
	# The private chapel behind the hall.
	kit.box(Vector3(6.0, 4.0, -9.0), Vector3(12.0, 8.0, 7.0), stone)
	kit.gable_roof(Vector3(6.0, 0, -9.0), Vector2(12.4, 7.6), 8.0, 4.5, roof, stone)
	kit.box(Vector3(0.6, 12.0, -9.0), Vector3(1.2, 3.0, 1.2), stone)  # Bell-cote on the west gable.
	kit.pyramid(Vector3(0.6, 0, -9.0), Vector2(1.6, 1.6), 13.5, 2.0, roof)
	for i in 3:
		kit.box(Vector3(2.5 + i * 3.5, 4.5, -12.54), Vector3(1.0, 3.2, 0.1), WINDOW)
	kit.box(Vector3(0, 0.25, 0), Vector3(31.0, 0.5, 12.0), dark)
	var mesh := kit.commit()
	mesh.set_meta("roof", roof)
	return mesh


## A patch of the close's burial ground, 12 by 20 m: rows of headstones, a few crosses and a yew.
static func graveyard(rng: RandomNumberGenerator) -> ArrayMesh:
	var kit := _kit()
	var stone := VillageBuilder.STONE
	for row in 6:
		for col in 5:
			if rng.randf() < 0.2:
				continue
			var p := Vector3(-4.8 + col * 2.4 + rng.randf_range(-0.3, 0.3), 0, -8.0 + row * 3.0 + rng.randf_range(-0.2, 0.2))
			var shade := stone.darkened(rng.randf_range(0.0, 0.25))
			if rng.randf() < 0.2:
				kit.box(p + Vector3(0, 0.7, 0), Vector3(0.2, 1.4, 0.2), shade)
				kit.box(p + Vector3(0, 1.05, 0), Vector3(0.8, 0.2, 0.2), shade)
			else:
				kit.box(p + Vector3(0, 0.4, 0), Vector3(0.7, 0.8 + rng.randf() * 0.3, 0.16), shade)
			kit.box(p + Vector3(0, 0.08, 0.9), Vector3(0.8, 0.16, 1.6), Color(0.33, 0.44, 0.24))  # The mound.
	var yew := Vector3(rng.randf_range(-4.0, 4.0), 0, 9.0)
	kit.cylinder(yew, 0.4, 1.8, Color(0.36, 0.25, 0.17), 6)
	kit.cylinder(yew + Vector3(0, 1.2, 0), 2.6, 7.0, Color(0.16, 0.30, 0.17), 8, 0.0)
	return kit.commit()


## One stretch of the low wall round the cathedral close, WALL_LENGTH long along x (stretched to
## fit). It reaches a meter below ground so it sits on slopes.
static func close_wall() -> ArrayMesh:
	var kit := _kit()
	var stone := Color(0.68, 0.64, 0.56)
	kit.box(Vector3(0, 1.0, 0), Vector3(WALL_LENGTH, 4.0, 0.8), stone)
	kit.box(Vector3(0, 3.1, 0), Vector3(WALL_LENGTH + 0.1, 0.25, 1.1), stone.darkened(0.2))
	for x: float in [-WALL_LENGTH * 0.5, WALL_LENGTH * 0.5]:
		kit.box(Vector3(x, 1.3, 0), Vector3(1.0, 4.6, 1.2), stone.darkened(0.1))
	return kit.commit()


## One section of town wall, WALL_LENGTH long along x (stretched to fit), with a wall walk and
## crenellations on the outer (-z) side. The town is on the +z side.
static func wall_section() -> ArrayMesh:
	var kit := _kit()
	var h := 7.5
	var t := 2.6
	kit.box(Vector3(0, h * 0.5, 0), Vector3(WALL_LENGTH, h, t), WALL_STONE)
	kit.box(Vector3(0, 0.5, -0.2), Vector3(WALL_LENGTH, 1.0, t + 0.5), WALL_DARK)  # Battered base.
	for j in 5:
		kit.box(Vector3(-WALL_LENGTH * 0.5 + 1.0 + j * 2.0, h + 0.45, -t * 0.5 + 0.3), Vector3(1.1, 0.9, 0.6), WALL_DARK)
	kit.box(Vector3(0, h + 0.3, t * 0.5 - 0.2), Vector3(WALL_LENGTH, 0.6, 0.4), WALL_STONE)  # Inner parapet.
	return kit.commit()


static func wall_tower() -> ArrayMesh:
	var kit := _kit()
	kit.cylinder(Vector3(0, 0, -1.0), 3.6, 10.5, WALL_STONE, 10)
	kit.cylinder(Vector3(0, 10.5, -1.0), 3.9, 0.7, WALL_DARK, 10)
	for k in 8:
		var a := TAU * k / 8.0
		kit.box(Vector3(cos(a) * 3.5, 11.6, -1.0 + sin(a) * 3.5), Vector3(1.0, 0.9, 1.0), WALL_DARK)
	kit.box(Vector3(0, 6.0, -4.55), Vector3(0.3, 1.0, 0.1), WINDOW)
	return kit.commit()


## A town gate: two round towers flanking a gate passage under a guard room. The road runs
## through along z; the wall runs along x.
static func gatehouse() -> ArrayMesh:
	var kit := _kit()
	for x: float in [-5.2, 5.2]:
		kit.cylinder(Vector3(x, 0, -1.0), 3.4, 12.5, WALL_STONE, 10)
		kit.cylinder(Vector3(x, 12.5, -1.0), 3.8, 3.8, SLATE, 10, 0.0)
	kit.box(Vector3(0, 9.0, -0.5), Vector3(7.2, 6.0, 7.0), WALL_STONE)
	kit.box(Vector3(0, 12.3, -0.5), Vector3(7.6, 0.6, 7.4), WALL_DARK)
	for j in 3:
		kit.box(Vector3(-2.4 + j * 2.4, 13.0, -4.0), Vector3(1.2, 0.9, 0.6), WALL_DARK)
	for x: float in [-2.6, 2.6]:  # The passage walls (the arch is open between them).
		kit.box(Vector3(x, 3.0, -0.5), Vector3(1.4, 6.0, 7.0), WALL_STONE)
	kit.box(Vector3(0, 3.2, -3.95), Vector3(3.8, 0.4, 0.15), VillageBuilder.DOOR)  # Raised portcullis.
	return kit.commit()
