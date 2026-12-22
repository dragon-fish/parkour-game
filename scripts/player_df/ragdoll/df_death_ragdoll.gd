class_name DfDeathRagdoll
extends RefCounted

# dfgk body/death-ragdoll.ts DeathRagdoll: a death that leaves a ragdoll. One
# death owns the worn body from the moment the doll exists to the respawn.
#
# HOW THE BODY IS HANDED OVER, by the death (begin()):
# - a blow with forces (FatalImpact: a shot or a blast): at once, the pose the
#   blow was aimed at, every part moving with the body, each force an impulse
#   at its point;
# - a fatal fall or hard landing: at once, from the figure as it landed, with
#   the velocity it hit at (DfDeathMotion.landing_velocity: along the surface
#   kept, into it capped);
# - in the air: at once, with the body's velocity;
# - on the ground: the death clip plays first (sample(), every drawn frame),
#   and the doll takes over at HANDOVER seconds into it -- Death01 0.70,
#   Death02 0.35: the two clips' pelvises drop hard at different times, and
#   counting back from the clip's end misses the main impact -- or 0.2 s later
#   on the death's own clock, or AT ONCE when the torso, head or a limb is
#   about to go into the scene (the feet stand on it, and do not count). Each
#   part starts moving as it moved between the last two poses drawn, its spin
#   the short way round; a jump between them is not trusted.
# Before the doll is made the whole pose is moved out of whatever it is in,
# together, never a knee apart from its thigh.
#
# The doll drives the WORN body (dfgk: Beriul when worn), fitted as Beriul,
# its eyes held closed, its spring chains swinging on it (DfRagdollSprings).
#
# KNOWN LIMIT, dfgk's: a pose from a clip may lie outside the joints' limits.
# The pose and the limits are both kept; the solver pulls such a joint back in
# range, which can show as a short snap.

const HANDOVER := {Death01 = 0.7}
const HANDOVER_DEFAULT := 0.35
## Seconds past the handover the death's own clock waits before handing over anyway.
const HANDOVER_SLACK := 0.2
## A velocity from two poses this far apart, or this close, is not trusted.
const SAMPLE_MIN := 0.001
const SAMPLE_MAX := 0.12
## The fastest a part is handed over moving, m/s.
const MAX_SPEED := 12.0
## The scene clearance kept when the pose is moved out of it, metres.
const CLEARANCE := 0.004
## The orbit: the pivot this far above the pelvis, its lag behind the pelvis at
## most this. The arm is the chase view's own distance (DfChaseFraming.back).
const LIFT := 0.32
const LEASH := 0.55
const FOLLOW_RATE := 8.0

## The doll, once there is one.
var corpse: DfRagdoll = null
var springs: DfRagdollSprings = null

var _player: Node
var _figure: DfFigure
var _model: DfRagdollModel
var _previous := {}
var _displayed: DfRagdollPose = null
var _pivot: Variant = null
var _distance := 0.0
## How far the pivot may trail the pelvis now: from what it began at down to LEASH.
var _leash := LEASH

func _init(player: Node) -> void:
	_player = player
	_figure = player.figure
	_model = player.ragdoll_model()

## The worn body as it is posed now, as a ragdoll pose (dfgk playerPose()).
static func player_pose(figure: DfFigure, model: DfRagdollModel) -> DfRagdollPose:
	var hips := model.world_position(model.bone("pelvis"))
	return DfRagdollPose.new(model, figure.body_height, hips, 0.0, 0.0, true)

## With the death ragdoll off, a killing blow pushes the whole body by its
## forces over the body's mass, and lifts it off its feet: an animated body
## has no joints to tip it over.
static func knockback(c: DfCharacter, pose: DfRagdollPose, forces: Array) -> void:
	var kick := Vector3.ZERO
	for force: Dictionary in forces:
		kick += force.impulse
	kick /= pose.total_mass()
	kick.y = maxf(kick.y, minf(5.0, 3.2 * sqrt(kick.length())))
	c.set_grounded(false)
	c.velocity += kick

## The death begins: `cause` killed it (PlayerContract.CAUSE_*), `impact`
## ({pose, forces: [{part, point, impulse}]}) or null.
func begin(c: DfCharacter, cause: int, impact: Variant) -> void:
	if impact != null:
		var pose: DfRagdollPose = impact.pose
		var offsets: Array[Vector3] = []
		for force: Dictionary in impact.forces:
			offsets.append((force.point as Vector3) - (force.part as DfRagdollPose.Part).position)
		_start(pose, c.velocity)
		for i in impact.forces.size():
			var force: Dictionary = impact.forces[i]
			var body := corpse.bodies[pose.parts.find(force.part)]
			body.apply_impulse(force.impulse, offsets[i])
	elif cause == PlayerContract.CAUSE_FALL or cause == PlayerContract.CAUSE_HARD_LANDING:
		_start(player_pose(_figure, _model), DfDeathMotion.landing_velocity(c.impact_velocity, c.body.floor_normal))
	elif not c.grounded:
		_start(player_pose(_figure, _model), c.velocity)

