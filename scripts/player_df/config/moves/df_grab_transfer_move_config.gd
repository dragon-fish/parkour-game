class_name DfGrabTransferMoveConfig
extends DfMoveConfig

# DfGrabTransferMove's numbers. Not dfgk's: the original's TdMove_GrabTransfer,
# as the ME player's GrabTransferMove carries it.

## How far to the side, or along the view, a pipe or a ledge is reached for,
## metres. [ME:CONFIRMED] 260 uu, from a hand's width out.
@export var side_reach := 2.8
## How far off that line a pipe may stand, metres.
@export var side_slack := 0.7
## The heights above the feet a ledge to the side may have, metres.
@export var side_ledge_min := 1.0
@export var side_ledge_max := 2.2
## The least and the most a ledge above may be over the one held, metres.
## [ME:CONFIRMED] AllowedZTransferDistance 140 uu.
@export var up_min := 0.1
@export var up_max := 1.4
## How far ahead of the axis a ledge above is looked for, metres.
@export var up_reach := 0.8
## The view this far above level asks for up with no key held, degrees.
## [ME:CONFIRMED]
@export var up_look_deg := 22.5
## The strafe below which no side is asked for, 0..1.
@export var stick := 0.3
## Seconds of turning before a flight to the side. [ME:CONFIRMED]
@export var turn_time := 0.2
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
## The gather of an upward one, seconds, and its pace.
@export var up_gather_time := 0.12
@export var up_ease := 1.6
## Seconds of going up and over a rail there is no room to hang from.
@export var over_time := 0.9
## How far past the lip of such a rail the feet may come down, metres, and how
## far under its top the ground there may be.
@export var over_reach := 1.2
@export var over_drop := 1.6
## How much slimmer than the body the way there must be clear for, metres. A
## hang overlaps its wall (DfIntoGrabMoveConfig.face_overlap): DO NOT go below
## that, or no hang is ever clear.
@export var slimmer := 0.1

func _init() -> void:
	allows_turn = false
	fall_counts_from_exit = true
