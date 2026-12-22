class_name DfIntoGrabMoveConfig
extends DfMoveConfig

# dfgk into-grab-move.ts IntoGrabMoveConfig, read by DfIntoGrabMove.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["min_wall_height", "ledge_max_height", "max_reach_distance", "side_reach", "probe_lift"])

## PKG align_speed (IntoGrabAlignSpeed): the speed the body is carried to the
## hang at after contact, m/s. The reach's length falls out of the distance.
@export var align_speed := 3.0
## PKG arrive_distance: how near the hang counts as there, metres.
@export var arrive_distance := 0.02
## PKG max_reach_distance: how near the WALL (axis to face, horizontally) must
## already be for a reach to start, metres. DO NOT widen it toward
## ledge_find_distance: the reach then reads as a magnet across open air.
@export var max_reach_distance := 0.8
## PKG max_duration: seconds the approach, and again the carry, may take before
## the reach gives up and falls.
@export var max_duration := 1.5
## Not dfgk's: a bar the body will fly to within this many seconds is waited for,
## and no edge on the way to it is taken.
@export var bar_ahead_time := 0.6
## PKG: the hang's crown above the lip, metres. PKG places the eye
## eye_below_ledge 0.05 under the lip, with eye_height 0.76 above a 0.9 m half
## body, so the crown is 0.9 - 0.76 - 0.05 above it.
@export var crown_above_lip := 0.09
## PKG: how far the hanging body reaches into the face, metres. PKG hangs the
## axis ledge_back_offset 0.45 from an edge LEDGE_ANCHOR_MARGIN 0.1 past the
## face, with a 0.4 radius. The hang overlaps the ledge on purpose; the
## collision is off while it does.
@export var face_overlap := 0.05
## PKG, mirrors grab.min_wall_height: the lowest top, above the feet, taken hold
## of rather than vaulted, metres.
@export var min_wall_height := 1.8
## PKG, mirrors grab.ledge_max_height: the highest top above the feet still
## reached for, metres.
@export var ledge_max_height := 2.8
## PKG, mirrors grab.ledge_find_distance: how far ahead the column looks for a
## face, metres. Not how far the body is hauled.
@export var ledge_find_distance := 3.5
## How far to either side of the axis a ledge the axis misses is looked for,
## metres. Not dfgk's: ME sweeps the body's own box for one, 0.3 either side.
@export var side_reach := 0.3
## PKG, mirrors grab.shimmy_probe_lift: how far above the top the safe-zone
## probe starts, metres.
@export var probe_lift := 0.3
## PKG, mirrors grab.shimmy_edge_tolerance: how far the top beside may differ in
## height and be the same ledge, metres.
@export var edge_tolerance := 0.15

func _init() -> void:
	# A reach that gives up hands back to Falling, which asks the grab question
	# before its landing question; without this the body goes straight back
	# into the reach it abandoned.
	redo_move_time = 0.3
	# Legs busy, being carried to the ledge.
	allows_turn = false
	# Set in PKG, and read by nothing there either: the reach asks no
	# affordances.
	check_for_vault_over = true
