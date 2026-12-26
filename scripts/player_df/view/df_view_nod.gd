class_name DfViewNod
extends RefCounted

# dfgk engine/player/view-nod.ts ([PKG CameraConfig]): the view's nods and
# banks, laid over the look the player aims. Only the drawn view moves: the aim,
# the head's turn and the body never see any of it, and the roll turns the up
# vector alone (DfEye).
#
# One nod at a time, positive up: to its peak over `rise`, home over
# `recover`. A new one starts from wherever the last had got to, so a landing
# that cuts a take-off short does not snap.
#
# Seen from outside, the nods and the turn roll are THIRD_PERSON_SCALE of the
# eye's and a beam's bank DfBeamView.ROLL_OUTSIDE of it; the hard landing's sink and the wall run's
# and the vault's banks are not scaled.
#
# Its dials are static vars, as dfgk's NOD is one shared object: the F1 panel
# (DfPanelDials) tunes them live.

## [PKG third_person_pitch_kick_scale] The nods and the bank seen from outside, as a share of the eye's.
static var THIRD_PERSON_SCALE := 0.3
## [PKG jump_pitch_kick_min_deg] A standing take-off's nod, negative down.
static var JUMP_MIN_DEG := -1.0
## [PKG jump_pitch_kick_deg] A running take-off's nod, up, reached at JUMP_SPEED_REF.
static var JUMP_DEG := 2.5
## [PKG jump_pitch_kick_speed_ref] Horizontal m/s at which the take-off nods its whole JUMP_DEG.
static var JUMP_SPEED_REF := 2.0
## [PKG jump_pitch_kick_rise_time / _recover_time] Both legs cubic ease-out.
static var JUMP_RISE := 0.25
static var JUMP_RECOVER := 0.55
## [PKG land_pitch_kick_deg] Every landing's small nod down, whatever the fall.
static var LAND_DEG := 1.5
static var LAND_RISE := 0.1
static var LAND_RECOVER := 0.1
## Dial: the jolt of a hold caught out of a throw from another.
static var CATCH_DEG := 3.0
static var CATCH_RISE := 0.06
static var CATCH_RECOVER := 0.3
## [PKG coil_land_pitch_kick_*] A landing with a coil in its airborne stretch
## throws the head down and springs back past level by COIL_LAND_BOUNCE_DEG.
## From the eye only: from outside it takes the ordinary nod.
static var COIL_LAND_DEG := 7.5
static var COIL_LAND_RISE := 0.2
static var COIL_LAND_RECOVER := 0.3
static var COIL_LAND_BOUNCE_DEG := 1.0
## Dial: how far the hard landing tips the view down at the impact, back to level
## by the end of the hold. Small: the figure's crouch is what takes the eye down.
## DO NOT put PKG's 0.35 rad back with it: that reads as looking at the floor.
static var HARD_LANDING_DEG := 6.0
## [PKG turn_roll_*] The bank into a turn: the most it leans, at this turn rate
## (deg/s) and this speed (m/s), eased at this rate (1/s).
static var TURN_ROLL_MAX_DEG := 2.0
static var TURN_ROLL_RATE_REF := 180.0
static var TURN_ROLL_SPEED_REF := 2.0
static var TURN_ROLL_SMOOTH := 8.0
## [PKG wall_camera_roll_deg / _speed] The roll on a wall run, the TOP leaning
## away from the wall (clockwise on a wall to the left), and how fast it comes
## on and off, deg/s. Not scaled from outside.
static var WALL_ROLL_DEG := 8.0
static var WALL_ROLL_SPEED := 56.0
## Dial: going sideways, the view leans the way it goes, as into a turn: all of it at
## this sideways speed (m/s), eased at this rate (1/s). It is HELD while the body goes
## that way. DO NOT swing it with the steps.
static var STRAFE_ROLL_DEG := 2.0
static var STRAFE_ROLL_SPEED_REF := 4.0
static var STRAFE_ROLL_SMOOTH := 8.0
## Dial: a side jump throws the top of the view over the way it goes, at once, and it
## comes back slowly: the push, told once. DO NOT let it swing past level or repeat, a
## view that rocks is what makes people sick.
static var DODGE_ROLL_DEG := 7.0
static var DODGE_ROLL_RISE := 0.07
static var DODGE_ROLL_RECOVER := 0.55
## [PKG vault_roll_deg] The bank through a vault, negative leaning the top of
## the view right, toward the hand SafetyVault plants. A clip that plants the
## other hand banks the other way (DfFigure.vault_bank). Not for a step-up: no
## hand goes down. Not scaled from outside.
static var VAULT_ROLL_DEG := -7.0
## Dial: seconds the vault's bank eases by, so a vault that ends mid-bank hands
## on no tilted horizon.
static var VAULT_ROLL_EASE := 0.05
## Display-only pitch on a swing. DO NOT feed it into the launch tangent.
static var SWING_PITCH_DEG := 14.0
## Dial: seconds the view takes to come back level once the bar is let go.
static var SWING_LEVEL_TIME := 0.25

