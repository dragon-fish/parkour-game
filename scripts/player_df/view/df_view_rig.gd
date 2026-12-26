class_name DfViewRig
extends RefCounted

# dfgk packages/parkour/src/view.ts ViewRig: the first-person eye -- where it is
# and how wide it sees. It reads the character and never writes to it.
#
# WHERE THE EYE LOOKS IS THE PLAYER'S ALONE. Nothing here, and no move, turns
# the view; what happens to the body shows as the eye's POSITION easing after
# it, never as its direction being taken away.
#
# Only what the eye needs to be in the right place lives here. Effects laid
# over the view (landing nods, shake, roll) belong to the camera that DfEye
# grows into.

## Degrees.
var fov := 90.0
## The speed the field of view is drawn for, m/s.
var _fov_speed := 0.0

var _character: DfCharacter
## The feet's height as the eye follows it: the body's, with steps eased out.
## Two filter stages, and the previous tick's value for rendering.
var _stage := 0.0
var _eased_feet_y := 0.0
var _previous_eased_feet_y := 0.0
var _previous_feet_y := 0.0
var _primed := false
var _dip := 0.0
var _dip_target := 0.0
## How far the eye is lowered because the body is shorter than standing, eased;
## and last tick's, for rendering.
var _crouch_drop := 0.0
var _previous_crouch_drop := 0.0

func _init(character: DfCharacter) -> void:
	_character = character
	fov = character.config.view.fov_base
	character.landed_listeners.append(_on_landed)

func _on_landed(height: float, _rolled: bool) -> void:
	var view := _character.config.view
	_dip_target = minf(height * view.landing_dip_per_metre, view.landing_dip_max)

func reset() -> void:
	_primed = false
	_dip = 0.0
	_dip_target = 0.0
	_crouch_drop = 0.0
	_previous_crouch_drop = 0.0

## Once per physics tick, after the character's.
func tick(dt: float) -> void:
	var c := _character
	var view := c.config.view
	var feet_y := c.footing.y
	var rate := clampf(view.step_smooth_speed * dt, 0.0, 1.0)
	# A lift's travel is not a step: everything eased rides with the base.
	var ridden := c.base_shift.y
	_stage += ridden
	_eased_feet_y += ridden
	_previous_feet_y += ridden
	_previous_eased_feet_y = _eased_feet_y
	if not _primed:
		_stage = feet_y
		_eased_feet_y = feet_y
		_previous_eased_feet_y = feet_y
		_previous_feet_y = feet_y
		_primed = true
	elif c.moves.grounded and c.moves.pose.duration <= 0.0:
		# Not while a move carries the body along a path: that rise is the
		# move's own shape, not a stair to ease out, and an eye that lags it
		# sinks into the chest of a figure that does not.
		# A step moves the body's height in one tick. Two stages, not one: on a
		# flight of stairs the steps come every two or three ticks, and a single
		# stage lets that through as a shudder.
		_stage = lerpf(_stage, feet_y, rate)
		_eased_feet_y = lerpf(_eased_feet_y, _stage, rate)
	else:
		# In the air the body's height is followed exactly and only the lag
		# already carried eases out. Pinning the eye to the body the tick it
		# leaves the floor would show as a jolt. Measured from where the feet
		# were, not from the velocity: a move that carries the body need not
		# keep the two in step. Feet lifted over an edge are a step like any other.
		_previous_feet_y += c.telemetry.stepped
		_stage = feet_y + (_stage - _previous_feet_y) * (1.0 - rate)
		_eased_feet_y = feet_y + (_eased_feet_y - _previous_feet_y) * (1.0 - rate)
	_previous_feet_y = feet_y
	# A long way behind means the body was moved, not stepped: catch up.
	var cap := c.config.body.max_step_height * 2.0
	_stage = clampf(_stage, feet_y - cap, feet_y + cap)
	_eased_feet_y = clampf(_eased_feet_y, feet_y - cap, feet_y + cap)

	# The eye keeps its distance below the TOP of the body, however the body is
	# shortened. Crouched, that is lower by what the body lost; tucked in the
	# air, where the feet come up as far as the head comes down, by half of it.
	# DO NOT hold the eye still through a tuck: tucked into a duct mouth, it
	# would be in the wall above. Eased: the body changes height in one tick and
	# the eye must not.
	_previous_crouch_drop = _crouch_drop
	_crouch_drop = lerpf(_crouch_drop, c.standing_height - c.body.shape_height, clampf(view.crouch_eye_speed * dt, 0.0, 1.0))

	_dip = lerpf(_dip, _dip_target, clampf(20.0 * dt, 0.0, 1.0))
	_dip_target = lerpf(_dip_target, 0.0, clampf(view.landing_dip_recovery * dt, 0.0, 1.0))

	# DO NOT follow the speed on a bar: it goes from nothing to its most and back
	# twice in a swing, and the view pumps in and out with it.
	if c.moves.current_name != MoveNames.SWING:
		_fov_speed = c.horizontal_speed
	var speed := _fov_speed
	var wanted := lerpf(view.fov_base, view.fov_max, clampf(speed / view.fov_speed_ref, 0.0, 1.0))
	fov = lerpf(fov, wanted, clampf(view.fov_lerp_speed * dt, 0.0, 1.0))

## The feet's height as the eye follows it, steps eased out, for a rendered frame.
func feet_height(alpha: float) -> float:
	return lerpf(_previous_eased_feet_y, _eased_feet_y, alpha)

## The eye's world position for a rendered frame. Its height is interpolated
## from the EASED heights of the last two ticks. DO NOT add an offset to the
## interpolated body height instead: between two ticks that straddle a step the
## two disagree by the whole step, and the eye saws up and down.
func eye(alpha: float) -> Vector3:
	var at := _character.render_feet(alpha)
	at.y = feet_height(alpha) + _character.config.view.eye_height - _dip - lerpf(_previous_crouch_drop, _crouch_drop, alpha)
	return at

## How far eye() has lowered the eye for a body shorter than standing, for a
## rendered frame. A presentation that follows a figure's head gives this back:
## the figure's own crouch already carries the eye down, and both together put
## it under the floor.
func shortening(alpha: float) -> float:
	return lerpf(_previous_crouch_drop, _crouch_drop, alpha)

## The view direction for a rendered frame, as [yaw, pitch]. `pending_look` is
## mouse travel the next tick has not consumed yet, pixels: adding it here keeps
## the view on the mouse at the display's rate rather than the simulation's.
func direction(pending_look: Vector2 = Vector2.ZERO, alpha: float = 1.0) -> PackedFloat64Array:
	var c := _character
	var view := c.config.view
	# Through the same limits the next tick will apply, so the drawn view does
	# not run past one and get pulled back.
	var held := c.clamp_look(c.yaw - pending_look.x * view.mouse_sensitivity, c.pitch - pending_look.y * view.mouse_sensitivity)
	# The part of the last tick's turn that was not the mouse's is spread over
	# the tick, like the body's position. DO NOT draw it as it lands: on a
	# display faster than the tick the view turns in steps.
	var moved := c.look_moved_this_tick
	return PackedFloat64Array([held[0] - moved[0] * (1.0 - alpha), held[1] - moved[1] * (1.0 - alpha)])
