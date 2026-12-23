class_name DfLegRig
extends RefCounted

# dfgk body/leg-ik.ts LegRig: two limbs bent after the clips have posed them --
# the hips moved, each end brought to a target by analytic two-bone IK, each
# end turned. The arms are bent by the same rig: an arm is a leg whose thigh is
# the upper arm, calf the forearm, foot the hand, ball a bone of the hand.
#
# Works on a DfPoseBuffer, never on the Skeleton3D: every read is the buffer's
# cached global pose and every write invalidates only the subtree below it, so
# a solve costs a handful of matrix products. The buffer is sampled afresh from
# the clips each frame, so nothing written here is bent twice: dfgk's
# restore() of last frame's writes has no work to do here beyond forgetting
# which limbs reached and their anchors.

## The leg is never stretched quite straight: a straight knee pops as it locks.
const STRAIGHT_MARGIN := 0.01
## Soft IK: over the last this share of the leg's length, the reach eases in
## toward straight instead of stopping dead at it. Stopped dead, a stance leg
## straightening toward a target out of reach slams into the limit within a
## frame and the foot is jerked up off the floor.
const SOFT_REACH := 0.06
## How far the clip's knee must be off its hip-to-ankle line for its own bend to
## be kept whole, metres on the figure as modelled.
const KNEE_OWN := 0.05

## One limb's bones: thigh, calf, foot, ball (an arm: upper arm, forearm, hand,
## a bone of the hand).
class Limb:
	var thigh := -1
	var calf := -1
	var foot := -1
	var ball := -1
	func _init(p_thigh: int, p_calf: int, p_foot: int, p_ball: int) -> void:
		thigh = p_thigh
		calf = p_calf
		foot = p_foot
		ball = p_ball

## A floating chain's world-space origin and preferred bend direction.
class LimbAnchor:
	var origin := Vector3.ZERO
	var bend := Vector3.FORWARD
	func _init(p_origin: Vector3, p_bend: Vector3) -> void:
		origin = p_origin
		bend = p_bend

var pose: DfPoseBuffer
var pelvis := -1
var legs: Array[Limb] = []
## Per limb, the anchor of the reach that bent it this frame, or null.
var anchors: Array = [null, null]
## Per limb, the way reach() is to bend it, a world direction, in place of the
## clip's. Cleared each frame.
var ways: Array = [null, null]
## Requested world positions before soft reach. Only valid where reached is true.
var targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var reached: Array[bool] = [false, false]
## The figure's scale: what a length on the figure as modelled is multiplied by.
var size := 1.0
## The way a knee (an elbow) bends when the clip has the limb near straight, in
## the upper bone's own frame. Carried by the upper bone, so it follows the
## hips' twist and a raised leg. See KNEE_OWN for when the clip's own bend is
## kept instead.
var _knees: Array[Vector3] = []
## The final local rotations of the last frame, by bone: retained rather than
## world-space targets, so after a release the limbs travel with the torso even
## while the pose fades.
var _previous_pose := {}
var _blend_from := {}
var _contact := ""
var _progress := 1.0

## Built from the skeleton's rest. `skeleton_in_root` is the skeleton's place in
## the figure's root, which faces +Z as dfgk's figures are modelled;
## `bend_at_rest` per limb is the way it bends at rest in that frame: a knee
## forward.
func _init(p_pose: DfPoseBuffer, p_pelvis: int, p_legs: Array[Limb], p_size: float,
		skeleton_in_root: Transform3D, bend_at_rest: Array = [Vector3(0, 0, 1), Vector3(0, 0, 1)]) -> void:
	pose = p_pose
	pelvis = p_pelvis
	legs = p_legs
	size = p_size
	var skeleton := pose.skeleton
	var to_root := skeleton_in_root.basis.get_rotation_quaternion()
	for side in 2:
		var thigh_rest := to_root * skeleton.get_bone_global_rest(legs[side].thigh).basis.get_rotation_quaternion()
		_knees.append(thigh_rest.inverse() * (bend_at_rest[side] as Vector3).normalized())

## Which line contact the limbs were last blended toward ("" for none).
var line_contact: String:
	get:
		return _contact

