shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled;
// Lake surface; darkens like everything else where the tree can't perceive.
uniform sampler2D fog_map : filter_linear, repeat_disable;
uniform vec2 map_origin = vec2(-512.0);
uniform float map_size = 1024.0;

varying vec3 world_pos;

// The fog map is a window around the camera; outside it nothing is perceived.
float seen_at(vec2 xz) {
	vec2 uv = (xz - map_origin) / map_size;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	return texture(fog_map, uv).r * inside;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float seen = seen_at(world_pos.xz);
	vec3 water = vec3(0.16, 0.34, 0.42);
	ALBEDO = mix(water * 0.22, water, seen);
	ROUGHNESS = 0.08;
	SPECULAR = mix(0.1, 0.8, seen);
	ALPHA = 0.8;
}
