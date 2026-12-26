class_name DfCharacter
extends RefCounted

# dfgk packages/parkour/src/character.ts: the simulated body -- the kinematic
# body, its velocity, the view direction, the move machine, the input buffers,
# and the order a tick runs in. Pure logic: nothing here draws, and the only
# engine it touches is the physics queries through DfShapeSweeper.
#
# THE TICK IS FIXED AT 60 Hz AND ITS ORDER IS dfgk's (tick()): poll the input,
# apply the look, run the timers, tick the posture, measure the fall, resolve
# penetration, tick the move machine, measure again, write the telemetry, probe
# the terrain. DO NOT reorder: the buffers, the coyote time and the fall depth
# are all read by moves within the same tick and each assumes this order.
#
# Positions here are dfgk's: `body.position` is the shape's centre and the
# footing is the floor under the feet. PlayerDf converts to the contract's body
# centre at its boundary.

## Seconds between the samples of output().trajectory, and how many there are.
const TRAJECTORY_STEP := 0.1
const TRAJECTORY_SAMPLES := 8
## How finely, seconds, a flight is followed for time_to_land(), and how far.
const FLIGHT_STEP := 0.06
const FLIGHT_MOST := 1.6

## How much slimmer than it walks a body is carried, metres: to ME's 0.3 half-width.
const CARRIED_SLIMMER := 0.1
## A body in the air that drops less than this in a tick is held up, metres.
const STUCK_DROP := 0.002

var body: DfKinematicBody
var velocity := Vector3.ZERO
var moves: DfMoveMachine
var telemetry := DfTelemetry.new()
## PKG: how far the body has dropped below where it left the ground.
var fall := DfFallTracker.new()
## The frame and casts detection queries are written against.
var probes: DfProbeRig
var posture: DfPosture
var config: DfTraversalConfig
var movement: Dictionary

## Where the player is looking. The body faces `yaw`; no move may write either.
var yaw := 0.0
var pitch := 0.0
var input := DfMoveInput.new()
var sprint_energy := 0.0
## This tick's yaw change, in the turn penalty's units.
var turn_this_tick := 0.0
var accel_curve: Array[Vector2] = []
## The length of the tick being run, seconds.
var tick_seconds := 1.0 / 60.0

## Whether the floor was last left by a jump() and not yet come back to.
var jumped := false
## Horizontal speed the last jump was taken at, before what the jump added.
var pre_jump_speed := 0.0
## PKG: the feet's height at the last declared ground contact.
var ground_reference_y := 0.0

## PKG pending_back_landing: a jump turned round in the air while still
## travelling the way it faced comes down on its back. Set by Turn180, spent by
## the landing (DfAirborneMove.settle_landing).
var back_landing_pending := false

## The player is watching from outside the body (a third-person camera), not
## from its eye. Set by whoever owns the camera; a move that turns the VIEW for
## the eye's sake asks it (the skill roll's levelling).
var view_from_outside := false

## PKG noclip. DEBUG: no collision, no gravity, flown along the view, so a spot
## deep in a level is reached without walking the route to it. The moves are
## pinned to Walking and NOT ticked, so nothing downstream learns of a state
## that exists only for testing.
var noclip := false
## PKG NOCLIP_SPEED: across the arena without waiting, slow enough to stop where meant.
var noclip_speed := 21.0

var impact_velocity := Vector3.ZERO
var last_landing_soft := false
## Called on touching down with (height, rolled), the height fallen and whether
## it was rolled out of. For presentation and the level rules; several listen.
var landed_listeners: Array[Callable] = []

var _input_source: DfInputSource
var _resets: Array[Callable] = []
var _landing_policies: Array[Callable] = []
var _is_grounded := false
var _jump_buffer := 0.0
var _coyote := 0.0
var _down_buffer := 0.0
var _turn_buffer := 0.0
var _gravity_multiplier := 1.0
var _gravity_window_left := 0.0
var _sweep_rate := 0.0
var _sweep_left := 0.0
## The reach the last tick held the view to.
var _reach: DfLookLimits = null
var _moved_yaw := 0.0
var _moved_pitch := 0.0
var _yaw_grace := 0.0
var _pitch_grace := 0.0
var _ceiling_speed := 0.0
var _ceiling_left := 0.0
var _recent_wall_normal := Vector3.ZERO
## Where the body's axis was when it last touched that wall.
var _recent_wall_from := Vector3.ZERO
var _recent_wall_side := 0
var _recent_wall_timer := 0.0
## Seconds in which no wall is climbed or run on; see DfTurn180Move.
var walls_off := 0.0
## Let into a gap and not landed since: its far side, level with the feet, is not
## vaulted, or a body walking across comes straight out again.
var dropping_in := false
## Seconds the body has stood with its centre over a drop; see DfMove.standing_step().
var off_balance := 0.0
## And the way it would tip.
var off_balance_way := Vector3.ZERO
## Not dfgk's: what the body stands on and where that was, so that a lift or a
## train carries it. Null off the ground.
var _base: Node3D = null
var _base_transform := Transform3D.IDENTITY
## How far the base carried the body this tick, metres. The eye and the drawn
## body move with it rigidly: a platform is drawn where the tick left it, so a
## body eased or interpolated onto it is seen to shake.
var base_shift := Vector3.ZERO
var _base_velocity := Vector3.ZERO
## See pass_through().
var _passing: Array[RID] = []
var _passing_left := 0.0
var _previous_feet := Vector3.ZERO
var _current_feet := Vector3.ZERO

