class_name DfSprings
extends SkeletonModifier3D

# dfgk body/springs.ts (poolcore Springs): spring bones, the VRM algorithm --
# what Godot's SpringBoneSimulator3D runs and PKG's SpringChains configures.
# Each joint's tail keeps its momentum less drag, is pulled back toward where
# the pose would put it by stiffness, falls by gravity, and is held at the
# bone's length from the joint; the bone is then turned to point at it. Joints
# run parent first, every frame, on top of whatever posed the skeleton.
#
# The chains are the body's own: every SpringChains node the body scene carries
# (PKG's four groups: hair, wings and halo, straps and hems, the metal chains)
# gives its prefixes and numbers, and is switched off so the two do not both
# swing the same bones. Why not Godot's simulator: dfgk's slide-time wing
# correction pulls the tails toward the pose INSIDE the simulation (wing_hold),
# and folds the wings after it (wing_fold); the engine's simulator has no hook
# for either.
#
# Simulated in the figure root's own space (`center`): walking carries the
# chains along rather than leaving them trailing; turning and jumping still
# swing them. A group whose SpringChains had a ground plane collider keeps its
# tails FLOOR_RADIUS over the floor, so a hanging chain lies on the ground
# instead of in it. The body's other colliders (head, arms, legs) are not
# carried over: dfgk has none.
#
# One read of the skeleton's global poses, before any write, and one write per
# joint at the end; everything between is this script's own arithmetic (see
# DfPoseBuffer for why).

## [poolcore] The metal group's floor clearance, metres in the world.
const FLOOR_RADIUS := 0.03
## dfgk beriul.ts: the joints the slide-time correction pulls to the pose, and
## the two roots it folds back. A body without them has nothing to correct.
const WING_PREFIX := "Wing."
const WING_ROOTS: Array[String] = ["Wing.L", "Wing.R"]
## [DIAL] How much of the pull to the pose the slide wants, and how far it folds
## the roots back about the body's left axis, radians at wing_fold 1.
const WING_POSE_WEIGHT := 0.84
const WING_FOLD := 1.1

class Group:
	var prefixes: Array[String] = []
	var stiffness := 1.0
	var drag := 0.4
	var gravity := 0.0
	var radius := -INF

	func matches(bone_name: String) -> bool:
		for p in prefixes:
			if bone_name.begins_with(p):
				return true
		return false

class Joint:
	var bone := -1
	var parent := -1
	## Toward the child the joint aims at, in the bone's own frame.
	var axis := Vector3.ZERO
	## To that child, in the skeleton's space: the world length is this times
	## the skeleton's drawn scale.
	var length := 0.0
	var rest := Quaternion.IDENTITY
	var group: Group
	var wing := false
	var prev := Vector3.ZERO
	var cur := Vector3.ZERO
	var live := false

## The figure's root: the space the tails are simulated in, and the floor
## (its height). Set by DfFigure.
var figure_root: Node3D = null
## First-person wing corrections: from free swing (0) to held to the pose (1), and
## how far the roots are folded back, 0 to 1.
var wing_hold := 0.0
var wing_fold := 0.0

var _joints: Array[Joint] = []
## Bones whose global pose this frame depends on a joint above them, in
## parent-first order, and the bones outside that set they hang from.
var _affected := PackedByteArray()
var _anchors := PackedInt32Array()
var _wing_roots := PackedInt32Array()
var _hips := -1

## The groups the chains were built from.
var groups: Array[Group] = []

## Builds the chains from `chains` (SpringChains nodes) on the skeleton at rest.
func build(skeleton: Skeleton3D, chains: Array) -> void:
	var from_chains: Array[Group] = []
	for node: Node in chains:
		var g := Group.new()
		var weight := float(node.get("weight"))
		g.prefixes.assign(node.get("chain_prefixes"))
		g.stiffness = lerpf(float(node.get("chain_stiffness")), SpringChains.HEAVY_STIFFNESS, weight)
		g.drag = lerpf(float(node.get("chain_drag")), SpringChains.HEAVY_DRAG, weight)
		g.gravity = lerpf(float(node.get("chain_gravity")), SpringChains.HEAVY_GRAVITY, weight)
		for c in node.get_children():
			if c is SpringBoneCollisionPlane3D:
				g.radius = FLOOR_RADIUS
		from_chains.append(g)
		if node is SkeletonModifier3D:
			(node as SkeletonModifier3D).active = false
	build_groups(skeleton, from_chains)

