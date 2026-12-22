extends ParkourTest

# dfgk packages/body/test/free-shoulder.test.ts: DfLegRig's floating chain. An
# anchored reach moves the chain's root to its anchor and still brings the end
# to the target, bending toward the anchor's way; without an anchor the root
# stays where the pose has it.

var _skeleton: Skeleton3D
var _pose: DfPoseBuffer
var _rig: DfLegRig
var _left: DfLegRig.Limb

func before_each() -> void:
	_skeleton = Skeleton3D.new()
	_skeleton.add_bone("torso")
	var arm := func() -> DfLegRig.Limb:
		var bones := PackedInt32Array()
		var parent := 0
		for length in [0.1, 0.3, 0.3, 0.1]:
			var b := _skeleton.get_bone_count()
			_skeleton.add_bone("b%d" % b)
			_skeleton.set_bone_parent(b, parent)
			_skeleton.set_bone_rest(b, Transform3D(Basis.IDENTITY, Vector3(0.0, -length, 0.0)))
			bones.append(b)
			parent = b
		return DfLegRig.Limb.new(bones[0], bones[1], bones[2], bones[3])
	_left = arm.call()
	var right: DfLegRig.Limb = arm.call()
	_skeleton.reset_bone_poses()
	_pose = DfPoseBuffer.new(_skeleton)
	# The torso turned and scaled in the world, as dfgk's.
	_pose.to_world = Transform3D(Basis.from_euler(Vector3(0.2, 0.7, 0.0)).scaled(Vector3.ONE * 1.2), Vector3.ZERO)
	var limbs: Array[DfLegRig.Limb] = [_left, right]
	_rig = DfLegRig.new(_pose, 0, limbs, 1.2, Transform3D.IDENTITY)

func after_each() -> void:
	_skeleton.free()

func test_a_floating_shoulder_reaches_a_distant_wrist_and_releases_both_rotation_and_translation() -> void:
	var rest := _pose.position[_left.thigh]
	var target := Vector3(0.3, -0.4, -1.0)
	var anchor := DfLegRig.LimbAnchor.new(Vector3(-0.1, -0.2, 0.0), Vector3.DOWN)
	_rig.reach(0, target, Vector3(0, 0, 1), true, anchor)
	assert_lt(_pose.world_position(_left.foot).distance_to(target), 1e-5, "the wrist on the target")
	assert_false(_pose.position[_left.thigh].is_equal_approx(rest), "the shoulder moved")
	# The next frame starts from the clip's pose again.
	_rig.restore()
	_pose.reset()
	assert_true(_pose.position[_left.thigh].is_equal_approx(rest), "the shoulder's place given back")
	assert_true(_pose.rotation[_left.thigh].is_equal_approx(Quaternion.IDENTITY), "the shoulder's turn given back")
	# A reachable grip keeps its floating shoulder and elbow plane as the view pitches up.
	var up := DfLegRig.LimbAnchor.new(Vector3(0.2, -0.15, 0.12), Vector3(0, 0, -1))
	var raised := up.origin + Vector3(0.0, 0.52, 0.0)
	_rig.reach(0, raised, Vector3(0, 0, 1), true, up)
	assert_lt(_pose.world_position(_left.thigh).distance_to(up.origin), 1e-5, "the shoulder at its anchor")
	assert_lt(_pose.world_position(_left.foot).distance_to(raised), 1e-5, "the wrist on the raised grip")
	assert_gt((_pose.world_position(_left.calf) - up.origin).dot(up.bend), 0.0, "the elbow bent the anchor's way")
	_rig.restore()
	_pose.reset()
	assert_null(_rig.anchors[0], "no anchor kept past restore()")
	_rig.reach(0, target, Vector3(0, 0, 1), true)
	assert_true(_pose.position[_left.thigh].is_equal_approx(rest), "unanchored, the shoulder stays")
	assert_gt(_pose.world_position(_left.foot).distance_to(target), 0.1, "and the wrist falls short")
