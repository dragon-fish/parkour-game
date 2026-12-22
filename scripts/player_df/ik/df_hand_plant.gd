class_name DfHandPlant
extends RefCounted

# dfgk body/hand-grip.ts HandPlant: one hand put on an obstacle's top through a
# one-handed climb or vault, as the clip plants it but where the obstacle
# actually is. Pulling up from a hang, both hands start on the grips they held:
# the planted one moves onto the top, the other lets go.

const H := preload("res://scripts/player_df/ik/df_hands.gd")

var enabled := true
## Per hand, how far it is bent to its target, 0 to 1.
var weights := PackedFloat64Array([0.0, 0.0])
var targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _active := false
var _spot: Variant = null
var _starts: Array = [null, null]
var _planted_hand := -1
var _ray: Callable

func _init(ray: Callable) -> void:
	_ray = ray

## One frame. `state` empty when no planted move is on, else {progress (through
## the move, 0 to 1), duration, plant (DfHands.plant_of), ledge, hands (the
## wrists as the clip has them), grips (the hang's, for a pull-up from one, or
## null)}.
func update(state: Dictionary, size: float) -> void:
	if state.is_empty() or not enabled:
		_active = false
		_spot = null
		_starts = [null, null]
		weights[0] = 0.0
		weights[1] = 0.0
		return
	var p: float = state.progress
	var plant: Dictionary = state.plant
	var ledge: Dictionary = state.ledge
	if not _active:
		_active = true
		var grips: Variant = state.grips
		_starts = [grips[0], grips[1]] if grips != null else [null, null]
	var planted: int = plant.hand
	_planted_hand = planted
	var free := 1 - planted
	var ramp := maxf(H.PLANT_EASE / maxf(float(state.duration), 1e-3), 1e-3)
	var start: Variant = _starts[planted]
	if _spot == null:
		_spot = _spot_for(start if start != null else state.hands[planted], ledge, size)
	var leaving := 1.0 - _smooth((p - float(plant.until)) / ramp)
	if start != null:
		# From the hang: held from the start, carried up onto the top as the clip plants.
		weights[planted] = leaving
		targets[planted] = (start as Vector3).lerp(_spot, _smooth(p / (float(plant.from) + ramp)))
	else:
		weights[planted] = minf(_smooth((p - float(plant.from)) / ramp), leaving)
		targets[planted] = _spot
	var other: Variant = _starts[free]
	weights[free] = 1.0 - _smooth(p / maxf(H.CLIMB_LET_GO, 1e-3)) if other != null else 0.0
	if other != null:
		targets[free] = other

## Whether this hand is the one put on the top, rather than one letting go of a grip.
func planted(side: int) -> bool:
	return _active and _planted_hand == side

## The planted wrist: on the top a little in from the face, beside where `near`
## is along the lip.
func _spot_for(near: Vector3, ledge: Dictionary, size: float) -> Vector3:
	var n := DfHandGrip._flat(ledge.face_normal)
	var along := Vector3.UP.cross(n)
	var lip: Vector3 = ledge.lip
	var at := lip + along * (near - lip).dot(along) - n * (H.PLANT_IN * size)
	var top: Variant = _ray.call(at + Vector3(0, 0.5, 0), at + Vector3(0, -0.5, 0))
	return Vector3(at.x, (float(top.y) if top != null else lip.y) + H.PLANT_ABOVE * size, at.z)

static func _smooth(x: float) -> float:
	var u := clampf(x, 0.0, 1.0)
	return u * u * (3.0 - 2.0 * u)
