class_name DfRagdollPose
extends RefCounted

# dfgk body/ragdoll.ts RagdollPose: the sixteen parts of a body -- where each
# one is, how it is turned, its capsule, its mass, its hit capsules, and the
# joint to its parent -- sized off a model's bones (DfRagdollModel) for a body
# `height` tall. Either from rest, leaned by `tilt` and dropped at `origin`
# (the ragdoll lab), or `live`: each part on its bone as the body is posed now
# (a death taking over the figure's pose). `p_mount` is the model's drawn size
# from rest (0 for the mannequin's own).
#
# Every part's turn is a change from the bind frame both fits share: facing
# +Z, Y up, left at +X. The bind pose is where every joint's angles are zero.
#
# THE MODEL'S MOUNT INCLUDES ITS UNIT CONVERSION. Widths and masses scale with
# the stature (`scale`) only, never with the units the model was authored in
# (`mount`).
#
# The hit capsules are where shots meet a part. Unlike the physics capsule,
# which stops a radius short of each joint so neighbours do not collide, these
# reach into some joints, so a bent elbow or knee leaves no gap to shoot
# through. Only the side that hurts less reaches: a joint never scores more
# than either side, and a head reaching over the neck would turn throat shots
# into headshots.

const RADIANS := PI / 180.0

class HitCapsule:
	extends RefCounted
	## Ends relative to the part's centre, in its bind frame.
	var a: Vector3
	var b: Vector3
	var radius: float

	func _init(p_a: Vector3, p_b: Vector3, p_radius: float) -> void:
		a = p_a
		b = p_b
		radius = p_radius

class Part:
	extends RefCounted
	## dfgk's part name (pelvis, spine_01, spine_03, Head, upperarm_l, ...).
	var name: String
	## The body's centre in the world, and its turn from the bind frame.
	var position: Vector3
	var rotation: Quaternion
	var mass: float
	## Half the capsule's core, from its centre, in the bind frame.
	var end: Vector3
	var radius: float
	var hits: Array[HitCapsule] = []
	## The capsule's centre in the root's frame at the model's drawn size.
	var center: Vector3
	var bone: int
	## The bone's rest turn, and its skeleton parent's inverted, in the root's frame.
	var rest_rotation: Quaternion
	var parent_inverse: Quaternion
	## The joint to the parent part: its index, the pivot from each centre in
	## its bind frame, and the angle limits about X, Y and Z, degrees. -1 for the
	## pelvis.
	var parent := -1
	var a := Vector3.ZERO
	var b := Vector3.ZERO
	var limits: Array = []

var parts: Array[Part] = []
var model: DfRagdollModel
var pelvis: Vector3
var mount: float
var scale: float