## The moves a body goes sideways in of its own accord.
const STRAFING: Array[StringName] = [MoveNames.WALKING, MoveNames.CROUCH, MoveNames.JUMP, MoveNames.FALLING, MoveNames.DODGE_JUMP]

enum Easing { CUBIC_OUT, SINE_IN_OUT }

var _character: DfCharacter
## The nod, radians, positive up; before the outside view's scale.
var _kick := 0.0
## {from, peak, rise, recover, rise_curve, back, recover_curve, time}, or empty.
var _running := {}
## A coil was taken since the last landing ([PKG] Player.last_landing_coiled).
var _coiled := false
## A touchdown the character reported, acted on at the next update, once the
## tick has settled where it went: {coiled}, or empty.
var _landed := {}
var _turn_roll := 0.0
var _wall_roll := 0.0
var _vault_roll := 0.0
var _beam_roll := 0.0
var _strafe_roll := 0.0
var _dodge_roll := 0.0
## A side jump began, its side read at the next update; then where the roll started
## from, where it goes, and how long ago.
var _dodge_due := false
var _dodge_from := 0.0
var _dodge_peak := 0.0
var _dodge_time := INF
var _swing_pitch := 0.0
var _last_yaw := NAN

func _init(character: DfCharacter) -> void:
	_character = character
	character.landed_listeners.append(_on_landed)

## Every move change of the character, in the order they happen.
func on_move_changed(_from: StringName, to: StringName) -> void:
	if to == MoveNames.COIL:
		_coiled = true
	# [PKG JumpMove.enter] Every take-off, a kick off a wall's as well.
	if to == MoveNames.JUMP:
		_take_off(_character.horizontal_speed)
	if to == MoveNames.DODGE_JUMP:
		_dodge_due = true
	# A hold caught out of a throw: the arms take the weight.
	if _from == MoveNames.GRAB_TRANSFER and (to == MoveNames.LADDER or to == MoveNames.GRAB) \
			and _character.moves.registered(_from).was_thrown():
		_start(-deg_to_rad(CATCH_DEG), CATCH_RISE, CATCH_RECOVER, Easing.CUBIC_OUT, Easing.SINE_IN_OUT, 0.0)
	# The take-off nod eases to level as the hands take the load.
	if to == MoveNames.SWING or to == MoveNames.ZIPLINE:
		_start(0.0, 0.15, 0.0, Easing.SINE_IN_OUT, Easing.SINE_IN_OUT, 0.0)

func _on_landed(_height: float, _rolled: bool) -> void:
	_landed = {coiled = _coiled}
	_coiled = false

func reset() -> void:
	_kick = 0.0
	_running = {}
	_coiled = false
	_landed = {}
	_turn_roll = 0.0
	_wall_roll = 0.0
	_vault_roll = 0.0
	_beam_roll = 0.0
	_strafe_roll = 0.0
	_dodge_roll = 0.0
	_dodge_due = false
	_dodge_time = INF
	_swing_pitch = 0.0
	_last_yaw = NAN

