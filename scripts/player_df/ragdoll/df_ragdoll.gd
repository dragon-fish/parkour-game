class_name DfRagdoll
extends Node3D

# dfgk body/ragdoll.ts Ragdoll: a DfRagdollPose made physical, and the model
# it poses. Sixteen rigid bodies in the world, one capsule each, and fifteen
# 6DoF joints, built through PhysicsServer3D directly so each joint's frame is
# given as dfgk gives it: the bind frame of each body, at the pivot.
#
# WHY NOT PhysicalBoneSimulator3D. Its bodies hang off the skeleton (scaled by
# the model's mount: scaled physics bodies are unreliable), each centred on its
# bone with the joint frame on the bone, and it writes whole bone poses back.
# dfgk's bodies are world-space and unscaled, centred where the fit puts the
# capsule (the pelvis lies across the hips, a foot's runs heel to toe), and it
# writes back TURNS ONLY: only the pelvis moves the model, so a joint the
# solver lets drift never stretches the skin.
#
# Jolt differs from Havok here, and how it is closed:
# - A 6DoF joint's angles are measured the other way round: Jolt (through
#   Godot) allows -upper..-lower of the turn of the child's frame against the
#   parent's. Each dfgk limit [lo, hi] is given as [-hi, -lo].
# - Jolt splits a 6DoF joint's turn into a twist about X and a swing about Y
#   and Z (a pyramid); Havok's three angles are not the same split. The limits
#   are dfgk's, unchanged: the joints that bend about one axis (knees, elbows)
#   or barely at all read alike, and the wide ones (shoulders, hips) differ
#   only near the corners of their range.
# - Havok's axis friction is a torque the joint resists turning with: here a
#   motor on each angular axis aiming at no speed, limited to the same torque.
# - dfgk steps the world in four substeps while a ragdoll exists. Godot steps
#   every space once a tick and has no per-space substeps; raising the tick
#   rate would change every other body and the player's own 60 Hz clock. The
#   bodies cast their motion instead (continuous collision), which is what
#   the substeps bought against limbs passing through a tread's edge.
# - Gravity: dfgk's dynamic bodies fall at 16 m/s^2; the project's is Godot's
#   default. gravity_scale makes up the difference.
# - Friction: dfgk combines the doll's 0.82 with a surface by the larger of
#   the two over Havok statics' 0.2. Godot takes the smaller unless a material
#   is rough, over statics at 1.0: the same 0.82 either way. The doll's own
#   parts meet at 0.82.

## A collision layer of their own: the doll meets the world and itself, and the
## player's moves, probes, eye and rays never see it (dfgk SIMULATION_ONLY).
const LAYER := 1 << 7
## What the doll's bodies collide with: the world and each other.
const MASK := 1 | LAYER
## dfgk's world gravity for dynamic bodies, m/s^2.
const GRAVITY := 16.0
const FRICTION := 0.82
const ANGULAR_DAMPING := 1.8
const LINEAR_DAMPING := 0.08
## Joint friction: this times the child's mass and the stature, N m.
const JOINT_FRICTION := 0.22
## Seconds every body and every spring must have been still before the pose
## is frozen.
const QUIET_TIME := 0.25

var pose: DfRagdollPose
var model: DfRagdollModel
## One per part, in the pose's order.
var bodies: Array[RigidBody3D] = []
var joints: Array[RID] = []
## Microseconds the last step() took.
var step_usec := 0

var _quiet := 0.0
var _material := PhysicsMaterial.new()

## Builds the doll for `p_pose`, every part moving at `velocity`, under
## `parent`. `exclude` are bodies it never collides with (the player's own).
static func spawn(p_pose: DfRagdollPose, velocity: Vector3, parent: Node, exclude: Array[RID] = []) -> DfRagdoll:
	var doll := DfRagdoll.new()
	doll.name = "Ragdoll"
	doll.pose = p_pose
	doll.model = p_pose.model
	parent.add_child(doll)
	doll._build(velocity, exclude)
	return doll

