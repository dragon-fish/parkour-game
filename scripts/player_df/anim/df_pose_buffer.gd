class_name DfPoseBuffer
extends RefCounted

# The figure's pose for one frame, worked out apart from the Skeleton3D and
# written to it ONCE (commit()). Every bone's local pose, and its pose in the
# skeleton's space computed on demand from its ancestors and cached until a
# write above it.
#
# WHY NOT WORK ON THE SKELETON DIRECTLY: Skeleton3D.get_bone_global_pose()
# after a set_bone_pose_*() recomputes every dirty bone first, so a loop that
# turns a bone and then reads the next one's global pose recomputes the
# subtree on every step -- thousands of matrix products a frame for a body
# with hair chains. DO NOT read a skeleton's global pose between writes: write
# here, read here, commit once at the end. Whoever writes bones after this
# buffer (IK on a SkeletonModifier3D, the springs) batches its own writes the
# same way.
#
# Spaces: "local" is the bone's pose against its parent, as Skeleton3D's
# set_bone_pose_*() take it; "global" is the skeleton's own space; "world" goes
# through `to_world`, the skeleton node's world transform, set by the figure
# each frame.

var skeleton: Skeleton3D
var count := 0
var parent := PackedInt32Array()
var rest_position := PackedVector3Array()
var rest_rotation: Array[Quaternion] = []
var rest_scale := PackedVector3Array()
var position := PackedVector3Array()
var rotation: Array[Quaternion] = []
var scale := PackedVector3Array()
## The skeleton node in the world, this frame. Uniformly scaled.
var to_world := Transform3D.IDENTITY

## Bones in depth-first order, and for each order position where its subtree
## ends (exclusive): a subtree is one contiguous run of the order.
var _order := PackedInt32Array()
var _at := PackedInt32Array()
var _end := PackedInt32Array()
var _global: Array[Transform3D] = []
var _valid := PackedByteArray()
## Bones commit() writes: every bone a clip or a correction may set.
var _written := PackedByteArray()

## Sampling buffers keep only rest data. Their source scene is released at mount.
func _init(p_skeleton: Skeleton3D, writable := true) -> void:
	skeleton = p_skeleton
	count = skeleton.get_bone_count()
	parent.resize(count)
	rest_position.resize(count)
	rest_scale.resize(count)
	position.resize(count)
	scale.resize(count)
	rest_rotation.resize(count)
	rotation.resize(count)
	_global.resize(count)
	_valid.resize(count)
	_written.resize(count)
	_at.resize(count)
	_end.resize(count)
	var children := {}
	var roots: Array[int] = []
	for i in count:
		var p := skeleton.get_bone_parent(i)
		parent[i] = p
		if p < 0:
			roots.append(i)
		else:
			if not children.has(p):
				children[p] = []
			children[p].append(i)
		var rest := skeleton.get_bone_rest(i)
		rest_position[i] = rest.origin
		rest_rotation[i] = rest.basis.get_rotation_quaternion()
		rest_scale[i] = rest.basis.get_scale()
	# Depth-first: the order, and each subtree's extent in it.
	for r in roots:
		_visit(r, children)
	if not writable:
		skeleton = null
	reset()

func _visit(bone: int, children: Dictionary) -> void:
	var k := _order.size()
	_order.append(bone)
	_at[bone] = k
	for c: int in children.get(bone, []):
		_visit(c, children)
	_end[k] = _order.size()

## Every bone back at rest, nothing marked for writing.
func reset() -> void:
	for i in count:
		position[i] = rest_position[i]
		rotation[i] = rest_rotation[i]
		scale[i] = rest_scale[i]
		_valid[i] = 0

## Marks `bone` as one commit() writes from now on.
func write_bone(bone: int) -> void:
	_written[bone] = 1

func set_rotation(bone: int, q: Quaternion) -> void:
	rotation[bone] = q
	_invalidate(bone)

func set_position(bone: int, p: Vector3) -> void:
	position[bone] = p
	_invalidate(bone)

func set_scale(bone: int, s: Vector3) -> void:
	scale[bone] = s
	_invalidate(bone)

## The whole buffer changed (a clip was sampled into it): nothing cached holds.
func invalidate_all() -> void:
	_valid.fill(0)

## `bone` and everything below it were written directly (rotation[] etc.):
## nothing cached for them holds.
func invalidate_subtree(bone: int) -> void:
	var k := _at[bone]
	for j in range(k, _end[k]):
		_valid[_order[j]] = 0

func _invalidate(bone: int) -> void:
	# Already invalid means the whole subtree already is.
	if _valid[bone] == 0:
		return
	var k := _at[bone]
	for j in range(k, _end[k]):
		_valid[_order[j]] = 0

func local_pose(bone: int) -> Transform3D:
	return Transform3D(Basis(rotation[bone]).scaled(scale[bone]), position[bone])

## The bone's pose in the skeleton's space.
func global_pose(bone: int) -> Transform3D:
	if _valid[bone] == 1:
		return _global[bone]
	var p := parent[bone]
	var g := local_pose(bone) if p < 0 else global_pose(p) * local_pose(bone)
	_global[bone] = g
	_valid[bone] = 1
	return g

func world_position(bone: int) -> Vector3:
	return to_world * global_pose(bone).origin

## The bone's rotation in the world, scale left out.
func world_rotation(bone: int) -> Quaternion:
	return (to_world.basis * global_pose(bone).basis).get_rotation_quaternion()

## Turns `bone` by `turn`, a rotation in the WORLD's axes about the bone's own
## joint: its local rotation becomes parent^-1 * turn * parent * local.
func turn_in_world(bone: int, turn: Quaternion) -> void:
	var p := parent[bone]
	var parent_world := to_world.basis.get_rotation_quaternion() if p < 0 else world_rotation(p)
	set_rotation(bone, (parent_world.inverse() * turn * parent_world * rotation[bone]).normalized())

## Sets `bone`'s local position so its joint lands at `world`.
func set_world_position(bone: int, world: Vector3) -> void:
	var in_skeleton := to_world.affine_inverse() * world
	var p := parent[bone]
	set_position(bone, in_skeleton if p < 0 else global_pose(p).affine_inverse() * in_skeleton)

## The bones below `bone`, itself not included, parents before children.
func descendants(bone: int) -> PackedInt32Array:
	var k := _at[bone]
	return _order.slice(k + 1, _end[k])

## Writes every marked bone's local pose to the skeleton.
func commit() -> void:
	for i in count:
		if _written[i] == 0:
			continue
		skeleton.set_bone_pose_position(i, position[i])
		skeleton.set_bone_pose_rotation(i, rotation[i])
		skeleton.set_bone_pose_scale(i, scale[i])