## Forgets which limbs reached this frame, first thing each frame.
func restore() -> void:
	anchors = [null, null]
	ways = [null, null]
	reached[0] = false
	reached[1] = false

## Eases the limbs from the pose they held under the last contact into the one
## they hold now, over `duration` seconds from a change of `contact`.
func blend_contact(contact: String, seconds: float, duration: float = -1.0) -> void:
	if duration < 0.0:
		duration = 0.26 if contact == "Balance" else 0.18
	if contact != _contact:
		_contact = contact
		_progress = 0.0
		for bone: int in _previous_pose:
			_blend_from[bone] = _previous_pose[bone]
	var t := _progress
	var weight := t * t * (3.0 - 2.0 * t)
	for leg in legs:
		for bone in [leg.thigh, leg.calf, leg.foot]:
			if t < 1.0 and _blend_from.has(bone):
				pose.set_rotation(bone, (_blend_from[bone] as Quaternion).slerp(pose.rotation[bone], weight))
			_previous_pose[bone] = pose.rotation[bone]
	_progress = minf(1.0, t + seconds / duration)

## Moves the hips up (positive) or down in the world, carrying everything above
## and below them.
func move_pelvis(dy: float) -> void:
	if absf(dy) < 1e-5:
		return
	pose.set_world_position(pelvis, pose.world_position(pelvis) + Vector3(0.0, dy, 0.0))

## The limb's two lengths together, in the world.
func length(side: int) -> float:
	var leg := legs[side]
	var a := pose.world_position(leg.thigh)
	var b := pose.world_position(leg.calf)
	return a.distance_to(b) + b.distance_to(pose.world_position(leg.foot))

## How far the hips must come down for the leg to reach `target` without
## straightening; 0 if it already reaches. Out of reach level with the hip it is
## the whole drop to the target's height, which is where the formula tends at
## the edge. DO NOT give 0 there: a foot swinging across the edge then sinks the
## hips most of a leg and snaps them back up in one frame.
func sink_to_reach(side: int, target: Vector3) -> float:
	var a := pose.world_position(legs[side].thigh)
	var full := length(side) - STRAIGHT_MARGIN
	var level := Vector2(target.x - a.x, target.z - a.z).length()
	if level >= full:
		return maxf(a.y - target.y, 0.0)
	return maxf(a.y - target.y - sqrt(full * full - level * level), 0.0)

