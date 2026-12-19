class_name FogShading
extends RefCounted
## Builds materials that darken outside what the tree perceives. Set `fog_texture` once at startup.

const SHADER := preload("res://scripts/fogged.gdshader")

static var fog_texture: Texture2D
static var rot_texture: Texture2D  ## Where the Death Tree has rotted the land, or fungus has spread.
static var _made: Array[ShaderMaterial] = []
static var world_size := 400.0


static func make(tint: Color = Color.WHITE, roughness: float = 0.95) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("fog_map", fog_texture)
	if rot_texture != null:
		m.set_shader_parameter("rot_map", rot_texture)
	m.set_shader_parameter("world_size", world_size)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("roughness_value", roughness)
	_made.append(m)
	return m


## Colours the blight on every fogged material.
static func set_blight_color(color: Color) -> void:
	for m in _made:
		m.set_shader_parameter("blight_color", Vector3(color.r, color.g, color.b))
