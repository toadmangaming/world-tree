class_name TreeVisual
extends Node3D
## Shows the world tree. Rebuilds the mesh in steps and scales smoothly between them. A big tree
## takes over 15 ms to build, so rebuilds run on a worker thread and the old mesh stays until then.

const TREE_SEED := 7

var _mesh_instance := MeshInstance3D.new()
var _built_height := -1.0
var _shown_height := 0.3
var _bloom := 0.0  ## Seconds of blossom left.
var _leaf_tint := Color.WHITE
var _job := -1  ## Worker task building the next mesh, or -1.
var _job_height := 0.0
var _job_arrays: Array = []  ## Written by the worker; read only once its task is complete.
const LOOKS := {
	# [bark, leaves, glow]. The mesh's vertex colours carry only shading, so these give the hues.
	"": [Color(0.52, 0.39, 0.27), Color(0.33, 0.52, 0.19), Color.BLACK],
	"evo_death": [Color(0.09, 0.08, 0.08), Color(0.30, 0.25, 0.29), Color(0.05, 0.0, 0.06)],  # Black bark, ashen leaves.
	"evo_storm": [Color(0.36, 0.38, 0.42), Color(0.34, 0.47, 0.6), Color(0.02, 0.06, 0.14)],
	"evo_sun": [Color(0.72, 0.6, 0.42), Color(0.95, 0.72, 0.18), Color(0.6, 0.38, 0.04)],  # Glowing gold.
	"evo_spore": [Color(0.82, 0.78, 0.74), Color(0.66, 0.45, 0.76), Color(0.1, 0.03, 0.14)],
}


func _ready() -> void:
	var bark := StandardMaterial3D.new()
	bark.vertex_color_use_as_albedo = true
	bark.vertex_color_is_srgb = true
	bark.roughness = 1.0
	var leaves := StandardMaterial3D.new()
	leaves.vertex_color_use_as_albedo = true
	leaves.vertex_color_is_srgb = true
	leaves.roughness = 0.85
	leaves.backlight_enabled = true
	leaves.backlight = Color(0.25, 0.35, 0.1)
	_mesh_instance.set_meta("bark", bark)
	_mesh_instance.set_meta("leaves", leaves)
	add_child(_mesh_instance)
	set_look("")


## Changes bark and leaf colours for an evolution ("" for the plain tree).
func set_look(evolution: String) -> void:
	var look: Array = LOOKS.get(evolution, LOOKS[""])
	var bark: StandardMaterial3D = _mesh_instance.get_meta("bark")
	var leaves: StandardMaterial3D = _mesh_instance.get_meta("leaves")
	bark.albedo_color = look[0]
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
	if _job >= 0 and WorkerThreadPool.is_task_completed(_job):
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		_apply(TreeMeshBuilder.mesh_from_arrays(_job_arrays), _job_height)
	var off := absf(_shown_height - _built_height) > maxf(0.06, _built_height * 0.08)
	if _built_height < 0.0 or (off and delta >= 1.0):
		# Nothing to show yet, or a jump (a test or a load): build right away.
		_finish_job()
		_apply(TreeMeshBuilder.build(_shown_height, TREE_SEED), _shown_height)
	elif off and _job < 0:
		_job_height = _shown_height
		_job = WorkerThreadPool.add_task(_build_job.bind(_job_height))
	if _bloom > 0.0:
		_bloom = maxf(_bloom - delta, 0.0)
		var leaves: StandardMaterial3D = _mesh_instance.get_meta("leaves")
		leaves.albedo_color = _leaf_tint.lerp(Color(1.9, 1.35, 1.6), clampf(_bloom / 5.0, 0.0, 1.0))
	var s := _shown_height / _built_height
	_mesh_instance.scale = Vector3(s, s, s)


func _build_job(h: float) -> void:
	_job_arrays = TreeMeshBuilder.build_arrays(h, TREE_SEED)


func _apply(mesh: ArrayMesh, built_height: float) -> void:
	_built_height = built_height
	_mesh_instance.mesh = mesh
	_mesh_instance.set_surface_override_material(0, _mesh_instance.get_meta("bark"))
	if mesh.get_surface_count() > 1:
		_mesh_instance.set_surface_override_material(1, _mesh_instance.get_meta("leaves"))


func _finish_job() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1


func _exit_tree() -> void:
	_finish_job()
