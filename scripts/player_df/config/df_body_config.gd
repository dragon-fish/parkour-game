class_name DfBodyConfig
extends Resource

# dfgk packages/parkour/src/config.ts BodyConfig. Provenance is written in
# words throughout config/: "ME <name>" is Mirror's Edge's own field as PKG's
# PawnConfig carries it, "PKG <name>" is PKG's hand-tuned value (90db1a8) that
# dfgk kept, "dial" is a value dfgk chose by eye. Where tuning STARTS, not a
# promise to match the original.

## Flat-bottomed either way; see DfKinematicBody. The cylinder is the body; the
## box stays for comparison.
@export_enum("cylinder", "box") var shape: String = "cylinder"
## PKG capsule radius: the cylinder's radius, or half the box's side, so
## distances tuned against PKG's capsule carry over as they are. Anything
## derived from the radius reads it from the body; DO NOT write 0.4 in a rule.
@export var half_width := 0.4
## ME CollisionHeight 90 uu is the half height. The standing height; a move may
## shrink the body below it.
@export var height := 1.8
## PKG crouch_capsule_height: how tall the body is crouched, sliding or rolling,
## and the body a hang is checked for room with.
@export var crouch_height := 0.9
## ME WalkableFloorZ: about 45 degrees.
@export var walkable_floor_y := 0.71
## ME MaxStepHeight.
@export var max_step_height := 0.4
## How far under the feet a floor is still walked down onto rather than fallen to.
@export var max_step_down_height := 0.35
## Not dfgk's: under this speed, m/s, a body held up by nothing but its rim over a
## gap ME's narrower box falls into goes in too. Faster, it runs over; see DfPosture.
@export var gap_below := 3.0
## Dial: how fast it is drawn over the middle of the gap, m/s.
@export var gap_draw_speed := 2.0
## Not dfgk's: whether a body whose centre is out over a drop slides off, as ME's
## does. OFF ON PURPOSE, though a flat base then stands on a crack: with it on, the
## edges feel wrong and some spots get much harder, the more so on a touch screen.
@export var slide_off_ledges := false
## [ME:CONFIRMED decompile] CheckValidFloor: how far past the edge the centre may
## be and still stand, metres, and half the width of a rail too narrow to stand
## on; and SlideOffLedge's timer, seconds.
@export var slide_off_margin := 0.1
@export var slide_off_delay := 0.2
## Dial: under this speed only, m/s: a handrail can be run along, not stood on.
@export var slide_off_below := 3.0
## Dial: how fast it goes, m/s. ME puts the body past the edge at once.
@export var slide_off_speed := 2.0
