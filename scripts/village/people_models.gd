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
const STRIDE := 1.35  ## Meters a person covers in two steps.
const HIP := 0.82  ## Height the legs swing from.
const KNEE := 0.42
const TWO_MEN := ["farmer", "woodcutter", "merchant", "guard"]  ## Jobs with a second man's look.

const GAIT := """
shader_type spatial;
render_mode diffuse_burley;  // As StandardMaterial3D shades, or people come out darker than their things.
instance uniform vec4 gait = vec4(0.0, 0.0, 0.0, 1.0);  // Where in the stride (0 to 1), how much of one, how much a skirt sways (0: trousers), size.
const float HIP = %f;
const float KNEE = %f;

vec3 swing(vec3 v, float a) {
	return vec3(v.x, v.y * cos(a) - v.z * sin(a), v.y * sin(a) + v.z * cos(a));
}

void vertex() {
	if (!OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + 0.055) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
	vec3 at = VERTEX / gait.w;
	// Hands and what they hold hang outside the legs.
	if (gait.y > 0.0 && at.y < HIP && (abs(at.x) <= (gait.z > 0.0 ? 0.6 : 0.21) || (gait.w > 1.2 && at.y < 0.33))) {
		float a = 6.2831853 * gait.x + (at.x > 0.0 ? 0.0 : 3.1415927);
		// Less for the hem in the middle and just under the hip, so nothing tears.
		float give = smoothstep(0.0, 0.06, abs(at.x)) * smoothstep(0.0, 0.18, HIP - at.y) * gait.y;
		float bend = (1.0 - smoothstep(KNEE - 0.06, KNEE + 0.06, at.y)) * max(cos(a), 0.0) * 0.75 * give;
		float hip = -sin(a) * 0.42 * give;
		if (gait.z > 0.0) {  // A skirt sways as one piece, one side forward and then the other.
			bend = 0.0;
			hip = -sin(6.2831853 * gait.x) * 0.2 * gait.z * clamp(at.x / 0.2, -1.0, 1.0) * smoothstep(0.0, 0.5, HIP - at.y) * gait.y;
		}
		vec3 v = swing(at - vec3(0.0, KNEE, 0.0), bend) + vec3(0.0, KNEE - HIP, 0.0);
		VERTEX = (swing(v, hip) + vec3(0.0, HIP, 0.0)) * gait.w;
		NORMAL = swing(swing(NORMAL, bend), hip);
	}
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.9;
}
"""

const SKIRTS := {"zealot": 1.0, "witch_hunter": 1.0, "herbalist": 1.0, "elder": 0.4, "wanderer": 0.4}  ## How much robes sway; less beside a staff.
const SIZES := {"warden": 1.5}  ## Models bigger than people.

static var _gait: ShaderMaterial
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
	set_shape(near, name)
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


## A man-at-arms in his lord's or kingdom's colours: the guard's red tabard takes `field` and its
## gold trim `charge`. The second mesh is the light model.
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
		out.append(tinted)
	return out


## Puts person `body` (and its light model, if it has one as a child) at `meters` walked, legs swinging
## with the ground; `amount` 0 stands still, 1 is a full stride. Needs gait_material().
static func stride(body: GeometryInstance3D, meters: float, amount := 1.0) -> void:
	var shape: Vector2 = body.get_meta("gait_shape", Vector2(0, 1))
	var at := Vector4(fposmod(meters / STRIDE / shape.y, 1.0), amount, shape.x, shape.y)
	body.set_instance_shader_parameter("gait", at)
	for child in body.get_children():
		if child is GeometryInstance3D:
			child.set_instance_shader_parameter("gait", at)


## Tells stride() how the model `name` walks: in a skirt or robe, and how big it is.
static func set_shape(body: GeometryInstance3D, name: String) -> void:
	var sway: float = SKIRTS.get(name.left(-2) if name.right(2) in ["_m", "_f"] else name, 1.0 if name.ends_with("_f") else 0.0)
	body.set_meta("gait_shape", Vector2(sway, SIZES.get(name, 1.0)))


## The same for someone who is simply moved about: call it each frame with where they stand now
## (world). Works out how far they have walked. `size` is their scale. Returns how far the hips dip.
static func pace(body: GeometryInstance3D, at: Vector3, size := 1.0) -> float:
	var now := Time.get_ticks_msec()
	var last: Vector3 = body.get_meta("pace_at", at)
	var gone: float = body.get_meta("pace_gone", float(body.get_instance_id() % 97) * 0.13)  # Out of step with each other.
	var moved := Vector2(at.x - last.x, at.z - last.z).length()
	if moved > 0.0005:
		body.set_meta("pace_at", at)
		body.set_meta("pace_moved", now)
		if moved < 6.0:  # Farther is a jump, or another person using this body.
			gone += moved / size
			body.set_meta("pace_gone", gone)
	elif not body.has_meta("pace_at"):
		body.set_meta("pace_at", at)
	# Villagers think a few times a second, so a short pause isn't a stop.
	var goal := 1.0 if now - int(body.get_meta("pace_moved", -1000)) < 200 else 0.0
	var amount := move_toward(float(body.get_meta("pace_amount", 0.0)), goal, 0.12)
	body.set_meta("pace_amount", amount)
	stride(body, gone, amount)
	return bob(gone) * amount * size


## How far the hips dip at the widest point of a step, for `meters` walked.
static func bob(meters: float) -> float:
	return -0.035 * (1.0 - cos(TAU * 2.0 * meters / STRIDE)) * 0.5


## The people's material: vertex colours, and legs that swing as stride() says.
static func gait_material() -> ShaderMaterial:
	if _gait == null:
		var shader := Shader.new()
		shader.code = GAIT % [HIP, KNEE]
		_gait = ShaderMaterial.new()
		_gait.shader = shader
	return _gait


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
