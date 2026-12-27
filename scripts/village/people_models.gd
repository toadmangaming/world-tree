class_name PeopleModels
extends RefCounted
## The villagers' bodies, built in Blender (tools/blender/people.py) and coloured here per person.
## Also loads the story's figures, the animals and the buildings.
## Each vertex says in its alpha which part it paints: 1 fixed, .75 skin, .5 hair, .25 cloth.
## Those parts are modelled in mid grey and take the person's own colour.

const DIR := "res://assets/models/people/"
const FIGURES := "res://assets/models/figures/"  ## tools/blender/figures.py: church, levies, raiders.
const ANIMALS := "res://assets/models/animals/"  ## tools/blender/animals.py
const BUILDINGS := "res://assets/models/buildings/"  ## tools/blender/buildings.py
const NATURE := "res://assets/models/nature/"  ## tools/blender/nature.py
const WAGON := "res://assets/models/wagon/"  ## tools/blender/wagon.py
const FULL_DETAIL_RANGE := 40.0  ## Past this the light bodies are drawn.
const GREY := 0.6  ## Matches Tint.BASE in tools/blender/kit.py.
const STEPS := 16  ## Poses in one walking cycle (two steps).
const STRIDE := 1.35  ## Meters a person covers in one cycle.
const HIP := 0.82  ## Height the legs swing from.
const KNEE := 0.42
const TWO_MEN := ["farmer", "woodcutter", "merchant", "guard"]  ## Jobs with a second man's look.

static var _base := {}  ## Model file -> mesh arrays with sRGB colours, loaded once.
static var _figures := {}  ## Model file -> a figure's finished mesh, shared by all who wear it.


## The model for a job: "farmer_f", "guard_m2"... `second` picks a job's other man where it has one.
static func model_name(job: int, female: bool, second: bool = false) -> String:
	var job_name: String = Villager.JOB_NAMES[job]
	if female:
		return job_name + "_f"
	return job_name + ("_m2" if second and job_name in TWO_MEN else "_m")


## A figure of the story ("zealot", "warden", "gatherer"...) ready to place: the full model up
## close and, as its child, the light one farther off.
static func figure(name: String, material: Material, dir: String = FIGURES) -> MeshInstance3D:
	var near := MeshInstance3D.new()
	var far := MeshInstance3D.new()
	for light: bool in [false, true]:
		var mi := far if light else near
		mi.mesh = figure_mesh(name, light, dir)
		mi.material_override = material
		if light:
			mi.visibility_range_begin = FULL_DETAIL_RANGE
		else:
			mi.visibility_range_end = FULL_DETAIL_RANGE
	near.add_child(far)
	return near


## A deer, boar or wolf ready to place, like a figure.
static func animal(name: String, material: Material) -> MeshInstance3D:
	return figure(name, material, ANIMALS)


## An animal's mesh arrays moved by `xf`, its colours multiplied by `shade`, for building into a
## bigger mesh (a flock, the ox on its wagon).
static func placed(name: String, light: bool, xf: Transform3D, shade: Color = Color.WHITE) -> Array:
	var base: Array = _load(ANIMALS + name + ("_lo" if light else "") + ".glb")
	var verts: PackedVector3Array = xf * (base[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var normals: PackedVector3Array = base[Mesh.ARRAY_NORMAL].duplicate()
	for i in normals.size():
		normals[i] = xf.basis * normals[i]
	var colors: PackedColorArray = base[Mesh.ARRAY_COLOR].duplicate()
	for i in colors.size():
		colors[i] = Color(colors[i].r * shade.r, colors[i].g * shade.g, colors[i].b * shade.b, 1.0)
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_NORMAL] = normals
	out[Mesh.ARRAY_COLOR] = colors
	out[Mesh.ARRAY_INDEX] = base[Mesh.ARRAY_INDEX]
	return out


static func figure_mesh(name: String, light: bool = false, dir: String = FIGURES) -> ArrayMesh:
	var path := dir + name + ("_lo" if light else "") + ".glb"
	if not _figures.has(path):
		var arrays: Array = _load(path).duplicate()
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR].duplicate()
		for i in colors.size():
			colors[i].a = 1.0
		arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_figures[path] = mesh
	return _figures[path]


