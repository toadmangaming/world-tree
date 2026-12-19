class_name TreeVisual
extends Node3D
## Shows the world tree. Rebuilds the mesh in steps and scales smoothly between them.

const TREE_SEED := 7

var _mesh_instance := MeshInstance3D.new()
var _built_height := -1.0
var _shown_height := 0.3
var _bloom := 0.0  ## Seconds of blossom left.
var _leaf_tint := Color.WHITE
const LOOKS := {
	"": [Color.WHITE, Color.WHITE, Color.BLACK],
	# Evolved trees drop the natural vertex colours for one strong colour each: [bark, leaves, glow].
	"evo_death": [Color(0.09, 0.08, 0.08), Color(0.30, 0.25, 0.29), Color(0.05, 0.0, 0.06)],  # Black bark, ashen leaves.
	"evo_storm": [Color(0.36, 0.38, 0.42), Color(0.34, 0.47, 0.6), Color(0.02, 0.06, 0.14)],
	"evo_sun": [Color(0.72, 0.6, 0.42), Color(0.95, 0.72, 0.18), Color(0.6, 0.38, 0.04)],  # Glowing gold.
	"evo_spore": [Color(0.82, 0.78, 0.74), Color(0.66, 0.45, 0.76), Color(0.1, 0.03, 0.14)],
}


func _ready() -> void:
	var bark := StandardMaterial3D.new()
	bark.vertex_color_use_as_albedo = true
	bark.roughness = 1.0
	var leaves := StandardMaterial3D.new()
	leaves.vertex_color_use_as_albedo = true
	leaves.roughness = 0.85
	leaves.backlight_enabled = true
	leaves.backlight = Color(0.25, 0.35, 0.1)
	_mesh_instance.set_meta("bark", bark)
	_mesh_instance.set_meta("leaves", leaves)
	add_child(_mesh_instance)


## Changes bark and leaf colours for an evolution ("" for the plain tree).
func set_look(evolution: String) -> void:
	var look: Array = LOOKS.get(evolution, LOOKS[""])
	var bark: StandardMaterial3D = _mesh_instance.get_meta("bark")
	var leaves: StandardMaterial3D = _mesh_instance.get_meta("leaves")
	bark.albedo_color = look[0]
	bark.vertex_color_use_as_albedo = evolution == ""
	leaves.vertex_color_use_as_albedo = evolution == ""
	_leaf_tint = look[1]
	leaves.albedo_color = _leaf_tint
	var glow: Color = look[2]
	leaves.emission_enabled = glow != Color.BLACK
	leaves.emission = glow


## Bursts into pink-white blossom for a while.
func bloom() -> void:
	_bloom = 25.0


func show_height(height: float, delta: float) -> void:
	_shown_height = lerpf(_shown_height, height, clampf(delta * 3.0, 0.0, 1.0))
	if _built_height < 0.0 or absf(_shown_height - _built_height) > maxf(0.06, _built_height * 0.08):
		_built_height = _shown_height
		var mesh := TreeMeshBuilder.build(_built_height, TREE_SEED)
		_mesh_instance.mesh = mesh
		_mesh_instance.set_surface_override_material(0, _mesh_instance.get_meta("bark"))
		if mesh.get_surface_count() > 1:
			_mesh_instance.set_surface_override_material(1, _mesh_instance.get_meta("leaves"))
	if _bloom > 0.0:
		_bloom = maxf(_bloom - delta, 0.0)
		var leaves: StandardMaterial3D = _mesh_instance.get_meta("leaves")
		leaves.albedo_color = _leaf_tint.lerp(Color(1.9, 1.35, 1.6), clampf(_bloom / 5.0, 0.0, 1.0))
	var s := _shown_height / _built_height
	_mesh_instance.scale = Vector3(s, s, s)
