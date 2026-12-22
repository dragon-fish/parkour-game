extends RefCounted

# dfgk body/hand-grip.ts HANDS: the hands' dials, shared by the hang grip
# (DfHandGrip), the one-handed plant (DfHandPlant) and the lying prop
# (DfFigureIk). dfgk's numbers. Its `enabled` is the "hand grip" switch, kept
# on the IK as a plain bool (DfFigureIk.hand_grip).
#
# Its dials are static vars, as dfgk's are one shared object: the F1 panel
# (DfPanelDials) tunes them live. Not read once into anything.

## Metres the wrist hangs below the ledge's top: the palm up the face, the
## fingers over the lip.
static var WRIST_BELOW := 0.12
## Metres the wrist sits out from the face: the palm's thickness, so the hand
## does not go into the wall.
static var WRIST_OUT := 0.04
## Metres each grip is taken wider than its shoulder.
static var WIDEN := 0.08
## Metres further the leading hand reaches along a shimmy, where the ledge goes
## on: the shimmy has already looked that way. Not past the ledge's end: found
## nothing to hold there, the hand keeps its shoulder's width.
static var SHIMMY_REACH := 0.25
## Metres a grip may fall behind its shoulder's before the hand lets go and takes another.
static var STEP_AT := 0.2
## Holding still, a hand goes back to its grip in short shuffles, the two hands
## in turn, rather than in one long reach: metres each shuffle covers at most,
## the seconds it takes, the metres the hand is lifted on the way, and how near
## its grip a hand counts as back.
static var SHUFFLE_STEP := 0.12
static var SHUFFLE_TIME := 0.12
static var SHUFFLE_LIFT := 0.03
static var SHUFFLE_DONE := 0.02
## Through a shimmy the hands go by the clip, never by how far they lag: one
## step each a cycle, in turn, every step as long as a cycle's travel. Measured
## on Climb_Left (Climb_Right mirrors it): the trailing hand slides in while the
## hips pull up over the first part of the cycle, the leading hand lifts and
## reaches over the rest. A share of the cycle.
static var TRAIL_UNTIL := 0.54
## Metres a hand is lifted clear of the lip stepping through a shimmy.
static var STEP_LIFT := 0.08
## Seconds the hands take to come onto the ledge and to leave it.
static var EASE_TIME := 0.12
## Round a corner, the shares of the swing over which the leading hand and then
## the trailing one move onto the new wall, and metres a hand is lifted on the
## way: over the top of an outside corner, which a hand carried straight across
## goes through.
const CORNER_LEAD := Vector2(0.0, 0.3)
const CORNER_TRAIL := Vector2(0.3, 0.65)
static var CORNER_LIFT := 0.15
## Round an outside corner the leading hand takes the new wall no further than
## this past the corner, metres, and the trailing hand half as far, beside it:
## their grips on the finished hang are out of reach while the body is still
## coming round, and the trailing hand's would be past the leading one's. The
## hang settles both once round, one hand at a time, as it does any grip its
## shoulder has left behind.
static var CORNER_REACH := 0.25
## Degrees the hand leans from straight up in toward the wall, its knuckles over the lip.
static var FINGER_TIP := 10.0
## The hang turn at all.
static var TURN := true
## [ME] StartTurningAngle 16384: degrees the view is off the wall before the body swings open.
static var TURN_ANGLE := 90.0
## Degrees back inside TURN_ANGLE the view must come before the body swings
## back: no flicker at the edge.
static var TURN_RETURN := 10.0
## Degrees the body swings open about the hand still holding.
static var TURN_SWING := 75.0
## Seconds the swing and the letting go take, each way.
static var TURN_TIME := 0.35
## The free arm hangs this share of its length below its shoulder, and this far
## out to its side and back off the wall, as shares of that.
static var HANG_REACH := 0.95
static var HANG_OUT := 0.3
static var HANG_BACK := 0.15
## The planted hand of a one-handed climb or vault, held on the obstacle's top
## over this share of the move, measured on the clips: SafetyVault plants the
## right hand and its clip has it hovering 0.14-0.7 m over a rail; ClimbUp_1m
## plants the left and has it 0.2-0.3 m over the top and out in front of the face.
static var VAULT_PLANT_FROM := 0.18
static var VAULT_PLANT_UNTIL := 0.7
static var CLIMB_PLANT_FROM := 0.1
static var CLIMB_PLANT_UNTIL := 0.6
## Seconds the planted hand takes to come onto the top and to leave it.
## Seconds, not a share of the move: a vault onto a top lasts 0.66 s, and a
## tenth of it carries the hand half a metre in four frames.
static var PLANT_EASE := 0.15
## Metres in from the face the hand is planted, and the height of the hand's
## bones over the top: the palm is laid flat on it, and the bones sit inside the
## palm's flesh, so 0 sinks the palm into the top.
static var PLANT_IN := 0.05
static var PLANT_ABOVE := 0.02
## The most the chest leans down over the planted arm, degrees, when the arm is
## too short to reach the top; 0 leaves the hand short in the air.
static var PLANT_LEAN := 35.0
## The share of the arm's length counted as reach, short of locking the elbow straight.
static var PLANT_STRAIGHT := 0.97
## Degrees the planted hand's fingers turn out to its side from pointing
## straight over the obstacle.
static var PLANT_SPLAY := 30.0
## Pulling up from a hang, the share of the climb by which the hand that does
## not push has let go.
static var CLIMB_LET_GO := 0.15
## Lying on the back, the palms propped on the floor beside the hips, at the
## figure's size: metres out to each side of the pelvis, and ahead of it. Left
## to the clip the arms lie through the floor. The lying pose holds the
## shoulders 0.44 m up and behind the hips, so anywhere beside the hips is
## nearly an arm's length away: the arms prop near straight, and a spot further
## forward is out of reach (the hand is brought in to where it reaches, see
## DfFigureIk._prop_hands). Sitting the chest up does not help: the shoulders
## rise as they come forward.
static var PROP_OUT := 0.33
static var PROP_AHEAD := -0.1
## Seconds down before the hands go to the floor: the clip is still falling until then.
static var PROP_FROM := 0.35
## Degrees the propped hands' fingers turn out to their sides from pointing straight ahead.
static var PROP_SPLAY := 45.0

## Which hand a one-handed clip plants (0 left, 1 right), and over what share of
## the move: {hand, from, until}, or empty for a clip that plants none.
static func plant_of(clip: String) -> Dictionary:
	if clip == "SafetyVault":
		return {hand = 1, from = VAULT_PLANT_FROM, until = VAULT_PLANT_UNTIL}
	if clip == "ClimbUp_1m":
		return {hand = 0, from = CLIMB_PLANT_FROM, until = CLIMB_PLANT_UNTIL}
	return {}