func _init(p_model: DfRagdollModel, height: float, origin: Vector3, tilt: float, p_mount: float, live: bool = false) -> void:
	model = p_model
	var beriul := model.fit == "beriul"
	var crown := model.crown
	scale = height / (1.8 if beriul else crown)
	# Live, the size the body is drawn at; else the one given, or the
	# mannequin's own (0): its stature over its crown.
	mount = model.mount() if live else (p_mount if p_mount > 0.0 else scale)
	pelvis = _point("pelvis")
	var lean := Quaternion(Vector3.RIGHT, tilt * RADIANS)

	var hips := pelvis + (_offset(0, -0.09, -0.01) if beriul else _offset(0, 0.045, 0.035))
	var hip := _add("pelvis", hips + _offset(-0.16, 0, 0), hips + _offset(0.16, 0, 0), 0.105, 11.0, null, [], Quaternion.IDENTITY, [false, false], origin, lean, live)
	# Neither the lower back nor the chest reaches into their joint: the spine
	# bends there, so either cap would surface in front of the other and take
	# mid-chest or belly shots.
	var back := _add("spine_01", _point("spine_01"), _point("spine_03"), 0.115, 9.0, hip,
		[[-15.0, 28.0], [-20.0, 20.0], [-16.0, 16.0]], Quaternion.IDENTITY, [true, false], origin, lean, live)
	# UAL has a long neck: the upper torso ends at the base of its skull, so
	# hits do not lean on a large tolerance to bridge the neck.
	var skull := _point("Head")
	var chest_base := _point("spine_03") + _offset(0, -0.04 if beriul else -0.01, 0)
	var chest_top := _point("neck_01") + _offset(0, 0.04, 0) if beriul else skull
	var chest := _add("spine_03", chest_base, chest_top, 0.12, 14.0, back,
		[[-12.0, 22.0], [-18.0, 18.0], [-15.0, 15.0]], Quaternion.IDENTITY, [false, false], origin, lean, live)
	# One capsule up the spine is too narrow for the shoulders: a second spans
	# them, ending at the shoulder joints so it never takes the upper arms' hits.
	var shoulders := 0.07 * scale
	var across := (_point("upperarm_r") - _point("upperarm_l")).normalized() * shoulders
	chest.hits.append(HitCapsule.new(_point("upperarm_l") + across - chest.center, _point("upperarm_r") - across - chest.center, shoulders))
	# The skull is fitted round Head in the model's space. Hair, horns and halo
	# reach beyond it.
	var head_size := mount * model.head_scale if beriul else 0.0
	var start := skull + Vector3(0, -0.012, 0.009) * head_size if beriul else skull
	# The live mannequin is fitted by its neck's height: its crown and Head
	# pivot use the same mount, even with a shorter movement capsule.
	var top := skull + Vector3(0, 0.193, 0.009) * head_size if beriul else Vector3(0, crown, 0.005) * mount
	_add("Head", start, top, 0.095 * head_size / scale if beriul else 0.1, 5.0, chest,
		[[-35.0, 45.0], [-55.0, 55.0], [-30.0, 30.0]], Quaternion.IDENTITY, [false, false], origin, lean, live)
	# The chest's capsule is too wide to reach the head without bulging round
	# the neck: a thin one spans the neck, from the chest's top into the head,
	# scored as chest.
	var neck := _point("neck_01")
	chest.hits.append(HitCapsule.new(neck - chest.center, start - chest.center, (0.05 if beriul else 0.055) * scale))
	for side: int in [1, -1]:
		var s := "_l" if side == 1 else "_r"
		var upper := _add("upperarm" + s, _point("upperarm" + s), _point("lowerarm" + s), 0.058, 2.2, chest,
			[[-55.0, 55.0], [-70.0, 70.0], [-88.0, 65.0] if side == 1 else [-65.0, 88.0]],
			Quaternion(Vector3.BACK, -side * 57.0 * RADIANS), [true, false], origin, lean, live)
		var lower := _add("lowerarm" + s, _point("lowerarm" + s), _point("hand" + s), 0.047, 1.4, upper,
			[[0.0, 0.0], [-140.0, 0.0] if side == 1 else [0.0, 140.0], [0.0, 0.0]],
			Quaternion(Vector3.UP, -side * 22.0 * RADIANS), [true, false], origin, lean, live)
		var fingers := _point("middle_03" + s) + _offset(side * 0.022, 0, 0) if beriul else _point("hand" + s) + _offset(side * 0.225, 0, 0)
		_add("hand" + s, _point("hand" + s), fingers, 0.048, 0.55, lower,
			[[-20.0, 20.0], [-35.0, 35.0], [-45.0, 45.0]], Quaternion.IDENTITY, [true, false], origin, lean, live)
		var leg := _add("thigh" + s, _point("thigh" + s), _point("calf" + s), 0.077, 7.5, hip,
			[[-105.0, 25.0], [-30.0, 30.0], [-15.0, 55.0] if side == 1 else [-55.0, 15.0]],
			Quaternion(Vector3.RIGHT, -12.0 * RADIANS), [true, false], origin, lean, live)
		var shin := _add("calf" + s, _point("calf" + s), _point("foot" + s), 0.061, 3.9, leg,
			[[0.0, 138.0], [0.0, 0.0], [0.0, 0.0]], Quaternion(Vector3.RIGHT, 24.0 * RADIANS), [true, false], origin, lean, live)
		var toes := _point("ball" + s) + _offset(0, 0.035, 0.067) if beriul else _point("ball_leaf" + s) + _offset(0, 0.04, 0.02)
		_add("foot" + s, _point("foot" + s) + _offset(0, -0.045, -0.065), toes, 0.059, 1.15, shin,
			[[-25.0, 45.0], [-15.0, 15.0], [-18.0, 18.0]], Quaternion.IDENTITY, [false, false], origin, lean, live)

## A bone's rest place in the root's frame at the drawn size.
func _point(part_name: String) -> Vector3:
	return model.rest_position[model.bone(part_name)] * mount

func _offset(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z) * scale

## `joints`: which ends of the hit capsule reach into their joint; the others
## stop a radius short, as the physics capsule does.
func _add(part_name: String, start: Vector3, finish: Vector3, width: float, mass: float, parent: Part,
		limits: Array, pose: Quaternion, joints: Array, origin: Vector3, lean: Quaternion, live: bool) -> Part:
	var bone := model.bone(part_name)
	var center := (start + finish) * 0.5
	var radius := width * scale
	var end := finish - start
	end *= maxf(0.005 * scale, end.length() / 2.0 - radius) / end.length()
	var hit := HitCapsule.new(start - center if joints[0] else -end, finish - center if joints[1] else end, radius)
	# Centres are rebuilt round shared pivots, and only world turns are copied
	# from a live pose: the first-person and chase bodies can be drawn at
	# different sizes.
	var rotation: Quaternion
	if live:
		rotation = (model.world_rotation(bone) * model.rest_rotation[bone].inverse()).normalized()
	elif parent != null:
		rotation = parent.rotation * pose
	else:
		rotation = lean
	var anchor := _point(part_name)
	var a := anchor - parent.center if parent != null else Vector3.ZERO
	var b := anchor - center
	# A live pose sits each part on its bone: the chest is one rigid part, so
	# chaining from it would leave the arms where a resting clavicle puts them.
	var pivot: Vector3
	if live and parent != null:
		pivot = model.world_position(bone)
	elif parent != null:
		pivot = parent.position + parent.rotation * a
	else:
		pivot = origin
	var part := Part.new()
	part.name = part_name
	part.position = pivot - rotation * b
	part.rotation = rotation
	part.mass = mass * scale * scale * scale
	part.end = end
	part.radius = radius
	part.hits.append(hit)
	part.center = center
	part.bone = bone
	part.rest_rotation = model.rest_rotation[bone]
	part.parent_inverse = model.rest_turn(model.skeleton.get_bone_parent(bone)).inverse()
	if parent != null and not limits.is_empty():
		part.parent = parts.find(parent)
		part.a = a
		part.b = b
		part.limits = limits
	parts.append(part)
	return part

## The part named `part_name`, or null.
func part(part_name: String) -> Part:
	for p in parts:
		if p.name == part_name:
			return p
	return null

## Every part's mass together.
func total_mass() -> float:
	var total := 0.0
	for p in parts:
		total += p.mass
	return total
