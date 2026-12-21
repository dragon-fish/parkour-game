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
## Metres a release may miss a ledge by and still be steered onto it; 0 for no
## help.
@export var swing_grab_margin := 0.4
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