func _init(sweeper: DfShapeSweeper, p_config: DfTraversalConfig, input_source: DfInputSource,
		p_movement: Dictionary = {}) -> void:
	config = p_config
	_input_source = input_source
	movement = p_movement if not p_movement.is_empty() else DfMoveRegistry.parkour()
	body = DfKinematicBody.new(sweeper)
	posture = DfPosture.new(body, config.body)
	probes = DfProbeRig.new(self)
	moves = DfMoveMachine.new(self)
	apply_body_config()
	accel_curve = DfLocomotion.build_accel_curve(config.speed.speed_curve)
	for kind: GDScript in movement.moves:
		moves.register(kind.new(self))
	for required in [MoveNames.WALKING, MoveNames.FALLING]:
		assert(moves.has(required), "Missing required movement: %s" % required)
	moves.on_changed = _on_move_changed
	moves.start(MoveNames.FALLING)

## Breaks the reference cycles between this, the moves and the probes. The
## character is unusable afterwards.
func dispose() -> void:
	moves.dispose()
	landed_listeners.clear()
	_resets.clear()
	_landing_policies.clear()
	on_move_changed = Callable()
	probes = null

## Called with (from, to) after every switch, in switch order; set by the player.
var on_move_changed: Callable = Callable()

func _on_move_changed(from: StringName, to: StringName) -> void:
	if from != &"":
		telemetry.log_event("%s -> %s" % [from, to])
	if on_move_changed.is_valid():
		on_move_changed.call(from, to)

## Per-character state owned by a mod must follow its actor. Returns the release.
func on_reset(reset: Callable) -> Callable:
	_resets.append(reset)
	return func() -> void: _resets.erase(reset)

## Where the character's feet are: on the floor it stands on. The shape rides a
## small gap above that; everything outside the body mover -- the view,
## perception, the output, anything shown to a person -- measures from here, so
## a 0.6 m ledge reads 0.6 and a model's soles meet the floor.
var footing: Vector3:
	get:
		var feet := body.feet
		feet.y -= body.floor_distance if _is_grounded and is_finite(body.floor_distance) else body.floor_gap
		return feet

## Puts the body where its footing is `at`. For a move carrying it along a path
## of its own.
func place_footing(at: Vector3) -> void:
	body.position = Vector3(at.x, at.y + body.floor_gap + body.shape_height / 2.0, at.z)

## Re-reads the body's shape and limits from the config, at standing height, and
## rebuilds the acceleration curve.
func apply_body_config() -> void:
	var b := config.body
	body.set_shape(StringName(b.shape), b.half_width, b.height)
	posture.reset()
	body.walkable_floor_y = b.walkable_floor_y
	body.max_step_height = b.max_step_height
	body.max_step_down_height = b.max_step_down_height
	accel_curve = DfLocomotion.build_accel_curve(config.speed.speed_curve)

var forward: Vector3:
	get:
		return Vector3(-sin(yaw), 0.0, -cos(yaw))
var right: Vector3:
	get:
		return Vector3(cos(yaw), 0.0, -sin(yaw))

## PKG consume_back_landing(): whether the coming landing is on the back,
## clearing the mark.
func consume_back_landing() -> bool:
	var armed := back_landing_pending
	back_landing_pending = false
	return armed

## Puts the body at rest with its feet at `feet`, looking along `p_yaw`.
func teleport(feet: Vector3, p_yaw: float) -> void:
	apply_body_config()
	body.position = Vector3(feet.x, feet.y + body.shape_height / 2.0 + 0.05, feet.z)
	body.resolve_penetration()
	velocity = Vector3.ZERO
	yaw = p_yaw
	pitch = 0.0
	sprint_energy = 0.0
	_sweep_left = 0.0
	_reach = null
	_moved_yaw = 0.0
	_moved_pitch = 0.0
	_ceiling_left = 0.0
	last_landing_soft = false
	impact_velocity = Vector3.ZERO
	_jump_buffer = 0.0
	_down_buffer = 0.0
	_turn_buffer = 0.0
	# No coyote jump out of a teleport.
	_coyote = 0.0
	_gravity_window_left = 0.0
	_recent_wall_timer = 0.0
	walls_off = 0.0
	off_balance = 0.0
	jumped = false
	dropping_in = false
	back_landing_pending = false
	moves.start(MoveNames.WALKING if body.probe_floor(true) else MoveNames.FALLING)
	fall.reset(body.feet.y)
	_current_feet = footing
	_previous_feet = _current_feet
	base_shift = Vector3.ZERO
	_note_base()
	telemetry.log_event("teleport")
	for reset in _resets:
		reset.call()

## Flips noclip, leaving a body the ordinary rules can take over from: no flight
## speed kept, a fall counted from here.
func toggle_noclip() -> void:
	noclip = not noclip
	velocity = Vector3.ZERO
	fall.reset(body.feet.y)
	moves.start(MoveNames.WALKING)
	telemetry.log_event("noclip %s" % ("on" if noclip else "off"))

