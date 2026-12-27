class_name FogShading
extends RefCounted
## Builds materials that darken outside what the tree perceives. Set `fog_texture` once at startup.
## The fog and rot maps are windows that follow the camera; set_window() moves them on every material.

const SHADER := preload("res://scripts/fogged.gdshader")
const OVERLAY_SHADER := preload("res://scripts/fogged_overlay.gdshader")
const GROUND_SHADER := preload("res://scripts/fogged_ground.gdshader")

static var fog_texture: Texture2D
static var rot_texture: Texture2D  ## Where the Death Tree has rotted the land, or fungus has spread.
static var _made: Array[ShaderMaterial] = []
static var map_origin := Vector2(-512.0, -512.0)
static var map_size := 1024.0
static var autumn := 0.0  ## How far the leaves have turned, 0..1 (Seasons).
static var snow := 0.0


## Points every material at a new world's maps. Shared materials outlive the scene they were made in.
static func use_maps(fog: Texture2D, rot: Texture2D) -> void:
	fog_texture = fog
	rot_texture = rot
	_made = _made.filter(func(m: ShaderMaterial) -> bool: return m.get_reference_count() > 2)
	for m in _made:
		m.set_shader_parameter("fog_map", fog)
		m.set_shader_parameter("rot_map", rot)
	set_season(0.0, 0.0)


static func make(tint: Color = Color.WHITE, roughness: float = 0.95, overlay := false, shader: Shader = null) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader if shader != null else (OVERLAY_SHADER if overlay else SHADER)
	m.set_shader_parameter("fog_map", fog_texture)
	if rot_texture != null:
		m.set_shader_parameter("rot_map", rot_texture)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("roughness_value", roughness)
	m.set_shader_parameter("season_autumn", autumn)
	m.set_shader_parameter("season_snow", snow)
	register(m)
	return m


## Keeps a material that reads the fog window (water, root view) in step with it.
static func register(m: ShaderMaterial) -> void:
	m.set_shader_parameter("map_origin", FloatingOrigin.to_render_2d(map_origin))
	m.set_shader_parameter("map_size", map_size)
	_made.append(m)


## Re-sends the window after the floating origin moved.
static func origin_moved() -> void:
	set_window(map_origin, map_size)


static func set_window(origin: Vector2, size: float) -> void:
	map_origin = origin
	map_size = size
	var drawn := FloatingOrigin.to_render_2d(origin)  # Shaders see drawn positions, not world ones.
	for m in _made:
		m.set_shader_parameter("map_origin", drawn)
		m.set_shader_parameter("map_size", size)


## Turns greens to autumn colours and lays snow on everything that faces up.
static func set_season(autumn_now: float, snow_now: float) -> void:
	autumn = autumn_now
	snow = snow_now
	for m in _made:
		m.set_shader_parameter("season_autumn", autumn)
		m.set_shader_parameter("season_snow", snow)


## Colours the blight on every fogged material.
static func set_blight_color(color: Color) -> void:
	for m in _made:
		m.set_shader_parameter("blight_color", Vector3(color.r, color.g, color.b))
