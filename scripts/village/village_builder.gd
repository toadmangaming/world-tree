class_name VillageBuilder
extends RefCounted
## Meshes for houses, the well, fields and paths. Simple shapes with a warm, hand-made palette.

static func material(color: Color, roughness: float = 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	return m


static func house(rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	var w := rng.randf_range(3.6, 5.2)
	var d := rng.randf_range(3.0, 4.0)
	var h := rng.randf_range(2.0, 2.6)
	var plaster := Color(0.86, 0.80, 0.66).lerp(Color(0.75, 0.66, 0.52), rng.randf())
	var walls := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(w, h, d)
	box.material = material(plaster)
	walls.mesh = box
	walls.position.y = h * 0.5
	root.add_child(walls)

	var beams := material(Color(0.30, 0.21, 0.14))
	for x in [-w * 0.5, w * 0.5]:
		for z in [-d * 0.5, d * 0.5]:
			var post := MeshInstance3D.new()
			var pm := BoxMesh.new()
			pm.size = Vector3(0.16, h, 0.16)
			pm.material = beams
			post.mesh = pm
			post.position = Vector3(x, h * 0.5, z)
			root.add_child(post)

	var roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	var roof_h := rng.randf_range(1.4, 2.0)
	prism.size = Vector3(d + 0.9, roof_h, w + 0.7)
	prism.material = material(Color(0.62, 0.50, 0.28).lerp(Color(0.48, 0.38, 0.22), rng.randf()), 1.0)
	roof.mesh = prism
	roof.rotation.y = PI * 0.5
	roof.position.y = h + roof_h * 0.5
	root.add_child(roof)

	var door := MeshInstance3D.new()
	var dm := BoxMesh.new()
	dm.size = Vector3(0.9, 1.6, 0.08)
	dm.material = beams
	door.mesh = dm
	door.position = Vector3(0, 0.8, d * 0.5 + 0.02)
	root.add_child(door)

	if rng.randf() < 0.6:
		var chimney := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(0.5, 1.4, 0.5)
		cm.material = material(Color(0.45, 0.43, 0.40))
		chimney.mesh = cm
		chimney.position = Vector3(w * 0.25, h + roof_h * 0.6, 0)
		root.add_child(chimney)
	root.set_meta("door_offset", d * 0.5 + 0.9)
	return root


static func well() -> Node3D:
	var root := Node3D.new()
	var ring := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.9
	cyl.bottom_radius = 0.95
	cyl.height = 0.8
	cyl.radial_segments = 12
	cyl.material = material(Color(0.52, 0.50, 0.47))
	ring.mesh = cyl
	ring.position.y = 0.4
	root.add_child(ring)
	var wood := material(Color(0.33, 0.23, 0.15))
	for x in [-0.8, 0.8]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.12, 2.0, 0.12)
		pm.material = wood
		post.mesh = pm
		post.position = Vector3(x, 1.0, 0)
		root.add_child(post)
	var cap := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(2.0, 0.6, 1.4)
	prism.material = material(Color(0.55, 0.42, 0.25), 1.0)
	cap.mesh = prism
	cap.position.y = 2.25
	root.add_child(cap)
	return root


static func forge() -> Node3D:
	var root := Node3D.new()
	var base := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.4, 1.0, 1.6)
	bm.material = material(Color(0.40, 0.38, 0.36))
	base.mesh = bm
	base.position.y = 0.5
	root.add_child(base)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.light_energy = 1.5
	glow.omni_range = 4.0
	glow.position = Vector3(0, 1.3, 0)
	root.add_child(glow)
	var roof := MeshInstance3D.new()
	var rm := BoxMesh.new()
	rm.size = Vector3(3.2, 0.15, 2.6)
	rm.material = material(Color(0.36, 0.26, 0.17))
	roof.mesh = rm
	roof.position.y = 2.4
	root.add_child(roof)
	return root


