class_name DfFallTracker
extends RefCounted

# dfgk packages/parkour/src/fall-tracker.ts (PKG's): how far below the point it
# left the ground the body is now, metres. What a landing is judged on.
#
# Measured from where the feet LEFT THE GROUND. DO NOT measure from the arc's
# apex, and do not start counting at some downward speed: either gives a jump
# on the spot a fall of its own height, and scores every ledge jumped off a jump
# deeper than it is.
#
# It is the CURRENT depth, not the deepest reached, and any declared ground
# contact resets it: height won back before touching down is not owed.

var fall_height := 0.0
var _launch_y := 0.0

## Measures afresh from `y`.
func reset(y: float) -> void:
	fall_height = 0.0
	_launch_y = y

func update(y: float) -> void:
	fall_height = maxf(0.0, _launch_y - y)
