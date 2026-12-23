@tool
extends RefCounted

# A particle material's expression graph (particles.py, material_graph) written
# out as a Godot shader. For a material that is more than the product of a
# texture and a colour, which me_particle_sprite.gdshader draws: a flame here
# is three noise textures pulling each other about over time.
#
# EVERY VALUE IS A vec4 AND A WIDTH. The original's arithmetic lets a scalar
# meet a vector of any size, so a scalar is written into all four components and
# an operation is component by component. A slot that wants less takes the first
# components, as the original's own cast does.
#
# The shader a graph becomes is the original's content: it is saved in the mesh
# library with the material, never here.

const BILLBOARD := "res://tools/me_level/me_particle_billboard.gdshaderinc"
const BLENDS := {"translucent": "blend_mix", "additive": "blend_add"}
## The material's distortion under which the original draws none at all.
## [ME:CONFIRMED DistortAccumulatePixelShader.usf] clip(|4 * shift|^2 - 0.1).
const DISTORTION_FLOOR := 0.079
## What a distortion of 1 moves the picture by, as a share of the screen.
## [ME:CONFIRMED DistortAccumulatePixelShader.usf, DistortApplyScreenPixelShader.usf]
## stored as 4 * shift / 255, read back times 1 / 4: the 255 stays in.
const DISTORTION_UNIT := 1.0 / 255.0
## The original adds up the shifts of every sprite over a pixel. Sprites that
## each redraw the screen cannot, the last one wins, so each shifts as much as
## this many would together.
const DISTORTION_OVERLAP := 4.0

## Uniform names of the textures, by texture name.
var textures := {}
var code := ""
## Why the graph cannot be written, or "".
var problem := ""

var _nodes: Array = []
var _widths := PackedInt32Array()
var _lines := PackedStringArray()


func _init(material: Dictionary) -> void:
	var graph: Dictionary = material["graph"]
	_nodes = graph["nodes"]
	var blend := str(material.get("blend", ""))
	if not BLENDS.has(blend):
		problem = "blend %s" % blend
		return
	for i in _nodes.size():
		var written := _write(i)
		if problem != "":
			return
		_lines.append("\tvec4 n%d = %s;" % [i, written])
	var emissive := _slot(graph, "emissive", "vec4(0.0)")
	var opacity := _slot(graph, "opacity", "vec4(1.0)")
	# Nothing but a shift of what is behind it: the gas. One that glows as well
	# is drawn for its glow.
	var shifts := graph.has("distortion") and _is_black(graph.get("emissive"))
	_lines.append("\tvec3 emissive = max(%s.rgb, vec3(0.0));" % emissive)
	_lines.append("\tfloat opacity = clamp(%s.x, 0.0, 1.0);" % opacity)
	if shifts:
		blend = "translucent"
		var wire: Array = graph["distortion"]
		var width: int = 1 if wire[1] != null and str(wire[1]).length() == 1 else _widths[wire[0]]
		_lines.append("\tvec4 shift = %s;" % _wire(wire))
		_lines.append("\tvec2 offset = vec2(shift.x, -shift.%s);" % ("x" if width == 1 else "y"))
		_lines.append("\tALBEDO = textureLod(screen, clamp(SCREEN_UV + offset * %f, vec2(0.002), vec2(0.998)), 0.0).rgb;" % (DISTORTION_UNIT * DISTORTION_OVERLAP))
		_lines.append("\tALPHA = smoothstep(%f, %f, length(offset));" % [DISTORTION_FLOOR * 0.5, DISTORTION_FLOOR * 1.5])
	else:
		_lines.append("\tALBEDO = emissive * exposure_compensation;")
		_lines.append("\tALPHA = opacity;")
	code = _source(blend, shifts)