func _fly(dt: float) -> void:
	# Along the view, pitch and all: look down and it descends.
	var ahead := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
	var wish := ahead * input.move.y + right * input.move.x
	# Straight up and down apart from the view: height and heading as two
	# controls land on a rooftop far more easily than one aimed vector.
	if input.jump_held:
		wish.y += 1.0
	if input.crouch_held:
		wish.y -= 1.0
	wish = wish.normalized() if wish.length_squared() > 1e-4 else Vector3.ZERO
	velocity = wish * noclip_speed
	_base = null
	base_shift = Vector3.ZERO
	_previous_feet = _current_feet
	body.position += velocity * dt
	_current_feet = footing
	set_grounded(true)
	# Re-based every tick: dropped out of in mid-air, the fall is from HERE.
	fall.reset(body.feet.y)

## Lets go of any authored motion without dispatching input, move offers or a
## second landing event: the dead body's tick. The same sweeps and
## interpolation as flight.
func tick_passive(dt: float) -> void:
	_ride_base(dt)
	_previous_feet = _current_feet + base_shift
	if _is_grounded:
		velocity = Vector3.ZERO
		_current_feet = footing
		_note_base()
		return
	if moves.current_name != MoveNames.FALLING:
		var momentum := velocity
		moves.start(MoveNames.FALLING)
		velocity = momentum
		body.resolve_penetration()
	_gravity_window_left = maxf(_gravity_window_left - dt, 0.0)
	velocity.y = maxf(-config.air.terminal_velocity, velocity.y - effective_gravity * dt)
	var hit := body.fall(velocity, dt)
	velocity = hit.velocity
	if hit.landed:
		velocity = Vector3.ZERO
		set_grounded(true)
	_current_feet = footing

func tick(dt: float) -> void:
	var t := telemetry
	t.tick += 1
	tick_seconds = dt
	input = _input_source.poll()
	_apply_look(dt)
	_tick_timers(dt)
	if noclip:
		_fly(dt)
		return
	_ride_base(dt)
	posture.tick()
	_settle_into_gap(dt)
	# Ground under the feet is where a fall would start from; in the air the
	# depth below that point is what is being counted.
	if _is_grounded:
		fall.reset(body.feet.y)
	else:
		fall.update(body.feet.y)

	# What a move reports only on the ticks it has something to report.
	t.offers = []
	t.path = null
	t.sprinting = false
	t.acceleration = Vector3.ZERO
	t.friction_modifier = 1.0
	t.wanted_speed = 0.0
	t.stepped = 0.0
	t.step_refusal = ""
	t.wall = null

	_previous_feet = _current_feet + base_shift
	var before := body.position
	if moves.collides:
		body.resolve_penetration()
	var held: bool = _held() != null
	moves.tick(dt)
	# Let go of in the air, what was held leaves the body its own velocity, as a
	# floor leaves it to a jump.
	if held and _held() == null and not _is_grounded:
		velocity += _base_velocity
	_current_feet = footing
	_note_base()
	if not _is_grounded:
		fall.update(body.feet.y)

	var moved := body.position - before
	t.move = moves.current_name
	t.move_time = moves.time
	t.group = moves.current_group
	t.grounded = _is_grounded
	t.speed = horizontal_speed
	t.path_speed = moved.length() / dt
	t.vertical_speed = moved.y / dt if _is_grounded else velocity.y
	t.sprint_energy = sprint_energy
	t.turn = turn_this_tick
	t.on_floor = body.on_floor
	t.floor_distance = body.floor_distance
	t.floor_normal = body.floor_normal
	t.slope_deg = rad_to_deg(acos(clampf(body.floor_normal.y, -1.0, 1.0)))
	t.fall_height = 0.0 if _is_grounded else fall.fall_height
	t.fall_tier = DfAirborneMove.landing_tier(t.fall_height, config.landing)
	t.body_height = body.shape_height
	t.cooldowns = []
	for move_name: StringName in moves.names:
		var left := moves.cooldown_left(move_name)
		if left > 0.0:
			t.cooldowns.append({move = move_name, left = left})

	var wish := wish_direction()
	var probe_direction := wish if wish.length_squared() > 0.0 else forward
	t.terrain = DfTerrainProbe.probe(body.sweeper, footing, probe_direction, body.max_step_height, standing_height, config.probe)

