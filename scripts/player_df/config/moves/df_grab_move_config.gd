class_name DfGrabMoveConfig
extends DfMoveConfig

# dfgk grab-move.ts GrabMoveConfig, read by DfGrabMove.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["min_wall_height", "ledge_max_height", "mantle_apex_above_top",
		"mantle_forward_offset", "top_probe_lift", "shimmy_probe_lift", "shimmy_body_half_width",
		"corner_probe_drop", "corner_probe_reach", "through_reach", "through_drop", "through_gap"])

## PKG min_wall_height (MinWallHeight 180 uu): the lowest top above the feet
## worth grabbing rather than vaulting, metres.
@export var min_wall_height := 1.8
## PKG ledge_max_height: the highest top above the feet that can still be
## grabbed, metres.
@export var ledge_max_height := 2.8
## PKG ledge_find_distance (LedgeFindDistance 350 uu): how far ahead the column
## looks for a face, metres.
@export var ledge_find_distance := 3.5

## PKG: the forward stick past which a hang pulls up (`input.move.y > 0.5`).
@export var pull_up_stick := 0.5
## PKG pull_up_angle_deg (GrabAllowedPullUpAngle): how far the view may be
## turned off the wall and still pull up, degrees. Past it the body hangs by
## one arm and cannot haul itself over anything.
@export var pull_up_angle_deg := 45.0
## Dial: seconds of pull-up before any rise. PKG's mantle_duration 1.3 was
## ClimbUp_2m's clip length.
@export var pull_up_time_base := 0.45
## Dial: seconds of pull-up per metre the footing climbs.
@export var pull_up_time_per_metre := 0.5
## PKG mantle_exit_speed: horizontal speed along the committed facing once on
## top, m/s.
@export var mantle_exit_speed := 2.0
## The exit speed goes the way the move keys point as the pull-up ends, and
## with none held the body stands still on top. Not PKG's, which always gives
## it along the facing committed at the start: a view turned on the way up then
## has the walk wrench the velocity round to the keys, and with no keys carry
## the body a step on for nothing -- either way a lurch the eye rides.
@export var mantle_exit_along_input := true
## PKG mantle_forward_offset: how far past the edge, along the committed facing,
## the feet come down, metres.
@export var mantle_forward_offset := 0.4
## Not dfgk's: a top that ends within this far of its face, metres, with a drop
## of more than a step behind it, is climbed OVER and not onto. ME's GrabPullUp
## looks for the floor 69 uu ahead of the hanging body's axis, about this far past
## the face. [ME:CONFIRMED decompile script TdMove_GrabPullUp.uc CanDoMove]
@export var heave_over_depth := 0.35
## Dial: air between the far face and the body let go past it, metres.
@export var heave_over_gap := 0.08
## Not dfgk's: with no room on the top itself, how far past the face a place to
## stand is looked for, and how far below the top it may be, metres.
@export var through_reach := 1.2
@export var through_drop := 1.6
## Dial: the least open air over the top the body is let through, metres.
@export var through_gap := 0.3
## Dial: how far above the top the rays that measure its depth start, metres.
@export var top_probe_lift := 0.3
## PKG mantle_apex_above_top: the body CENTRE's peak above the top, metres. As a
## footing it is this less half the standing height, which at PKG's 0.9 is level
## with the top: a rise, then forward.
@export var mantle_apex_above_top := 0.9
## PKG mantle_control_bias: the path's control point slid back toward the
## start; the body rises before it goes forward.
@export var mantle_control_bias := 0.7
## PKG mantle_path_ease: 1 is a steady pace along the path.
@export var mantle_path_ease := 1.0

## PKG jump_angle_deg (GrabAllowedJumpAngle 45): past this angle off the wall,
## jump pushes off the ledge instead of pulling up. Equal to pull_up_angle_deg
## on purpose: no band where both or neither fire.
@export var jump_angle_deg := 45.0
## PKG jump_speed: launch speed along the view, m/s. A jump is a jump: base_jump_z.
@export var jump_speed := 6.3
## PKG jump_speed_up (GrabJumpOffZHeight 160 uu read as a speed): upward speed
## added on top of the launch, m/s.
@export var jump_speed_up := 1.6
## PKG jump_min_pitch_deg: the lowest incline the launch leaves at, degrees; a
## view pitched higher launches higher.
@export var jump_min_pitch_deg := 45.0