## Builds the chains of `p_groups` on the skeleton at rest.
func build_groups(skeleton: Skeleton3D, p_groups: Array[Group]) -> void:
	groups = p_groups
	_joints.clear()
	_wing_roots.clear()
	var count := skeleton.get_bone_count()
	var group_of := func(bone: int) -> Group:
		var n := skeleton.get_bone_name(bone)
		for g in groups:
			if g.matches(n):
				return g
		return null
	var order := _parent_first(skeleton)
	_affected.resize(count)
	_affected.fill(0)
	var is_joint := PackedByteArray()
	is_joint.resize(count)
	for bone in order:
		var g: Group = group_of.call(bone)
		if g == null:
			continue
		var child := -1
		for c in skeleton.get_bone_children(bone):
			if group_of.call(c) == g and skeleton.get_bone_rest(c).origin.length_squared() > 1e-10:
				child = c
				break
		if child < 0:
			continue
		var j := Joint.new()
		j.bone = bone
		j.parent = skeleton.get_bone_parent(bone)
		j.axis = skeleton.get_bone_rest(child).origin.normalized()
		j.length = skeleton.get_bone_global_rest(bone).origin.distance_to(skeleton.get_bone_global_rest(child).origin)
		j.rest = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		j.group = g
		j.wing = skeleton.get_bone_name(bone).begins_with(WING_PREFIX)
		_joints.append(j)
		is_joint[bone] = 1
	var anchors := {}
	for bone in order:
		var p := skeleton.get_bone_parent(bone)
		if p >= 0 and (is_joint[p] == 1 or _affected[p] == 1):
			_affected[bone] = 1
	for j in _joints:
		if j.parent >= 0 and _affected[j.parent] == 0:
			anchors[j.parent] = true
	_anchors = PackedInt32Array(anchors.keys())
	for n in WING_ROOTS:
		var b := skeleton.find_bone(n)
		if b >= 0:
			_wing_roots.append(b)
	_hips = skeleton.find_bone("Hips")

static func _parent_first(skeleton: Skeleton3D) -> PackedInt32Array:
	var out := PackedInt32Array()
	var stack: Array[int] = []
	for i in skeleton.get_bone_count():
		if skeleton.get_bone_parent(i) < 0:
			stack.append(i)
	while not stack.is_empty():
		var b: int = stack.pop_back()
		out.append(b)
		var children := skeleton.get_bone_children(b)
		for k in range(children.size() - 1, -1, -1):
			stack.append(children[k])
	return out

## Forgets motion, as after a teleport: tails start again from the pose.
func reset() -> void:
	for j in _joints:
		j.live = false

func _process_modification_with_delta(delta: float) -> void:
	var skeleton := get_skeleton()
	if skeleton == null or _joints.is_empty() or figure_root == null:
		return
	var root_xf := figure_root.global_transform
	# The floor is the root's own height, so in the root's space it is at 0.
	simulate(skeleton, delta, root_xf.origin, root_xf.basis.get_rotation_quaternion(), 0.0)

## Whether every tail has started and moved less than `tolerance` (metres)
## on the last step.
func settled(tolerance: float) -> bool:
	for j in _joints:
		if not j.live or j.cur.distance_squared_to(j.prev) >= tolerance * tolerance:
			return false
	return true

