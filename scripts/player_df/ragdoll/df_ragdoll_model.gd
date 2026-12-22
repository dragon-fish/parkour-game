class_name DfRagdollModel
extends RefCounted

# A skinned body a ragdoll can pose (dfgk's posed root, its RestPose and its
# BeriulFit together): the root node the ragdoll places, its skeleton, every
# bone's rest in the root's frame, and which bone plays each of dfgk's part
# names.
#
# TWO FITS, dfgk's two. The UAL mannequin's ("mannequin": its crown measured
# off its meshes, a toe leaf, fingers reached from the hand) and Beriul's
# ("beriul": every size from her bones, a head fitted round the Head bone at
# her drawn scale). Every worn body is fitted as Beriul: its bones are named
# by Godot's humanoid profile, which BERIUL_BONES maps dfgk's names onto, and
# the mannequin's crown and leaf bones belong to the UAL rig alone.
#
# Bones are humanoid-profile names. dfgk's spine_03 is the bone the arms and
# neck hang from: UpperChest on a rig that has its own, Chest where the
# UpperChest is missing or was spliced in (BoneSplice) at the Chest's place.

## dfgk's part names onto humanoid-profile bones, for either side's suffix.
const COMMON := {pelvis = "Hips", spine_01 = "Spine", neck_01 = "Neck", Head = "Head"}
const LIMBS := {upperarm = "UpperArm", lowerarm = "LowerArm", hand = "Hand", thigh = "UpperLeg",
	calf = "LowerLeg", foot = "Foot", ball = "Toes", middle_03 = "MiddleDistal"}

var root: Node3D
var skeleton: Skeleton3D
## "mannequin" or "beriul".
var fit := "beriul"
## The head bone's size against the model's own (dfgk headScale), for the beriul fit.
var head_scale := 1.0
## The mannequin fit's crown: the top of its meshes, in the model's units.
var crown := 0.0
## The skeleton in the root's frame.
var skeleton_in_root := Transform3D.IDENTITY
## dfgk part name -> bone index.
var names := {}
## Per bone, its rest in the root's frame: turn and place (model units).
var rest_rotation: Array[Quaternion] = []
var rest_position := PackedVector3Array()
## The root's turn in the root's frame: identity, but what a parentless bone's
## parent rest is.
var _root_turn := Quaternion.IDENTITY
## The spring groups the body's own SpringChains give, if it has any (DfSprings.Group).
var spring_groups: Array = []

static func make(p_root: Node3D, p_skeleton: Skeleton3D, p_fit: String, p_head_scale: float = 1.0) -> DfRagdollModel:
	var m := DfRagdollModel.new()
	m.root = p_root
	m.skeleton = p_skeleton
	m.fit = p_fit
	m.head_scale = p_head_scale
	if not m._build():
		return null
	return m

func _build() -> bool:
	skeleton_in_root = Transform3D.IDENTITY
	var n: Node = skeleton
	while n != root and n is Node3D:
		skeleton_in_root = (n as Node3D).transform * skeleton_in_root
		n = n.get_parent()
	var count := skeleton.get_bone_count()
	rest_rotation.resize(count)
	rest_position.resize(count)
	var turn := skeleton_in_root.basis.get_rotation_quaternion()
	_root_turn = turn
	for b in count:
		var rest := skeleton.get_bone_global_rest(b)
		rest_rotation[b] = (turn * rest.basis.get_rotation_quaternion()).normalized()
		rest_position[b] = skeleton_in_root * rest.origin
	for key: String in COMMON:
		names[key] = skeleton.find_bone(COMMON[key])
	var spliced := false
	for node in skeleton.get_children():
		if node is BoneSplice and (node as BoneSplice).bone_name == "UpperChest":
			spliced = true
	var upper := skeleton.find_bone("UpperChest")
	names["spine_03"] = upper if upper >= 0 and not spliced else skeleton.find_bone("Chest")
	for side: String in ["l", "r"]:
		var prefix := "Left" if side == "l" else "Right"
		for key: String in LIMBS:
			names[key + "_" + side] = skeleton.find_bone(prefix + String(LIMBS[key]))
		names["ball_leaf_" + side] = skeleton.find_bone("ball_leaf_" + side)
	var needed := ["pelvis", "spine_01", "spine_03", "neck_01", "Head"]
	for side: String in ["l", "r"]:
		for key in ["upperarm", "lowerarm", "hand", "thigh", "calf", "foot"]:
			needed.append(key + "_" + side)
		needed.append(("ball_leaf_" if fit == "mannequin" else "ball_") + side)
		if fit == "beriul":
			needed.append("middle_03_" + side)
	for key: String in needed:
		if int(names[key]) < 0:
			push_warning("DfRagdollModel: %s has no bone for %s" % [root.name, key])
			return false
	if fit == "mannequin":
		for mesh: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			crown = maxf(crown, mesh.get_aabb().end.y)
	return true

func bone(part_name: String) -> int:
	return names[part_name]

## A bone's rest turn in the root's frame; the root's own for no bone (-1).
func rest_turn(b: int) -> Quaternion:
	return rest_rotation[b] if b >= 0 else _root_turn

## The root's drawn size now.
func mount() -> float:
	return root.global_transform.basis.get_scale().x

## A bone's turn and place in the world as the skeleton has it now.
func world_rotation(b: int) -> Quaternion:
	return (skeleton.global_transform.basis * skeleton.get_bone_global_pose(b).basis).get_rotation_quaternion()

func world_position(b: int) -> Vector3:
	return skeleton.global_transform * skeleton.get_bone_global_pose(b).origin

# --- handing the body to a ragdoll ------------------------------------------

var _held: Dictionary = {}

## dfgk Mannequin.takeBody(): every bone back at rest and the root turned to
## the world's axes, what was there kept for give_back().
func take() -> void:
	var poses: Array = []
	for b in skeleton.get_bone_count():
		poses.append([skeleton.get_bone_pose_position(b), skeleton.get_bone_pose_rotation(b), skeleton.get_bone_pose_scale(b)])
	_held = {poses = poses, transform = root.global_transform}
	skeleton.reset_bone_poses()
	var size := mount()
	root.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), root.global_position)

## Puts back what take() kept.
func give_back() -> void:
	if _held.is_empty():
		return
	var poses: Array = _held.poses
	for b in poses.size():
		skeleton.set_bone_pose_position(b, poses[b][0])
		skeleton.set_bone_pose_rotation(b, poses[b][1])
		skeleton.set_bone_pose_scale(b, poses[b][2])
	root.global_transform = _held.transform
	_held = {}
