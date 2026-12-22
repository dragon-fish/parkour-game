class_name DfRagdollSprings
extends RefCounted

# dfgk body/ragdoll-springs.ts: a ragdoll's spring chains (hair, wings and
# halo, straps and hems, the metal chains), stepped with the physics after the
# rigid pose is written. Simulated relative to the pelvis in the world's axes,
# so a hit or a landing swings them by the pelvis's change of speed.
#
# CONTACT IS ONE-WAY. A tail is pushed out of every part's capsule and out of
# the scene; nothing pushes back on the rigid bodies, so a chain can never
# throw the body it hangs from.
#
# The groups are the body's own (its SpringChains, as DfSprings reads them),
# retuned for a body lying down as dfgk retunes Beriul's: the wings and halo
# stiffer and heavier, with the halo's root free (its three ends are siblings,
# so only the root can turn them); the metal chains loose and heavy, with the
# shackle's root free (rigid, its first link swings below the floor) and no
# floor of their own (the scene query keeps them out of it); everything else
# dragged less.

## Metres the tails' probe is across for a body drawn at `reference_mount`:
## the doll's own size scales it.
const PROBE_RADIUS := 0.018
const INERTIA := 0.22
## Metres a tail may still move in a step for the chains to count as settled.
const SETTLED := 0.0005

## What DfSprings.simulate() reads: added to every tail each step.
var inertia := Vector3.ZERO

var _doll: DfRagdoll
var _springs: DfSprings
var _sweeper: DfShapeSweeper
var _probe := SphereShape3D.new()
var _velocity := Vector3.ZERO
## Per part: [centre from the pelvis, unit axis, half length, radius with the probe].
var _capsules: Array = []
var _center := Vector3.ZERO

## Null when the body has no spring chains.
static func make(doll: DfRagdoll, groups: Array, sweeper: DfShapeSweeper, reference_mount: float) -> DfRagdollSprings:
	if groups.is_empty():
		return null
	var s := DfRagdollSprings.new()
	s._build(doll, groups, sweeper, reference_mount)
	return s

func _build(doll: DfRagdoll, groups: Array, sweeper: DfShapeSweeper, reference_mount: float) -> void:
	_doll = doll
	_sweeper = sweeper
	var retuned: Array[DfSprings.Group] = []
	for from: DfSprings.Group in groups:
		var g := DfSprings.Group.new()
		g.prefixes = from.prefixes.duplicate()
		g.stiffness = from.stiffness
		g.drag = from.drag
		g.gravity = from.gravity
		g.radius = from.radius
		if "Wing." in from.prefixes:
			g.prefixes.append("AngelHaloRoot")
			g.stiffness = 0.84
			g.drag = 0.55
			g.gravity = 0.25
		elif "Chain." in from.prefixes:
			g.prefixes.append("ShacklesRoot")
			g.radius = -INF
			g.stiffness = 0.12
			g.drag = 0.23
			g.gravity = 0.7
		else:
			g.drag = 0.58
		retuned.append(g)
	_springs = DfSprings.new()
	_springs.build_groups(doll.model.skeleton, retuned)
	var radius := PROBE_RADIUS * doll.model.mount() / reference_mount
	_probe.radius = radius
	_velocity = doll.velocity
	for part in doll.pose.parts:
		_capsules.append([Vector3.ZERO, Vector3.ZERO, part.end.length(), part.radius + radius])
	_springs.simulate(doll.model.skeleton, 0.0, doll.bodies[0].global_position, Quaternion.IDENTITY, 0.0)

func settled() -> bool:
	return _springs.settled(SETTLED)

func step(seconds: float) -> void:
	var pelvis := _doll.bodies[0]
	_center = pelvis.global_position
	var velocity := pelvis.linear_velocity
	inertia = (_velocity - velocity) * (seconds * INERTIA)
	_velocity = velocity
	for i in _capsules.size():
		var body := _doll.bodies[i]
		var capsule: Array = _capsules[i]
		capsule[0] = body.global_position - _center
		capsule[1] = (body.global_basis.get_rotation_quaternion() * _doll.pose.parts[i].end).normalized()
	_springs.simulate(_doll.model.skeleton, seconds, _center, Quaternion.IDENTITY, 0.0, self)

## A tail (relative to the pelvis) out of every part's capsule, then out of
## the scene. The scene query skips the doll's own layer: the capsules above
## are the doll.
func project(tail: Vector3) -> Vector3:
	for capsule: Array in _capsules:
		var delta: Vector3 = tail - capsule[0]
		var axis: Vector3 = capsule[1]
		var half: float = capsule[2]
		var radius: float = capsule[3]
		var nearest := axis * clampf(delta.dot(axis), -half, half)
		delta -= nearest
		var d2 := delta.length_squared()
		if d2 > 1e-12 and d2 < radius * radius:
			tail += delta * (radius / sqrt(d2) - 1.0)
	if _sweeper != null:
		tail += _sweeper.depenetration(_probe, tail + _center)
	return tail

func dispose() -> void:
	if _sweeper != null:
		_sweeper.forget(_probe)
	if _springs != null:
		_springs.free()
		_springs = null
