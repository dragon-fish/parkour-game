class_name DfSpeedVaultMoveConfig
extends DfMoveConfig

# dfgk speed-vault-move.ts SpeedVaultMoveConfig and its vault tables, read by
# DfSpeedVaultMove.
#
# A ROW of a vault table (the original's TdMove_SpeedVault.VaultTypes, PKG's
# SpeedVaultConfig.variants). The first row whose bounds all admit the approach
# is the vault taken. Every key is always present:
#   name: String
#   min_height, max_height: float   PKG min_height / max_height: the top's
#                         height above the feet, metres.
#   onto: bool            PKG vault_onto: true for a row that may land on the
#                         obstacle. A row with false carries the body past it,
#                         and needs the query to have found the obstacle thin
#                         enough to be carried past. An onto row is admissible
#                         either way: a thin obstacle can be stood on as well
#                         as crossed.
#   min_speed_z, max_speed_z: float  vertical speed when it is met, m/s.
#   entry_speed_min, entry_speed_max: float  horizontal speed when it is met,
#                         m/s. Which rows an approach may trigger.
#   clamp_speed_min: float, clamp_speed_max: float or null   the horizontal
#                         speed the vault leaves with is held in this band,
#                         m/s. null is the ground speed limit (PKG's 7.2 there
#                         is PawnConfig.ground_speed).
#   speed_addition: float added to the arriving horizontal speed before the
#                         clamp, m/s.
#   duration: float       seconds the path takes; the original's VaultTimeUp +
#                         Over + Down.
#   max_distance_time: float  the vault commits once the face is this many
#                         SECONDS away at the current speed.
#
# The table, in two readings, to be compared by playing. ORDER IS SIGNIFICANT
# in both: the first row that admits the approach is taken.
#
# PKG is the hand-tuned one. Its step-up is for a slow approach only, and the
# hand-plant rows take everything from the same height up at a run. DO NOT start
# those at the waist: heights are from the feet, which rise with the jump, and a
# run that jumped a moment early then steps up onto what it should go over, which
# reads as catching a foot.
#
# ME is the original's table as transcribed: the hand-plant rows start at
# 0.64 m, need 4 m/s, leave with at least 4 m/s plus the bonus; the step-up is
# for an approach under 2 m/s only. Between 2 and 4 m/s nothing below 1.45 m is
# vaulted on the way up.
#
# Both end with the original's falling rescue (autostepuprightleg): a body
# already coming down whose feet are at most 0.48 m under the top is put on it,
# at 1 to 3 m/s. It is the price of jumping too early, so it is the slowest exit
# in the table and it has no entry speed gate: it exists for the run that fell
# short. It is the only row a falling body can match.

