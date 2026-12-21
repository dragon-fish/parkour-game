extends ParkourTest

# GENERATOR-DRIFT GUARD for scenes/generated/df_arena.tscn, the same check
# tests/test_generated_scenes.gd runs on the ME arena and for the same
# reasons: compared IN MEMORY against what ResourceLoader loads back, so
# measuring the drift can never repair it.
#
# Wider than that file's signature: this scene's level data lives in node
# metadata and groups (DfLevelData), and its labels and materials carry the
# colour coding, so those are compared too. Numbers are quantised to
# TOLERANCE so the float -> text -> float round trip does not register.

const SCENE := "res://scenes/generated/df_arena.tscn"
const TOLERANCE := 0.0005

func test_the_committed_df_arena_matches_what_its_generator_produces() -> void:
	var fresh: Node = DfArenaBuilder.new().build()
	var committed: Node = load(SCENE).instantiate()
	var a := _signatures(fresh, fresh)
	var b := _signatures(committed, committed)
	var fix := "%s is stale -- re-run:  .engine\\Godot_v4.7.1-stable_win64_console.exe --headless --path . --script res://tools/build_df_arena.gd" % SCENE
	fresh.free()
	committed.free()
	if a.size() != b.size():
		assert_true(false, "%s  (generator %d nodes, committed %d)" % [fix, a.size(), b.size()])
		return
	for i in a.size():
		if a[i] != b[i]:
			assert_true(false, "%s\n    generator: %s\n    committed: %s" % [fix, a[i], b[i]])
			return
	assert_true(true)

func test_every_course_in_the_travel_list_exists_and_has_a_start() -> void:
	# A travel entry without its course, or a course with no return panel,
	# leaves DfArena.travel_to() with nowhere to put the body.
	var arena: Node = load(SCENE).instantiate()
	var courses := arena.get_node("Courses")
	for entry: Dictionary in arena.get_meta(DfLevelData.META_TRAVEL):
		if entry["name"] == "":
			continue
		var course := courses.get_node_or_null(String(entry["name"]))
		assert_not_null(course, "no course node for travel entry '%s'" % entry["name"])
		if course != null:
			var exits: Array = course.get_meta(DfLevelData.META_COURSE)["exits"]
			assert_gt(exits.size(), 0, "course '%s' has no start" % entry["name"])
	arena.free()

func test_the_player_stands_on_every_start_of_every_course() -> void:
	# Every start is a return panel's feet, and every course shares the same
	# ground: a start that drops the body, or a hidden course that still
	# collides, shows up here as a body that is not standing where it was put.
	var arena: DfArena = load(SCENE).instantiate()
	arena.capture_mouse = false
	add_child_autofree(arena)
	await step(2)
	for course: Node in arena.get_node("Courses").get_children():
		var exits: Array = course.get_meta(DfLevelData.META_COURSE)["exits"]
		for i in exits.size():
			arena.travel_to(String(course.name), i)
			await step(30)
			var feet: Vector3 = exits[i]
			var body: Vector3 = arena.player.global_position
			var where := "%s start %d at %s" % [course.name, i, feet]
			assert_true(arena.player.grounded, "%s: not standing" % where)
			assert_almost_eq(Vector2(body.x, body.z), Vector2(feet.x, feet.z), Vector2(0.3, 0.3), "%s: moved off" % where)
			assert_almost_eq(body.y - arena.player.standing_height() * 0.5, feet.y, 0.15, "%s: wrong height" % where)

func _signatures(node: Node, root: Node) -> PackedStringArray:
	var out := PackedStringArray()
	out.append(_signature(node, root))
	for child in node.get_children():
		out.append_array(_signatures(child, root))
	return out

