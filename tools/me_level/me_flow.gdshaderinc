// A surface the original pans textures over: a fall, a spray, a contrail. The
// bake is the whole graph at one instant, its fixed outline included, so it stays
// where it is and only streaks run over it. DO NOT scroll the bake itself: the
// outline goes with it and wraps round.

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D streaks : filter_linear_mipmap, repeat_enable;
uniform vec2 uv1_scale = vec2(1.0);
// The original's fastest Panner, texture lengths a second.
uniform vec2 flow = vec2(0.0, -1.0);
// How far the streaks darken and brighten the bake.
uniform float depth = 0.6;

void fragment() {
	vec4 base = texture(albedo_texture, UV * uv1_scale);
	// Long along the way it runs, narrow across it.
	vec2 stretch = abs(flow.y) >= abs(flow.x) ? vec2(6.0, 1.0) : vec2(1.0, 6.0);
	float run = texture(streaks, UV * stretch + flow * TIME).r
			+ texture(streaks, UV * stretch * 1.7 + flow * TIME * 0.6 + 0.37).r;
	float wave = 1.0 + (run - 1.0) * 2.0 * depth;
#ifdef ME_FLOW_MUL
	// White leaves what is behind as it is.
	ALBEDO = clamp(vec3(1.0) - (vec3(1.0) - base.rgb) * wave, 0.0, 1.0);
#else
	ALBEDO = base.rgb;
	ALPHA = clamp(base.a * wave, 0.0, 1.0);
#endif
}