func _apply_look(dt: float) -> void:
	var view := config.view
	var turn := -input.look.x * view.mouse_sensitivity

	# The reach closes in on a view that is outside it instead of snapping it
	# back, whether the move just began or its reach just moved: the grace is
	# how far out the view stood before this tick's input, running down. The
	# player's own turning never earns any.
	var limits: DfLookLimits = null if _sweep_left > 0.0 else moves.look_limits
	_reach = limits
	if limits != null and limits.locked:
		_moved_yaw = 0.0
		_moved_pitch = 0.0
		turn_this_tick = 0.0
		return
	var out := _look_excess(limits)
	var closing := deg_to_rad(view.look_limit_closing_deg) * dt
	_yaw_grace = maxf(out[0] * (1.0 - dt / view.look_limit_closing_time) - closing, 0.0)
	_pitch_grace = maxf(out[1] * (1.0 - dt / view.look_limit_closing_time) - closing, 0.0)
	# What the closing reach does to the view as it stood, before any input: a
	# turn this tick made, not the player.
	var pulled := clamp_look(yaw, pitch)
	_moved_yaw = pulled[0] - yaw
	_moved_pitch = pulled[1] - pitch

	var from := yaw
	yaw += turn
	pitch -= input.look.y * view.mouse_sensitivity
	# A commanded sweep rides on top of the player's own turning.
	if _sweep_left > 0.0:
		var step := minf(dt, _sweep_left)
		yaw += _sweep_rate * step
		_moved_yaw += _sweep_rate * step
		_sweep_left -= step
	var held := clamp_look(yaw, pitch, from)
	yaw = held[0]
	pitch = held[1]
	turn_this_tick = DfLocomotion.turn_units(turn)

## How far outside `limits` the view is, radians, as [yaw, pitch]; zero inside.
func _look_excess(limits: DfLookLimits) -> PackedFloat64Array:
	if limits == null:
		return PackedFloat64Array([0.0, 0.0])
	var yaw_out := 0.0
	if limits.has_yaw():
		yaw_out = maxf(absf(wrap_angle(yaw - limits.yaw_centre)) - limits.yaw_half_span, 0.0)
	var pitch_out := maxf(maxf(limits.pitch_min - pitch, pitch - limits.pitch_max), 0.0)
	return PackedFloat64Array([yaw_out, pitch_out])

## A view direction held within the current move's reach and the view's own
## pitch limit, as [yaw, pitch] in double precision. The renderer passes its
## between-ticks direction through this too, so the drawn view never runs ahead
## of a limit.
##
## `p_yaw` is reached by turning from `from`, a view already held: only `from`
## is measured against the reach's centre and wrapped, the turn is added to it
## whole. DO NOT wrap the turned yaw against the centre: a flick fast enough to
## cross the gap behind a wide reach in one tick (20 degrees, hanging) wraps
## round to its far side, inside the reach, and the view turns a full circle
## through the wall.
func clamp_look(p_yaw: float, p_pitch: float, from: float = NAN) -> PackedFloat64Array:
	if is_nan(from):
		from = yaw
	var own := deg_to_rad(config.view.pitch_limit_deg)
	# The reach this tick's look was held to, NOT the current move's. A move
	# entered during the tick brings a reach the view has had no time to close
	# in on; asked for here, a frame drawn before the next tick would be cut
	# straight to its edge.
	var limits := _reach
	if limits != null and limits.locked:
		return PackedFloat64Array([yaw, pitch])
	if limits != null:
		if limits.has_yaw():
			var span := limits.yaw_half_span + _yaw_grace
			var off := wrap_angle(from - limits.yaw_centre) + (p_yaw - from)
			if absf(off) > span:
				p_yaw += signf(off) * span - off
		var low := (-own if is_inf(limits.pitch_min) else limits.pitch_min) - _pitch_grace
		var high := (own if is_inf(limits.pitch_max) else limits.pitch_max) + _pitch_grace
		p_pitch = clampf(p_pitch, low, high)
	return PackedFloat64Array([p_yaw, clampf(p_pitch, -own, own)])

## Turns the view by `yaw_delta` radians over `seconds`, on top of whatever the
## player does with the mouse meanwhile; no reach applies while it runs. ONLY
## for a turn the player asked for with a key (the half turn).
func sweep_look(yaw_delta: float, seconds: float) -> void:
	if seconds <= 0.0:
		yaw += yaw_delta
		return
	_sweep_rate = yaw_delta / seconds
	_sweep_left = seconds

## Turns the view by `yaw_delta` radians at once, because what the body is on
## turned under it: a wall run carrying the head round a curved wall. For the
## body's pose taking the head with it and nothing else. DO NOT aim the view at
## a target with this; a move that wants the view somewhere narrows its reach
## and lets the reach close in.
func carry_look(yaw_delta: float, pitch_delta: float = 0.0) -> void:
	yaw += yaw_delta
	_moved_yaw += yaw_delta
	pitch += pitch_delta
	_moved_pitch += pitch_delta

## How much of the view's direction this tick turned by itself (a closing
## reach, a sweep, a carry) and not by the mouse, radians, as [yaw, pitch]. A
## tick is a sixtieth of a second and a frame can be shorter: the renderer
## spreads this over the frames of the tick as it does the body's position.
## Drawn as it lands, the view turns in steps and is seen to shake.
var look_moved_this_tick: PackedFloat64Array:
	get:
		return PackedFloat64Array([_moved_yaw, _moved_pitch])

## Whether a commanded sweep of the view is still running.
var sweeping_look: bool:
	get:
		return _sweep_left > 0.0

## PKG: for `seconds`, the ground speed model may not take the body past
## `speed`: what a move that spent the body's momentum leaves behind it.
func hold_speed_ceiling(speed: float, seconds: float) -> void:
	_ceiling_speed = speed
	_ceiling_left = maxf(seconds, 0.0)

