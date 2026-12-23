class_name DfMovePose
extends RefCounted

# dfgk moves/move.ts MovePose: what a body DRAWN for a move needs beyond the
# move's name. Read by presentation only; no rule reads another move's pose.
# Fields a move has nothing to say about stay at their "absent" value (NAN or
# null).

## Which form of the move the body is in, in the move's own words; "" when it
## has only one.
var variant := ""
## -1 left, 1 right, 0 neither: the wall's side, the way a shimmy or a dodge goes.
var side := 0
## Seconds the action in progress takes from start to end, for a body the move
## is carrying along a path: a clip is stretched to fit it. 0 otherwise. PKG: DO
## NOT give one for a move that merely lasts a fixed time (a roll, a half turn):
## its clip plays as authored and is cut where the move ends. Fitted, a 1.7 s
## turn clip is squeezed into 0.3 s.
var duration := 0.0
## The yaw the BODY faces, when the move fixes it apart from the view: into the
## wall it hangs from or climbs. NAN when the body simply follows the view. The
## view is never set from this.
var facing := NAN
## A third-person shuffle watches the last direction of travel, independent of
## the orbit: {yaw, pitch} or null.
var head: Variant = null
## Heading of the corridor that a chase camera has to fit inside; NAN for none.
var corridor_yaw := NAN
## Balance lean in radians, positive to the runner's right; NAN for none.
var lean := NAN
## On a wall, or turning off one beside: the flat direction a jump pressed now
## pushes the body off it, for the crosshair; null for none.
var kick: Variant = null
## World-space midpoint of a grip, or a palm contact on a wall; null for none.
var anchor: Variant = null
## Direction along the bar toward the right hand; null for none.
var bar: Variant = null
## Pendulum angle from vertical in radians, positive on the forward arc; NAN for none.
var swing_angle := NAN
## How fast it turns, rad/s, positive forward.
var swing_speed := 0.0
## Progress of the hand exchange about the bar, from the original grip to its
## reverse; NAN for none.
var swing_turn := NAN
## Rung grid in world metres, measured up from the base of the ladder:
## {bottom, top, spacing} or null.
var ladder: Variant = null
## PKG camera_spin: radians the first-person view is turned over FORWARD, on top
## of its pitch, across the move's `over` seconds from its start. The roll's:
## the head goes over with the body. A whole turn ends level. {total, over} or null.
var spin: Variant = null
## The ledge the hands are on, for a body hanging from one or vaulting one: a
## point on the lip (where the top meets the face) and the face's horizontal
## normal, pointing back at the body: {lip, face_normal} or null. For
## presentation; the move never reads it back.
var ledge: Variant = null
## Rounding a corner: the ledge it turns onto, in `ledge`'s terms; null for none.
var turn_ledge: Variant = null
## Fraction of the turn duration elapsed, before body easing.
var corner_progress := 0.0

static func of(p_variant: String = "", p_side: int = 0, p_duration: float = 0.0) -> DfMovePose:
	var out := DfMovePose.new()
	out.variant = p_variant
	out.side = p_side
	out.duration = p_duration
	return out
