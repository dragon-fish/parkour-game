shader_type spatial;
render_mode unshaded;

// Flat-coloured blocks that go by and come round again. INSTANCE_CUSTOM.x picks the few
// in the accent colour.

uniform vec3 sky : source_color = vec3(0.96, 0.96, 0.94);
uniform vec3 lit : source_color = vec3(0.9);
uniform vec3 shaded : source_color = vec3(0.7);
uniform vec3 accent : source_color = vec3(0.914, 0.004, 0.0);
uniform float travelled = 0.0;
uniform float span = 120.0;
varying vec3 world;
varying vec3 facing;
varying float picked;

void vertex() {
	float along = MODEL_MATRIX[3].z;
	float now = mod(along + travelled + span * 0.5, span) - span * 0.5;
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + vec3(0.0, 0.0, now - along);
	facing = normalize(mat3(MODEL_MATRIX) * NORMAL);
	picked = INSTANCE_CUSTOM.x;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec3 colour = picked > 0.5 ? accent : (facing.y > 0.5 || facing.z < -0.5 ? lit : shaded);
	ALBEDO = mix(colour, sky, smoothstep(14.0, 55.0, length(world - CAMERA_POSITION_WORLD)));
}