func _source(blend: String, shifts: bool) -> String:
	var body := "\n".join(_lines)
	var out := PackedStringArray([
		"shader_type spatial;",
		"render_mode unshaded, %s, depth_draw_never, cull_disabled, shadows_disabled%s;" % [BLENDS[blend],
				# Fog mixed into an additive sprite lights up its whole quad.
				", fog_disabled" if blend == "additive" or shifts else ""],
		"",
		"#include \"%s\"" % BILLBOARD,
		"uniform vec2 sub_images = vec2(1.0, 1.0);",
		"uniform bool blend_sub_images = false;",
		"uniform float exposure_compensation = 1.0;",
	])
	for texture: String in textures:
		out.append("uniform sampler2D %s : source_color, filter_linear_mipmap, repeat_enable;" % textures[texture])
	if shifts or "screen" in body:
		out.append("uniform sampler2D screen : hint_screen_texture, filter_linear, repeat_disable;")
	if "scene_depth(" in body:
		out.append("uniform sampler2D depth_texture : hint_depth_texture, filter_nearest;")
		out.append("""
float scene_depth(vec2 at, mat4 inv_projection) {
	vec4 behind = inv_projection * vec4(at * 2.0 - 1.0, texture(depth_texture, at).r, 1.0);
	return -behind.z / behind.w * 100.0;
}""")
	out.append("""
varying vec2 uv_a;
varying vec2 uv_b;
varying float sub_blend;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * billboard(MODEL_MATRIX, INV_VIEW_MATRIX, INSTANCE_CUSTOM.x);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	float total = sub_images.x * sub_images.y;
	float index = clamp(INSTANCE_CUSTOM.z, 0.0, total - 1.0);
	float first = floor(index);
	float next = mod(first + 1.0, total);
	sub_blend = blend_sub_images ? index - first : 0.0;
	vec2 cell = vec2(1.0) / sub_images;
	uv_a = (vec2(mod(first, sub_images.x), floor(first / sub_images.x)) + UV) * cell;
	uv_b = (vec2(mod(next, sub_images.x), floor(next / sub_images.x)) + UV) * cell;
}

void fragment() {
	// Depths are in the original's units, a hundredth of a metre.
	float pixel_depth = -VERTEX.z * 100.0;
%s
}
""" % body)
	return "\n".join(out)


func _is_black(wire: Variant) -> bool:
	if wire == null:
		return true
	var node: Dictionary = _nodes[wire[0]]
	return node["op"] == "Constant" and is_zero_approx(float(node.get("R", 0.0)))


func _slot(graph: Dictionary, key: String, fallback: String) -> String:
	return _wire(graph[key]) if graph.has(key) else fallback


## A link's value: the node it comes from, through the link's channel mask.
func _wire(wire: Array) -> String:
	return "n%d" % wire[0] if wire[1] == null else _masked("n%d" % wire[0], str(wire[1]))


func _width_of(wire: Array) -> int:
	return _widths[wire[0]] if wire[1] == null else str(wire[1]).length()


static func _masked(value: String, mask: String) -> String:
	var channels := mask.to_lower()
	match channels.length():
		1:
			return "vec4(%s.%s)" % [value, channels]
		2:
			return "vec4(%s.%s, 0.0, 0.0)" % [value, channels]
		3:
			return "vec4(%s.%s, 1.0)" % [value, channels]
	return value


static func _number(value: Variant) -> String:
	return "%.8f" % float(value)


## An input's value, or `fallback` when nothing is linked to it.
func _in(node: Dictionary, key: String, fallback := "") -> String:
	var inputs: Dictionary = node["in"]
	if inputs.has(key):
		return _wire(inputs[key])
	if fallback == "" and problem == "":
		problem = "%s without %s" % [node["op"], key]
	return fallback


