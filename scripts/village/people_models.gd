class_name PeopleModels
extends RefCounted
## The villagers' bodies, built in Blender (tools/blender/people.py) and coloured here per person.
## Each vertex says in its alpha which part it paints: 1 fixed, .75 skin, .5 hair, .25 cloth.
## Those parts are modelled in mid grey and take the person's own colour.

const DIR := "res://assets/models/people/"
const FIGURES := "res://assets/models/figures/"  ## tools/blender/figures.py: church, levies, raiders.
const FULL_DETAIL_RANGE := 40.0  ## Past this the light bodies are drawn.
const GREY := 0.6  ## Matches Tint.BASE in tools/blender/kit.py.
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
static func figure(name: String, material: Material) -> MeshInstance3D:
	var near := MeshInstance3D.new()
	var far := MeshInstance3D.new()
	for light: bool in [false, true]:
		var mi := far if light else near
		mi.mesh = figure_mesh(name, light)
		mi.material_override = material
		if light:
			mi.visibility_range_begin = FULL_DETAIL_RANGE
		else:
			mi.visibility_range_end = FULL_DETAIL_RANGE
	near.add_child(far)
	return near


static func figure_mesh(name: String, light: bool = false) -> ArrayMesh:
	var path := FIGURES + name + ("_lo" if light else "") + ".glb"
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
static func mesh(name: String, skin: Color, hair: Color, cloth: Color, light: bool = false) -> ArrayMesh:
	var arrays: Array = _load(DIR + name + ("_lo" if light else "") + ".glb").duplicate()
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
