class_name DfLandingConfig
extends Resource

# dfgk config.ts LandingConfig. Provenance words as in DfBodyConfig.

## PKG skill_roll_landing_height: a fall of at least this, metres, can be rolled
## out of.
@export var skill_roll_height := 2.0
## PKG soft_landing_height: from here a landing is shown as heavier. Changes
## nothing the body does.
@export var soft_height := 3.0
## ME: a fall of at least this, metres, is a hard landing: unrolled, it takes
## all the body's speed.
@export var hard_height := 5.3
## PKG falling_uncontrolled_height: past this, control is lost in the air.
@export var uncontrolled_height := 10.0
## ME: landing from a jump, the horizontal speed is capped at the speed the jump
## was taken at less this, m/s. It is what a jump costs: without it, hopping
## outruns the acceleration curve. ME takes 0.65; less here, so that a jump in
## the middle of a run does not break its flow. A dial.
@export var speed_reduction := 0.4