## The speed the ground model is held under just now; INF when it is not.
var speed_ceiling: float:
	get:
		return _ceiling_speed if _ceiling_left > 0.0 else INF

## Lets the body through `bodies` for `seconds`, and on until it is out of them:
## what it has just let go of, and is still level with. DO NOT end it inside one,
## which throws the body out of it. One set at a time; an empty one ends it.
func pass_through(bodies: Array[RID], seconds: float) -> void:
	for rid in _passing:
		body.sweeper.exclude.erase(rid)
	_passing = bodies.filter(func(rid: RID) -> bool: return rid not in body.sweeper.exclude)
	body.sweeper.exclude.append_array(_passing)
	_passing_left = seconds

func _inside_passing() -> bool:
	var kept := body.sweeper.exclude
	body.sweeper.exclude = kept.filter(func(rid: RID) -> bool: return rid not in _passing)
	var inside := false
	for contact in body.sweeper.proximity(body.shape, body.position, 0.0):
		if contact.body is CollisionObject3D and (contact.body as CollisionObject3D).get_rid() in _passing:
			inside = true
	body.sweeper.exclude = kept
	return inside

func _tick_timers(dt: float) -> void:
	if not _passing.is_empty():
		_passing_left -= dt
		if _passing_left <= 0.0 and not _inside_passing():
			pass_through([], 0.0)
	_jump_buffer = config.jump.buffer_time if input.jump_pressed else maxf(_jump_buffer - dt, 0.0)
	_down_buffer = config.intent.down_buffer_time if input.crouch_pressed else maxf(_down_buffer - dt, 0.0)
	_turn_buffer = config.intent.turn_buffer_time if input.turn_pressed else maxf(_turn_buffer - dt, 0.0)
	# Refilled for as long as the body is on the ground, so it runs from the
	# moment the ground is left, however it is left.
	_coyote = config.jump.coyote_time if _is_grounded else maxf(_coyote - dt, 0.0)
	_gravity_window_left = maxf(_gravity_window_left - dt, 0.0)
	_recent_wall_timer = maxf(_recent_wall_timer - dt, 0.0)
	walls_off = maxf(walls_off - dt, 0.0)
	_ceiling_left = maxf(_ceiling_left - dt, 0.0)

## The body's horizontal state, as the speed model reads it.
func locomotion_state(falling: bool) -> DfLocomotion.State:
	var s := DfLocomotion.State.new()
	s.velocity = Vector3(velocity.x, 0.0, velocity.z)
	s.forward = forward
	s.right = right
	s.falling = falling
	s.sprint_energy = sprint_energy
	return s

# --- intent --------------------------------------------------------------------

## PKG: the move keys as a horizontal unit vector in the world, relative to the
## facing; zero with none held.
func wish_direction() -> Vector3:
	var wish := forward * input.move.y + right * input.move.x
	var length := wish.length()
	return Vector3.ZERO if length < 0.01 else wish * (1.0 / length)

## PKG: which way the body is heading: its horizontal velocity's direction, or
## the wish direction when it is still.
func approach_direction() -> Vector3:
	var speed := horizontal_speed
	if speed > 0.01:
		return Vector3(velocity.x / speed, 0.0, velocity.z / speed)
	return wish_direction()

## PKG: square to the left or right of the facing when the strafe axis is
## pushed at least `strafe_threshold`; zero otherwise. The threshold is the
## asking move's own number.
func dodge_direction(strafe_threshold: float) -> Vector3:
	var axis := input.strafe_axis
	if absf(axis) < strafe_threshold:
		return Vector3.ZERO
	return right * signf(axis)

## PKG: whether `direction` is ahead: within intent.forward_arc_deg of the
## facing. No direction at all counts as ahead. The small tolerance keeps a
## diagonal, which sits exactly on the edge, from flickering in and out.
func in_forward_arc(direction: Vector3) -> bool:
	var length := sqrt(direction.x * direction.x + direction.z * direction.z)
	if length < 0.01:
		return true
	var facing := forward
	return (direction.x * facing.x + direction.z * facing.z) / length >= cos(deg_to_rad(config.intent.forward_arc_deg)) - 0.01

## PKG: how far the stick is pushed, 0..1; the walk key holds it to
## speed.walk_key_scale.
func stick_amount() -> float:
	var amount := minf(sqrt(input.move.x * input.move.x + input.move.y * input.move.y), 1.0)
	return minf(amount, config.speed.walk_key_scale) if input.walk_held else amount

## PKG: takes a pending jump press, if the body is on the ground or left it
## within the coyote time. Spends both, so one press is one jump.
func consume_jump() -> bool:
	if _jump_buffer <= 0.0 or _coyote <= 0.0:
		return false
	_jump_buffer = 0.0
	_coyote = 0.0
	return true

## PKG: takes a pending jump press wherever the body is. For a move that jumps
## off something other than the floor.
func consume_buffered_jump() -> bool:
	if _jump_buffer <= 0.0:
		return false
	_jump_buffer = 0.0
	return true

## Whether a landing from roll height rolls. Asked once, on the tick of the
## touchdown, after every other condition. A rule set may replace it; the
## default is PKG's: a crouch press within the roll window.
func roll_on_landing() -> bool:
	if not _landing_policies.is_empty():
		return _landing_policies[_landing_policies.size() - 1].call()
	return consume_down()

