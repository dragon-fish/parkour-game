class_name TriggerDebug
extends Node

## F3: the level's triggers, air walls and interest lines, drawn as lines in
## one colour per kind, each named at its centre. Nothing of these shows
## otherwise -- a trigger has no picture, and an air wall is exactly the thing
## you cannot see.
##
## Built when switched on, from whatever is loaded then, and hung under the
## nodes it draws so a moving one (a lift car's zones) takes its lines along.
## Level geometry is left out: a chapter has thousands of those bodies, and
## they are drawn already.

const KEY := KEY_F3

const AIR_WALL := Color(1.0, 0.2, 0.2)
const AIR_WALL_NO_INTERACTION := Color(1.0, 0.55, 0.1)
const SLIDE := Color(0.2, 0.95, 0.95)
const SOFT_LANDING := Color(0.3, 1.0, 0.3)
const DEATH := Color(0.6, 0.2, 0.9)
const HAZARD := Color(1.0, 0.2, 0.8)
const MODIFIER := Color(0.2, 0.7, 0.6)
const CHECKPOINT := Color(0.3, 0.5, 1.0)
const USE_ZONE := Color(1.0, 0.95, 0.2)
const MATINEE_TRIGGER := Color(0.95, 0.95, 0.95)
const LEVEL_END := Color(1.0, 0.8, 0.2)
const GLASS := Color(0.6, 0.85, 1.0)
const STREAMING := Color(0.2, 1.0, 0.6)

## Opacity of a shape's faces behind its lines.
const FILL_ALPHA := 0.1

const LABEL_SIZE := 48
## How far the direction and facing arrows reach, metres.
const ARROW := 0.7
## Rings drawn along a line to show how far from it a body still reaches: one
## per this many metres, and never fewer than the two at its ends. A line's
## volume is a capsule of reach_radius around it, and the radius is the number
## a level author actually tunes -- without it the line says where the bar is
## but not how near you have to be.
const REACH_RING_SPACING_M := 1.0
const REACH_RING_SEGMENTS := 16

## How far from the camera a Kismet event zone is still drawn. A chapter has
## two hundred of them, most in the persistent package and so always there:
## drawn all at once the overlay was a wall of labels.
const KISMET_ZONE_RANGE_M := 40.0

var _shown := false
## [body, [what was drawn for it]]: a body on no collision layer is not drawn.
## An overlay that draws a wall Kismet has switched off exactly like one that
## is on cannot answer the one question it is opened for.
var _watched: Array[Array] = []
## Everything built for the current showing, freed when it goes off.
var _drawn: Array[Node] = []
var _materials: Dictionary = {}
var _fills: Dictionary = {}


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY:
		set_shown(not _shown)


func set_shown(on: bool) -> void:
	_shown = on
	_clear()
	if on:
		_build()


func overlay_shown() -> bool:
	return _shown


func _clear() -> void:
	for node in _drawn:
		if is_instance_valid(node):
			node.queue_free()
	_drawn.clear()
	_watched.clear()
	set_process(false)


func _build() -> void:
	for node in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		var kind: Array = _kind_of(node)
		if not kind.is_empty():
			_draw_shapes(node as CollisionObject3D, kind[0], kind[1])
	for line in get_tree().get_nodes_in_group("interest_lines"):
		if line is InterestLine:
			_draw_line(line)


## [colour, type name] a body or area is drawn with, or empty to leave it out.
func _kind_of(node: Node) -> Array:
	var parent := node.get_parent()
	if parent is InterestLine:
		return []
	if parent is BreakableGlass:
		return [GLASS, "玻璃"]
	if node is LevelEnd:
		return [LEVEL_END, "通关"]
	if node is DeathVolume:
		return [DEATH, "死亡区"]
	if node is Checkpoint or parent is Checkpoint:
		return [CHECKPOINT, "检查点"]
	if node.name == &"KismetTouch":
		return [HAZARD, "Kismet 触碰伤害"]
	if parent is KismetRunner:
		return [STREAMING, "Kismet 墙" if node is PhysicsBody3D else "Kismet 事件"]
	if node is UseZone:
		return [USE_ZONE, "按钮"]
	if node is ModifierVolume:
		for spec in (node as ModifierVolume).apply:
			if spec != null and spec.effect == Status.Effect.STAGGER:
				return [HAZARD, "伤害区"]
		return [MODIFIER, "状态体积"]
	if node is Area3D and parent is Matinee:
		return [MATINEE_TRIGGER, "动画触发"]
	if node.is_in_group(Probes.UNCONTROLLED_SLIDE_GROUP):
		return [SLIDE, "滑坡"]
	if node.is_in_group(Probes.SOFT_LANDING_GROUP):
		return [SOFT_LANDING, "软着陆"]
	if parent != null and parent.name == "AirWalls":
		if node.is_in_group(Probes.NO_INTERACTION_GROUP):
			return [AIR_WALL_NO_INTERACTION, "无交互空气墙"]
		return [AIR_WALL, "空气墙"]
	return []


