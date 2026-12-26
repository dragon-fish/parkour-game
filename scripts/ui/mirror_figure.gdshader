shader_type spatial;
render_mode unshaded, cull_disabled;

// Two flat tones and nothing between them. One tone is a figure only in profile: from in
// front, above or close by it is a blot.

uniform vec3 lit : source_color = vec3(0.914, 0.004, 0.0);
uniform vec3 shaded : source_color = vec3(0.55, 0.0, 0.02);
varying vec3 facing;

void vertex() {
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(facing) * (FRONT_FACING ? 1.0 : -1.0);
	float light = dot(n, normalize(vec3(0.55, 0.75, -0.35)));
	ALBEDO = mix(shaded, lit, smoothstep(0.0, 0.03, light + 0.12));
}
