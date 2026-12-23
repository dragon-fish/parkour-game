shader_type spatial;
// Modern lighting's version of a surface whose DiffuseColor is its cube map and
// little else (the Shard's glass): the cube as its albedo, under the live lights.
// Its plain picture can only be the cube's average, one flat colour.

#include "res://tools/me_level/me_lightmap_reflection.gdshaderinc"

uniform vec2 uv1_scale = vec2(1.0);
uniform sampler2D base_texture : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float base_level = 1.0;
// What brings the surface's average under white, as every live-lit albedo is.
uniform float white = 1.0;
uniform float roughness = 0.9;
uniform float specular = 0.5;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_texture = false;
uniform float normal_scale = 1.0;

void fragment() {
	vec2 uv = UV * uv1_scale;
	vec3 n = vec3(0.0, 0.0, 1.0);
	mat3 tangent_to_view = mat3(TANGENT, BINORMAL, NORMAL);
	if (use_normal_texture) {
		// Green back to the original's: see me_lightmap.gdshaderinc.
		vec3 stored = texture(normal_texture, uv).xyz;
		vec2 xy = (stored.xy * 2.0 - 1.0) * normal_scale;
		n = normalize(vec3(xy.x, -xy.y, sqrt(max(1.0 - dot(xy, xy), 0.0))));
		NORMAL_MAP = stored;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	vec3 color = texture(base_texture, uv).rgb * base_level;
	if (use_cube) {
		vec3 sky = reflected(n, VIEW * tangent_to_view, mat3(INV_VIEW_MATRIX) * tangent_to_view);
		color += sky * cube_diffuse * texture(cube_diffuse_texture, uv).rgb;
	}
	ALBEDO = min(color / white, vec3(1.0));
	METALLIC = 0.0;
	ROUGHNESS = roughness;
	SPECULAR = specular;
}
