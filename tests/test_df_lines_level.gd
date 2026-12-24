extends ParkourTest

# DfLevelLines: what a PKG level hands the lines mod.

func _interest_line(kind: InterestLine.Kind, points: Array, facing: Vector3) -> InterestLine:
	var line := InterestLine.new()
	line.kind = kind
	var curve := Curve3D.new()
	for point: Vector3 in points:
		curve.add_point(point)
	line.curve = curve
	line.basis = Basis.looking_at(facing, Vector3.UP)
	return line

func test_an_interest_line_maps_onto_dfgk_conventions() -> void:
	var level := Node3D.new()
	add_child_autofree(level)
	level.position = Vector3(10, 0, 0)
	# Authored top to bottom, facing the wall it is on (-Z), climbed from +Z.
	var ladder := _interest_line(InterestLine.Kind.LADDER, [Vector3(0, 4, 0), Vector3(0, 0, 0)], Vector3(0, 0, 1))
	# PKG's ledge front points AT the wall (-X here); dfgk's points out of it.
	var ledge := _interest_line(InterestLine.Kind.LEDGE_WALK, [Vector3(0, 1, 0), Vector3(0, 1, -5)], Vector3(-1, 0, 0))
	ledge.narrow_space = true
	level.add_child(ladder)
	level.add_child(ledge)
	var records := DfLevelLines.read(get_tree())
	assert_eq(records.size(), 2)
	var by_kind := {}
	for record: Dictionary in records:
		by_kind[record["kind"]] = record
	var l: Dictionary = by_kind["ladder"]
	assert_almost_eq((l["points"][0] as Vector3).distance_to(Vector3(10, 0, 0)), 0.0, 1e-4)
	assert_almost_eq((l["points"][1] as Vector3).distance_to(Vector3(10, 4, 0)), 0.0, 1e-4)
	assert_almost_eq((l["front"] as Vector3).distance_to(Vector3(0, 0, 1)), 0.0, 1e-4)
	var e: Dictionary = by_kind["ledge"]
	assert_almost_eq((e["front"] as Vector3).distance_to(Vector3(1, 0, 0)), 0.0, 1e-4)
	assert_true(e["narrowSpace"])
	assert_false(l.has("reach"), "dfgk's per-kind reach, not the ME tuning")
	for record: Dictionary in records:
		assert_true(DfLinePath.new(record).valid)

func test_a_reread_keeps_the_records_and_skips_twins_and_lines_out_of_the_world() -> void:
	var level := Node3D.new()
	add_child_autofree(level)
	var record := {kind = "balance", points = [Vector3(0, 1, 0), Vector3(0, 1, -4)]}
	var node := Node3D.new()
	node.set_meta(DfLevelData.META_LINE, record)
	node.add_to_group(DfLevelData.GROUP_LINES)
	node.add_child(_interest_line(InterestLine.Kind.BALANCE, record["points"], Vector3(0, 0, -1)))
	level.add_child(node)
	var mine := _interest_line(InterestLine.Kind.SWING, [Vector3(-1, 3, 0), Vector3(1, 3, 0)], Vector3(0, 0, -1))
	level.add_child(mine)
	var cache := {}
	var first := DfLevelLines.read(get_tree(), cache)
	var second := DfLevelLines.read(get_tree(), cache)
	assert_eq(first.size(), 2)
	for i in first.size():
		assert_true(is_same(first[i], second[i]), "the same record on a reread")
	level.process_mode = Node.PROCESS_MODE_DISABLED
	assert_eq(DfLevelLines.read(get_tree(), cache).size(), 0)

func test_a_cable_brings_its_own_corridor() -> void:
	var line := _interest_line(InterestLine.Kind.ZIPLINE, [Vector3(0, 9, 0), Vector3(0, 6, -20)], Vector3(0, 0, -1))
	add_child_autofree(line)
	assert_eq(DfLevelLines.from_interest_line(line)["corridor"], DfLevelLines.CABLE_CORRIDOR)
	# A cable that hangs under the straight box it is caught in: by the box, not by
	# how far under the cable the body is.
	line.position.x = 40.0
	line.set_meta(DfLevelLines.VOLUME_META, [[Plane(1, 0, 0, 1), Plane(-1, 0, 0, 1), Plane(0, 1, 0, 10), Plane(0, -1, 0, -7),
		Plane(0, 0, 1, 0), Plane(0, 0, -1, 20)]])
	var path := DfLinePath.new(DfLevelLines.from_interest_line(line))
	var w := DfWorld.make(self)
	var move := DfZiplineMove.new(w.character, [path])
	for case: Array in [[Vector3(40, 7.5, -4), true], [Vector3(40, 6.5, -4), false], [Vector3(41.5, 7.5, -4), true], [Vector3(42, 7.5, -4), false]]:
		var hands: Vector3 = case[0] + Vector3.UP * (move.line_cfg.grip_height - w.character.standing_height * 0.5)
		assert_eq(move._within(path, hands, path.at(path.nearest(hands))), case[1], str(case[0]))

func test_a_line_stamped_after_it_was_read_is_read_again() -> void:
	var line := _interest_line(InterestLine.Kind.LADDER, [Vector3(0, 0, 0), Vector3(0, 6, 0)], Vector3(0, 0, 1))
	add_child_autofree(line)
	var cache := {}
	var first := DfLevelLines.read(get_tree(), cache)
	assert_same(DfLevelLines.read(get_tree(), cache)[0], first[0], "a line nothing changed lost its record")
	line.set_meta(DfLevelLines.DROP_META, 0.4)
	assert_eq(DfLevelLines.read(get_tree(), cache)[0]["drop"], 0.4)