## Node `i` as an expression; its width is appended to _widths.
func _write(i: int) -> String:
	var node: Dictionary = _nodes[i]
	var op := str(node["op"])
	var inputs: Dictionary = node["in"]
	var widest := 1
	for key: String in inputs:
		widest = maxi(widest, _width_of(inputs[key]))
	var out := ""
	var width := widest
	match op:
		"Multiply":
			out = "%s * %s" % [_in(node, "A"), _in(node, "B")]
		"Add":
			out = "%s + %s" % [_in(node, "A"), _in(node, "B")]
		"Subtract":
			out = "%s - %s" % [_in(node, "A"), _in(node, "B")]
		"Divide":
			out = "%s / %s" % [_in(node, "A"), _in(node, "B")]
		"Power":
			# The original's compiler guards the base the same way.
			out = "pow(max(%s, vec4(0.0)), vec4(%s.x))" % [_in(node, "Base"), _in(node, "Exponent")]
			width = _width_of(inputs["Base"]) if inputs.has("Base") else 1
		"OneMinus":
			out = "vec4(1.0) - %s" % _in(node, "Input")
		"SquareRoot":
			out = "sqrt(max(%s, vec4(0.0)))" % _in(node, "Input")
		"Sine", "Cosine":
			out = "%s(%s * %s)" % ["sin" if op == "Sine" else "cos", _in(node, "Input"),
					_number(TAU / maxf(float(node.get("Period", 1.0)), 0.0001))]
		"LinearInterpolate":
			out = "mix(%s, %s, %s)" % [_in(node, "A"), _in(node, "B"), _in(node, "Alpha")]
		"Clamp":
			out = "clamp(%s, %s, %s)" % [_in(node, "Input"), _in(node, "Min", "vec4(0.0)"), _in(node, "Max", "vec4(1.0)")]
		"ConstantClamp":
			out = "clamp(%s, vec4(%s), vec4(%s))" % [_in(node, "Input"), _number(node.get("Min", 0.0)), _number(node.get("Max", 1.0))]
		"If":
			var a := _in(node, "A")
			var b := _in(node, "B")
			var greater := _in(node, "AGreaterThanB")
			out = "(%s.x > %s.x ? %s : (%s.x < %s.x ? %s : %s))" % [a, b, greater, a, b,
					_in(node, "ALessThanB"), _in(node, "AEqualsB", greater)]
		"AppendVector":
			var a: Array = inputs.get("A", [0, "R"])
			var b: Array = inputs.get("B", [0, "R"])
			var parts := _parts(_in(node, "A"), _width_of(a)) + _parts(_in(node, "B"), _width_of(b))
			width = mini(parts.size(), 4)
			while parts.size() < 4:
				parts.append("0.0")
			out = "vec4(%s)" % ", ".join(parts.slice(0, 4))
		"Constant":
			width = 1
			out = "vec4(%s)" % _number(node.get("R", 0.0))
		"Constant2Vector", "Constant3Vector", "Constant4Vector":
			width = int(op.trim_prefix("Constant").left(1))
			out = "vec4(%s, %s, %s, %s)" % [_number(node.get("R", 0.0)), _number(node.get("G", 0.0)),
					_number(node.get("B", 0.0)), _number(node.get("A", 0.0))]
		"ScalarParameter":
			width = 1
			out = "vec4(%s)" % _number(node.get("DefaultValue", 0.0))
		"VectorParameter":
			width = 4
			var value: Array = node.get("DefaultValue", [0.0, 0.0, 0.0, 0.0])
			out = "vec4(%s)" % ", ".join(value.map(_number))
		"ComponentMask":
			var mask := ""
			for channel: String in ["R", "G", "B", "A"]:
				if node.get(channel, false):
					mask += channel
			width = maxi(mask.length(), 1)
			out = _masked("(%s)" % _in(node, "Input"), mask if mask != "" else "R")
		"Desaturation":
			var weights: Array = node.get("LuminanceFactors", [0.3, 0.59, 0.11, 0.0])
			width = 3
			out = "mix(%s, vec4(dot((%s).rgb, vec3(%s, %s, %s))), %s)" % [_in(node, "Input"), _in(node, "Input"),
					_number(weights[0]), _number(weights[1]), _number(weights[2]), _in(node, "Percent", "vec4(1.0)")]
		"TextureCoordinate":
			width = 2
			var from := "uv_b" if int(node.get("CoordinateIndex", 0)) == 1 else "uv_a"
			out = "vec4(%s * vec2(%s, %s), 0.0, 0.0)" % [from, _number(node.get("UTiling", 1.0)), _number(node.get("VTiling", 1.0))]
		"Panner":
			width = 2
			out = "vec4((%s).xy + fract((%s).x * vec2(%s, %s)), 0.0, 0.0)" % [_in(node, "Coordinate", "vec4(uv_a, 0.0, 0.0)"),
					_in(node, "Time", "vec4(TIME)"), _number(node.get("SpeedX", 0.0)), _number(node.get("SpeedY", 0.0))]
		"Rotator":
			width = 2
			var centre := "vec2(%s, %s)" % [_number(node.get("CenterX", 0.5)), _number(node.get("CenterY", 0.5))]
			var angle := "(%s).x * %s" % [_in(node, "Time", "vec4(TIME)"), _number(node.get("Speed", 0.25))]
			# A row-vector dot against (cos, -sin) and (sin, cos).
			out = "vec4(vec2(dot(vec2(cos(%s), -sin(%s)), (%s).xy - %s), dot(vec2(sin(%s), cos(%s)), (%s).xy - %s)) + %s, 0.0, 0.0)" % [
					angle, angle, _in(node, "Coordinate", "vec4(uv_a, 0.0, 0.0)"), centre,
					angle, angle, _in(node, "Coordinate", "vec4(uv_a, 0.0, 0.0)"), centre, centre]
		"Time":
			width = 1
			out = "vec4(TIME)"
		"VertexColor", "MeshEmitterVertexColor":
			width = 4
			out = "COLOR"
		"TextureSample", "TextureSampleParameter2D":
			width = 4
			out = "texture(%s, (%s).xy)" % [_sampler(str(node["texture"])), _in(node, "Coordinates", "vec4(uv_a, 0.0, 0.0)")]
		"ParticleSubUV":
			width = 4
			var sheet := _sampler(str(node["texture"]))
			out = "mix(texture(%s, uv_a), texture(%s, uv_b), sub_blend)" % [sheet, sheet]
		"SceneTexture":
			# What is on screen is exposed with the level already; everything else a
			# material gives out is not, so this is divided by what they are
			# multiplied by at the end.
			width = 4
			out = "vec4(textureLod(screen, (%s).xy, 0.0).rgb / exposure_compensation, 1.0)" % _in(node, "Coordinates", "vec4(SCREEN_UV, 0.0, 0.0)")
		"ScreenPosition":
			# On its own it is the clip position, whose z and w are both the depth in
			# the original's units; ScreenAlign makes it the place on the screen.
			width = 4
			out = "vec4(SCREEN_UV, 1.0, 1.0)" if node.get("ScreenAlign", false) \
					else "vec4((SCREEN_UV * 2.0 - 1.0) * vec2(1.0, -1.0) * pixel_depth, pixel_depth, pixel_depth)"
		"PixelDepth":
			width = 1
			out = "vec4(pixel_depth)"
		"SceneDepth":
			width = 1
			out = "vec4(scene_depth(SCREEN_UV, INV_PROJECTION_MATRIX))"
		"DepthBiasedAlpha":
			# [ME:CONFIRMED MaterialTemplate.usf DepthBiasedAlpha]
			width = 1
			out = "vec4((%s).x * clamp((scene_depth(SCREEN_UV, INV_PROJECTION_MATRIX) - pixel_depth) / max((1.0 - (%s).x) * %s, 0.001), 0.0, 1.0))" % [
					_in(node, "Alpha"), _in(node, "Bias", "vec4(0.0)"), _number(node.get("BiasScale", 1.0))]
		_:
			problem = "expression %s" % op
	_widths.append(width)
	return out


static func _parts(value: String, width: int) -> PackedStringArray:
	var out := PackedStringArray()
	for i in width:
		out.append("(%s).%s" % [value, "xyzw"[i]])
	return out


func _sampler(texture: String) -> String:
	if not textures.has(texture):
		textures[texture] = "tex_%d" % textures.size()
	return textures[texture]
