// How a particle's quad faces the camera, shared by the fixed sprite shader and
// the ones written from a material's graph (me_particle_graph.gd).
//
// [ME:CONFIRMED Engine/Shaders/ParticleSpriteVertexFactory.usf] a square or
// rectangular sprite lies along the camera's right and up, turned by the
// particle's rotation; a velocity-aligned one has its height along the way the
// particle moves and turns round that to face the camera, and takes no rotation.

// 0 square or rectangle, 1 along the velocity (the particle's Z axis, which
// me_particle_process.gdshader points that way).
uniform int alignment = 0;

mat4 billboard(mat4 model, mat4 inv_view, float rotation) {
	float width = length(model[0].xyz);
	float height = length(model[1].xyz);
	vec3 right = normalize(inv_view[0].xyz);
	vec3 up = normalize(inv_view[1].xyz);
	if (alignment == 1) {
		vec3 along = normalize(model[2].xyz);
		vec3 across = cross(along, inv_view[3].xyz - model[3].xyz);
		if (length(across) > 0.0001) {
			up = along;
			right = normalize(across);
		}
	} else {
		vec3 turned = right * cos(rotation) - up * sin(rotation);
		up = right * sin(rotation) + up * cos(rotation);
		right = turned;
	}
	return mat4(vec4(right * width, 0.0), vec4(up * height, 0.0), vec4(cross(right, up), 0.0), model[3]);
}
