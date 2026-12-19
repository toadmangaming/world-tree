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
var _bob := 0.0


func setup(v: Villager, rng: RandomNumberGenerator) -> void:
	villager = v
	var scale_f := 0.68 if v.job == Villager.Job.CHILD else 1.0
	add_child(_body)
	_body.scale = Vector3.ONE * scale_f

	var tunic := CapsuleMesh.new()
	tunic.radius = 0.2
	tunic.height = 1.15
	tunic.radial_segments = 8
	tunic.rings = 2
	tunic.material = VillageBuilder.material(JOB_COLORS[v.job].lerp(Color(rng.randf(), rng.randf(), rng.randf()), 0.12))
	var body := MeshInstance3D.new()
	body.mesh = tunic
	body.position.y = 0.6
	_body.add_child(body)

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.15
	head_mesh.height = 0.3
	head_mesh.radial_segments = 8
	head_mesh.rings = 5
	var skin := Color(0.93, 0.76, 0.62).lerp(Color(0.55, 0.38, 0.27), rng.randf() * 0.8)
	head_mesh.material = VillageBuilder.material(skin)
	var head := MeshInstance3D.new()
	head.mesh = head_mesh
	head.position.y = 1.32
	_body.add_child(head)

	var hair_mesh := SphereMesh.new()
	hair_mesh.radius = 0.16
	hair_mesh.height = 0.18
	hair_mesh.is_hemisphere = true
	var hair_color := Color(0.85, 0.85, 0.82) if v.job == Villager.Job.ELDER or v.job == Villager.Job.WANDERER \
		else Color(0.15, 0.10, 0.06).lerp(Color(0.75, 0.55, 0.25), rng.randf())
	hair_mesh.material = VillageBuilder.material(hair_color)
	var hair := MeshInstance3D.new()
	hair.mesh = hair_mesh
	hair.position.y = 1.36
	_body.add_child(hair)

	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.38
	ring_mesh.outer_radius = 0.46
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(1.0, 0.9, 0.4)
	ring_mesh.material = ring_mat
	_ring.mesh = ring_mesh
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
		_bob += delta * 10.0
	position = villager.pos
	_body.position.y = absf(sin(_bob)) * 0.06 if moving else 0.0
	if villager.activity == "chop":
		_body.rotation.x = sin(Time.get_ticks_msec() * 0.012) * 0.35
	else:
		_body.rotation.x = 0.0
	_ring.visible = selected
	_label.text = villager.bubble if villager.bubble_time > 0.0 else ""
