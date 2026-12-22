class_name DfWallClimbMoveConfig
extends DfMoveConfig

# dfgk wall-climb-move.ts WallClimbMoveConfig, read by DfWallClimbMove.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["min_wall_height", "chest_above_centre", "climb_height", "climb_height_running"])

## PKG vertical_start_angle: widest incidence from head-on that kicks up,
## radians. Past it the wall is the wall run's.
@export var vertical_start_angle := deg_to_rad(33.0)
## PKG min_wall_height: the face must still be there this high above the feet,
## metres. Shorter is a vault or a grab.
@export var min_wall_height := 1.8
## PKG check_distance: reach of the forward rays from the body's axis, metres.
@export var check_distance := 0.6
## PKG WALL_AHEAD_CHEST_Y: the chest ray's height above the STANDING body's
## centre, metres.
@export var chest_above_centre := 0.2
## PKG gravity_scale: share of gravity the climb rises against. The gravity
## window is not read.
@export var gravity_scale := 0.5
## PKG horizontal_friction: horizontal speed bled away while climbing, m/s^2.
@export var horizontal_friction := 6.0
## PKG climb_height: how far above the contact point a climb with no run-up
## ends, metres.
@export var climb_height := 1.3
## PKG climb_height_running: the same at `run_speed_limit`; linear between.
@export var climb_height_running := 1.47
## PKG rise_speed_bonus: upward speed a full run-up adds to the derived base, m/s.
@export var rise_speed_bonus := 1.0
## PKG run_speed_limit: horizontal speed at which a run-up has earned all it
## can, m/s.
@export var run_speed_limit := 6.5
## PKG max_drift: horizontal distance from the contact point past which the
## climb lets go, metres.
@export var max_drift := 1.2
## PKG wall_stick_force: velocity added toward the wall each PKG tick, m/s.
## Applied scaled by dt / PKG_TICK so it is the same pull at any tick rate; DO
## NOT apply it unscaled per tick.
@export var wall_stick_force := 0.5
## Not dfgk's: jump with a strafe key past `side_jump_stick`, on the climb, goes
## off to that side: up and aside at these speeds, m/s. [ME:CONFIRMED decompile]
## TdMove_WallClimbDodgeJump.
@export var side_jump_stick := 0.8
@export var side_jump_up := 7.0
@export var side_jump_aside := 1.5
## Seconds the view takes to come round to that side.
@export var side_jump_turn_time := 0.25

func _init() -> void:
	# A fall off the wall counts from where it left.
	fall_counts_from_exit = true
	# A lip that comes within reach on the way up is caught, an obstacle vaulted.
	check_for_grab = true
	check_for_vault_over = true
	# No reader while the climb has the body: it never walks it.
	friction_modifier = 0.3