## Every drawn frame while the death clip plays, after the clip and the IK
## have posed it: hands over when it is time. `elapsed` is the death's own clock.
func sample(c: DfCharacter, elapsed: float) -> void:
	if corpse != null:
		return
	var pose := _displayed if _displayed != null else player_pose(_figure, _model)
	_displayed = null
	var previous: DfRagdollPose = _previous.get("pose")
	var time := _figure.clip_time
	var until: float = HANDOVER.get(_figure.clip, HANDOVER_DEFAULT)
	var blocked := false
	for i in pose.parts.size():
		var part := pose.parts[i]
		if part.name.begins_with("foot_"):
			continue
		var now := _samples(part)
		var last: Array = _samples(previous.parts[i]) if previous != null else []
		for k in now.size():
			var ahead: Vector3 = now[k] + (now[k] - last[k]) if previous != null else now[k]
			if c.probes.sphere_overlaps(part.radius, ahead):
				blocked = true
				break
		if blocked:
			break
	if not blocked and time < until and elapsed < until + HANDOVER_SLACK:
		if previous == null or time > float(_previous.time):
			_previous = {pose = pose, time = time}
		return
	var dt: float = time - float(_previous.time) if previous != null else 0.0
	var velocities: Array = []
	for i in pose.parts.size():
		if previous == null or dt < SAMPLE_MIN or dt > SAMPLE_MAX:
			velocities.append(null)
			continue
		var part := pose.parts[i]
		var last := previous.parts[i]
		var linear := (part.position - last.position) / dt
		if linear.length_squared() > MAX_SPEED * MAX_SPEED:
			linear = linear.normalized() * MAX_SPEED
		velocities.append([linear, DfDeathMotion.angular_velocity(last.rotation, part.rotation, dt)])
	_start(pose, Vector3.ZERO)
	for i in velocities.size():
		if velocities[i] == null:
			continue
		corpse.bodies[i].linear_velocity = velocities[i][0]
		corpse.bodies[i].angular_velocity = velocities[i][1]

## A part's centre and the two ends of its capsule's core.
static func _samples(part: DfRagdollPose.Part) -> Array:
	var half := part.rotation * part.end
	return [part.position, part.position - half, part.position + half]

func _start(pose: DfRagdollPose, velocity: Vector3) -> void:
	_clear_scene(pose)
	_model.take()
	_figure.worn.springs.active = false
	corpse = DfRagdoll.spawn(pose, velocity, _player, [_player.get_rid()])
	_figure.hold_eyes(true)
	springs = DfRagdollSprings.make(corpse, _figure.worn.springs.groups, _player.sweeper, _reference_mount())
	_previous = {}

## The worn body's chase-view size for a body 1.8 m tall: what the springs'
## probe is sized against.
func _reference_mount() -> float:
	return _figure.worn.mount_scale / (_figure.body_height / DfWornBody.MOUNT_HEIGHT) * DfWornBody.THIRD_PERSON_SCALE

## Once a physics tick while the doll exists.
func step(seconds: float) -> void:
	if corpse != null:
		corpse.step(seconds, springs)

## Microseconds the last tick's step took.
var step_usec: int:
	get:
		return corpse.step_usec if corpse != null else 0

## Gives the body back to the figure and frees the doll.
func dispose() -> void:
	if corpse == null:
		return
	if springs != null:
		springs.dispose()
		springs = null
	corpse.dispose()
	corpse = null
	_model.give_back()
	_figure.worn.springs.active = true
	_figure.worn.springs.reset()

## The pelvis body's velocity.
var velocity: Vector3:
	get:
		return corpse.velocity

## Moves the whole pose out of the scene together: the joints are never pulled apart.
func _clear_scene(pose: DfRagdollPose) -> void:
	var shift := Vector3.ZERO
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var mask: int = _player.collision_mask
	var exclude: Array[RID] = [_player.get_rid()]
	for pass_index in 3:
		var before := shift
		for part in pose.parts:
			shift += capsule_depenetration(space, part.position + shift, part.rotation * part.end, part.radius, CLEARANCE, mask, exclude)
		if before.distance_squared_to(shift) < 1e-6:
			break
	for part in pose.parts:
		part.position += shift

