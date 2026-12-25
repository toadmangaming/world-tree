shader_type spatial;
render_mode unshaded, cull_disabled;

// Roots in the root view: rounded bark that pales toward the growing tips, ridged along its
// length, with slow pulses of sap drawn back toward the trunk.
// COLOR: r = how mature (thick) the root is, g = root hair, b = growing tip, a = random per piece.
// UV: x = once round the root, y = meters of root back to the trunk.

uniform vec3 young : source_color = vec3(0.97, 0.89, 0.70);
uniform vec3 old_bark : source_color = vec3(0.54, 0.34, 0.20);
uniform vec3 ridge : source_color = vec3(0.84, 0.64, 0.40);
uniform vec3 sap : source_color = vec3(0.55, 1.0, 0.55);

varying vec3 world_normal;

void vertex() {
	world_normal = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// Pull the roots toward the eye: they stay at the same spot on screen but land in front of the
	// ground, while still hiding behind each other properly.
	POSITION = PROJECTION_MATRIX * vec4(view.xyz * 0.6, 1.0);
}

void fragment() {
	float age = COLOR.r;
	vec3 n = normalize(world_normal);
	float sun = dot(n, normalize(vec3(-0.45, 0.75, -0.5)));
	float around = UV.x * 6.28318;
	float wave = sin(UV.y * 1.7) * 1.3 + sin(UV.y * 4.3 + around * 2.0) * 0.5;
	// Fine bark: narrow dark furrows and the odd pale ridge.
	float furrow = smoothstep(0.55, 1.0, sin(around * 9.0 + wave));
	float crest = smoothstep(0.7, 1.0, sin(around * 4.0 - wave * 1.4 + 2.0));
	float bark = smoothstep(0.08, 0.5, age);
	vec3 col = mix(young, old_bark, smoothstep(0.05, 0.55, age));
	col = mix(col, old_bark * 0.55, furrow * bark * 0.7);
	col = mix(col, ridge, crest * bark * 0.45);
	col *= 0.92 + 0.16 * sin(UV.y * 1.3) * sin(around * 2.0 + UV.y * 3.7);
	col *= 0.5 + 0.62 * smoothstep(-0.5, 1.0, sun);
	// A dark edge lifts the roots off pale soil.
	float facing = abs(dot(normalize(NORMAL), VIEW));
	col *= mix(0.42, 1.0, smoothstep(0.05, 0.6, facing));
	col += vec3(0.16, 0.13, 0.08) * pow(max(sun, 0.0), 8.0);
	float pulse = pow(max(0.0, sin(UV.y * 0.45 + TIME * 2.0)), 90.0);
	col = mix(col, sap, pulse * 0.3 * (1.0 - COLOR.g));
	col = mix(col, young * 0.7, COLOR.g);
	col = mix(col, mix(young, sap, 0.35) * 1.15, COLOR.b);
	ALBEDO = col;
}
