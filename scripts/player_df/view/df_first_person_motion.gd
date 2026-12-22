class_name DfFirstPersonMotion
extends RefCounted

# dfgk engine/player/first-person-motion.ts, as dfgk's sandbox installs it
# (firstPersonMotion with runRollDeg 0.2, the rest its defaults): the
# first-person eye's gait damping, its pitch arc, the collar clearance, the
# run roll and the slide's wing hold. Run once a frame after the view's look
# is known and the figure has chosen its clip, before the figure is posed: the
# eye's place() reads what this sets.

## The share of the head's displacement the eye follows while walking or
## crouch-walking in first person. Looking down it goes back to all of it:
## the eye must stay ahead of the collar as the torso leans.
var walk_follow := 0.4
## Metres from the eye to the pivot its pitch arc turns about, which sits as
## far below the eye as behind it: looking down the eye moves forward and down,
## looking up back and up. Level, the eye is where it was. 0 is off.
var pitch_radius := 0.12
## Degrees the view rolls toward the supporting foot at a run, from the
## figure's feet after IK (DfEye). 0 is off.
var run_roll_deg := 0.2
## Seconds the slide's wing hold takes to let go after the slide.
const SLIDE_WINGS_RELEASE := 0.2

var _gait := 0.0

## The sandbox's collar clearance, on while this runs.
func install(eye: DfFirstPersonEye) -> void:
	eye.collar_clearance = 1.0

## `pitch` and `yaw` are the view's this frame (the aimed look, not the nods);
## `clip` the figure's clip on screen, or "" without one.
func apply(seconds: float, pitch: float, yaw: float, move: StringName, clip: String, dead: bool, outside: bool,
		eye: DfFirstPersonEye, figure: DfFigure) -> void:
	var exiting := clip == "Slide_Exit"
	var walking := (move == MoveNames.WALKING or move == MoveNames.CROUCH) and not exiting
	_gait = lerpf(_gait, 1.0 if walking else 0.0, 1.0 - exp(-seconds / 0.08))
	# Looking down, the eye must stay ahead of the collar as the torso leans:
	# the damping is whole down to 45 degrees below level and gone by 70.
	var level := clampf((pitch + deg_to_rad(70.0)) / deg_to_rad(25.0), 0.0, 1.0)
	eye.gait_scale = lerpf(1.0, clampf(walk_follow, 0.0, 1.0), _gait * level)

	# Half the pitch keeps the eye rising even looking almost straight up.
	var radius := maxf(0.0, pitch_radius)
	var angle := PI / 4.0 + pitch / 2.0
	var ahead := radius * (cos(angle) - sqrt(0.5))
	var rise := radius * (sin(angle) - sqrt(0.5))
	eye.offset = Vector3(-sin(yaw) * ahead, rise, -cos(yaw) * ahead)

	# The wings held back while sliding and getting up from it, seen from the
	# eye: the hips tip back and would throw the feathers into view.
	if figure != null:
		var sliding := move == MoveNames.SLIDE or move == MoveNames.RAMP_SLIDE or exiting
		var wings := figure.slide_wings
		if dead or outside:
			wings = 0.0
		elif sliding:
			wings = 1.0
		else:
			wings = maxf(0.0, wings - seconds / SLIDE_WINGS_RELEASE)
		figure.set_slide_wings(wings)