## Type names of the interest-line kinds, for the labels.
const LINE_TYPES := {
	InterestLine.Kind.ZIPLINE: "滑索",
	InterestLine.Kind.SWING: "秋千",
	InterestLine.Kind.BALANCE: "平衡木",
	InterestLine.Kind.LADDER: "梯子",
	InterestLine.Kind.LEDGE_WALK: "壁架",
}


func _material(colour: Color) -> StandardMaterial3D:
	if not _materials.has(colour):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = colour
		_materials[colour] = m
	return _materials[colour]


## The same colour, faint, for a shape's faces.
func _fill(colour: Color) -> StandardMaterial3D:
	if not _fills.has(colour):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.albedo_color = Color(colour, FILL_ALPHA)
		_fills[colour] = m
	return _fills[colour]


func _draw_shapes(body: CollisionObject3D, colour: Color, type: String) -> void:
	var first_drawn := _drawn.size()
	_draw_shapes_of(body, colour, type)
	# A touch area with no shapes YET is watched all the same: a clear tunnel
	# piece has none until the lap that gives it a beam.
	if _drawn.size() > first_drawn or body.name == &"KismetTouch":
		_watched.append([body, _drawn.slice(first_drawn), colour, type, body.get_child_count()])
		set_process(true)


## Every frame: a few hundred comparisons, only while the overlay is up.
func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	for entry in _watched:
		var body := entry[0] as CollisionObject3D
		if not is_instance_valid(body):
			continue
		# Its shapes have been replaced -- the subway's tunnel pieces take a new
		# obstacle every lap -- and what was drawn under the old ones went with
		# them. Told by a drawing having been freed as well as by the count:
		# two shapes swapped for two others is the same count.
		# UNTYPED loops over what was drawn: a typed loop variable cannot even
		# be handed a freed instance to ask whether it is one.
		var stale: bool = body.get_child_count() != entry[4]
		for drawn in entry[1]:
			stale = stale or not is_instance_valid(drawn)
		if stale:
			for drawn in entry[1]:
				if is_instance_valid(drawn):
					drawn.queue_free()
			# What is kept is what is still there: a lap a second would
			# otherwise pile freed drawings up for as long as F3 stays on.
			_drawn = _drawn.filter(func(node: Variant) -> bool: return is_instance_valid(node))
			var first_drawn := _drawn.size()
			_draw_shapes_of(body, entry[2], entry[3])
			entry[1] = _drawn.slice(first_drawn)
			entry[4] = body.get_child_count()
		var on: bool = body.collision_layer != 0 or body.collision_mask != 0
		if on and camera != null and body.get_parent() is KismetRunner:
			on = camera.global_position.distance_to(body.global_position) <= KISMET_ZONE_RANGE_M
		for drawn in entry[1]:
			if is_instance_valid(drawn):
				(drawn as Node3D).visible = on


func _draw_shapes_of(body: CollisionObject3D, colour: Color, type: String) -> void:
	var bounds := AABB()
	var first := true
	for child in body.get_children():
		var shape_node := child as CollisionShape3D
		if shape_node == null or shape_node.shape == null:
			continue
		var mesh := shape_node.shape.get_debug_mesh()
		var drawn := MeshInstance3D.new()
		drawn.mesh = mesh
		# The debug mesh is edges AND faces: one material for both drew every
		# volume as a solid box.
		for surface in mesh.get_surface_count():
			var lines := mesh.surface_get_primitive_type(surface) == Mesh.PRIMITIVE_LINES
			drawn.set_surface_override_material(surface, _material(colour) if lines else _fill(colour))
		drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shape_node.add_child(drawn, false, Node.INTERNAL_MODE_BACK)
		_drawn.append(drawn)
		var box: AABB = shape_node.transform * mesh.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	if not first:
		_label(body, "%s:%s" % [type, body.name], bounds.get_center(), colour)