# --- the camera ---------------------------------------------------------------

## The eye on the figure's head as the death clip poses it, before the doll
## takes over (the first-person ragdoll view from the first dying frame). The
## pose it reads is the one sample() hands over from, so the eye and the doll
## start from the same head.
func follow_animated_head() -> Transform3D:
	_displayed = player_pose(_figure, _model)
	var head := _displayed.part("Head")
	return _place_eye(head.position, head.rotation, head.radius)

func _place_eye(position: Vector3, rotation: Quaternion, radius: float) -> Transform3D:
	var forward := rotation * Vector3.BACK
	var at := position + forward * (radius * 0.5)
	return Transform3D(Basis.looking_at(forward, rotation * Vector3.UP), at)

## The eye in the doll's head.
func head_eye() -> Transform3D:
	var head := corpse.body_named("Head")
	return _place_eye(head.global_position, head.global_basis.get_rotation_quaternion(), corpse.pose.part("Head").radius)

## The next orbit() starts afresh.
func leave_orbit() -> void:
	_pivot = null

## Where the eye is this frame orbiting the doll's pelvis along `direction`,
## `arm_length` away and centred on it, starting from `camera_at` (null: from its
## full distance), pulled in short of anything behind (`probe` swept by
## `sweeper`).
func orbit(camera_at: Variant, sweeper: DfShapeSweeper, probe: Shape3D, direction: Vector3, arm_length: float, seconds: float) -> Transform3D:
	var hips := corpse.bodies[0].global_position
	var pivot := hips + Vector3(0.0, LIFT, 0.0)
	# Only the translation is eased. Easing the eye's place turns a mouse flick
	# into a delayed orbit, and can cut straight through the body.
	if _pivot == null:
		# From where the camera is, so taking over does not jump it to the middle.
		_distance = arm_length
		_pivot = pivot
		if camera_at != null:
			_distance = clampf((pivot - (camera_at as Vector3)).dot(direction), 0.0, arm_length)
			_pivot = (camera_at as Vector3) + direction * _distance
		_leash = maxf(LEASH, (_pivot as Vector3).distance_to(pivot))
	var ease := 1.0 - exp(-seconds * FOLLOW_RATE)
	var eased: Vector3 = (_pivot as Vector3).lerp(pivot, ease)
	var lag := eased - pivot
	_leash += (LEASH - _leash) * ease
	if lag.length_squared() > _leash * _leash:
		eased = pivot + lag.normalized() * _leash
	_pivot = eased
	_distance += (arm_length - _distance) * ease
	var at := eased - direction * _distance
	var arm := at - pivot
	var hit := sweeper.sweep(probe, pivot, arm)
	var placed := pivot + arm * (maxf(0.0, hit.time - 0.01) if hit.hit else 1.0)
	return Transform3D(Basis.looking_at(direction, Vector3.UP), placed)

# --- queries ------------------------------------------------------------------

## How far a capsule (centre `center`, core from -`half` to `half`) must move
## to be out of everything it is in, leaving `margin`: DfShapeSweeper's
## recovery for a turned capsule.
static func capsule_depenetration(space: PhysicsDirectSpaceState3D, center: Vector3, half: Vector3, radius: float,
		margin: float, mask: int, exclude: Array[RID]) -> Vector3:
	var shape := CapsuleShape3D.new()
	shape.radius = radius
	shape.height = 2.0 * half.length() + 2.0 * radius
	var axis := half.normalized() if half.length_squared() > 1e-12 else Vector3.UP
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	params.collision_mask = mask
	params.margin = margin
	var basis := Basis(Quaternion(Vector3.UP, axis))
	var total := Vector3.ZERO
	var at := center
	for i in DfShapeSweeper.RECOVERY_ITERATIONS:
		var step := Vector3.ZERO
		var skip: Array[RID] = exclude.duplicate()
		for k in DfShapeSweeper.PROXIMITY_LIMIT:
			params.transform = Transform3D(basis, at)
			params.exclude = skip
			var info := space.get_rest_info(params)
			if info.is_empty():
				break
			skip.append(info["rid"])
			var normal: Vector3 = info["normal"]
			var point: Vector3 = info["point"]
			var reach := absf(normal.dot(axis)) * half.length() + radius
			var distance := (at.dot(normal) - reach) - point.dot(normal)
			var depth := margin - distance - normal.dot(step)
			if depth > 0.0:
				step += normal * (depth * DfShapeSweeper.RECOVERY_AMOUNT)
		if step.length_squared() < 1e-12:
			break
		total += step
		at += step
	return total
