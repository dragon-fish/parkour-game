shader_type spatial;
render_mode unshaded, cull_disabled;

// The menu's dots on a real plane, for a camera that tilts.

uniform vec3 sky : source_color = vec3(0.96, 0.96, 0.94);
uniform vec3 dots : source_color = vec3(0.75, 0.82, 0.92);
uniform vec3 shadow : source_color = vec3(0.8);
uniform float travelled = 0.0;
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 cell = vec2(world.x, world.z - travelled) * 2.2;
	vec2 own = floor(cell);
	float beat = fract(sin(dot(mod(own, 512.0), vec2(12.9898, 78.233))) * 43758.5453);
	float radius = 0.16 + 0.1 * sin(TIME * 1.6 + beat * 6.283);
	float away = length(fract(cell) - 0.5);
	float soft = fwidth(cell.x) + fwidth(cell.y);
	float dot_here = (1.0 - smoothstep(radius - soft, radius + soft, away)) * (1.0 - smoothstep(0.4, 1.0, soft));
	// Long lines along the run, which is what makes it fast.
	float lane = abs(fract(world.x / 3.0) - 0.5) * 3.0;
	float line = (1.0 - smoothstep(0.02, 0.02 + fwidth(world.x) * 1.5, lane)) * step(0.35, fract((world.z - travelled) / 9.0));
	vec3 colour = mix(sky, dots, max(dot_here, line));
	colour = mix(colour, shadow, 1.0 - smoothstep(0.12, 0.5, length(world.xz * vec2(1.3, 0.8))));
	ALBEDO = mix(colour, sky, smoothstep(10.0, 38.0, length(world - CAMERA_POSITION_WORLD)));
}