## Two-bone IK: the end to `target`, the knee bent the limb's own way, the end
## bone holding the turn it had in the world. `forward` is the figure's, for a
## limb whose own way is lost. `bends_more`: the limb may bend further than its
## clip has it, which a leg must not (see below) and an arm brought in to a
## ledge must. `anchor` (a LimbAnchor) floats the chain: its root is moved by
## the shortfall instead of the limb straightening.
func reach(side: int, target: Vector3, forward: Vector3, bends_more: bool = false, anchor: LimbAnchor = null, soft_reach := SOFT_REACH) -> void:
	var leg := legs[side]
	targets[side] = target
	reached[side] = true
	anchors[side] = anchor
	var a := pose.world_position(leg.thigh)
	var b := pose.world_position(leg.calf)
	var c := pose.world_position(leg.foot)
	var foot_world := pose.world_rotation(leg.foot)
	var thigh_world := pose.world_rotation(leg.thigh)
	var calf_world := pose.world_rotation(leg.calf)
	var upper := a.distance_to(b)
	var lower := b.distance_to(c)
	var to_target := target - (anchor.origin if anchor != null else a)
	var full := upper + lower
	var soft := full * soft_reach
	var distance := to_target.length()
	var span := distance
	if span > full - soft:
		span = full - soft + soft * (1.0 - exp(-(span - (full - soft)) / soft))
	# Never bent more than the clip bends it: a leg the clip has near straight
	# reaching a target no farther than its own ankle stays as straight.
	if not bends_more:
		span = maxf(span, minf(distance, a.distance_to(c)))
	span = minf(maxf(span, absf(upper - lower) + 1e-4), full - 1e-4)
	var down := to_target.normalized()
	if anchor != null:
		# The whole chain translated by the shortfall, keeping the soft bend.
		var shift := target - down * span - a
		a += shift
		b += shift
		c += shift
		pose.set_world_position(leg.thigh, a)
	# The clip's own bend, where its knee is off the hip-to-ankle line: kept
	# whole once that is clear of KNEE_OWN. A leg the clip splays or tucks bent
	# the rest pose's way instead is not the clip's leg, and the instant the
	# bending lets go the thighs swing back out to it. Near straight that offset
	# is noise and the knee would snap backward for a frame: the rest pose's way
	# is mixed in, wholly at a straight leg.
	var bend := anchor.bend if anchor != null else b - a
	if ways[side] != null:
		bend = ways[side]
	elif anchor == null:
		var line := (c - a).normalized()
		bend -= line * bend.dot(line)
		var own := bend.length()
		var clear := KNEE_OWN * size
		if own < clear:
			bend += (thigh_world * _knees[side]) * (clear - own)
	bend -= down * bend.dot(down)
	if bend.length_squared() < 1e-6:
		bend = forward - down * forward.dot(down)
	bend = bend.normalized()
	var cosine := clampf((upper * upper + span * span - lower * lower) / (2.0 * upper * span), -1.0, 1.0)
	var knee := a + down * (upper * cosine) + bend * (upper * sqrt(1.0 - cosine * cosine))
	var ankle := a + down * span

	var turn_thigh := _arc((b - a).normalized(), (knee - a).normalized())
	var thigh_now := turn_thigh * thigh_world
	var parent_world := pose.world_rotation(pose.parent[leg.thigh])
	var carried := knee + turn_thigh * (c - b)
	var turn_calf := _arc((carried - knee).normalized(), (ankle - knee).normalized())
	var calf_now := turn_calf * turn_thigh * calf_world
	# All three written from the rotations read above: nothing read in between.
	pose.set_rotation(leg.thigh, (parent_world.inverse() * thigh_now).normalized())
	pose.set_rotation(leg.calf, (thigh_now.inverse() * calf_now).normalized())
	pose.set_rotation(leg.foot, (calf_now.inverse() * foot_world).normalized())

## Turns a limb's end about its joint by `turn`, in the world's axes.
func turn_foot(side: int, turn: Quaternion) -> void:
	var foot := legs[side].foot
	var world := turn * pose.world_rotation(foot)
	pose.set_rotation(foot, (pose.world_rotation(pose.parent[foot]).inverse() * world).normalized())

## Closes a hand's `fingers` (each a chain of bones from the knuckle out) by
## `angle` at every joint about `axis`, a world direction. The hand is read once
## and all of it written before it is read again.
func curl(side: int, fingers: Array, axis: Vector3, angle: float) -> void:
	for chain: PackedInt32Array in fingers:
		var above := pose.world_rotation(legs[side].foot)
		for bone in chain:
			var own := pose.rotation[bone]
			pose.rotation[bone] = (Quaternion((above.inverse() * axis).normalized(), angle) * own).normalized()
			above = above * own
	pose.invalidate_subtree(legs[side].foot)

## Sets a bone's local rotation.
func turn_local(bone: int, rotation: Quaternion) -> void:
	pose.set_rotation(bone, rotation)

## Sets a hand's finger bones' local rotations, by bone name: every write
## first, nothing read between them. DO NOT turn each finger with turn_local
## and read the hand back after each: that recomputes the hand once per finger.
func turn_fingers(side: int, fingers: Dictionary) -> void:
	var skeleton := pose.skeleton
	for bone in pose.descendants(legs[side].foot):
		var name := skeleton.get_bone_name(bone)
		if fingers.has(name):
			pose.rotation[bone] = fingers[name]
	pose.invalidate_subtree(legs[side].foot)

## The shortest turn taking unit vector `from` onto `to` (Babylon
## FromUnitVectorsToRef).
static func _arc(from: Vector3, to: Vector3) -> Quaternion:
	var d := from.dot(to)
	if d > 1.0 - 1e-7:
		return Quaternion.IDENTITY
	return Quaternion(from, to)
