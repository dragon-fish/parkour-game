class_name DfSpringBoardMoveConfig
extends DfMoveConfig

# dfgk spring-board-move.ts SpringBoardMoveConfig. The move itself is a later
# task; DfSpringBoardQuery already reads these.

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["plant_1_height", "plant_2_min_height", "plant_2_max_height",
		"plant_height_tolerance", "plant_spacing", "plant_spacing_tolerance", "plant_reach"])

## PKG jump_z: vertical speed of the throw, m/s.
@export var jump_z := 9.5
## PKG xy_add: added to the horizontal speed the body arrived with, m/s.
## Negative: height is bought with speed.
@export var xy_add := -1.0
## PKG xy_min: the throw's horizontal speed never drops below this, m/s; also
## the walk-up's least speed.
@export var xy_min := 4.0
## PKG plant_1_height: the first plant's height above the feet, metres.
@export var plant_1_height := 0.64
## PKG plant_spacing: horizontal distance from the first plant to the second, metres.
@export var plant_spacing := 1.12
## PKG plant_2_min_height / plant_2_max_height: the second plant's height above
## the feet, metres.
@export var plant_2_min_height := 0.8
@export var plant_2_max_height := 1.48
## PKG step_time_1 / step_time_2: seconds each of the two steps takes.
@export var step_time_1 := 0.2
@export var step_time_2 := 0.2
## PKG approach_angle_deg: half-width of the fan the line from plant 1 to plant
## 2 may lie in, degrees.
@export var approach_angle_deg := 53.0
## PKG trigger_distance: how far ahead of the feet the first plant may be for
## the press to mean a spring board, metres.
@export var trigger_distance := 2.4
## PKG plant_sample_step: spacing of the samples looking for the first plant, metres.
@export var plant_sample_step := 0.1
## PKG plant_height_tolerance: either way on plant_1_height, and the least plant
## 2 stands above plant 1, metres.
@export var plant_height_tolerance := 0.2
## PKG plant_spacing_tolerance: either way on plant_spacing, metres.
@export var plant_spacing_tolerance := 0.3
## PKG plant_probe_radius: the sphere dropped onto each candidate point, metres.
## A foot, so a pole thinner than the body counts.
@export var plant_probe_radius := 0.12
## PKG plant_reach: how close the feet must come to plant 1, horizontally,
## before the first step, metres. Covers the body's radius (where a face stops
## it) plus the depth the plant sits in from that face. It is the only thing
## that ends the walk-up: DO NOT replace it with a stall detector, which fires
## on whatever blocks the body, a wall in front of the plant included, and arcs
## the body through it.
@export var plant_reach := 0.8
## PKG approach_timeout: seconds the walk-up may take before the move hands
## back to Walking.
@export var approach_timeout := 1.0
## PKG plant_arc_height: how far each step's path peaks above its higher end,
## metres. A difference of heights, so unchanged from PKG's centre path.
@export var plant_arc_height := 0.15
## PKG plant_arc_bias: the steps' control bias (0 hugs the destination, 1 rises
## first).
@export var plant_arc_bias := 0.6

func _init() -> void:
	allows_turn = false
	# The rise looks for all three. PKG's wall-climb flag gates the wall run too.
	check_for_grab = true
	check_for_vault_over = true
	check_for_wall_climb = true
	check_for_wall_run = true
	# The throw's rise offers a tuck as a jump's does. Read only once thrown.
	check_for_coil = true
