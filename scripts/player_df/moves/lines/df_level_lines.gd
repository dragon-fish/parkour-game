class_name DfLevelLines
extends RefCounted

## Metres to either side of a cable, below it and above it, that the middle of a
## body may be in to catch it. [ME:DERIVED] the medians of the 21 cables' volumes;
## a line stamped with CORRIDOR_META has its own (0.6 to 2.2, 1.6 to 4.8, 0.1 to
## 2.1), which is how a level says a cable is to be jumped for from well below.
const CABLE_CORRIDOR := Vector3(1.3, 2.9, 1.1)
## The collision layer of a ladder's own model, which stops a body walking into it
## and nothing asked by one climbing it: DfLadderMove. The ME port sees no such
## layer and passes through, as it was built to.
const LADDER_LAYER := 1 << 23
## Set by the ME importer: ShellBuilder.corridor_of().
const CORRIDOR_META := &"line_corridor"
## How far under a ladder's or a pipe's own foot the original's volume begins,
## metres: ShellBuilder.drop_of(). None without one.
const DROP_META := &"line_drop"

# The interest lines a PKG level supplies, as dfgk InterestLine records for
# DfLines. Kept apart from DfLines so the mod itself (and the parity harness,
# which runs it outside any level) does not depend on the level scripts.
#
# WHAT IS READ:
#   - A Node3D in DfLevelData.GROUP_LINES with a DfLevelData.META_LINE record:
#     dfgk's InterestLine as it is (the df arena's shape, see DfLevelData).
#   - PKG's own InterestLine node (scripts/level/interest_line.gd), mapped:
#       kind       ZIPLINE zipline, SWING swing, BALANCE balance, LADDER ladder,
#                  LEDGE_WALK ledge.
#       points     the curve tessellated into a polyline, in world space; exact
#                  for straight runs. A ladder's are sorted bottom to top, as
#                  dfgk requires. A cable keeps its curve order (travel order
#                  in both projects); the ME player hangs its hands on the
#                  cable itself, as dfgk's points are where the hands hang.
#       front      a ladder's front() (the side climbed from, dfgk's front); a
#                  ledge's front() REVERSED, since PKG's points at the wall and
#                  dfgk's points out of it. Other kinds do not read front.
#       narrowSpace  narrow_space, ledges only.
#       followsFloor  set on every balance and ledge: the original's lines run
#                  0.2 to 0.4 m from the wall and up to 0.4 m off the floor.
#       Not carried: reach_radius (tuned for the ME player's own reach test,
#       e.g. 2.4 m on a cable against dfgk's 1.15; dfgk's per-kind default is
#       used), pipe, can_exit_at_top and tag (dfgk's lines have no such
#       properties).
#     An InterestLine whose parent carries a META_LINE record is that record's
#     ME twin (the df arena builds both) and is skipped.
#   - Only lines that are in the world: a line under a node taken out of
#     processing (DfArena's unselected courses) is not read, as dfgk's level
#     only lists the lines of the groups it has streamed in.

## The lines of the level in `tree`, as dfgk InterestLine records. `cache` maps
## an ME InterestLine node to the record made from it, so reading the level
## again hands back the same record (and refresh() keeps its path).
static func read(tree: SceneTree, cache: Dictionary = {}) -> Array:
	var out: Array = []
	for node: Node in tree.get_nodes_in_group(DfLevelData.GROUP_LINES):
		if node.has_meta(DfLevelData.META_LINE) and node.can_process():
			out.append(node.get_meta(DfLevelData.META_LINE))
	for node: Node in tree.get_nodes_in_group(&"interest_lines"):
		if not node is InterestLine or not node.can_process():
			continue
		var parent := node.get_parent()
		if parent != null and parent.has_meta(DfLevelData.META_LINE):
			continue
		# A streamed level stamps its lines after the player first reads them.
		if not cache.has(node) or cache[node].get("volume") != _volume_of(node):
			var record := from_interest_line(node)
			if record.is_empty():
				continue
			cache[node] = record
		out.append(cache[node])
	return out

## A PKG InterestLine as a dfgk record (see the header for the mapping); empty
## when it has no usable curve.
static func from_interest_line(line: InterestLine) -> Dictionary:
	if line.curve == null or line.curve.point_count < 2:
		return {}
	var kinds := {
		InterestLine.Kind.ZIPLINE: "zipline", InterestLine.Kind.SWING: "swing",
		InterestLine.Kind.BALANCE: "balance", InterestLine.Kind.LADDER: "ladder",
		InterestLine.Kind.LEDGE_WALK: "ledge",
	}
	var kind: String = kinds[line.kind]
	var points: Array = []
	for local: Vector3 in line.curve.tessellate():
		points.append(line.global_transform * local)
	if kind == "ladder":
		points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
	var record := {kind = kind, points = points, volume = _volume_of(line)}
	if kind == "zipline":
		record["corridor"] = line.get_meta(CORRIDOR_META, CABLE_CORRIDOR)
	if kind == "ladder":
		record["front"] = line.front()
		record["pipe"] = line.pipe
		record["drop"] = line.get_meta(DROP_META, 0.0)
		record["modelOut"] = line.model_out
	elif kind == "ledge":
		record["front"] = -line.front()
		if line.narrow_space:
			record["narrowSpace"] = true
	if kind == "ledge" or kind == "balance":
		record["followsFloor"] = true
	return record

static func _volume_of(line: Node) -> Array:
	# DO NOT ask get_meta() with null for a default: to it that is no default, and
	# every line without the mark is an error in the log each time a stretch loads.
	return [
		line.get_meta(CORRIDOR_META) if line.has_meta(CORRIDOR_META) else null,
		line.get_meta(DROP_META) if line.has_meta(DROP_META) else null,
	]
