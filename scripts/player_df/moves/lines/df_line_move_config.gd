class_name DfLineMoveConfig
extends DfMoveConfig

# dfgk mods/lines/index.ts LineMoveConfig: every line move's numbers, shared by
# Ladder, Balance, LedgeWalk, Swing and Zipline.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["grip_height", "ladder_hands"])

## How far above the feet the hands hold a bar or a cable, metres.
@export var grip_height := 1.9
## How far above the feet the hands hold a ladder, metres.
@export var ladder_hands := 1.65
## How far off a ladder the body's axis hangs where its own half-width puts it in
## something, metres. [ME:CONFIRMED decompile 15 §15.12] a pipe's, 62 uu.
@export var ladder_stand_off := 0.62
## How much slimmer than it walks the body climbs, metres: the 0.6 m a hole in a
## deck round a ladder was cut for is 0.2 m less than this body.
@export var ladder_slimmer := 0.1
## The deck a ladder is left onto at the top: how far over and under the ladder's
## own top it may be, and how far behind it the body may come to stand, metres.
@export var deck_over := 0.9
## Over the top by more than this it has to go on a body's width further in: a
## roof, not the rim of something on the wall a pipe goes up.
@export var deck_over_rim := 0.5
@export var deck_under := 1.7
@export var deck_reach := 0.95
## Seconds of climbing off onto a deck, however little there is left to rise. DO
## NOT shorten it for a deck level with the feet, as under a ladder whose rails go
## on over it: the top of a ladder is meant to cost time, which a jump off to the
## side saves. ME's takes 1.53 s, 0.9 s of them with the look held.
@export var deck_time := 1.0
## m/s along a ladder at full stick.
@export var climb_speed := 1.8
## Down held all the way slides, from this far over the end of the ladder:
## [ME:CONFIRMED TdMove_Climb] four steps, and half of gravity to pick up speed by.
@export var slide_from := 1.2
@export var slide_accel := 8.0
## What it is stopped by, at the end or on letting go of the key, m/s^2.
@export var slide_brake := 20.0
## m/s along a beam at full stick.
@export var balance_speed := 1.7
## Seconds a body leaning as far as it can holds on before it falls: back under
## `balance_rescue_lean` of that lean in time, it is saved. [ME:CONFIRMED TdMove_Balance]
## both; dfgk's falls at once. DO NOT take it out: a lean is seen late, and the
## fall then comes before the key that would have stopped it.
@export var balance_rescue_time := 0.8
@export var balance_rescue_lean := 0.9
## Degrees the view has to be turned off a beam, either way along it, for crouch
## to step off it. Not dfgk's, whose crouch always does; ME has no such step at all.
@export var balance_drop_yaw := 45.0
## Degrees the view turns to either side of the beam. [ME:CONFIRMED TdMove_Balance] the
## original's is 33. DO NOT bring it under balance_drop_yaw: crouch then never steps off.
@export var balance_look_yaw := 80.0
## m/s along a ledge at full stick.
@export var shuffle_speed := 1.2
## Seconds a ledge walker takes to turn between facing out and facing in.
@export var ledge_turn_time := 0.5
## Degrees the view may turn either side of the ledge's facing, facing out.
@export var ledge_eye_yaw := 54.93
## Degrees the view may turn either side of the facing a chase camera watches
## from, facing in.
@export var ledge_chase_yaw := 87.5
## The pendulum's length, metres. Only shapes the arc: the angular quantities
## below are in radians and seconds and do not depend on it.
@export var swing_length := 1.2
## Metres in from a bar's end the hands go, or its middle where it is short.
@export var swing_end_margin := 0.5
## Degrees the view may turn either side of the swing's forward.
@export var swing_look_yaw := 20.0
## Degrees the view may pitch up or down on a swing.
@export var swing_look_pitch := 12.0
## rad/s: the fastest a swing turns at the bottom, and the cap on the way out.
@export var swing_max_omega := 4.25
## rad/s^2 per radian of sin(angle).
@export var swing_gravity := 10.0
## 1/s.
@export var swing_damping := 0.8
## rad/s^2 the forward key adds along the swing.
@export var pump := 3.0
## A jump off a bar, PKG's: any time the body swings forward faster than
## `swing_exit_omega` rad/s, or up to `swing_exit_grace` seconds after, it leaves
## at this one speed (m/s) and angle (degrees). With another bar within
## `swing_bar_range` metres the angle may come down, no lower than
## `swing_exit_angle_min`, to reach it under what hangs over the way (not PKG's).
## Where no angle at that speed reaches it -- a bar well over or under this one --
## the speed gives too, by as little as does, between `swing_reach_speed_min` and
## `swing_reach_speed_max`, up to `swing_reach_angle`. ME flies the body to such a
## bar itself, as fast as 8 m/s. DO NOT make either follow the swing, or raise the
## speed where the plain launch reaches: the worst press still has to carry, and a
## body sped up reads as fired from a gun.
@export var swing_exit_speed := 6.0
@export var swing_exit_angle := 45.0
@export var swing_exit_angle_min := 10.0
@export var swing_reach_speed_min := 4.0
@export var swing_reach_speed_max := 8.0
@export var swing_reach_angle := 60.0
@export var swing_bar_range := 8.0
@export var swing_exit_omega := 0.8
@export var swing_exit_grace := 0.35
## Seconds a turn about the bar takes.
@export var swing_turn_time := 0.9
## Degrees the view may turn either side of a cable's heading.
@export var zip_look_yaw := 38.45
## Degrees the view may pitch below and above a cable's slope.
@export var zip_look_down := 30.0
@export var zip_look_up := 45.0
## m/s: the slowest a cable carries the body, and where it starts.
@export var zip_speed := 4.0
## m/s^2 on the flat; a slope adds or takes 4 m/s^2 per unit of its tangent's
## rise.
@export var zip_acceleration := 1.4

func _init() -> void:
	# Hands and feet are both on the line.
	allows_turn = false
	# Dropped or jumped off, the fall counts from here.
	fall_counts_from_exit = true