const VAULT_TABLES := {
	# Heights overlap on purpose (1.45..1.48): a fast rising approach there
	# gets the sweet spot.
	"PKG": [
		{name = "vault_over", min_height = 0.48, max_height = 1.48, onto = false,
			min_speed_z = 0.0, max_speed_z = 100.0, entry_speed_min = 4.0, entry_speed_max = INF,
			clamp_speed_min = 0.0, clamp_speed_max = null, speed_addition = 0.8, duration = 0.65, max_distance_time = 0.4},
		{name = "vault_onto", min_height = 0.48, max_height = 1.48, onto = true,
			min_speed_z = 0.0, max_speed_z = 100.0, entry_speed_min = 4.0, entry_speed_max = INF,
			clamp_speed_min = 0.0, clamp_speed_max = null, speed_addition = 0.8, duration = 0.65, max_distance_time = 0.4},
		{name = "vault_over_high", min_height = 1.45, max_height = 1.92, onto = false,
			min_speed_z = 0.5, max_speed_z = 100.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 2.0, clamp_speed_max = 4.0, speed_addition = 0.0, duration = 1.03, max_distance_time = 0.4},
		{name = "vault_onto_high", min_height = 1.45, max_height = 1.92, onto = true,
			min_speed_z = 0.5, max_speed_z = 100.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 2.0, clamp_speed_max = 4.0, speed_addition = 0.0, duration = 1.17, max_distance_time = 0.4},
		{name = "step_up_right_leg_88", min_height = 0.48, max_height = 1.48, onto = true,
			min_speed_z = 0.0, max_speed_z = 7.0, entry_speed_min = 0.0, entry_speed_max = 4.0,
			clamp_speed_min = 0.0, clamp_speed_max = 7.0, speed_addition = 0.0, duration = 0.65, max_distance_time = 0.4},
		# PKG auto_step_up_right_leg, except entry_speed 1..3: that gate kept a
		# running body, the one this row exists for, out of it.
		{name = "auto_step_up_right_leg", min_height = 0.0, max_height = 0.48, onto = true,
			min_speed_z = -6.0, max_speed_z = 0.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 0.0, clamp_speed_max = 3.0, speed_addition = 0.0, duration = 0.5, max_distance_time = 0.2},
	],
	"ME": [
		{name = "step_up_right_leg_88", min_height = 0.48, max_height = 1.48, onto = true,
			min_speed_z = 0.0, max_speed_z = 7.0, entry_speed_min = 0.0, entry_speed_max = 2.0,
			clamp_speed_min = 2.0, clamp_speed_max = 7.0, speed_addition = 0.0, duration = 0.65, max_distance_time = 0.4},
		{name = "vault_over", min_height = 0.64, max_height = 1.48, onto = false,
			min_speed_z = 0.0, max_speed_z = 100.0, entry_speed_min = 4.0, entry_speed_max = INF,
			clamp_speed_min = 4.0, clamp_speed_max = null, speed_addition = 0.8, duration = 0.65, max_distance_time = 0.4},
		{name = "vault_onto", min_height = 0.64, max_height = 1.48, onto = true,
			min_speed_z = 0.0, max_speed_z = 100.0, entry_speed_min = 4.0, entry_speed_max = INF,
			clamp_speed_min = 4.0, clamp_speed_max = null, speed_addition = 0.8, duration = 0.65, max_distance_time = 0.4},
		{name = "vault_over_high", min_height = 1.45, max_height = 1.92, onto = false,
			min_speed_z = 0.5, max_speed_z = 100.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 2.0, clamp_speed_max = 4.0, speed_addition = 0.0, duration = 1.03, max_distance_time = 0.4},
		{name = "vault_onto_high", min_height = 1.45, max_height = 1.92, onto = true,
			min_speed_z = 0.5, max_speed_z = 100.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 2.0, clamp_speed_max = 4.0, speed_addition = 0.0, duration = 1.17, max_distance_time = 0.4},
		# ME autostepuprightleg: MinHeight 0, MaxHeight 48, SpeedZ -600..0,
		# ClampSpeed 100..300, MaxDistanceTime 0.2, 0 + 0.3 + 0.2 s.
		{name = "auto_step_up_right_leg", min_height = 0.0, max_height = 0.48, onto = true,
			min_speed_z = -6.0, max_speed_z = 0.0, entry_speed_min = 0.0, entry_speed_max = INF,
			clamp_speed_min = 1.0, clamp_speed_max = 3.0, speed_addition = 0.0, duration = 0.5, max_distance_time = 0.2},
	],
}

func body_lengths() -> PackedStringArray:
	return PackedStringArray(["max_edge_above_feet", "surface_origin_height", "pass_height", "over_apex_above_top", "onto_apex_above_top"])

