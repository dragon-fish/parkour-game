shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// A jagged arc across a quad, drawn for a volume that shocks where the original
// shows nothing (me_particles.gd, mark_dangers). Made here, from no asset.
// INSTANCE_CUSTOM.y is the particle's age, COLOR.a its fade, and COLOR.r a
// number of its own, so no two arcs are the same line.

uniform vec3 colour : source_color = vec3(0.45, 0.65, 1.0);
// Undoes the level's exposure, as the original's sprites do.
uniform float strength = 1.0;

varying float pick;

void vertex() {
	pick = COLOR.r;
	mat4 facing = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float turn = pick * TAU;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	VERTEX.xy = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * VERTEX.xy * size;
	MODELVIEW_MATRIX = VIEW_MATRIX * facing;
}

float hash(float n) {
	return fract(sin(n) * 43758.5453);
}

float jag(float x, float seed) {
	float i = floor(x);
	return mix(hash(i + seed), hash(i + 1.0 + seed), fract(x)) - 0.5;
}

void fragment() {
	// A new line many times a second: an arc jumps, it does not travel.
	float seed = floor(TIME * 24.0) * 7.0 + pick * 911.0;
	float ends = 1.0 - pow(abs(UV.x * 2.0 - 1.0), 3.0);
	float line = 0.5 + ends * (jag(UV.x * 5.0, seed) * 0.5 + jag(UV.x * 14.0, seed + 31.0) * 0.2);
	float off = abs(UV.y - line);
	float glow = (0.006 / (off + 0.006) + 0.12 * exp(-off * 14.0)) * ends * smoothstep(0.5, 0.3, abs(UV.y - 0.5));
	ALBEDO = mix(colour, vec3(1.0), smoothstep(0.03, 0.0, off)) * strength;
	ALPHA = clamp(glow, 0.0, 1.0) * COLOR.a;
}