## Advances the nods and banks by `seconds` and returns what to lay over the
## look: Vector2(pitch up, roll), radians; a positive roll leans the top of the
## view left, into a turn to the left.
##
## `vault_bank` is how far through its swing the figure's pelvis is in a vault,
## 0 to 1, negative for a clip that leans to the left hand; or null with no
## figure or another clip on screen: the bank then rises and falls over the
## vault as [PKG] sin(PI * progress), to the right.
func update(seconds: float, yaw: float, outside: bool, vault_bank: Variant) -> Vector2:
	var c := _character
	var move := c.moves.current_name
	if not _landed.is_empty():
		# [PKG] NOT ON A HARD LANDING: its own sink IS that landing's nod, and
		# the two stacked tip the view twice.
		if move != MoveNames.LANDING:
			_touch_down(bool(_landed.coiled) and not outside)
		_landed = {}
	_advance(seconds)
	var scale := THIRD_PERSON_SCALE if outside else 1.0
	var pitch := _kick * scale
	# [PKG LandingMove._drive_effects] Severity 1 at the impact, linear to 0 over
	# the hold. Not scaled from outside, as in PKG.
	if move == MoveNames.LANDING and not c.last_landing_soft:
		var hold: float = (c.config.move(DfLandingMoveConfig) as DfLandingMoveConfig).lockout_time
		pitch -= deg_to_rad(HARD_LANDING_DEG) * (1.0 - clampf(c.moves.time / maxf(hold, 1e-4), 0.0, 1.0))
	var pose := c.moves.pose
	var swinging := not is_nan(pose.swing_angle)
	var swing := deg_to_rad(SWING_PITCH_DEG) * sin(pose.swing_angle if swinging else 0.0)
	var follow := 0.035 if swinging else SWING_LEVEL_TIME
	_swing_pitch += (swing - _swing_pitch) * (1.0 - exp(-seconds / follow))
	pitch += _swing_pitch * scale
	var wall := float(pose.side) if move == MoveNames.WALL_RUN else 0.0
	var wall_step := deg_to_rad(WALL_ROLL_SPEED) * seconds
	_wall_roll += clampf(deg_to_rad(WALL_ROLL_DEG) * wall - _wall_roll, -wall_step, wall_step)
	var vault := 0.0
	if move == MoveNames.SPEED_VAULT and pose.variant != "step":
		if vault_bank != null:
			vault = float(vault_bank)
		else:
			vault = sin(PI * clampf(c.moves.time / pose.duration if pose.duration > 0.0 else 1.0, 0.0, 1.0))
	_vault_roll += (deg_to_rad(VAULT_ROLL_DEG) * vault - _vault_roll) * (1.0 - exp(-seconds / maxf(VAULT_ROLL_EASE, 1e-3)))
	var facing := yaw if is_nan(pose.facing) else pose.facing
	var beam := -DfBeamView.bank(pose.lean) * cos(facing - yaw) * (DfBeamView.ROLL_OUTSIDE if outside else 1.0)
	_beam_roll += (beam - _beam_roll) * (1.0 - exp(-seconds / maxf(DfBeamView.ROLL_EASE, 1e-3)))
	_roll_dodge(seconds, pose.side if move == MoveNames.DODGE_JUMP else 0)
	_roll_strafe(seconds, yaw, move)
	# The side jump's throw takes the lean's place and hands it back, not one on the other.
	var thrown := clampf(absf(_dodge_roll) / maxf(deg_to_rad(DODGE_ROLL_DEG), 1e-3), 0.0, 1.0)
	return Vector2(pitch, (_bank(seconds, yaw) + _strafe_roll * (1.0 - thrown) + _dodge_roll) * scale + _beam_roll + _wall_roll + _vault_roll)

func _roll_strafe(seconds: float, yaw: float, move: StringName) -> void:
	var sideways := 0.0
	if move in STRAFING:
		var v := _character.velocity
		sideways = clampf((v.x * cos(yaw) - v.z * sin(yaw)) / maxf(STRAFE_ROLL_SPEED_REF, 1e-3), -1.0, 1.0)
	_strafe_roll += (-deg_to_rad(STRAFE_ROLL_DEG) * sideways - _strafe_roll) * (1.0 - exp(-STRAFE_ROLL_SMOOTH * seconds))

func _roll_dodge(seconds: float, side: int) -> void:
	if _dodge_due and side != 0:
		_dodge_from = _dodge_roll
		_dodge_peak = -deg_to_rad(DODGE_ROLL_DEG) * side
		_dodge_time = 0.0
	_dodge_due = false
	_dodge_time += seconds
	var rise := maxf(DODGE_ROLL_RISE, 1e-3)
	if _dodge_time < rise:
		_dodge_roll = lerpf(_dodge_from, _dodge_peak, 1.0 - pow(1.0 - _dodge_time / rise, 3.0))
	else:
		_dodge_roll = _dodge_peak * (1.0 - smoothstep(0.0, 1.0, (_dodge_time - rise) / maxf(DODGE_ROLL_RECOVER, 1e-3)))