## A person in model `name` with their own colours. `light` is the low-detail version.
static func mesh(name: String, skin: Color, hair: Color, cloth: Color, light: bool = false,
		dir: String = DIR) -> ArrayMesh:
	var arrays: Array = _load(dir + name + ("_lo" if light else "") + ".glb").duplicate()
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR].duplicate()
	var tints := [Color.WHITE, skin, hair, cloth]
	for i in colors.size():
		var c := colors[i]
		var role := roundi((1.0 - c.a) * 4.0)
		if role > 0:
			var t: Color = tints[role]
			colors[i] = Color(c.r * t.r / GREY, c.g * t.g / GREY, c.b * t.b / GREY, 1.0)
		else:
			c.a = 1.0
			colors[i] = c
	arrays[Mesh.ARRAY_COLOR] = colors
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


## A man-at-arms in his lord's or kingdom's colours, walking (see walk()): the guard's red tabard
## takes `field` and its gold trim `charge`. The second set is the light model.
static func soldier(name: String, field: Color, charge: Color) -> Array:
	var out := []
	for light: bool in [false, true]:
		var base := mesh(name, Color(0.85, 0.66, 0.52), Color(0.28, 0.19, 0.12), Color(0.52, 0.50, 0.46), light)
		var arrays := base.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in colors.size():
			var c := colors[i]
			if c.r > 0.4 and c.g < c.r * 0.4 and c.b < c.r * 0.4:  # The red cloth...
				var k := c.r / 0.62
				colors[i] = Color(field.r * k, field.g * k, field.b * k)
			elif c.r > 0.6 and c.g > c.r * 0.55 and c.b < c.r * 0.5:  # ...and its gold.
				var k := c.r / 0.88
				colors[i] = Color(charge.r * k, charge.g * k, charge.b * k)
		arrays[Mesh.ARRAY_COLOR] = colors
		var tinted := ArrayMesh.new()
		tinted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.append(walk(tinted))
	return out


## `mesh` (a person facing +Z) in STEPS poses of walking, legs swinging and knees bending. Show
## number step(distance walked), and the feet keep pace with the ground at any speed.
static func walk(source: Mesh) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for k in STEPS:
		var arrays := source.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for i in verts.size():
			var v := verts[i]
			if v.y >= HIP or absf(v.x) > 0.21:  # Hands and what they hold hang outside the legs.
				continue
			var a := TAU * k / STEPS + (0.0 if v.x > 0.0 else PI)
			# Less for the hem in the middle and just under the hip, so nothing tears.
			var give := smoothstep(0.0, 0.06, absf(v.x)) * smoothstep(0.0, 0.18, HIP - v.y)
			var bend := smoothstep(KNEE + 0.06, KNEE - 0.06, v.y) * maxf(cos(a), 0.0) * 0.75 * give
			var knee := Basis(Vector3.RIGHT, bend)
			var hip := Basis(Vector3.RIGHT, -sin(a) * 0.42 * give)
			v = Vector3(0, KNEE, 0) + knee * (v - Vector3(0, KNEE, 0))
			verts[i] = Vector3(0, HIP, 0) + hip * (v - Vector3(0, HIP, 0))
			normals[i] = hip * (knee * normals[i])
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.append(mesh)
	return out


## Which pose of walk() goes with having walked `meters`; `offset` (0 to 1) sets people out of step.
static func step(meters: float, offset: float = 0.0) -> int:
	return int(fposmod(meters / STRIDE + offset, 1.0) * STEPS) % STEPS


## How far the hips dip at the widest point of a step, for `meters` walked.
static func bob(meters: float, offset: float = 0.0) -> float:
	return -0.035 * (1.0 - cos(TAU * 2.0 * (meters / STRIDE + offset))) * 0.5


static func _load(path: String) -> Array:
	if _base.has(path):
		return _base[path]
	var scene: Node = (load(path) as PackedScene).instantiate()
	var found := scene.find_children("*", "MeshInstance3D", true, false)
	var source: Mesh = (scene as MeshInstance3D).mesh if found.is_empty() else (found[0] as MeshInstance3D).mesh
	var arrays := source.surface_get_arrays(0)
	scene.free()
	# glTF keeps colours linear; the game's material expects sRGB.
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in colors.size():
		var c := colors[i].linear_to_srgb()
		c.a = colors[i].a
		colors[i] = c
	arrays[Mesh.ARRAY_COLOR] = colors
	_base[path] = arrays
	return arrays
