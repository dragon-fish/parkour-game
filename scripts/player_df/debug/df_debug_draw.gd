class_name DfDebugDraw
extends MeshInstance3D

# dfgk core/debug-draw.ts: immediate-mode lines. Call the drawing methods, then
# flush() once a frame. Drawn over everything, as dfgk draws its lines in a
# rendering group of their own: no depth test, unshaded, the colour's alpha
# kept. In world space, whatever the parent.

var _mesh := ImmediateMesh.new()
var _points := PackedVector3Array()
var _colours := PackedColorArray()
## How many segments the last flush drew: kept here for a headless check,
## which cannot read the mesh back.
var drawn := 0

func _init() -> void:
	mesh = _mesh
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	material.render_priority = 1
	material_override = material
	# The vertices move every frame; bounds made once would cull them.
	extra_cull_margin = 16384.0

func line(a: Vector3, b: Vector3, colour: Color) -> void:
	_points.append(a)
	_points.append(b)
	_colours.append(colour)
	_colours.append(colour)

func polyline(points: Array, colour: Color) -> void:
	for i in range(1, points.size()):
		line(points[i - 1], points[i], colour)

## From `from` along `vector`, with a head; nothing when the vector is negligible.
func arrow(from: Vector3, vector: Vector3, colour: Color) -> void:
	var length := vector.length()
	if length < 0.02:
		return
	var tip := from + vector
	line(from, tip, colour)
	var along := vector / length
	var side := Vector3(1, 0, 0) if absf(along.y) > 0.9 else along.cross(Vector3.UP).normalized()
	var head := minf(0.15, length * 0.4)
	line(tip, tip - along * head + side * (head * 0.5), colour)
	line(tip, tip - along * head - side * (head * 0.5), colour)

## A box by its centre and half extents, square to the world.
func box(centre: Vector3, half: Vector3, colour: Color) -> void:
	var corner := func(x: float, y: float, z: float) -> Vector3:
		return Vector3(centre.x + x * half.x, centre.y + y * half.y, centre.z + z * half.z)
	for y in [-1.0, 1.0]:
		polyline([corner.call(-1.0, y, -1.0), corner.call(1.0, y, -1.0), corner.call(1.0, y, 1.0),
			corner.call(-1.0, y, 1.0), corner.call(-1.0, y, -1.0)], colour)
	for xz: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		line(corner.call(xz.x, -1.0, xz.y), corner.call(xz.x, 1.0, xz.y), colour)

## An upright cylinder by its centre, radius and height.
func cylinder(centre: Vector3, radius: float, height: float, colour: Color) -> void:
	var segments := 20
	for y in [-height / 2.0, height / 2.0]:
		var ring: Array = []
		for i in segments + 1:
			var a := float(i) / segments * TAU
			ring.append(Vector3(centre.x + cos(a) * radius, centre.y + y, centre.z + sin(a) * radius))
		polyline(ring, colour)
	for i in 4:
		var a := float(i) / 4.0 * TAU
		var x := centre.x + cos(a) * radius
		var z := centre.z + sin(a) * radius
		line(Vector3(x, centre.y - height / 2.0, z), Vector3(x, centre.y + height / 2.0, z), colour)

## A small three-axis cross at a point.
func cross(at: Vector3, size: float, colour: Color) -> void:
	line(at + Vector3(-size, 0, 0), at + Vector3(size, 0, 0), colour)
	line(at + Vector3(0, -size, 0), at + Vector3(0, size, 0), colour)
	line(at + Vector3(0, 0, -size), at + Vector3(0, 0, size), colour)

## The lines drawn since the last flush, shown when `shown`; then forgotten.
func flush(shown: bool) -> void:
	_mesh.clear_surfaces()
	visible = shown and not _points.is_empty()
	drawn = int(_points.size() / 2.0) if visible else 0
	if visible:
		_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in _points.size():
			_mesh.surface_set_color(_colours[i])
			_mesh.surface_add_vertex(_points[i])
		_mesh.surface_end()
	_points.clear()
	_colours.clear()

