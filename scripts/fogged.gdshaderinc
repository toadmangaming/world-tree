// Lit material that fades to a dim, cold silhouette where the tree can't perceive.
// Uses vertex or MultiMesh instance colors times `tint`.
uniform sampler2D fog_map : filter_linear, repeat_disable;
uniform sampler2D rot_map : filter_linear, repeat_disable, hint_default_black;
uniform vec3 blight_color = vec3(0.52, 0.43, 0.43);  // Ash for the Death Tree, violet for the Spore Mother.
uniform vec2 map_origin = vec2(-512.0);  // Drawn x, z of the fog window's corner (world minus the floating origin).
uniform float map_size = 1024.0;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness_value = 0.95;
uniform float hidden_brightness = 0.2;
uniform float blight_strength = 0.85;  // 0 for things the blight grows, like the Spore Mother's mushrooms.
uniform float depth_pull = 0.0;  // Overlay variant only: share of the camera distance to pull toward the camera.
// Instances standing within hole.z of (hole.x, hole.y), drawn x and z, aren't drawn: NearDetail has them.
uniform vec3 hole = vec3(0.0);

uniform float season_autumn = 0.0;  // 0..1, greens turned to autumn colours.
uniform float season_snow = 0.0;  // 0..1, snow lying on whatever faces up.

varying vec3 world_pos;
varying float facing_up;

#ifdef RIVER_BANKS
// Colours are sRGB like vertex colours. UV.x: metres from the river's edge (negative in the water), UV.y: state (flowing, ice, dry bed).
// The distance blends smoothly between vertices, so the bank is a clean line, not a 2 m staircase.
uniform vec3 river_flow = vec3(0.17, 0.34, 0.47);
uniform vec3 river_ice = vec3(0.80, 0.87, 0.93);
uniform vec3 river_dry = vec3(0.52, 0.43, 0.31);
#endif

// The fog map is a window around the camera; outside it nothing is perceived.
float seen_at(vec2 xz) {
	vec2 uv = (xz - map_origin) / map_size;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	return texture(fog_map, uv).r * inside;
}

void vertex() {
	if (hole.z > 0.0 && distance(MODEL_MATRIX[3].xz, hole.xy) < hole.z) {
		VERTEX = vec3(0.0);  // Every corner in one spot: nothing is drawn.
	}
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	facing_up = normalize(mat3(MODEL_MATRIX) * NORMAL).y;
#ifdef DEPTH_PULL
	// Writing POSITION applies to every vertex, so only the overlay variant does it.
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view.xyz *= 1.0 - depth_pull;
	POSITION = PROJECTION_MATRIX * view;
#endif
}

void fragment() {
	vec2 uv = (world_pos.xz - map_origin) / map_size;
	float seen = seen_at(world_pos.xz);
	// Vertex and instance colours are authored in sRGB, like the standard material treats them.
	vec3 vc = COLOR.rgb;
#ifdef RIVER_BANKS
	float edge = UV.x;
	float aa = max(fwidth(edge), 0.04) * 0.75;
	float water = 1.0 - smoothstep(-aa, aa, edge);
	float state = UV.y;
	vec3 rc = state < 0.5 ? river_flow : (state < 1.5 ? river_ice : river_dry);
	// Damp, darker soil along a flowing river's edge.
	float damp = (1.0 - smoothstep(0.0, 1.8, edge)) * step(state, 0.5) * 0.22;
	vc = mix(vc * (1.0 - damp), rc, water);
#endif
	vc = mix(vc / 12.92, pow((vc + 0.055) / 1.055, vec3(2.4)), step(0.04045, vc));
	vec3 c = vc * tint.rgb;
	// Autumn: yellow-greens turn, in patches; the blue-green of pines barely does.
	float green = clamp((c.g - max(c.r, c.b)) / max(c.g, 0.001) * 3.0, 0.0, 1.0);
	float broadleaf = smoothstep(0.35, 0.7, (c.g - c.b) / max(c.g, 0.001));
	float patchy = 0.5 + 0.5 * sin(world_pos.x * 0.23 + sin(world_pos.z * 0.31) * 1.7);
	vec3 turned = c.g * mix(vec3(1.5, 0.72, 0.18), vec3(1.55, 1.0, 0.2), patchy);
	c = mix(c, turned, season_autumn * green * broadleaf * 0.75);
	float lying = season_snow * smoothstep(0.35, 0.8, facing_up) * 0.78;
#ifdef RIVER_BANKS
	lying *= 1.0 - water;
#endif
	lying = max(lying, season_snow * green * 0.55);  // Frost on grass blades and the sides of bushes.
	c = mix(c, vec3(0.78, 0.83, 0.9), lying);
	// Blight (Death Tree rot or Spore Mother fungus): life drains toward the blight colour.
	float rot = texture(rot_map, uv).r * step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	float lum = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(c, mix(vec3(lum), blight_color, 0.65) * 0.75, rot * blight_strength);
	float grey = dot(c, vec3(0.3, 0.59, 0.11));
	vec3 hidden = vec3(grey) * vec3(0.62, 0.68, 0.82) * hidden_brightness;
	ALBEDO = mix(hidden, c, seen);
	ROUGHNESS = roughness_value;
}