## Returns the release.
func install_landing_policy(test: Callable) -> Callable:
	_landing_policies.append(test)
	return func() -> void: _landing_policies.erase(test)

## Whether a crouch press is waiting to be taken, without taking it.
var crouch_pending: bool:
	get:
		return _down_buffer > 0.0

## PKG: takes a pending crouch press. One press is one of a roll, a slide, a
## crouch or a tuck: ask for it LAST, after every other condition, or a move that
## then refuses has eaten the press the next one needed.
func consume_down() -> bool:
	if _down_buffer <= 0.0:
		return false
	_down_buffer = 0.0
	return true

## PKG: takes a pending turn press.
func consume_buffered_turn() -> bool:
	if _turn_buffer <= 0.0:
		return false
	_turn_buffer = 0.0
	return true

# --- speed ---------------------------------------------------------------------

var horizontal_speed: float:
	get:
		return sqrt(velocity.x * velocity.x + velocity.z * velocity.z)

## PKG: gravity now, m/s^2: the config's, times the multiplier of a window a
## move has opened.
var effective_gravity: float:
	get:
		return config.air.gravity * (_gravity_multiplier if _gravity_window_left > 0.0 else 1.0)

## PKG: scales gravity by `multiplier` for the next `seconds`, whatever move has
## the body by then.
func apply_gravity_window(multiplier: float, seconds: float) -> void:
	_gravity_multiplier = multiplier
	_gravity_window_left = maxf(seconds, 0.0)

## The plain jump's take-off: up at base_jump_z, and jump_add_xy more along the
## facing when already moving that way. Marks the body as having jumped, which
## is what its landing is charged for. The caller hands the body to Jump.
func jump() -> void:
	var j := config.jump
	velocity.y = j.base_jump_z
	pre_jump_speed = horizontal_speed
	if forward.dot(velocity) > 0.1:
		velocity += forward * j.jump_add_xy
	# ME: a jump off something moving keeps its velocity.
	velocity += _base_velocity
	jumped = true
	telemetry.log_event("jump at %.1f km/h" % (horizontal_speed * 3.6))

# --- ground --------------------------------------------------------------------

## Whether the body counts as on the ground: what the current move last declared.
var grounded: bool:
	get:
		return _is_grounded

## PKG: declares the body on the ground or off it. The machine does this from
## the move's enters_grounded on entry; a move whose state changes while it runs
## calls it then. Declaring the ground is a ground contact: the fall is measured
## afresh from here and the jump is over.
func set_grounded(value: bool) -> void:
	_is_grounded = value
	if not value:
		return
	dropping_in = false
	ground_reference_y = body.feet.y
	fall.reset(body.feet.y)
	jumped = false

## Reports a touchdown from `height` metres: the vertical speed is spent, and
## the listeners are told.
func land(height: float, rolled: bool, soft: bool = false) -> void:
	last_landing_soft = soft
	velocity.y = 0.0
	telemetry.last_landing_height = height
	telemetry.log_event("landed from %.2f m%s" % [height, ", rolled" if rolled else ""])
	for listener in landed_listeners:
		listener.call(height, rolled)

# --- the body's height -----------------------------------------------------------

## The body's full height, metres.
var standing_height: float:
	get:
		return config.body.height

## PKG: whether a body `height` tall fits with its soles on the surface point `feet`.
func fits_at(feet: Vector3, height: float) -> bool:
	return body.fits_at(Vector3(feet.x, feet.y + DfProbeRig.CLEARANCE_LIFT + slope_allowance(feet), feet.z), height)

## How far above `feet` a body `height` tall has room to stand, up to one step:
## 0 where it fits as it is, NAN where it does not even so. A top is not always
## flat: DO NOT ask fits_at() alone whether a ledge can be climbed onto, a rim a
## hand high round an air conditioner then keeps the body hanging from it.
func rise_to_fit(feet: Vector3, height: float) -> float:
	if fits_at(feet, height):
		return 0.0
	return body.rest_over(feet, height, body.max_step_height)

## How far a flat base centred over `feet` must be lifted to clear the walkable
## surface there: nothing on the level, and on a slope the rise across the
## base's half-width. PKG's rounded capsule needed none of this; a flat base
## tested at its centre's height is IN any slope, and the test then refuses
## every sloping top as having no room.
func slope_allowance(feet: Vector3) -> float:
	var reach := 0.1
	var hit := probes.ray_down(Vector3(feet.x, feet.y + reach, feet.z), reach * 2.0)
	if hit == null or not probes.is_walkable(hit.normal):
		return 0.0
	var ny := hit.normal.y
	return (body.shape_half_width * sqrt(maxf(1.0 - ny * ny, 0.0))) / ny

