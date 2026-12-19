shader_type canvas_item;
// Fog of war over the skill map. Clear holes sit around every revealed skill; everything else drifts
// under slow, layered cloud. Positions arrive in the panel's own pixel space.

uniform vec2 rect_size = vec2(1600.0, 900.0);
uniform vec4 holes[64];  // x, y: centre in pixels; z: radius in pixels; w: how clear (0..1).
uniform int hole_count = 0;
uniform vec2 drift = vec2(0.0);  // The map's pan offset, so the clouds move with the map.
uniform float zoom = 1.0;
uniform vec3 fog_color : source_color = vec3(0.015, 0.025, 0.055);

// A sine-free hash: stays smooth on GPUs with low-precision sin, which showed as square steps.
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);  // Quintic: no creases at cell edges.
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 turn = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));  // Rotate each octave so no grid lines up.
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = turn * p + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 px = UV * rect_size;
	vec2 world = (px - drift) / (180.0 * zoom);
	float clouds = fbm(world + vec2(TIME * 0.035, TIME * 0.02));
	float wisps = fbm(world * 2.3 - vec2(TIME * 0.05, 0.0));

	// How clear this pixel is: the best of all the holes, with ragged, cloudy edges.
	float clear = 0.0;
	for (int i = 0; i < 64; i++) {
		if (i >= hole_count) {
			break;
		}
		vec4 h = holes[i];
		float d = length(px - h.xy) / h.z;
		d += (clouds - 0.5) * 0.6 * smoothstep(0.35, 1.0, d);  // Ragged edges, clear middles.
		clear = max(clear, (1.0 - smoothstep(0.6, 1.0, d)) * h.w);
	}
	float density = (1.0 - clear) * (0.78 + 0.22 * clouds);
	vec3 col = fog_color + vec3(0.05, 0.08, 0.14) * wisps * wisps * 1.6;
	COLOR = vec4(col, clamp(density, 0.0, 0.96));
}