## Steps the chains of `skeleton` by `delta` seconds (0: only turns the bones
## again over a pose rebuilt under them), simulated in the space of `center`
## turned by `center_turn`, the floor at `local_floor` in it. `motion`, if
## given, has `inertia` (a Vector3 added to every tail each step) and
## `project(tail) -> Vector3` (contact: a tail moved out of what it is in),
## both in that space.
func simulate(skeleton: Skeleton3D, delta: float, center: Vector3, center_turn: Quaternion, local_floor: float, motion: Object = null) -> void:
	if _joints.is_empty():
		return
	var to_world := skeleton.global_transform
	var sk_turn := to_world.basis.get_rotation_quaternion()
	var drawn := to_world.basis.get_scale().x
	var unturn := center_turn.inverse()
	var step := minf(delta, 1.0 / 30.0)
	var down := unturn * Vector3.DOWN
	var inertia: Vector3 = motion.inertia if motion != null else Vector3.ZERO
	# Every global pose this frame needs from outside the chains, read before
	# anything is written.
	var known := {}
	for a in _anchors:
		known[a] = skeleton.get_bone_global_pose(a)
	var hips_pose := skeleton.get_bone_global_pose(_hips) if _hips >= 0 and wing_fold > 0.0 else Transform3D.IDENTITY
	var written := {}
	for j in _joints:
		var parent_global: Transform3D = known[j.parent] if known.has(j.parent) else _global_of(skeleton, j.parent, known)
		var node_global := parent_global * Transform3D(Basis(j.rest).scaled(skeleton.get_bone_pose_scale(j.bone)), skeleton.get_bone_pose_position(j.bone))
		var head := unturn * (to_world * node_global.origin - center)
		var world := (sk_turn * node_global.basis.get_rotation_quaternion()).normalized()
		var length := j.length * drawn
		# Where the pose alone would put the tail, in the body's space.
		var dir := unturn * (world * j.axis)
		if not j.live or head.distance_to(j.cur) > length * 4.0 + 1.0:
			j.cur = head + dir * length
			j.prev = j.cur
			j.live = true
		if step > 0.0:
			var g := j.group
			var velocity := (j.cur - j.prev) * (1.0 - g.drag)
			var next := j.cur + velocity + dir * (g.stiffness * step) + down * (g.gravity * step) + inertia
			next = head + (next - head).normalized() * length
			var pose_weight := WING_POSE_WEIGHT * wing_hold if j.wing else 0.0
			if pose_weight > 0.0:
				# Kept in the simulation, so releasing it cannot reveal a stored swing.
				next = next.lerp(head + dir * length, pose_weight)
				next = head + (next - head).normalized() * length
			if next.y < local_floor + g.radius:
				next.y = local_floor + g.radius
				next = head + (next - head).normalized() * length
			if motion != null:
				next = motion.project(next)
				next = head + (next - head).normalized() * length
			j.prev = j.cur
			j.cur = next
		# From the pose's direction to the tail's: a turn between body-space
		# directions, carried back into the world.
		var aim := (j.cur - head).normalized()
		var turn := Quaternion(dir.normalized(), aim) if aim.length_squared() > 0.5 else Quaternion.IDENTITY
		var world_turn := center_turn * turn * unturn
		var parent_world := (sk_turn * parent_global.basis.get_rotation_quaternion()).normalized()
		var local := (parent_world.inverse() * world_turn * world).normalized()
		known[j.bone] = parent_global * Transform3D(Basis(local).scaled(skeleton.get_bone_pose_scale(j.bone)), skeleton.get_bone_pose_position(j.bone))
		written[j.bone] = local
	# The sliding hips tip the wing roots toward the camera even at rest. Folded
	# back in the hips' space, without feeding the fold into the springs.
	if wing_fold > 0.0 and _hips >= 0:
		var axis := center_turn * Vector3(1, 0, 0)
		var fold := Quaternion(axis.normalized(), wing_fold * WING_FOLD)
		var hips := (sk_turn * hips_pose.basis.get_rotation_quaternion()).normalized()
		var in_hips := hips.inverse() * fold * hips
		for b in _wing_roots:
			var current: Quaternion = written[b] if written.has(b) else skeleton.get_bone_pose_rotation(b)
			written[b] = (in_hips * current).normalized()
	for b: int in written:
		skeleton.set_bone_pose_rotation(b, written[b])

## A bone between two joints that is not one itself: from its parent's pose
## this frame and its own local pose.
func _global_of(skeleton: Skeleton3D, bone: int, known: Dictionary) -> Transform3D:
	if known.has(bone):
		return known[bone]
	var p := skeleton.get_bone_parent(bone)
	var pg := Transform3D.IDENTITY if p < 0 else _global_of(skeleton, p, known)
	var g := pg * skeleton.get_bone_pose(bone)
	known[bone] = g
	return g