func _build(velocity: Vector3, exclude: Array[RID]) -> void:
	top_level = true
	_material.friction = FRICTION
	_material.bounce = 0.0
	var gravity_scale := GRAVITY / float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	for part in pose.parts:
		var body := RigidBody3D.new()
		body.name = part.name
		body.top_level = true
		body.collision_layer = LAYER
		body.collision_mask = MASK
		body.mass = part.mass
		body.gravity_scale = gravity_scale
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.linear_damp = LINEAR_DAMPING
		body.angular_damp = ANGULAR_DAMPING
		body.continuous_cd = true
		body.physics_material_override = _material
		var shape := CapsuleShape3D.new()
		shape.radius = part.radius
		shape.height = 2.0 * part.end.length() + 2.0 * part.radius
		var collider := CollisionShape3D.new()
		collider.shape = shape
		# The capsule's axis, Y, along the part's end.
		collider.basis = Basis(Quaternion(Vector3.UP, part.end.normalized()))
		body.add_child(collider)
		add_child(body)
		body.global_transform = Transform3D(Basis(part.rotation), part.position)
		body.linear_velocity = velocity
		for rid in exclude:
			PhysicsServer3D.body_add_collision_exception(body.get_rid(), rid)
		bodies.append(body)
	for i in pose.parts.size():
		var part := pose.parts[i]
		if part.parent < 0:
			continue
		var joint := PhysicsServer3D.joint_create()
		PhysicsServer3D.joint_make_generic_6dof(joint, bodies[part.parent].get_rid(), Transform3D(Basis.IDENTITY, part.a),
			bodies[i].get_rid(), Transform3D(Basis.IDENTITY, part.b))
		PhysicsServer3D.joint_disable_collisions_between_bodies(joint, true)
		var friction := JOINT_FRICTION * part.mass * pose.scale
		for axis in 3:
			PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, true)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_LOWER_LIMIT, 0.0)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_UPPER_LIMIT, 0.0)
			var range: Array = part.limits[axis]
			PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, true)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_LOWER_LIMIT, -float(range[1]) * DfRagdollPose.RADIANS)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_UPPER_LIMIT, -float(range[0]) * DfRagdollPose.RADIANS)
			if range[0] != range[1]:
				PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_MOTOR, true)
				PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_TARGET_VELOCITY, 0.0)
				PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT, friction)
		joints.append(joint)
	_sync()

## Once a physics tick, before the world steps: what the last step did is
## written to the model, then `springs` (DfRagdollSprings) swing on it. Once
## every body is asleep and the springs have settled for QUIET_TIME, the pose
## is frozen and nothing more is written or queried until a body wakes.
func step(seconds: float, springs: DfRagdollSprings = null) -> void:
	var from := Time.get_ticks_usec()
	var asleep := true
	for body in bodies:
		if not body.sleeping:
			asleep = false
			break
	if not asleep:
		_quiet = 0.0
	if _quiet >= QUIET_TIME:
		step_usec = Time.get_ticks_usec() - from
		return
	# The final rigid pose first, then the chains finish swinging.
	_sync()
	if springs != null:
		springs.step(seconds)
	if asleep:
		if springs == null:
			_quiet = QUIET_TIME
		else:
			_quiet = _quiet + seconds if springs.settled() else 0.0
	step_usec = Time.get_ticks_usec() - from

## Whether the pose is frozen.
var frozen: bool:
	get:
		return _quiet >= QUIET_TIME

func _sync() -> void:
	var hips := bodies[0]
	var hips_part := pose.parts[0]
	var turn := hips.global_basis.get_rotation_quaternion()
	var size := pose.mount
	var root_at := hips.global_position + turn * (pose.pelvis - hips_part.center) - pose.pelvis
	model.root.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), root_at)
	# Only the pelvis moves the model. A joint the solver lets drift must never
	# stretch the skin.
	var skeleton := model.skeleton
	for i in pose.parts.size():
		var part := pose.parts[i]
		var own := bodies[i].global_basis.get_rotation_quaternion()
		var delta := own if part.parent < 0 else bodies[part.parent].global_basis.get_rotation_quaternion().inverse() * own
		skeleton.set_bone_pose_rotation(part.bone, (part.parent_inverse * delta * part.rest_rotation).normalized())

## The pelvis body's velocity.
var velocity: Vector3:
	get:
		return bodies[0].linear_velocity

func body_of(part: DfRagdollPose.Part) -> RigidBody3D:
	return bodies[pose.parts.find(part)]

func body_named(part_name: String) -> RigidBody3D:
	for i in pose.parts.size():
		if pose.parts[i].name == part_name:
			return bodies[i]
	return null

func _exit_tree() -> void:
	_free_joints()

func _free_joints() -> void:
	for joint in joints:
		PhysicsServer3D.free_rid(joint)
	joints.clear()

## Takes the bodies and joints out of the world.
func dispose() -> void:
	_free_joints()
	queue_free()
