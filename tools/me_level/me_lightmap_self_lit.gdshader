shader_type spatial;
// A surface with no DiffuseColor and no SpecularColor in the original: what it
// gives off and what it reflects, whatever light stands around it and under every
// lighting mode. The night sea.
render_mode unshaded;

#include "res://tools/me_level/me_lightmap_reflection.gdshaderinc"

uniform vec2 uv1_scale = vec2(1.0);
// The original lays the ripples and the picture over two coordinate sets.
uniform bool picture_on_uv2 = false;
uniform vec2 uv2_scale = vec2(1.0);
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_texture = false;
uniform float normal_scale = 1.0;
uniform sampler2D emissive_texture : source_color, hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec2 uv = UV * uv1_scale;
	vec3 n = vec3(0.0, 0.0, 1.0);
	if (use_normal_texture) {
		// Green back to the original's: see me_lightmap.gdshaderinc.
		vec2 xy = (texture(normal_texture, uv).xy * 2.0 - 1.0) * normal_scale;
		n = normalize(vec3(xy.x, -xy.y, sqrt(max(1.0 - dot(xy, xy), 0.0))));
	}
	vec2 picture = picture_on_uv2 ? UV2 * uv2_scale : uv;
	mat3 tangent_to_view = mat3(TANGENT, BINORMAL, NORMAL);
	ALBEDO = texture(emissive_texture, picture).rgb;
	if (use_cube) {
		vec3 sky = reflected(n, VIEW * tangent_to_view, mat3(INV_VIEW_MATRIX) * tangent_to_view);
		ALBEDO += sky * cube_emissive * texture(cube_emissive_texture, picture).rgb;
	}
}
