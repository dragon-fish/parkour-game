// What the original adds to a surface out of its cube map, for the surfaces that
// have one (materials.py, MaterialBaker._reflection):
//   DiffuseColor  += cube(D * R) * diffuse share * Fresnel
//   EmissiveColor += cube(D * R) * emissive share * Fresnel
//
// [ME:CONFIRMED Engine/Shaders/MaterialTemplate.usf, CompilingShader-Material.usf]
//   TangentReflectionVector = -V_t + N_t * dot(N_t, V_t) * 2, not normalised
//   Fresnel                 = pow(1 - max(0, dot(N, V_t)), Exponent)
// with N (0, 0, 1) where the graph gives the node no normal.
//
// DO NOT look every cube up in world space. The original's graph says which:
// without a Transform node the vector stays in the surface's tangent space, and
// the generic cubes are pictures of glints meant to be seen that way.

uniform bool use_cube = false;
uniform samplerCube cube_texture : source_color, filter_linear_mipmap;
// The graph turns the vector to world space, in the original's axes.
uniform bool cube_world = false;
// The graph looks the cube up along the view and not its reflection.
uniform bool cube_by_camera = false;
uniform mat3 cube_basis = mat3(1.0);
// Factor head-on, factor at a grazing angle, exponent.
uniform vec3 cube_fresnel = vec3(1.0, 1.0, 3.0);
uniform bool cube_fresnel_normal = false;
// Linear, and over 1 where the original multiplies a dark cube up.
uniform vec3 cube_diffuse = vec3(0.0);
uniform vec3 cube_emissive = vec3(0.0);
uniform sampler2D cube_diffuse_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D cube_emissive_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// The cube along the reflection, times the Fresnel factor. `n` and `v` in the
// original's tangent space, `tangent_to_world` from there to our world.
vec3 reflected(vec3 n, vec3 v, mat3 tangent_to_world) {
	vec3 along = cube_by_camera ? v : -v + n * dot(n, v) * 2.0;
	if (cube_world) {
		// The original's (X, Y, Z) is our (X, Z, Y).
		along = (tangent_to_world * along).xzy;
	}
	float facing = max(cube_fresnel_normal ? dot(n, v) : v.z, 0.0);
	float fresnel = pow(max(1.0 - facing, 0.0), cube_fresnel.z);
	return texture(cube_texture, cube_basis * along).rgb * mix(cube_fresnel.x, cube_fresnel.y, fresnel);
}
