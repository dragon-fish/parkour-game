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
## The deck a ladder is left onto at the top: how far over and under the ladder's
## own top it may be, and how far behind it the body may come to stand, metres.
@export var deck_over := 0.9
## Over the top by more than this it has to go on a body's width further in: a
## roof, not the rim of something on the wall a pipe goes up.
@export var deck_over_rim := 0.5
@export var deck_under := 1.7
@export var deck_reach := 0.95
## Seconds of climbing off onto a deck a body's height over the feet; and the
## least of them for one that is nearer.
@export var deck_time := 0.9
@export var deck_time_min := 0.45
## m/s along a ladder at full stick.
@export var climb_speed := 1.8
## m/s along a beam at full stick.
@export var balance_speed := 1.7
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
## m/s along the arc's tangent at release.
@export var swing_exit_speed := 6.0
## On trial: a jump lets go by PKG's rule. Any time the body swings forward
## faster than `swing_pkg_omega` rad/s, or up to `swing_pkg_grace` seconds after,
## it leaves at the one angle (degrees) and swing_exit_speed, with no aid.
## `swing_pkg_bar_range` metres, not PKG's, flies it to another bar that near; 0
## is none. Off, the angle and the aid come from the dials after these.
@export var swing_pkg_launch := true
@export var swing_pkg_angle := 45.0
@export var swing_pkg_omega := 0.8
@export var swing_pkg_grace := 0.35
@export var swing_pkg_bar_range := 0.0
## Not dfgk's: degrees the launch is held between, whatever the swing's own angle.
## The tangent itself goes up and nowhere at the top of a swing, and out and down
## near its bottom, and leaves a few frames that carry the body anywhere.
@export var swing_launch_min := 30.0
@export var swing_launch_max := 45.0
## Not dfgk's: how far ahead of the bar the next hold is looked for, metres. DO
## NOT take ME's 6 m: the tutorial's pipes stand 6.8 m from their bar.
@export var swing_aim_range := 8.0
## Not dfgk's: how far to either side of straight ahead a ladder may stand,
## degrees. Of several, the one nearest the view is taken.
@export var swing_ladder_angle := 25.0
## Metres a release may miss a ledge by and still be steered onto it, and the
## most speed that may add, m/s; 0 for no help.
@export var swing_grab_margin := 1.2
@export var swing_grab_push := 2.5
## Not dfgk's: seconds a jump pressed too early in a forward swing is kept for.
@export var swing_jump_wait := 0.5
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
