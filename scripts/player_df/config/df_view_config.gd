class_name DfViewConfig
extends Resource

# dfgk config.ts ViewConfig. Provenance words as in DfBodyConfig.

## Eye above the feet, metres.
@export var eye_height := 1.66
## Radians per pixel of mouse travel. The settings page's sensitivity writes it.
@export var mouse_sensitivity := 0.0022
@export var pitch_limit_deg := 89.0
## ME TdMove.ConstrainAxis: a view outside a move's reach is brought back by its
## excess x dt / this, seconds. Never a snap. A wall run's boost lives in this
## lag: DO NOT shorten it to tidy the view up faster.
@export var look_limit_closing_time := 0.2
## Dial: degrees per second closed on top of that, so the last of the excess
## does not take for ever.
@export var look_limit_closing_deg := 30.0
## Vertical field of view, degrees, as Babylon's camera reads it and Godot's
## Camera3D (keep height) does. The settings page's FOV writes it.
@export var fov_base := 90.0
@export var fov_max := 105.0
## The speed at which the field of view is fully widened, m/s.
@export var fov_speed_ref := 7.2
@export var fov_lerp_speed := 6.0
## Dial: how fast the eye catches up after a step moved the body; 1/s, exponential.
@export var step_smooth_speed := 24.0
## Dial: metres the eye dips per metre fallen on landing, and the most it dips.
@export var landing_dip_per_metre := 0.06
@export var landing_dip_max := 0.45
## Dial: how fast the dip springs back; 1/s.
@export var landing_dip_recovery := 5.0
## Dial: how fast the eye follows the body getting shorter or taller; 1/s, exponential.
@export var crouch_eye_speed := 12.0
