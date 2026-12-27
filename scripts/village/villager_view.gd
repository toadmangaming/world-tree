class_name VillagerView
extends Node3D
## The visible body of a villager, plus a speech bubble and a selection ring.

const JOB_COLORS := [
	Color(0.72, 0.55, 0.20),  # farmer: ochre
	Color(0.20, 0.42, 0.20),  # woodcutter: forest green
	Color(0.45, 0.28, 0.55),  # herbalist: purple
	Color(0.22, 0.22, 0.25),  # smith: soot
	Color(0.50, 0.55, 0.65),  # elder: grey-blue
	Color(0.30, 0.50, 0.75),  # child: blue
	Color(0.40, 0.30, 0.20),  # wanderer: brown cloak
	Color(0.62, 0.18, 0.16),  # merchant: red
	Color(0.38, 0.40, 0.45),  # guard: steel
]

var villager: Villager
var _body := Node3D.new()
var _label := Label3D.new()
var _ring := MeshInstance3D.new()
var _prop := MeshInstance3D.new()
var _shown_prop := ""
var _phase := 0.0  ## Offsets work animations so neighbours don't swing in step.


static var _material: StandardMaterial3D
static var _ring_mesh: TorusMesh
static var _prop_meshes := {}


func setup(v: Villager, _rng: RandomNumberGenerator) -> void:
	villager = v
	var scale_f := 0.68 if v.job == Villager.Job.CHILD else 1.0
	add_child(_body)
	_body.scale = Vector3.ONE * scale_f
	# The whole person is one mesh with one shared material: one draw call each.
	# Looks come from the villager's own id, not the village's random stream, so changing how people
	# are drawn never changes what happens in the village.
	var look_rng := RandomNumberGenerator.new()
	look_rng.seed = v.id * 7919 + 13
	var look := look_of(v, look_rng)
	for light: bool in [false, true]:
		var mi := MeshInstance3D.new()
		mi.mesh = PeopleModels.mesh(look.model, look.skin, look.hair, look.cloth, light)
		mi.material_override = PeopleModels.gait_material()
		if light:
			mi.visibility_range_begin = PeopleModels.FULL_DETAIL_RANGE
		else:
			mi.visibility_range_end = PeopleModels.FULL_DETAIL_RANGE
		PeopleModels.set_shape(mi, look.model)
		_body.add_child(mi)
	_prop.material_override = shared_material()
	_prop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_prop.visible = false
	_body.add_child(_prop)
	_phase = look_rng.randf() * TAU

	if _ring_mesh == null:
		_ring_mesh = TorusMesh.new()
		_ring_mesh.inner_radius = 0.38
		_ring_mesh.outer_radius = 0.46
		_ring_mesh.rings = 24
		_ring_mesh.ring_segments = 4
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.albedo_color = Color(1.0, 0.9, 0.4)
		_ring_mesh.material = ring_mat
	_ring.mesh = _ring_mesh
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.05
	_ring.visible = false
	add_child(_ring)

	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.006
	_label.font_size = 32
	_label.outline_size = 10
	_label.modulate = Color(1, 1, 0.94)
	_label.outline_modulate = Color(0, 0, 0, 0.85)
	_label.width = 420.0
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.position.y = 2.0 * scale_f + 0.35
	_label.no_depth_test = true
	_label.fixed_size = false
	add_child(_label)


func refresh(delta: float, visible_to_player: bool, selected: bool) -> void:
	visible = visible_to_player and not villager.inside
	if not visible:
		return
	var moving := villager.pos.distance_to(position) > 0.001
	if moving:
		var dir := villager.pos - position
		if Vector2(dir.x, dir.z).length() > 0.0005:
			rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(delta * 8.0, 0.0, 1.0))
	position = villager.pos
	var bodies := _body.get_children()
	var dip := PeopleModels.pace(bodies[0], villager.pos, _body.scale.y)
	PeopleModels.pace(bodies[1], villager.pos, _body.scale.y)
	_body.position.y = dip if moving else 0.0
	_body.rotation = Vector3.ZERO
	var t := Time.get_ticks_msec() * 0.001 + _phase
	var pose := "chop" if villager.activity == "chop" else ("" if moving else villager.pose)
	match pose:
		"chop":
			_body.rotation.x = sin(t * 12.0) * 0.35
		"hoe":
			_body.rotation.x = 0.25 + sin(t * 5.0) * 0.25
		"hammer":
			_body.rotation.x = 0.12 + absf(sin(t * 9.0)) * 0.18
		"kneel":
			_body.position.y = -0.22
			_body.rotation.x = 0.45 + sin(t * 2.5) * 0.06
		"draw":
			_body.rotation.x = 0.15 + sin(t * 3.0) * 0.08
		"pour":
			_body.rotation.x = 0.35
		"pump":
			_body.position.y = absf(sin(t * 4.0)) * -0.08
			_body.rotation.x = 0.2
		"sit":
			_body.position.y = -0.32
		"pray":
			_body.position.y = -0.2
			_body.rotation.x = 0.18
		"sweep":
			_body.rotation.x = 0.2
			_body.rotation.y = sin(t * 4.0) * 0.4
		"wave":
			_body.rotation.z = sin(t * 7.0) * 0.18
		"play":
			_body.position.y = absf(sin(t * 8.0)) * 0.22
	var prop := villager.prop
	if prop == "" and villager.carrying != "":
		prop = "bucket" if villager.carrying == "water" else "sack"
	if prop != _shown_prop:
		_shown_prop = prop
		_prop.visible = prop != ""
		if prop != "":
			_prop.mesh = prop_mesh(prop)
	_ring.visible = selected
	_label.text = villager.bubble if villager.bubble_time > 0.0 else ""