## Whether a body `height` tall can be carried from `from` up to the level of `top_y`,
## and across there to over `to`. [ME:CONFIRMED decompile script
## TdPhysicsMove.uc CanHeaveOverLedge] the same two sweeps, at ME's own width.
## Every move that carries the body with its collision off has to ask it. DO NOT ask
## only for room where it ends: a level's ceiling is one skin, and the far side of
## it is all room.
func way_over(from: Vector3, top_y: float, to: Vector3, height: float) -> bool:
	var slim: float = body.shape_half_width - CARRIED_SLIMMER
	var start := from + Vector3.UP * DfProbeRig.CLEARANCE_LIFT
	var above := Vector3(from.x, maxf(start.y, maxf(top_y, to.y) + DfProbeRig.CLEARANCE_LIFT), from.z)
	return body.way_is_clear(start, above, height, slim) \
		and body.way_is_clear(above, Vector3(to.x, above.y, to.z), height, slim)

## PKG: whether the standing body fits with its soles on `feet`.
func fits_standing_at(feet: Vector3) -> bool:
	return fits_at(feet, standing_height)

## ME's box drops through slots this body is too wide for: see DfPosture.enter_gap().
## Asked of a slow body standing, or stuck in the air between the two sides.
func _settle_into_gap(dt: float) -> void:
	if not moves.collides:
		return
	var slim := config.body.half_width - CARRIED_SLIMMER
	posture.widen(slim)
	var held: bool = moves.current_name == MoveNames.WALKING or moves.current_name == MoveNames.CROUCH
	if moves.current_name == MoveNames.FALLING:
		held = velocity.y <= 0.0 and absf(_current_feet.y - _previous_feet.y) < STUCK_DROP
	if not held or horizontal_speed > config.body.gap_below or not posture.enter_gap(slim, dt):
		return
	velocity.y = 0.0
	dropping_in = true
	telemetry.log_event("into a gap")
	if _is_grounded:
		moves.force(MoveNames.FALLING)

# --- what the body stands on -----------------------------------------------------

## What the current move has hold of, or null.
func _held() -> Node3D:
	var move := moves.current
	return move.holding if move != null and is_instance_valid(move.holding) else null

## Carries the body by what its base moved since the last tick: the floor, or
## what the current move holds. The rise is placed, not swept: the floor itself
## is what would stop the sweep.
func _ride_base(dt: float) -> void:
	base_shift = Vector3.ZERO
	_base_velocity = Vector3.ZERO
	var held := _held()
	if (held == null and not _is_grounded) or not is_instance_valid(_base) or not _base.is_inside_tree():
		_base = null
		return
	var now := _base.global_transform
	if now == _base_transform:
		return
	if held != null:
		_ride_held(held, now * _base_transform.affine_inverse(), dt)
		return
	var before := body.position
	var shift := now * (_base_transform.affine_inverse() * before) - before
	body.position.y += shift.y
	body.move(Vector3(shift.x, 0.0, shift.z))
	base_shift = body.position - before
	_base_velocity = base_shift / dt

## Takes the move's places along with what it holds, and the body too once the
## move carries it: still reaching, it flies its own arc. Shifted by what the
## place held moved and turned about the vertical only: a hook that swings tilts,
## and a body hanging upright from it does not.
func _ride_held(held: Node3D, delta: Transform3D, dt: float) -> void:
	if held != _base:
		return
	var move := moves.current
	var ahead := delta.basis * Vector3.FORWARD
	var turn := Basis(Vector3.UP, atan2(-ahead.x, -ahead.z))
	var motion := Transform3D(turn, delta * move.holding_at - turn * move.holding_at)
	if not move.collides():
		var before := body.position
		body.position = motion * before
		base_shift = body.position - before
		_base_velocity = base_shift / dt
	move.carried(motion)

func _note_base() -> void:
	var floor_body: Object = body.floor_hit.body if _is_grounded and body.on_floor and body.floor_hit != null else null
	_base = floor_body as Node3D if is_instance_valid(floor_body) else null
	if _held() != null:
		_base = _held()
	if _base != null:
		_base_transform = _base.global_transform

# --- the wall last left ----------------------------------------------------------

## PKG: remembers the wall a move has just let go of, for `seconds`: `normal`
## points off the wall, `side` is -1 with it on the left and +1 on the right.
## The same wall is then not run on again, nor climbed onto from behind.
func note_wall_contact(normal: Vector3, side: int, seconds: float) -> void:
	_recent_wall_normal = normal
	_recent_wall_from = body.position
	_recent_wall_side = side
	_recent_wall_timer = seconds

## PKG: the side of the wall last noted: -1, +1, or 0 when none ever was.
var recent_wall_side: int:
	get:
		return _recent_wall_side

func _has_recent_wall() -> bool:
	return _recent_wall_timer > 0.0 and _recent_wall_normal.length_squared() > 0.0

## PKG: whether a wall with this `normal` on this `side` is the one just left:
## same side, and facing within `same_wall_angle` radians.
func recent_wall_refuses_run(normal: Vector3, side: int, same_wall_angle: float) -> bool:
	if not _has_recent_wall() or side != _recent_wall_side:
		return false
	var alike := normal.dot(_recent_wall_normal) / (normal.length() * _recent_wall_normal.length())
	return alike > cos(same_wall_angle)

## PKG: whether `point` lies behind the wall just left, so that reaching it
## would mean climbing that wall. Measured from the wall's face, not from the
## body as PKG does: a ledge straight ahead that the wall leads to is a hand's
## breadth to the wall's side of the body, and is what the kick was for.
func recent_wall_refuses_climb_onto(point: Vector3) -> bool:
	if not _has_recent_wall():
		return false
	return (point - _recent_wall_from).dot(_recent_wall_normal.normalized()) < -body.shape_half_width

