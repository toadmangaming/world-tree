shader_type spatial;
render_mode unshaded;

// Root view: the ground seen as soil. Blue = water, gold = nutrients.
uniform sampler2D soil_map : filter_linear;
uniform float world_size = 200.0;

varying vec3 world_pos;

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
	col *= mix(1.0, 0.45, smoothstep(60.0, 100.0, d));
	ALBEDO = col;
}
