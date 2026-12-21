class_name DfFirstPersonEye
extends RefCounted

# dfgk body/first-person-eye.ts (PKG's CameraRig.update_effects() and
# Player._camera_head_offset()): where the first-person eye sits when a figure
# is drawn around it. Called once a frame from the figure's `posed`, when its
# bones are final.
#
# THE EYE IS NOT AT THE FIGURE'S EYES, AND MUST NOT BE MOVED THERE. It stays
# where the body's own eye height puts it (DfViewRig.eye()), pushed a little
# forward -- in front of the neck -- and inherits only the head's DISPLACEMENT
# from its rest pose. Parked on the head joint itself, looking down shows the
# neck and the chest from inside.
#
# The chase view's pivot is the same rig riding the head the same way,
# `outside`, without what only puts an eye INSIDE the head: the step forward of
# the neck, the slide off a wall, the hold-back from one, the collar push, the
# lifts for lying and falling flat.

## [PKG camera_head_follow_strength] How much of the head's displacement the
## eye takes, 0 to 1. NOT a "how much head bob" dial: whatever is not followed
## is the head sliding through the eye, and shows as the neck passing through
## the view on a run. 0 is the eye with no figure at all.
var follow := 1.0
## Per-frame share of `follow` while walking in first person (DfFirstPersonMotion).
var gait_scale := 1.0
## [PKG eye_forward] Metres the eye sits ahead of the body's axis, at the
## figure's own size, for a worn body with no eye_forward of its own. Pinned
## from below by looking straight down: shrink it and the view goes into the
## chest.
var eye_forward := 0.078
## [PKG slide_eye_lift] Metres the eye is raised in a slide, where following
## the head lands it too low.
var slide_eye_lift := 0.15
## The least lead the eye keeps over the visible collar (the worn body's neck
## and head joints) along the horizontal sight line, as a share of its forward
## offset. 0 is off; DfFirstPersonMotion sets 1.
var collar_clearance := 0.0
## [PKG lay_on_ground_eye_lift] Metres the eye is raised lying on the back.
## Propped up on its hands the head is clear of the floor, but an eye riding it
## looks down along the body into its own chest; the lift puts the view over
## it. Whole while down and through the first LAY_LIFT_HOLD of the get-up,
## where KipUp rolls the body back and still has the chest over the eye; gone
## by its end. Inside the head only. PKG's 0.2 leaves the eye in the chest
## early in KipUp on the mannequin.
var lay_eye_lift := 0.3
var lay_lift_hold := 0.45
## [PKG fall_uncontrolled_eye_lift] Metres the eye is raised while
## LiftAir_Fall_Air holds the body flat in the air (a fall out of control, a
## jump turned round in the air), where the eye riding the head is inside the
## chest. Inside the head only.
var fall_eye_lift := 0.15
## [PKG wall_run.head_follow_scale] The share of the head's displacement
## followed on a wall; the clip's lean otherwise rides the view.
var wall_follow_scale := 0.75
## [PKG wall_run.eye_off_wall] Metres the eye is moved AWAY from the wall on a
## wall run, toward where the figure is held.
var eye_off_wall := 0.7
## [PKG scripted_eye_offset_blend_time] Seconds over which the eye's corrections hand over.
var blend_time := 0.2
## [PKG crouch_lerp_speed] Metres a second the slide's lift comes on.
var lift_rate := 9.0
## [PKG eye_lift_release_time] Seconds the lift takes to go; the stand-up it covers lasts that long.
var lift_release_time := 0.5
## Dial, not PKG's, which has no answer here: metres the eye keeps clear of the
## world. The eye sits ahead of the body's axis and rides the head, so against
## a wall a clip that leans the head forward (a landing, a pull-up) carries it
## into the wall for a few frames. Sized to the near plane's corners at the
## widest view, not to its depth.
var clearance := 0.15
## Seconds the eye takes to come back out once the wall is no longer in its
## way; pulled IN at once.
var release_time := 0.15

## World-space adjustment, metres, before the wall clearance (the pitch arc).
var offset := Vector3.ZERO
## How far the last place() held the eye back, in the world: the figure is
## moved back with it, or the eye ends inside its chest.
var held_back_by := Vector3.ZERO

var _follow_scale := 1.0
## Metres the eye is held back toward the body's axis by something in its way.
var _held_back := 0.0
var _lateral := 0.0
var _lift := 0.0
## Seconds the body has been getting up off its back.
var _rising := 0.0
## How much of the clip's own offset the eye takes: all of it in a move that
## carries the body along a path, none elsewhere.
var _path_follow := 0.0