## Things people carry, held in the right hand (logs and sheaves go on the shoulder).
static func prop_mesh(kind: String) -> ArrayMesh:
	if _prop_meshes.has(kind):
		return _prop_meshes[kind]
	var kit := MeshKit.new()
	var hand := Vector3(0.25, 0.71, 0.07)
	var wood := Color(0.5, 0.36, 0.2)
	match kind:
		"bucket":
			kit.cylinder(hand + Vector3(0.03, -0.33, 0.04), 0.1, 0.22, Color(0.45, 0.32, 0.18), 7, 0.12)
			kit.cylinder(hand + Vector3(0.03, -0.24, 0.04), 0.115, 0.025, Color(0.35, 0.35, 0.38), 7)
			kit.tube(hand + Vector3(0.03, -0.11, 0.04), hand + Vector3(0.03, -0.02, 0.04), 0.012, 0.012, Color(0.35, 0.35, 0.38), 4)
		"logs":
			for i in 3:
				var off := Vector3(0.0, i * 0.07, i * 0.02 - 0.02)
				kit.tube(Vector3(0.12, 1.12, -0.45) + off, Vector3(0.12, 1.12, 0.45) + off, 0.06, 0.055, Color(0.42, 0.3, 0.18), 6)
		"sheaf":
			kit.cylinder(Vector3(0.14, 1.0, -0.05), 0.12, 0.65, Color(0.86, 0.74, 0.4), 6, 0.2)
			kit.cylinder(Vector3(0.14, 1.25, -0.05), 0.13, 0.05, Color(0.62, 0.5, 0.25), 6)
		"basket":
			kit.cylinder(hand + Vector3(0.02, -0.26, 0.05), 0.12, 0.13, Color(0.66, 0.52, 0.3), 8, 0.15)
			kit.cylinder(hand + Vector3(0.02, -0.12, 0.05), 0.11, 0.03, Color(0.35, 0.55, 0.25), 8)  # Herbs.
		"sack":
			kit.ico(hand + Vector3(0.04, -0.2, 0.06), Vector3(0.13, 0.16, 0.12), Color(0.72, 0.62, 0.45), RandomNumberGenerator.new(), 0.1)
		"hoe", "broom", "sickle":
			kit.tube(hand + Vector3(0, -0.6, 0.12), hand + Vector3(0, 0.55, -0.05), 0.02, 0.02, wood, 5)
			match kind:
				"hoe":
					kit.box(hand + Vector3(0, -0.62, 0.2), Vector3(0.14, 0.04, 0.16), Color(0.5, 0.5, 0.54))
				"broom":
					kit.cylinder(hand + Vector3(0, -0.72, 0.13), 0.1, 0.18, Color(0.7, 0.6, 0.35), 6, 0.03)
				"sickle":
					kit.box(hand + Vector3(0, -0.62, 0.22), Vector3(0.03, 0.04, 0.22), Color(0.6, 0.6, 0.64))
	_prop_meshes[kind] = kit.commit()
	return _prop_meshes[kind]


static func shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 0.9
	return _material


## Which model a villager wears and in what colours.
static func look_of(v: Villager, rng: RandomNumberGenerator) -> Dictionary:
	var job := v.job
	var female := v.first_name in Names.FEMALE
	var base: Color = JOB_COLORS[job]
	if job == Villager.Job.FARMER and female:
		base = Color(0.55, 0.33, 0.2)  # Farmers' wives wear rust.
	var cloth := base.lerp(Color(rng.randf(), rng.randf(), rng.randf()), 0.12)
	var skin := Color(0.93, 0.76, 0.62).lerp(Color(0.55, 0.38, 0.27), rng.randf() * 0.8)
	var grey := job == Villager.Job.ELDER or job == Villager.Job.WANDERER
	var hair := Color(0.85, 0.85, 0.82) if grey else Color(0.15, 0.10, 0.06).lerp(Color(0.75, 0.55, 0.25), rng.randf())
	return {"model": PeopleModels.model_name(job, female, rng.randf() < 0.4), "skin": skin, "hair": hair, "cloth": cloth}


## A whole person as one mesh facing +Z, for drawing in numbers (the light model by default).
static func build_body(v: Villager, rng: RandomNumberGenerator, light: bool = true) -> ArrayMesh:
	var look := look_of(v, rng)
	return PeopleModels.mesh(look.model, look.skin, look.hair, look.cloth, light)