## PKG vault_reach: how far ahead of the axis the vault looks, metres.
@export var vault_reach := 1.4
## PKG max_edge_above_feet: the highest a face may reach above the feet and
## still be vaulted (hand reach), metres.
@export var max_edge_above_feet := 1.89
## PKG vault_over_probe_distance: how far past the top to look for a floor
## beyond, which tells over from onto, metres.
@export var over_probe_distance := 0.5
## Not dfgk's: how deep an obstacle a run carries the body past, metres, is
## `over_depth_time` seconds at its speed, within the two limits. ME's SpeedVault:
## the depth to the CENTRE of a body-wide box behind the obstacle is at most
## clamp(speed * 0.2, 60 uu, 180 uu), and a floor beyond that is under 64 uu
## lower is vaulted onto. DO NOT leave it at over_probe_distance alone: a run at a
## waist-high wall then stops on top of it and steps off.
## [ME:CONFIRMED decompile script TdMove_SpeedVault.uc CheckCollision]
@export var over_depth_time := 0.2
@export var over_depth_min := 0.6
@export var over_depth_max := 1.8
@export var over_box_half_width := 0.3
@export var deep_over_drop := 0.64
## PKG, mirrors grab.ledge_max_height: the downward top ray starts
## SURFACE_ORIGIN_MARGIN over the higher of this and the table's ceiling, metres
## above the feet.
@export var surface_origin_height := 2.8
## Not dfgk's: the room a vault needs over the top, metres: the body goes over
## bent, and only has to stand where it lands. The top of the box ME's
## SpeedVault sweeps over a ledge (VaultClearObjectHeight 35 uu + 90). DO NOT ask
## for the standing height here: ME's levels vault through windows and under slabs.
@export var pass_height := 1.25
## PKG vault_exit_forward: how far past the found point (top, or floor beyond)
## the path ends, along the exit direction, metres.
@export var exit_forward := 0.6
## Not dfgk's: a vault ONTO something leaves the way the keys and the view point
## as it ends, not the way it came in. See DfGrabMoveConfig.mantle_exit_along_input,
## the same for the pull-up.
@export var onto_exit_along_input := true
## Dial: a view turned during such a vault costs what a run pays for the same turn
## made in this many seconds. Shorter costs more.
@export var onto_turn_time := 0.15
## PKG approach_timeout: seconds the ballistic approach waits for contact
## before giving up.
@export var approach_timeout := 0.6
## PKG duration_floor_pct: the shortest a fast vault is squeezed to, as a share
## of its row's duration (the time the ground would take at the arriving speed,
## held between this share and the whole). 1 keeps every vault at its row's
## time, which is what the original does.
@export var duration_floor_pct := 1.0
## Dial: the slowest the path carries a body, as a share of the speed the vault
## leaves with. A row's duration counts from the commit, as the original's does, so
## one committed to late has most of it left at the face: spent there, the body
## stops dead against the obstacle and picks its speed up again.
@export var slowest_share := 0.55
## Dial: how far the path's highest point sits above the obstacle's top for a
## vault OVER, metres, of the FOOTING. Negative: the feet never clear a vaulted
## obstacle, the hands carry the body past it. PKG vault_over_apex_above_top
## 0.43 of the body's centre, less half the body.
@export var over_apex_above_top := 0.43 - 0.9
## Dial: the same for a vault ONTO. PKG vault_onto_apex_above_top 0.33 of the
## centre, less half the body. It is below the landing, so it does not shape an
## onto at this value.
@export var onto_apex_above_top := 0.33 - 0.9
## Dial: where the path's control point sits between the end (0) and the start
## (1), vault over. 0.5 carries the body forward at one pace. DO NOT go back to
## PKG's 0.7: it starts at under half that pace, which reads as catching a foot.
@export var over_control_bias := 0.5
## Dial: the same, vault onto. PKG vault_onto_control_bias.
@export var onto_control_bias := 0.7
## Dial: ease on the path's pace; 1 is steady. PKG vault_path_ease.
@export var path_ease := 1.0
## Dial: how far under the soles a top met by a falling body still catches it as
## a landing, metres: the rescue row leaves those to the body layer. Measured,
## not chosen: the flat cylinder and the box both land on an edge up to 0.05 to
## 0.06 m under the base and meet a lower one as a wall. DO NOT set it to 0: a
## body that would have landed on the top at full speed is then put on it at
## the rescue's 3 m/s.
@export var edge_catch := 0.05

## Which of VAULT_TABLES is in use; change it with use_table().
var table := "PKG"
## The rows in use. See the header.
var variants: Array = []

## What the rows' heights are multiplied by: this body's height over the one
## the tables are written for.
var _height_scale := 1.0

func _init() -> void:
	# Legs busy, hands and feet both on the obstacle.
	allows_turn = false
	# A drop behind the obstacle counts from its top.
	fall_counts_from_exit = true
	use_table("PKG")

func deep_over_distance(speed: float) -> float:
	return clampf(speed * over_depth_time, over_depth_min, over_depth_max) - over_box_half_width

## The longest before contact any row commits, seconds.
func commit_time() -> float:
	var longest := 0.0
	for row: Dictionary in variants:
		longest = maxf(longest, float(row.max_distance_time))
	return longest

func use_table(name: String) -> void:
	table = name
	variants = []
	for row: Dictionary in VAULT_TABLES[name]:
		var scaled := row.duplicate()
		scaled.min_height = float(row.min_height) * _height_scale
		scaled.max_height = float(row.max_height) * _height_scale
		variants.append(scaled)

## The rows' height bands are body lengths too, and they are not plain fields.
func scale_body(k: float) -> void:
	super.scale_body(k)
	_height_scale = k
	use_table(table)

## PKG table_ceiling(): the highest top any row takes. Read from the table so it
## cannot drift from it.
func table_ceiling() -> float:
	var ceiling := 0.0
	for row: Dictionary in variants:
		ceiling = maxf(ceiling, float(row.max_height))
	return ceiling

## PKG pick_variant(): the first row that admits this approach, or an empty
## Dictionary.
func pick_variant(height: float, over: bool, speed_z: float, speed_xy: float) -> Dictionary:
	for v: Dictionary in variants:
		if height < float(v.min_height) or height > float(v.max_height):
			continue
		if not v.onto and not over:
			continue
		if speed_z < float(v.min_speed_z) or speed_z > float(v.max_speed_z):
			continue
		if speed_xy < float(v.entry_speed_min) or speed_xy > float(v.entry_speed_max):
			continue
		return v
	return {}
