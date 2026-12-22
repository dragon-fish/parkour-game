class_name DfSpeedConfig
extends Resource

# dfgk config.ts SpeedConfig: the speed model's numbers (DfLocomotion).
# Provenance words as in DfBodyConfig.

## Makes this a body that only walks, never faster than `speed` on the ground or
## in the air. The three numbers move together: set one alone and another lets
## the body past it.
func walk_only(speed: float) -> void:
	ground_speed = speed
	max_base_velocity = speed
	sprint_input_threshold = INF

## ME top running speed, m/s (25.9 km/h). Also the hard cap on ground velocity.
@export var ground_speed := 7.2
## ME: the most acceleration input can ever ask for, m/s^2.
@export var accel_rate := 61.44
## ME: seconds of running -> speed, m/s, as (x seconds, y speed) knots. Running
## reads it backwards: the acceleration at a given speed is this curve's slope
## where it passes that speed.
@export var speed_curve: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(0.4, 4.0), Vector2(1.0, 5.2), Vector2(3.5, 6.5), Vector2(7.0, 7.2),
]
## ME: the speed a walk leans toward before any input scaling, m/s.
@export var min_base_velocity := 0.1
## ME: what walking and strafing settle at with no energy left, m/s (14.4 km/h).
@export var max_base_velocity := 4.0
## ME: how hard a walk closes the gap to its target speed, along the facing; 1/s.
@export var walk_accel_factor := 7.0
## ME: the same, across the facing.
@export var strafe_accel_factor := 10.0
## ME: how hard a run turns its velocity toward the input direction; 1/s.
@export var sprint_accel_factor := 30.0
## ME: seconds for a full energy budget to drain when walking dead sideways.
@export var energy_decel_time := 3.0
## ME: shapes the drain against how far the input is off straight ahead.
@export var energy_decel_exponent := 0.5
## ME: speed lost per unit of view turn in one tick while running.
@export var turn_decel_factor := 10.0
## ME: forward input above this, with speed already along it, runs rather than walks.
@export var sprint_input_threshold := 0.7
## Dial: what the walk key scales the input to. Under the sprint threshold, so it walks.
@export var walk_key_scale := 0.5

## ME GroundFriction: speed shed per second is a tenth of this times the speed.
@export var ground_friction := 8.0
## ME: braking, with no input, sheds 2 x friction x this per second.
@export var braking_friction_strength := 0.5
## ME: friction grows going up a slope and shrinks going down it:
## 1 + scale x sin(slope) x how squarely the slope is faced, kept within
## [min, max]. The acceleration only ever cancels the FLAT friction, so the
## difference is a drag uphill and a push downhill, in proportion to speed.
@export var upward_friction_scale := 1.1
@export var downward_friction_scale := 0.8
@export var min_friction_modifier := 0.4
@export var max_friction_modifier := 2.0