## The editor gizmo's line, direction and facing: the axis in the kind's
## colour, beads on its ends, an arrowhead down the line at its middle and an
## arrow out of its -Z (InterestLine.front()).
## The edges of the volume a line brings (DfLevelLines.VOLUME_META).
func _volume_edges(line: InterestLine, lines: PackedVector3Array) -> void:
	for hull: Array in line.get_meta(DfLevelLines.VOLUME_META):
		var planes: Array[Plane] = []
		planes.assign(hull)
		var corners := Geometry3D.compute_convex_mesh_points(planes)
		for i in corners.size():
			for j in range(i + 1, corners.size()):
				# An edge is where two faces meet.
				if planes.filter(func(plane: Plane) -> bool:
						return plane.has_point(corners[i], 0.01) and plane.has_point(corners[j], 0.01)).size() >= 2:
					lines.append(corners[i])
					lines.append(corners[j])


## Rings of reach_radius about the line, upright to it, in the line's own
## colour -- the kind is what the colour already says, and a second colour
## here would only ask to be looked up.
func _reach_rings(line: InterestLine, lines: PackedVector3Array) -> void:
	var radius := line.reach_radius
	var length := line.curve.get_baked_length()
	if radius <= 0.0 or length <= 0.0:
		return
	var rings := maxi(2, int(ceil(length / REACH_RING_SPACING_M)) + 1)
	for i in rings:
		var at_length := length * float(i) / float(rings - 1)
		var centre := line.curve.sample_baked(at_length)
		var ahead := line.curve.sample_baked(minf(at_length + 0.05, length))
		var behind := line.curve.sample_baked(maxf(at_length - 0.05, 0.0))
		var along := ahead - behind
		along = along.normalized() if along.length() > 0.0001 else Vector3.FORWARD
		var u := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
		var v := along.cross(u).normalized()
		for segment in REACH_RING_SEGMENTS:
			var a := TAU * float(segment) / float(REACH_RING_SEGMENTS)
			var b := TAU * float(segment + 1) / float(REACH_RING_SEGMENTS)
			lines.append(centre + (u * cos(a) + v * sin(a)) * radius)
			lines.append(centre + (u * cos(b) + v * sin(b)) * radius)


func _draw_line(line: InterestLine) -> void:
	if line.curve == null or line.curve.point_count < 2:
		return
	var colour: Color = InterestLine.KIND_COLORS.get(line.kind, Color.WHITE)
	var points := line.curve.get_baked_points()
	var lines := PackedVector3Array()
	for i in range(points.size() - 1):
		lines.append(points[i])
		lines.append(points[i + 1])
	var length := line.curve.get_baked_length()
	var mid := line.curve.sample_baked(length * 0.5)
	var ahead := line.curve.sample_baked(minf(length * 0.5 + 0.05, length))
	var along := (ahead - mid).normalized() if (ahead - mid).length() > 0.0001 else Vector3.UP
	var side := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
	var tip := mid + along * 0.25
	for wing in [side, -side]:
		lines.append(tip)
		lines.append(tip - along * 0.15 + wing * 0.1)
	if line.has_meta(DfLevelLines.VOLUME_META):
		_volume_edges(line, lines)
	else:
		_reach_rings(line, lines)
	var front := line.global_transform.basis.inverse() * line.front()
	var out := mid + front * ARROW
	lines.append(mid)
	lines.append(out)
	var across := front.cross(Vector3.UP).normalized()
	for wing in [across, -across]:
		lines.append(out)
		lines.append(out - front * 0.2 + wing * 0.12)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, _material(colour))
	for p in lines:
		mesh.surface_add_vertex(p)
	mesh.surface_end()
	var drawn := MeshInstance3D.new()
	drawn.mesh = mesh
	drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	line.add_child(drawn, false, Node.INTERNAL_MODE_BACK)
	_drawn.append(drawn)
	var bead := SphereMesh.new()
	bead.radius = 0.07
	bead.height = 0.14
	bead.radial_segments = 10
	bead.rings = 5
	bead.material = _material(colour)
	for at in [line.curve.get_point_position(0), line.curve.get_point_position(line.curve.point_count - 1)]:
		var end := MeshInstance3D.new()
		end.mesh = bead
		end.position = at
		line.add_child(end, false, Node.INTERNAL_MODE_BACK)
		_drawn.append(end)
	_label(line, "%s:%s" % [LINE_TYPES.get(line.kind, "兴趣线"), line.name], mid + Vector3.UP * 0.3, colour)


func _label(parent: Node3D, text: String, at: Vector3, colour: Color) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = LABEL_SIZE
	label.pixel_size = 0.004
	label.modulate = colour
	label.outline_modulate = Color.BLACK
	label.outline_size = 8
	parent.add_child(label, false, Node.INTERNAL_MODE_BACK)
	_drawn.append(label)
