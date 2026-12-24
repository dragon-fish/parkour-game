class_name DfWallRunMoveConfig
extends DfMoveConfig

# dfgk wall-run-move.ts WallRunMoveConfig, read by DfWallRunMove.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["side_ray_height", "foot_contact_height", "initial_height", "min_wall_height", "alongside_min_rise"])

## ME: seconds the turn key takes to bring the view round to face off the wall.
@export var turn_out_time := 0.15

# --- entry ---

## PKG wall_running_min_speed: horizontal speed needed to attach AND to stay
## attached, m/s. A run carries speed, never creates it.
@export var min_speed := 2.0
## Not dfgk's: the facing's least angle off head-on at which a wall AHEAD is run
## on, radians. ME WallRunningForwardMaxStartAngle, 57 degrees, is measured from
## the wall's PLANE, so it is 33 from head-on: where the wall climb's cone ends.
## DO NOT leave a gap between the two: a wall in it answers to nothing.
@export var ahead_min_incidence := deg_to_rad(33.0)
## Not dfgk's: how far ahead along the facing that wall is looked for, metres.
## The body must still be within check_distance of its plane to attach.
@export var ahead_reach := 1.0
## ME WallRunningMinWallHeight: how high a wall must stand, metres: one ahead
## above the feet, one beside above the ground jumped from. Lower ones are the
## vault's and the grab's.
@export var min_wall_height := 1.92
## Dial: going into a wall by less than this is going alongside it, radians.
@export var alongside_angle := deg_to_rad(6.0)
## Dial: how far a jump made alongside a wall rises before it may run on it, metres.
@export var alongside_min_rise := 0.6
## PKG wall_running_forward_check_distance: reach of the side rays and of the
## tracking ray, from the axis, metres.
@export var check_distance := 0.5
## PKG WallLeft/WallRight height (0.2 above the standing centre): the side
## rays' height above the feet, metres.
@export var side_ray_height := 1.1
## PKG WALL_CONTACT_FOOT_MARGIN: the tracking ray's height above the feet,
## metres. DO NOT raise it to the chest: the run would end with a body-length
## of wall still under the feet. Where the feet have no wall, side_ray_height is
## asked as well.
@export var foot_contact_height := 0.15

# --- the run ---

## ME WallRun.StartMove: the least speed a run that is still rising begins at, m/s.
@export var begin_speed_min := 3.0
## PKG wall_running_horisontal_initial_z_height: how high above the ground it
## took off from a run peaks, metres. Measured from the GROUND, not from the
## contact point.
@export var initial_height := 1.7
## PKG wall_running_velocity_stop_limit: the run lets go once sinking faster
## than this, m/s (negative).
@export var sink_limit := -5.0
## PKG wall_gravity_scale_rising: share of gravity while rising.
@export var gravity_scale_rising := 0.49
## PKG wall_gravity_scale_falling: share of gravity while sinking.
@export var gravity_scale_falling := 0.32
## ME physWallRunning: after each tick's travel the body is pushed this far
## toward the wall and stops against it, metres. It is what holds a run on a
## wall that curves away. DO NOT turn it into a velocity into the wall: at
## running speed a pull of that kind cannot follow a convex wall, and the run
## flies off it.
@export var stick_reach := 0.37

# --- same-wall lockout ---

## PKG same_wall_lockout: seconds after leaving a wall that it refuses a run on
## the same side, armed every tick of the run.
@export var same_wall_lockout := 1.0
## PKG same_wall_angle: walls whose normals are within this are the same wall,
## radians.
@export var same_wall_angle := deg_to_rad(20.0)

# --- the view ---

## PKG min_look_constraint.y (-16384 units) with max 0, absolute and
## mirror_yaw_by_wall_side: the view may turn from straight along the wall, in
## the direction of travel, up to this many degrees AWAY from the wall, and not
## at all into it. One-sided: DO NOT make it a fan either side of the wall's
## line, and DO NOT centre it on the facing at attach.
@export var look_yaw_span_deg := 90.0
## PKG min/max_look_constraint.x (13000 units): how far, degrees, the view may
## pitch up or down on the wall.
@export var look_pitch_half_span_deg := 71.4
## PKG view_assist: the share of a curved wall's turn the view is carried
## through, 0 to 1. Short of 1 on purpose: the run guides the eyes, it does not
## steer them.
@export var view_assist := 0.6
## PKG fan_track_speed: how fast the run's line closes on the wall's tangent,
## per second (the share of the difference taken each second).
@export var line_track_speed := 6.0
## Dial: a tick that leaves less than this share of the run's speed is a body
## stopped, and the run takes the loss.
@export var blocked_share := 0.5

# --- the kick (PKG's wallrun_jump config, read only by this move) ---

## ME WallRunningPushAwaySpeedNoob: push off the wall with the view along it, m/s.
@export var push_away_speed := 1.2
## ME WallRunningPushAwaySpeedProAdd: added as the view turns to face away from
## the wall, m/s.
@export var push_away_pro_add := 4.0
## ME WallRunningPushForwardSpeedMin: share of the along-wall speed kept with the
## view square off the wall.
@export var push_forward_min := 0.1
## ME WallRunningJumpOffZHeightForward: rise of the kick with the view along the
## wall, metres.
@export var jump_off_height := 1.0
## ME WallRunningJumpOffZHeightMaxAddTurned: rise added as the view turns away
## from the wall, metres.
@export var jump_off_height_add := 0.6

func _init() -> void:
	# PKG redo_move_time: blind to WHICH wall; the short guard against a run
	# flickering off and back on.
	redo_move_time = 0.15
	# A kick off the wall counts its fall from where it left.
	fall_counts_from_exit = true
	allows_turn = false
	# ME WallRunningHorisontalFriction: share of the horizontal speed shed per
	# second on the wall.
	friction_modifier = 0.05
