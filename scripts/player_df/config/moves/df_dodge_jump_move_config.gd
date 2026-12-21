class_name DfDodgeJumpMoveConfig
extends DfMoveConfig

# dfgk dodge-jump-move.ts DodgeJumpMoveConfig. The move itself is a later task.
# The affordance flags stay false: a dodge reaches for nothing. DO NOT set
# check_for_grab etc. to make it "feel like a jump".

## PKG base_jump_z: upward speed of the hop, m/s; half an ordinary jump's.
@export var base_jump_z := 3.0
## PKG jump_add_xy: sideways speed added once at take-off, m/s.
@export var jump_add_xy := 6.0
## PKG inertia_conservation: share of the horizontal velocity kept into the
## dodge, before jump_add_xy is added. DO NOT make it 0.
@export var inertia_conservation := 0.3
## PKG strafe_threshold: how far the RAW strafe axis must be pushed. On the axis,
## not on the normalised move vector: a keyboard diagonal (W+A) pushes the axis
## full-scale and dodges, and must keep doing so.
@export var strafe_threshold := 0.99
## PKG, mirrors jump.enter_to_falling_z_speed: the hop becomes a fall once coming
## down this fast, m/s.
@export var enter_to_falling_z_speed := -2.0

func _init() -> void:
	# A dodge cannot be chained; one pressed inside this is a plain jump.
	redo_move_time = 0.5
	# The only turn in the air is a jump's.
	allows_turn = false
