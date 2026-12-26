shader_type canvas_item;

// The pane BreakingGlass is cut from. UV is already where each piece looks, which is not
// where it is; COLOR.rgb is the light on an edge and COLOR.a how much of it.

uniform sampler2D picture : source_color, filter_linear, repeat_disable;
uniform vec2 pane = vec2(1920.0, 1080.0);
// 0 nothing of the pane, 1 all of it: a slanted edge that comes in from the right.
uniform float wipe = 1.0;
uniform vec4 wipe_colour : source_color = vec4(0.914, 0.004, 0.0, 1.0);
// Seconds since the pane gave way; under 0 it holds.
uniform float broken = -1.0;
uniform vec2 impact = vec2(0.5);

varying vec2 place;
varying float glint;

void vertex() {
	place = VERTEX / pane;
	glint = 0.0;
	// CUSTOM0: the piece's middle in pixels, when it goes, and a number of its own.
	float t = max(broken - CUSTOM0.z, 0.0);
	if (broken >= 0.0 && t > 0.0) {
		vec2 middle = CUSTOM0.xy;
		float own = CUSTOM0.w;
		vec2 out_from = (middle - impact * pane) / pane.y;
		vec3 axis = normalize(vec3(sin(own * 41.0), cos(own * 23.0), 0.5 * sin(own * 67.0)));
		float angle = t * mix(2.5, 7.0, fract(own * 7.31));
		vec3 arm = vec3((VERTEX - middle) / pane.y, 0.0);
		arm = arm * cos(angle) + cross(axis, arm) * sin(angle) + axis * dot(axis, arm) * (1.0 - cos(angle));
		vec3 at = vec3(out_from, 0.0) + arm;
		// Outwards, at the eye, and down.
		at.xy += normalize(out_from + vec2(0.001)) * t * mix(0.35, 1.0, fract(own * 3.7));
		at.y += 1.3 * t * t;
		at.z += t * mix(0.3, 1.3, fract(own * 11.9));
		VERTEX = impact * pane + at.xy / max(1.0 - at.z, 0.12) * pane.y;
		glint = pow(abs(sin(angle + own * 6.0)), 12.0) * 0.7;
	}
}

void fragment() {
	vec3 seen = texture(picture, UV).rgb;
	seen = mix(seen, COLOR.rgb, COLOR.a);
	seen = mix(seen, vec3(1.0), glint);
	float edge = (1.0 - wipe) * 1.7 - 0.35;
	float across = place.x - edge + (place.y - 0.5) * 0.3;
	COLOR = vec4(mix(wipe_colour.rgb, seen, step(0.13, across)), step(0.0, across));
}