## PKG shimmy_speed: hands along the ledge, m/s (measured 2.15 km/h in the original).
@export var shimmy_speed := 0.6
## PKG shimmy_deadzone: the strafe below which the hands stay put, 0..1.
@export var shimmy_deadzone := 0.3
## PKG shimmy_probe_lift: how far above the top the probe for the ledge beside
## starts, metres.
@export var shimmy_probe_lift := 0.3
## PKG shimmy_edge_tolerance: how far the top beside may differ in height and
## still be the same ledge, metres.
@export var shimmy_edge_tolerance := 0.15
## Not dfgk's: how wide a thing standing on the lip (a fence's post) the hands
## reach past, metres. The top has to go on beyond it.
@export var shimmy_gap := 0.3
## PKG shimmy_body_half_width: the hanging body's half-width toward the travel,
## metres. Wider than the body's own radius on purpose: the leading hand
## reaches past the shoulder. DO NOT replace it with the body radius.
@export var shimmy_body_half_width := 0.55
## PKG shimmy_grip_lift: how far above the top the hand-height probe runs, metres.
@export var shimmy_grip_lift := 0.06
## PKG shimmy_assist_angle_deg: how far the view may be turned off the wall and
## still have a strafe travel, degrees. Past it the turn is read as aiming a
## jump. Only the band is kept: PKG's narrowing of the view toward the wall
## while a strafe is held is not ported.
@export var shimmy_assist_angle_deg := 90.0

## The approach and final reach share the 1.6 s window with the pause
## before the next shimmy. Keep enough pause for the last hand to settle.
@export var corner_duration := 1.35
@export var corner_lockout := 0.25
## PKG corner_probe_drop: how far below the lip the face and corner probes
## fire, metres.
@export var corner_probe_drop := 0.3
## PKG corner_sweep: how far the corner path's control points go toward the
## hang lines' crossing, 0..1+.
@export var corner_sweep := 1.0
## PKG corner_probe_reach: how far past the corner the outside-corner probe
## looks back from, metres.
@export var corner_probe_reach := 0.6

## PKG min/max_look_constraint yaw: how far either side of looking square into
## the wall the view may turn while hanging, degrees. The owner's measured 170,
## not HangFree's 90.
@export var hang_look_yaw_deg := 170.0
## [ME:CONFIRMED decompile] TdMove_Grab / TdMove_Climb HandleMoveAction(Turn):
## seconds the turn key takes to bring the view round behind.
@export var look_behind_time := 0.2
## Dial: the view's floor while hanging, degrees. PKG keeps the view level until
## it is turned well off the wall; here it may look down from any angle. DO NOT
## bring the level floor back: not being able to glance at the drop while
## hanging was felt as the game holding the head.
@export var hang_pitch_min_deg := -70.0
## PKG max_look_constraint pitch (HangFree 16000 units): the view's ceiling
## while hanging, degrees.
@export var hang_pitch_max_deg := 87.9
## PKG pull_up_look_yaw_deg: FULL width of the view's yaw reach during the
## pull-up, degrees (a placeholder in PKG too).
@export var pull_up_look_yaw_deg := 175.0

## ME TdMove_Grab CanPullUp, bGrabFromHighZSpeed: seconds a catch that stopped a fall
## of landing.hard_height or more hangs with no input. DO NOT take the hard landing's
## 2 s for it.
@export var hard_catch_lockout := 1.0

func _init() -> void:
	# PKG redo_move_time: armed on every exit, and what IntoGrab's offer checks,
	# so a drop or a jump off does not re-grab the same ledge on the next tick.
	# PKG's own value, above the original's 0.15.
	redo_move_time = 0.45
	# Dropped, jumped off or climbed over, the fall counts from here.
	fall_counts_from_exit = true
	# Legs busy, hanging.
	allows_turn = false

## Hangs and ladders share the same view fan and launch rules.
func grip_limits(yaw_centre: float, moving: bool, pulling_up: bool) -> DfLookLimits:
	var half: float = pull_up_look_yaw_deg / 2.0 if pulling_up else (pull_up_angle_deg if moving else hang_look_yaw_deg)
	return DfLookLimits.yaw(yaw_centre, deg_to_rad(half)).with_pitch(
		deg_to_rad(hang_pitch_min_deg), deg_to_rad(hang_pitch_max_deg))

## ME HandleMoveAction(Turn): the turn key looks back over the shoulder, as far as
## the hang lets the view go; the body stays where it is. Over the right one, or
## the left when the view is already well round that way: from there the right
## would be a sweep across the whole wall.
func look_behind(character, wall_yaw: float) -> void:
	if not character.consume_buffered_turn():
		return
	var off := DfCharacter.wrap_angle(character.yaw - wall_yaw)
	var side := 1.0 if off > deg_to_rad(pull_up_angle_deg) else -1.0
	character.sweep_look(side * deg_to_rad(hang_look_yaw_deg) - off, look_behind_time)

## Preserve the into-wall component: it can carry the body over the lip.
func jump_velocity(forward: Vector3, view_pitch: float) -> Vector3:
	var elevation := maxf(view_pitch, deg_to_rad(jump_min_pitch_deg))
	var launch := forward * (cos(elevation) * jump_speed)
	launch.y = sin(elevation) * jump_speed + jump_speed_up
	return launch