## A field patch with rows of crops. Returns the node; its "crops" child is recoloured by health.
static func field(size: Vector2, rng: RandomNumberGenerator) -> Node3D:
	var root := Node3D.new()
	var soil := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(size.x, 0.1, size.y)
	sm.material = material(Color(0.36, 0.27, 0.18), 1.0)
	soil.mesh = sm
	soil.position.y = 0.02
	root.add_child(soil)

	var sprout := CylinderMesh.new()
	sprout.top_radius = 0.0
	sprout.bottom_radius = 0.12
	sprout.height = 0.5
	sprout.radial_segments = 4
	var crop_mat := material(Color(0.55, 0.62, 0.25))
	sprout.material = crop_mat
	var rows := int(size.y / 0.7)
	var per_row := int(size.x / 0.5)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sprout
	mm.instance_count = rows * per_row
	var k := 0
	for r in rows:
		for c in per_row:
			var p := Vector3(-size.x * 0.5 + 0.25 + c * 0.5, 0.3, -size.y * 0.5 + 0.35 + r * 0.7)
			var s := rng.randf_range(0.7, 1.2)
			mm.set_instance_transform(k, Transform3D(Basis().scaled(Vector3(s, s, s)), p))
			k += 1
	var crops := MultiMeshInstance3D.new()
	crops.name = "crops"
	crops.multimesh = mm
	crops.set_meta("material", crop_mat)
	root.add_child(crops)
	return root


static func path(a: Vector3, b: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	bm.size = Vector3(1.1, 0.04, length)
	bm.material = material(Color(0.50, 0.42, 0.30), 1.0)
	mi.mesh = bm
	mi.position = (a + b) * 0.5 + Vector3(0, 0.03, 0)
	mi.rotation.y = atan2(b.x - a.x, b.z - a.z)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A covered merchant wagon pulled by an ox. Faces +Z.
static func wagon() -> Node3D:
	var root := Node3D.new()
	var wood := material(Color(0.40, 0.28, 0.17))
	var bed := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.5, 0.5, 2.8)
	bm.material = wood
	bed.mesh = bm
	bed.position.y = 0.85
	root.add_child(bed)

	var cover := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.8
	cm.bottom_radius = 0.8
	cm.height = 2.6
	cm.radial_segments = 12
	cm.material = material(Color(0.88, 0.84, 0.72))
	cover.mesh = cm
	cover.rotation.x = PI * 0.5
	cover.position.y = 1.15
	cover.scale = Vector3(1.0, 1.0, 0.9)
	root.add_child(cover)

	var wheel_mesh := CylinderMesh.new()
	wheel_mesh.top_radius = 0.45
	wheel_mesh.bottom_radius = 0.45
	wheel_mesh.height = 0.12
	wheel_mesh.radial_segments = 12
	wheel_mesh.material = material(Color(0.30, 0.21, 0.13))
	for x in [-0.82, 0.82]:
		for z in [-0.9, 0.9]:
			var wheel := MeshInstance3D.new()
			wheel.mesh = wheel_mesh
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(x, 0.45, z)
			root.add_child(wheel)

	var pole := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.1, 0.1, 1.6)
	pm.material = wood
	pole.mesh = pm
	pole.position = Vector3(0, 0.7, 2.1)
	root.add_child(pole)

	var hide := material(Color(0.45, 0.33, 0.22))
	var ox := MeshInstance3D.new()
	var om := CapsuleMesh.new()
	om.radius = 0.42
	om.height = 1.9
	om.material = hide
	ox.mesh = om
	ox.rotation.x = PI * 0.5
	ox.position = Vector3(0, 0.95, 3.4)
	root.add_child(ox)
	var head := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.4, 0.42, 0.55)
	hm.material = hide
	head.mesh = hm
	head.position = Vector3(0, 1.15, 4.45)
	root.add_child(head)
	for x in [-0.25, 0.25]:
		for z in [2.9, 3.9]:
			var leg := MeshInstance3D.new()
			var lm := BoxMesh.new()
			lm.size = Vector3(0.14, 0.7, 0.14)
			lm.material = hide
			leg.mesh = lm
			leg.position = Vector3(x, 0.35, z)
			root.add_child(leg)
	return root
