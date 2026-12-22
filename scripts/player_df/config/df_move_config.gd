class_name DfMoveConfig
extends Resource

# dfgk packages/parkour/src/moves/move-config.ts: what every move's own config
# starts from. A move declares its numbers in a class that extends this one
# (config/moves/), and reads the single instance DfTraversalConfig.move() keeps
# for it. The defaults are PKG's MoveConfig. DO NOT add a field here for one
# move's benefit: it goes in that move's own config class.

## The body height every body length in a move's config is written for, metres.
const REFERENCE_HEIGHT := 1.8

## This config's numbers that are lengths of the BODY (a reach, a height
## measured against the body), by field name. They are written for a body of
## REFERENCE_HEIGHT and scaled once, when the config is made for a character of
## another height. A new field that is such a length is listed here by its
## move; one left out stays an adult's on a child. Speeds, times, angles and
## distances in the world are NOT body lengths.
func body_lengths() -> PackedStringArray:
	return PackedStringArray()

## Scales the body lengths by `k`. Called once by DfTraversalConfig; a config
## with lengths that are not plain fields overrides it.
func scale_body(k: float) -> void:
	for field in body_lengths():
		set(field, float(get(field)) * k)

## PKG redo_move_time: seconds after the move ends in which it cannot be
## entered again.
@export var redo_move_time := 0.0
## PKG fall_counts_from_exit: the fall is measured afresh from where this move
## lets go of the body.
@export var fall_counts_from_exit := false
## PKG allows_turn: the turn key may start a half turn out of this move.
@export var allows_turn := true
## PKG speed_modifier: scales the ground speed limit while the move walks the body.
@export var speed_modifier := 1.0
## PKG friction_modifier: scales braking friction while the move walks the body.
@export var friction_modifier := 1.0

# Which affordances the move looks for while it has the body in the air. This
# is how "a rising jump may start a wall climb, a fall may not" is said: as
# data on the move asking, not as a test inside the move asked. The names are
# DfAffordances' flags.

## PKG check_for_grab
@export var check_for_grab := false
## PKG check_for_vault_over
@export var check_for_vault_over := false
## PKG check_for_wall_climb
@export var check_for_wall_climb := false
## PKG reads check_for_wall_climb for the wall run as well; here it is a flag
## of its own.
@export var check_for_wall_run := false
## PKG check_for_coil
@export var check_for_coil := false