## The eye for this frame. `eye` is DfViewRig's, `yaw` the view's.
## `death_blend` is the death camera's blend while dying, else NAN.
func place(c: DfCharacter, view: DfViewRig, figure: DfFigure, eye: Vector3, yaw: float, alpha: float,
		seconds: float, outside: bool = false, death_blend: float = NAN) -> Vector3:
	var pose := c.moves.pose
	var move := c.moves.current_name
	var k := figure.mannequin_scale
	var ease := 1.0 - exp(-seconds / blend_time)
	var dying := not is_nan(death_blend)
	var on_wall := not dying and move == MoveNames.WALL_RUN

	_follow_scale += ((wall_follow_scale if on_wall else 1.0) - _follow_scale) * ease
	# AWAY from the wall: the clip's offset holds the figure out from it, and an
	# eye moved toward the wall goes into it. side is +1 for a wall on the right.
	_lateral += ((-float(pose.side) * eye_off_wall * k if on_wall else 0.0) - _lateral) * ease
	# [PKG] The eye follows the ANIMATION and ignores the clip's offset: an
	# offset is where the figure sits against the world, not where the player
	# looks from. EXCEPT along a path, where the offset is part of the journey
	# (StepUp's leaves the eye inside the neck otherwise).
	_path_follow += ((1.0 if not dying and pose.duration > 0.0 else 0.0) - _path_follow) * ease

	var lift_wanted := slide_eye_lift * k if not dying and (move == MoveNames.SLIDE or move == MoveNames.RAMP_SLIDE) else 0.0
	var lift_step := ((slide_eye_lift * k) / lift_release_time if lift_wanted < _lift else lift_rate) * seconds
	_lift += clampf(lift_wanted - _lift, -lift_step, lift_step)

	var placed := eye
	var strength_follow := follow * (1.0 if outside or dying else gait_scale)
	# [PKG] The figure owns the eye's height: the eased drop for a shorter body
	# is given back by as much as the head is followed, or a crouch lowers the
	# eye twice and puts it under the floor.
	placed.y += view.shortening(alpha) * strength_follow + _lift
	# [PKG] Written straight onto the eye, not eased: it goes down and comes up
	# with the body.
	_rising = _rising + seconds if move == MoveNames.LAY_ON_GROUND and pose.variant == "rising" else 0.0
	if not dying and not outside and move == MoveNames.LAY_ON_GROUND:
		var get_up: float = (c.config.move(DfLayOnGroundMoveConfig) as DfLayOnGroundMoveConfig).get_up_time
		var share := _rising / maxf(get_up, 1e-4)
		placed.y += lay_eye_lift * k * (1.0 - clampf((share - lay_lift_hold) / maxf(1.0 - lay_lift_hold, 1e-4), 0.0, 1.0))
	var falling := move == MoveNames.FALL_UNCONTROLLED or move == MoveNames.SOFT_LANDING \
		or (move == MoveNames.TURN_180 and pose.variant == "air")
	if not dying and not outside and falling:
		placed.y += fall_eye_lift * k
	# dfgk's Mannequin.headAtEye (afloat, the figure's head brought to the eye)
	# belongs to swimming, which this player does not have: the eye keeps all of
	# its own corrections.
	var own := 1.0
	var inside := 1.0 - (death_blend if dying else (1.0 if outside else 0.0))
	var worn_forward: Variant = figure.eye_forward
	var ahead := inside * (float(worn_forward) if worn_forward != null else eye_forward * k) * own
	var lateral := inside * _lateral
	# The lateral slide is along the BODY's right, the frame the clip's offset is
	# in. PKG writes it in the view's, where its body and view agree; here the
	# hips trail the view, and in the view's frame the eye and the figure part
	# when the head turns.
	var body := figure.body_yaw
	var strength := strength_follow * _follow_scale * own
	var carried := figure.head_displacement - figure.clip_offset * (1.0 - _path_follow)
	var forward_x := -sin(yaw)
	var forward_z := -cos(yaw)
	placed.x += forward_x * ahead + cos(body) * lateral
	placed.z += forward_z * ahead - sin(body) * lateral
	placed += carried * strength
	if not outside and not dying:
		placed += offset

	# Along the horizontal sight line only: the eye goes only as far forward as
	# it must to keep ahead of the collar. The wall clearance below moves the
	# figure with the eye, so this separation holds against a wall too.
	if not outside and not dying and collar_clearance > 0.0 and own > 0.0:
		var push := 0.0
		for point in figure.collar():
			var lead := (placed.x - point.x) * forward_x + (placed.z - point.z) * forward_z
			push = maxf(push, ahead * collar_clearance - lead)
		placed.x += forward_x * push
		placed.z += forward_z * push

	# From a point INSIDE the body, which the world cannot be in, out to the eye
	# and a clearance beyond: whatever that meets, the eye stops short of.
	var feet := c.render_feet(alpha)
	var top := feet.y + c.body.shape_height - 0.1
	var anchor := Vector3(feet.x, clampf(placed.y, feet.y + 0.1, maxf(top, feet.y + 0.1)), feet.z)
	var reach := placed - anchor
	var length := reach.length()
	held_back_by = Vector3.ZERO
	if outside or length < 1e-4:
		return placed
	var hit := c.body.sweeper.raycast(anchor, anchor + reach * ((length + clearance) / length))
	var blocked := clampf(length - (hit.time * (length + clearance) - clearance), 0.0, length) if hit.hit else 0.0
	# In at once, out eased: let go at once, it pops back the frame the head
	# leans away.
	_held_back = blocked if blocked >= _held_back else _held_back + (blocked - _held_back) * (1.0 - exp(-seconds / release_time))
	var held := minf(_held_back, length)
	if held <= 0.0:
		return placed
	held_back_by = reach * (-held / length)
	return placed + held_back_by
