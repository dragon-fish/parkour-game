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
## The share of it seen from outside, where the figure's own lean (DfBeamPose) tells
## the most: a hint, more of it turns the stomach.
static var ROLL_OUTSIDE := 0.3
## How much of the bank comes early: 0 is in proportion to the lean, higher shows more
## of a small lean and less of what is added to a large one.
static var ROLL_EARLY := 1.7
## Seconds the bank follows the lean by. [ME:CONFIRMED TdAnimNodeBalanceBlend]
## the original's 3.5 a second. DO NOT take it out: the keys then whip the view.
static var ROLL_EASE := 0.3
## Degrees the view leans to either side toward the foot stood on.
static var STEP_DEG := 1.5
## At the full lean: how dark the corners are, how far in from them that reaches,
## and how much the whole picture is dimmed. The corners go with the lean from its
## first hundredth; the dimming with its square. And the seconds both ease by. DO
## NOT raise the dimming or the reach to frighten more: the middle is where the
## beam is, and it has to be seen to be saved.
static var FEAR_DARK := 0.9
static var FEAR_WIDTH := 0.7
static var FEAR_DIM := 0.08
static var FEAR_EASE := 0.12
## From this share of the full lean the dark breathes, drawing back and closing in
## again: the seconds a breath takes, and the share of the dark and of its reach it
## gives up at the full lean, less in proportion below it.
static var BREATH_FROM := 0.5
static var BREATH_TIME := 0.9
static var BREATH_DEPTH := 0.35

## The full lean's share, -1 to 1, of a pose's `lean`; 0 off a beam.
static func share(lean: float) -> float:
	return 0.0 if is_nan(lean) else clampf(lean / DfFootLineMove.FALL_LEAN, -1.0, 1.0)

## The bank for a lean, radians, on the lean's side.
static func bank(lean: float) -> float:
	var s := share(lean)
	return deg_to_rad(ROLL_DEG) * (tanh(ROLL_EARLY * s) / tanh(ROLL_EARLY) if ROLL_EARLY > 0.01 else s)

## Draws the fear of a lean `amount` of the full one, 0 to 1, `seconds` after it began.
static func show_fear(effects: ScreenEffects, amount: float, seconds: float) -> void:
	var depth := BREATH_DEPTH * clampf((amount - BREATH_FROM) / maxf(1.0 - BREATH_FROM, 1e-3), 0.0, 1.0)
	var kept := 1.0 - depth * (0.5 - 0.5 * cos(TAU * seconds / maxf(BREATH_TIME, 0.1)))
	effects.set_fear(FEAR_DARK * amount * kept, FEAR_WIDTH * kept, FEAR_DIM * amount * amount)
