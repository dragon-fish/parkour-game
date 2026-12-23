shader_type spatial;
// Running water and trails. See me_flow.gdshaderinc.
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled, depth_draw_never, fog_disabled;

#define ME_FLOW_MIX
#include "res://tools/me_level/me_flow.gdshaderinc"
