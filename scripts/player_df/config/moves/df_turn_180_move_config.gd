class_name DfTurn180MoveConfig
extends DfMoveConfig

# dfgk turn-180-move.ts Turn180MoveConfig, read by DfTurn180Move.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["ray_above_centre"])

## PKG min/max_look_constraint yaw (absolute): how far the view may be off the
## turned-to heading once the sweep is done, radians.
@export var look_yaw_half_span := deg_to_rad(55.0)
## PKG turn_time: how long a turn on the ground takes, seconds. Also the
## mid-air turn's.
@export var turn_time := 0.3
## PKG wall_turn_time: how long the view takes to come round off a wall, seconds.
@export var wall_turn_time := 0.5

# --- finding the wall (PKG's find_wall, both probes along the facing) ---

## PKG WALL_AHEAD_CHEST_Y, and WallLeft/WallRight's offset: both rays' height
## above the STANDING body's centre, metres.
@export var ray_above_centre := 0.2
## PKG, mirrors wall_climb.check_distance: reach of the ray ahead from the axis,
## metres.
@export var ahead_reach := 0.6
## PKG, mirrors wall_run.wall_running_forward_check_distance: reach of the side
## rays from the axis, metres.
@export var side_reach := 0.5

# --- off a wall ---

## ME JumpTimeWindow: seconds from the key in which a jump kicks off the wall.
@export var kick_window := 0.6
## Seconds from a climb's kick in which no wall is climbed or run on.
## [ME:CONFIRMED decompile] TdMove_WallClimb180TurnJump clears bCheckForWallClimb,
## which gates both, for its whole 0.7 s, and the Falling it ends in asks for
## neither. It has to outlast the Jump the kick goes into (0.7 s of it), which
## takes hold of a wall to its last tick. DO NOT shorten it or count it from
## the key: between two walls a few metres apart, climb, turn and kick then go up
## for ever, and a kick past a side wall ends in a run along it.
@export var climb_walls_off := 0.8
## PKG wall_kick_speed_out: the kick off a wall BESIDE, straight out along its
## normal, m/s.
@export var wall_kick_speed_out := 3.0
## PKG wall_kick_speed_up: the same kick's upward speed, m/s.
@export var wall_kick_speed_up := 5.8
## PKG climb_jump_push_away_speed: the kick off a wall AHEAD (a climb's turn),
## out along its normal, m/s.
@export var climb_jump_push_away_speed := 4.0
## PKG climb_jump_off_z_height: that kick's rise, metres, launched at
## sqrt(2 g h). DO NOT read it as a speed.
@export var climb_jump_off_height := 2.5

# --- on the ground ---

## PKG slowdown_time: seconds over which a ground turn bleeds the entry speed to
## nothing. DO NOT keep the speed outright.
@export var slowdown_time := 0.3
## PKG speed_keep_ceiling: the most speed a ground turn leaves in the sprint
## budget to recover to quickly, m/s.
@export var speed_keep_ceiling := 5.28

func _init() -> void:
	# Covers the mid-air turn too, which in PKG had none.
	redo_move_time = 0.5
	# Already turning; the key again is nothing.
	allows_turn = false
	# Nothing here walks the body by the speed model, so nothing reads it.
	friction_modifier = 0.3