## [PKG kick_takeoff] Down a little from a standstill, up from a run.
func _take_off(speed: float) -> void:
	var strength := clampf(speed / maxf(JUMP_SPEED_REF, 1e-3), 0.0, 1.0)
	_start(deg_to_rad(JUMP_MIN_DEG + (JUMP_DEG - JUMP_MIN_DEG) * strength), JUMP_RISE, JUMP_RECOVER, Easing.CUBIC_OUT, Easing.CUBIC_OUT, 0.0)

## [PKG kick_landing] The small nod every time; the coil's throw from the eye.
func _touch_down(coiled: bool) -> void:
	if coiled:
		_start(-deg_to_rad(COIL_LAND_DEG), COIL_LAND_RISE, COIL_LAND_RECOVER, Easing.SINE_IN_OUT, Easing.SINE_IN_OUT, deg_to_rad(COIL_LAND_BOUNCE_DEG))
	else:
		_start(-deg_to_rad(LAND_DEG), LAND_RISE, LAND_RECOVER, Easing.SINE_IN_OUT, Easing.SINE_IN_OUT, 0.0)

func _start(peak: float, rise: float, recover: float, rise_curve: Easing, recover_curve: Easing, bounce: float) -> void:
	_running = {
		from = _kick,
		peak = peak,
		rise = maxf(rise, 1e-3),
		recover = maxf(recover, 1e-3),
		rise_curve = rise_curve,
		back = _back_constant(absf(bounce) / maxf(absf(peak), 1e-4)) if bounce != 0.0 else 0.0,
		recover_curve = recover_curve,
		time = 0.0,
	}

func _advance(seconds: float) -> void:
	if _running.is_empty():
		return
	var k := _running
	k.time += seconds
	var t: float = k.time
	var rise: float = k.rise
	var recover: float = k.recover
	var peak: float = k.peak
	if t < rise:
		_kick = k.from + (peak - k.from) * _curve(k.rise_curve, t / rise)
	elif t < rise + recover:
		var u := (t - rise) / recover
		var back: float = k.back
		_kick = peak * (1.0 - (_ease_out_back(u, back) if back > 0.0 else _curve(k.recover_curve, u)))
	else:
		_kick = 0.0
		_running = {}

## [PKG _advance_turn_roll] Leans into a turn by how fast the view's yaw turns
## and how fast the body moves.
func _bank(seconds: float, yaw: float) -> float:
	if seconds <= 0.0:
		return _turn_roll
	var rate := 0.0
	if not is_nan(_last_yaw):
		var turned := yaw - _last_yaw
		turned -= roundf(turned / TAU) * TAU
		rate = rad_to_deg(turned) / seconds
	_last_yaw = yaw
	var turn := clampf(rate / maxf(TURN_ROLL_RATE_REF, 1e-3), -1.0, 1.0)
	var moving := clampf(_character.horizontal_speed / maxf(TURN_ROLL_SPEED_REF, 1e-3), 0.0, 1.0)
	var target := deg_to_rad(TURN_ROLL_MAX_DEG) * turn * moving
	_turn_roll += (target - _turn_roll) * clampf(TURN_ROLL_SMOOTH * seconds, 0.0, 1.0)
	return _turn_roll

static func _curve(kind: Easing, u: float) -> float:
	if kind == Easing.CUBIC_OUT:
		return 1.0 - pow(1.0 - u, 3.0)
	return (1.0 - cos(PI * u)) / 2.0

static func _ease_out_back(u: float, s: float) -> float:
	return 1.0 + (s + 1.0) * pow(u - 1.0, 3.0) + s * pow(u - 1.0, 2.0)

## [PKG _back_constant] The ease-out-back constant whose curve overshoots its
## end by `fraction`; bisected, as the closed form is unreadable.
static func _back_constant(fraction: float) -> float:
	var low := 0.0
	var high := 20.0
	for i in 40:
		var s := (low + high) / 2.0
		if (4.0 * s * s * s) / (27.0 * (s + 1.0) * (s + 1.0)) < fraction:
			low = s
		else:
			high = s
	return (low + high) / 2.0
