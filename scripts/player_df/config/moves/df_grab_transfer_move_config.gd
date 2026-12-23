class_name DfGrabTransferMoveConfig
extends DfMoveConfig

# DfGrabTransferMove's numbers. Not dfgk's: the original's TdMove_GrabTransfer,
# as the ME player's GrabTransferMove carries it.

## How far to the side, or along the view, a pipe or a ledge is reached for,
## metres. [ME:CONFIRMED] 260 uu, but from the body's side and not its middle: DO NOT
## go under 3.0, Stormdrain's two pipes stand 2.96 m apart and are one route.
@export var side_reach := 3.1
## How far off that line a pipe may stand, metres.
@export var side_slack := 0.7
## With no side key, a view turned off the wall by less than this also asks for
## the side it is turned to, degrees. Past it the body is meant to leap away.
@export var side_look_deg := 120.0
## The heights over the feet a ledge to the side may have, metres; negative is
## under them. DO NOT raise the least: from the upper part of a pipe the press
## then finds no ledge, and leaps for whatever else is near.
@export var side_ledge_min := -0.6
@export var side_ledge_max := 2.2
## The least and the most a ledge above may be over the one held, metres.
## [ME:CONFIRMED] AllowedZTransferDistance 140 uu.
@export var up_min := 0.1
@export var up_max := 1.4
## How far ahead of the axis a ledge above is looked for, metres.
@export var up_reach := 0.8
## How far apart in height the rays looking for a ledge are, metres. DO NOT make
## it wider than a railing's bar is thick.
@export var ledge_spacing := 0.03
## The view this far above level asks for up with no key held, degrees.
## [ME:CONFIRMED]
@export var up_look_deg := 22.5
## The strafe below which no side is asked for, 0..1.
@export var stick := 0.3
## Seconds of turning before a flight to the side. [ME:CONFIRMED]
@export var turn_time := 0.2
## Going round to another wall, the view is turned only as far as brings it
## within this of facing the new one, degrees; a view that is there already is
## left alone. DO NOT turn it by the wall's own angle: a head already looking
## that way is swung well past it. Keep it under DfGrabMoveConfig's
## pull_up_angle_deg, or the body arrives unable to climb and leaps off instead.
@export var look_off_wall_deg := 40.0
## The flight's longest, seconds, and its slowest, m/s. [ME:CONFIRMED]
@export var flight_time := 0.55
@export var flight_speed_min := 2.0
## Dials: the throw. A gather away from the target and down (metres) over the
## turn, then a thrown body's arc: how far over the higher end it peaks, how far
## out from the wall it swings, and how much of its pace is spent early (1 is
## steady). DO NOT flatten it back to the straight, even flight of the
## original's: there an animation throws the arm out, and with none the body is
## carried along on a rail.
@export var gather_back := 0.1
@export var gather_down := 0.14
@export var throw_height := 0.4
@export var throw_out := 0.3
@export var throw_ease := 1.35
## Dials: an upward one's pace, m/s on the whole, and its longest, seconds. It
## has no gather and no arc. DO NOT give it the throw's: straight up, the view
## goes down first and then leaps, and the key feels late.
@export var up_speed := 2.8
@export var up_time := 0.45
## Seconds of going up and over a rail there is no room to hang from.
@export var over_time := 0.9
## How far past the lip of such a rail the feet may come down, metres, and how
## far under its top the ground there may be.
@export var over_reach := 1.2
@export var over_drop := 1.6
## How much slimmer than the body the way there must be clear for, metres. A
## hang overlaps its wall (DfIntoGrabMoveConfig.face_overlap): DO NOT go below
## that, or no hang is ever clear.
@export var slimmer := 0.15

func _init() -> void:
	allows_turn = false
	fall_counts_from_exit = true