func _signature(node: Node, root: Node) -> String:
	var parts := PackedStringArray()
	parts.append(String(root.get_path_to(node)))
	parts.append(node.get_class())
	var script: Variant = node.get_script()
	parts.append("script=%s" % (script.resource_path if script != null else "none"))
	var groups := PackedStringArray()
	for group in node.get_groups():
		if not String(group).begins_with("_"):
			groups.append(String(group))
	groups.sort()
	parts.append("groups=%s" % ",".join(groups))
	for key in node.get_meta_list():
		parts.append("meta.%s=%s" % [key, _value(node.get_meta(key))])
	if node is Node3D:
		var t: Transform3D = (node as Node3D).transform
		parts.append("xform=%s" % _value(t))
	if node is MeshInstance3D:
		var mesh := (node as MeshInstance3D).mesh
		parts.append(_mesh(mesh))
		parts.append(_material((node as MeshInstance3D).material_override))
	if node is CollisionShape3D:
		parts.append(_shape((node as CollisionShape3D).shape))
	if node is Label3D:
		var label := node as Label3D
		parts.append("label=%s size=%d px=%s colour=%s" % [label.text, label.font_size, _f(label.pixel_size), _value(label.modulate)])
	if node is Path3D:
		var curve := (node as Path3D).curve
		var points := PackedStringArray()
		for i in curve.point_count:
			points.append(_value(curve.get_point_position(i)))
		parts.append("curve=%s" % "".join(points))
	if node is InterestLine:
		var line := node as InterestLine
		parts.append("kind=%d reach=%s narrow=%s" % [line.kind, _f(line.reach_radius), line.narrow_space])
	for property in ["display_name", "index", "damage", "interval", "refresh_interval"]:
		if property in node:
			parts.append("%s=%s" % [property, _value(node.get(property))])
	return "  ".join(parts)

func _mesh(mesh: Mesh) -> String:
	if mesh is BoxMesh:
		return "BoxMesh%s" % _value((mesh as BoxMesh).size)
	if mesh is CylinderMesh:
		var c := mesh as CylinderMesh
		return "CylinderMesh(r=%s h=%s)" % [_f(c.top_radius), _f(c.height)]
	if mesh is QuadMesh:
		return "QuadMesh%s" % _value((mesh as QuadMesh).size)
	if mesh is PlaneMesh:
		return "PlaneMesh%s" % _value((mesh as PlaneMesh).size)
	return "mesh=%s" % (mesh.get_class() if mesh != null else "none")

func _shape(shape: Shape3D) -> String:
	if shape is BoxShape3D:
		return "BoxShape%s" % _value((shape as BoxShape3D).size)
	if shape is CylinderShape3D:
		var c := shape as CylinderShape3D
		return "CylinderShape(r=%s h=%s)" % [_f(c.radius), _f(c.height)]
	if shape is ConvexPolygonShape3D:
		var hull := shape as ConvexPolygonShape3D
		return "ConvexPolygonShape(margin=%s points=%s)" % [_f(hull.margin), _value(Array(hull.points))]
	return "shape=%s" % (shape.get_class() if shape != null else "none")

func _material(material: Material) -> String:
	if material is ShaderMaterial:
		return "grid%s" % _value((material as ShaderMaterial).get_shader_parameter("base_color"))
	if material is StandardMaterial3D:
		var m := material as StandardMaterial3D
		return "albedo%s shading=%d" % [_value(m.albedo_color), m.shading_mode]
	return "material=%s" % (material.get_class() if material != null else "none")

func _f(value: float) -> String:
	var quantised: float = roundf(value / TOLERANCE) * TOLERANCE
	if quantised == 0.0:
		quantised = 0.0
	return "%.4f" % quantised

## Any metadata value, with every float quantised.
func _value(value: Variant) -> String:
	match typeof(value):
		TYPE_FLOAT:
			return _f(value)
		TYPE_VECTOR3:
			var v: Vector3 = value
			return "(%s,%s,%s)" % [_f(v.x), _f(v.y), _f(v.z)]
		TYPE_VECTOR2:
			var v2: Vector2 = value
			return "(%s,%s)" % [_f(v2.x), _f(v2.y)]
		TYPE_COLOR:
			var c: Color = value
			return "(%s,%s,%s,%s)" % [_f(c.r), _f(c.g), _f(c.b), _f(c.a)]
		TYPE_TRANSFORM3D:
			var t: Transform3D = value
			return "[%s|%s|%s|%s]" % [_value(t.basis.x), _value(t.basis.y), _value(t.basis.z), _value(t.origin)]
		TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var items := PackedStringArray()
			for item in value:
				items.append(_value(item))
			return "[%s]" % ",".join(items)
		TYPE_DICTIONARY:
			var d: Dictionary = value
			# Keyed by text: a literal's keys and an assigned key can differ in
			# type (String, StringName), and sort() orders by type first.
			var items := PackedStringArray()
			for key in d:
				items.append("%s:%s" % [key, _value(d[key])])
			items.sort()
			return "{%s}" % ",".join(items)
		_:
			return str(value)
