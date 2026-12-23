class_name DfPosture
extends RefCounted

# dfgk packages/parkour/src/posture.ts: who owns the body's height. Shape
# ownership lasts beyond a move: a tucked fall and a blocked stand both span
# transitions.
#
# And, not dfgk's, its width in a gap. The body is 0.2 m wider than ME's, so it
# would stand on both sides of a slot ME's levels mean to be dropped through.
# DO NOT make it ME's width everywhere instead: landings on a top's very edge,
# transfers and slots are tuned to the full one.

## How far aside a gap's middle is looked for, and in what steps, metres.
const GAP_ASIDE := 0.15
const GAP_ASIDE_STEP := 0.05
const GAP_WAYS := 8
## How much further than the slim body the full one is tried for room, metres: more
## than it is wider, by the diagonal of a corner. What tells a cliff from a gap.
const GAP_CLIFF_ASIDE := 0.2
const GAP_CLIFF_WAYS := 16
## How much deeper than a step a gap is, and how far under its rim the body is let
## in, metres: past the floor gap and the rounding of an edge, or it lands on it.
const GAP_DEEPER := 0.1
const GAP_DIP := 0.05
## Ticks before a body standing still over an edge is asked for again: the whole
## question costs near a millisecond, and a hatch may open under it meanwhile.
const GAP_ASK_AGAIN := 15

var _body: DfKinematicBody
var _config: DfBodyConfig
var _centred := false
var _restoring := false
## Where there was last found to be no gap, and how long that is taken as read.
var _no_gap_at := Vector3.INF
var _no_gap_ticks := 0

func _init(body: DfKinematicBody, config: DfBodyConfig) -> void:
	_body = body
	_config = config

var height: float:
	get:
		return _body.shape_height
var tucked: bool:
	get:
		return _centred
var low: bool:
	get:
		return height < _config.height
var standing_blocked: bool:
	get:
		return _restoring and low
var progress: float:
	get:
		var span := _config.height - _config.crouch_height
		return clampf((_config.height - height) / span, 0.0, 1.0) if span > 0.0 else 0.0

func reset() -> void:
	_centred = false
	_restoring = false

func set_height(value: float, anchor: StringName = &"feet") -> void:
	_restoring = false
	_centred = anchor == &"centre"
	_body.set_height(value, anchor)

func can_stand() -> bool:
	return _body.fits_at(_body.feet, _config.height)

func stand() -> void:
	_centred = false
	if can_stand():
		set_height(_config.height)
	else:
		_restoring = true

func tick() -> void:
	if _restoring:
		stand()

## Gives a slimmed body its width back where there is room for it.
func widen(slim: float) -> void:
	if is_equal_approx(_body.shape_half_width, slim) and _body.fits_at(_body.feet, height, _config.half_width):
		_body.set_shape(_body.shape_kind, _config.half_width, height)

## Slims a body held up by its rim alone over a gap that is too narrow for it but
## not for `slim`, and draws it over the gap. True once it is let in, and falls.
func enter_gap(slim: float, dt: float) -> bool:
	var feet := _body.feet
	var depth := maxf(_config.max_step_height, _config.max_step_down_height) + GAP_DEEPER
	# Ordinary floor answers here, for one ray.
	if _body.sweeper.raycast(feet + Vector3.UP * GAP_DIP, feet + Vector3.DOWN * depth).hit:
		return false
	if _no_gap_ticks > 0 and feet.is_equal_approx(_no_gap_at):
		_no_gap_ticks -= 1
		return false
	var aside: Variant = _gap_aside(feet, slim, depth)
	if aside == null or _full_width_fits(feet + aside + Vector3.DOWN * depth, depth - GAP_DIP):
		_no_gap_at = feet
		_no_gap_ticks = GAP_ASK_AGAIN
		return false
	_body.set_shape(_body.shape_kind, slim, height)
	var way: Vector3 = aside
	var step := _config.gap_draw_speed * dt
	_body.move(way.limit_length(step))
	if way.length() > step:
		return false
	_body.move(Vector3.DOWN * GAP_DIP)
	return true

## The least move, horizontal, that takes a slim body from `feet` to where it can
## drop `depth`, or null.
func _gap_aside(feet: Vector3, slim: float, depth: float) -> Variant:
	for ring in roundi(GAP_ASIDE / GAP_ASIDE_STEP) + 1:
		for i in (GAP_WAYS if ring > 0 else 1):
			var aside := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / GAP_WAYS) * (ring * GAP_ASIDE_STEP)
			var at := feet + aside
			if _body.way_is_clear(at, at + Vector3.DOWN * depth, height, slim):
				return aside
	return null

## Whether the full width has room at `base`, `tall` high, or a little aside of it.
func _full_width_fits(base: Vector3, tall: float) -> bool:
	if _body.fits_at(base, tall, _config.half_width):
		return true
	for i in GAP_CLIFF_WAYS:
		var aside := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / GAP_CLIFF_WAYS) * GAP_CLIFF_ASIDE
		if _body.fits_at(base + aside, tall, _config.half_width):
			return true
	return false