## Moves the interpolation records by `offset`, for a body the level has just
## shifted as a whole (a lift, a wrap): the frames drawn before the next tick
## then show it where it now is, not sliding across the gap.
func shift_records(offset: Vector3) -> void:
	_previous_feet += offset
	_current_feet += offset
	_recent_wall_from += offset
	# A wrap may have shifted the base along with the body: do not carry it twice.
	_note_base()

## The feet's position between the last two ticks; `alpha` is the fixed-step
## loop's remainder.
func render_feet(alpha: float) -> Vector3:
	return _previous_feet.lerp(_current_feet, alpha)

## What the logic hands to presentation each tick: enough to pose a camera or a
## body, to pick an animation, or to match one against where the body is about
## to go. {feet, velocity, yaw, move, move_time, grounded, floor_normal,
## trajectory, trajectory_step, contacts}.
func output() -> Dictionary:
	var feet := footing
	var trajectory: Array[Vector3] = []
	var at := feet
	var v := Vector3(velocity.x, 0.0 if _is_grounded else velocity.y, velocity.z)
	var a := telemetry.acceleration
	var top := config.speed.ground_speed
	for i in TRAJECTORY_SAMPLES:
		if _is_grounded:
			# Net of friction, the acceleration only matters until the speed it
			# is heading for; past that the body just carries on.
			v.x += (a.x - v.x * config.speed.ground_friction * 0.1) * TRAJECTORY_STEP
			v.z += (a.z - v.z * config.speed.ground_friction * 0.1) * TRAJECTORY_STEP
			var speed := sqrt(v.x * v.x + v.z * v.z)
			if speed > top:
				v *= top / speed
		else:
			v.y -= config.air.gravity * TRAJECTORY_STEP
		at += v * TRAJECTORY_STEP
		trajectory.append(at)
	return {
		feet = feet, velocity = velocity, yaw = yaw, move = moves.current_name, move_time = moves.time,
		grounded = _is_grounded, floor_normal = body.floor_normal, trajectory = trajectory,
		trajectory_step = TRAJECTORY_STEP, contacts = [],
	}

## Seconds until a body in flight comes down on something to stand on, by its arc from
## here; FLIGHT_MOST when that is further off. For presentation: the feet's middle is
## followed, so by an edge it can be wrong, and it is to be asked again on the way.
func time_to_land() -> float:
	var at := footing
	var v := velocity
	var time := 0.0
	while time < FLIGHT_MOST:
		var next := v
		next.y = maxf(v.y - effective_gravity * FLIGHT_STEP, -config.air.terminal_velocity)
		var to := at + (v + next) * (0.5 * FLIGHT_STEP)
		v = next
		var hit: DfShapeSweeper.Hit = body.sweeper.raycast(at, to)
		if hit.hit:
			if hit.normal.y > 0.7:
				if v.y <= 0.0:
					return time + FLIGHT_STEP * at.distance_to(hit.point) / maxf(at.distance_to(to), 1e-4)
			else:
				# Along a wall it goes on down.
				v.x = 0.0
				v.z = 0.0
				to = Vector3(at.x, to.y, at.z)
		at = to
		time += FLIGHT_STEP
	return FLIGHT_MOST

## Seconds until the body is `depth` metres under where it left the ground, falling
## free; 0 once it is. For presentation.
func time_to_fall(depth: float) -> float:
	var left := depth - fall.fall_height
	if left <= 0.0:
		return 0.0
	return (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * effective_gravity * left)) / effective_gravity

## What a body in flight comes up against within `seconds`, chest first, by its arc from
## here: a wall, a ladder, a pipe. {point, way, time}, `way` level and into it; empty for
## nothing, or a floor first. For presentation.
func wall_in_flight(seconds: float) -> Dictionary:
	var up := Vector3.UP * (standing_height * 0.75)
	var at := footing
	var v := velocity
	var time := 0.0
	while time < seconds:
		var next := v
		next.y = maxf(v.y - effective_gravity * FLIGHT_STEP, -config.air.terminal_velocity)
		var to := at + (v + next) * (0.5 * FLIGHT_STEP)
		v = next
		# Its own half width further: the chest stops that far off.
		var ahead := Vector3(v.x, 0.0, v.z).normalized() * body.shape_half_width
		var hit: DfShapeSweeper.Hit = body.sweeper.raycast(at + up, to + up + ahead)
		if hit.hit and absf(hit.normal.y) < 0.5:
			return {point = hit.point, time = time,
				way = -Vector3(hit.normal.x, 0.0, hit.normal.z).normalized()}
		if v.y <= 0.0 and body.sweeper.raycast(at + Vector3.UP * 0.1, to).hit:
			return {}
		at = to
		time += FLIGHT_STEP
	return {}

## dfgk core math wrapAngle(): an angle brought into (-PI, PI].
static func wrap_angle(radians: float) -> float:
	var wrapped := fposmod(radians, TAU)
	return wrapped - TAU if wrapped > PI else wrapped
