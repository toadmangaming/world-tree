shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;
// Lake surface; darkens like everything else where the tree can't perceive.
uniform sampler2D fog_map : filter_linear, repeat_disable;
uniform float world_size = 400.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = (world_pos.xz + world_size * 0.5) / world_size;
	float seen = texture(fog_map, uv).r;
	vec3 water = vec3(0.16, 0.34, 0.42);
	ALBEDO = mix(water * 0.22, water, seen);
	ROUGHNESS = 0.08;
	SPECULAR = mix(0.1, 0.8, seen);
	ALPHA = 0.8;
}
