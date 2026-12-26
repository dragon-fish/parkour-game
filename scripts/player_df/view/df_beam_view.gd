class_name DfBeamView
extends RefCounted

# How a beam's lean is shown: the view's bank, its sway with every step, and the
# dark closing in from the corners the further it leans. Shown only: nothing here moves the
# body or the lean. Dials, static vars as DfViewNod's: the F1 panel tunes them
# live.
#
# [ME:CONFIRMED AS_C1P_Unarmed, EyeJoint] The original banks the view 32 degrees
# at the full lean, in proportion to it, and 5.5 degrees from side to side over
# the two steps of its walk. This one stops short of that, which turns the
# stomach, and spends what it has early, where the lean has to be noticed.

## Degrees the view is banked at the full lean.
static var ROLL_DEG := 22.0
## How much of that comes early: 0 is in proportion to the lean, higher shows more
## of a small lean and less of what is added to a large one.
static var ROLL_EARLY := 1.7
## Seconds the bank follows the lean by. [ME:CONFIRMED TdAnimNodeBalanceBlend]
## the original's 3.5 a second. DO NOT take it out: the keys then whip the view.
static var ROLL_EASE := 0.3
## Degrees the view leans to either side toward the foot stood on.
static var STEP_DEG := 1.5
## At the full lean: how dark the corners are, how far in from them that reaches,
## and how much the whole picture is dimmed. The corners go with the lean from its
## first hundredth; the dimming with its square, so a small lean stays clear to
## see by. And the seconds both ease by.
static var FEAR_DARK := 0.95
static var FEAR_WIDTH := 0.85
static var FEAR_DIM := 0.4
static var FEAR_EASE := 0.12

## The full lean's share, -1 to 1, of a pose's `lean`; 0 off a beam.
static func share(lean: float) -> float:
	return 0.0 if is_nan(lean) else clampf(lean / DfFootLineMove.FALL_LEAN, -1.0, 1.0)

## The bank for a lean, radians, on the lean's side.
static func bank(lean: float) -> float:
	var s := share(lean)
	return deg_to_rad(ROLL_DEG) * (tanh(ROLL_EARLY * s) / tanh(ROLL_EARLY) if ROLL_EARLY > 0.01 else s)

## Draws the fear of a lean `amount` of the full one, 0 to 1.
static func show_fear(effects: ScreenEffects, amount: float) -> void:
	effects.set_fear(FEAR_DARK * amount, FEAR_WIDTH, FEAR_DIM * amount * amount)
