shader_type spatial;
render_mode unshaded;

// Root view: the ground seen as soil. Blue = water, gold = nutrients.
uniform sampler2D soil_map : filter_linear, repeat_disable;
uniform float world_size = 400.0;  // The soil map covers the valley, centred on the tree.
uniform vec2 map_origin = vec2(-512.0);
uniform float map_size = 1024.0;
uniform sampler2D fog_map : filter_linear, repeat_disable;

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
	vec2 uv = (world_pos.xz + world_size * 0.5) / world_size;
	vec3 s = texture(soil_map, uv).rgb;
	vec3 col = vec3(0.13, 0.09, 0.07);
	col = mix(col, vec3(0.10, 0.36, 0.78), s.r * 0.9);
	col = mix(col, vec3(0.98, 0.76, 0.22), smoothstep(0.08, 0.6, s.g) * 0.85);
	// Faint 2 m grid so distances are readable.
	vec2 g = abs(fract(world_pos.xz / 2.0) - 0.5);
	float line = 1.0 - smoothstep(0.47, 0.5, max(g.x, g.y));
	col *= mix(0.82, 1.0, line);
	// Fade toward the valley rim.
	float d = length(world_pos.xz);
	// Soil the roots can't sense stays dark: you have to explore to know what's there.
	float seen = seen_at(world_pos.xz);
	ALBEDO = mix(vec3(0.05, 0.045, 0.05) + col * 0.12, col, seen);
}
