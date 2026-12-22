class_name DfMove
extends RefCounted

# dfgk packages/parkour/src/moves/move.ts Move: one thing the body can be
# doing. A move owns the body for as long as it is current: it reads input and
# perception, moves the body, and names the move to hand over to.
#
# A move is entered in one of two ways. It is OFFERED the body by the current
# move (offer() answers, and keeps what it found for enter()), or the current
# move returns its name outright, having set up whatever the hand-over needs.
# Either way the question "may X go to Y" is asked in X's tick and nowhere
# else.
#
# A move never refers to another move's class: it names the move it hands over
# to with a MoveNames constant, and asks for offers through the order tables
# in DfAffordances. &"" is "no move" wherever a name is returned.
#
# `character` is a DfCharacter, held untyped: DfCharacter -> DfMoveMachine ->
# DfMove must stay one-directional for GDScript's class_name resolution, the
# same constraint the ME player's Move.player lives under.

## PKG CONTACT_MARGIN: how far past the body's side a face still counts as
## touched, metres.
const CONTACT_MARGIN := 0.08

const LEGS := &"legs"
const HANDS := &"hands"

static var _default_config: DfMoveConfig = null
static var _no_pose: DfMovePose = null

## What a move has when it declares no config of its own. Shared: never written.
static func default_config() -> DfMoveConfig:
	if _default_config == null:
		_default_config = DfMoveConfig.new()
	return _default_config

static func no_pose() -> DfMovePose:
	if _no_pose == null:
		_no_pose = DfMovePose.new()
	return _no_pose

## The move's name, a MoveNames value.
var name: StringName = &""
## Which limbs the move occupies. A body has one pair of each: moves of the same
## group never run together.
var group: StringName = LEGS
## Whether the body counts as on the ground when this move takes it. Declared,
## not measured: the machine applies it on entry, and a move whose answer
## changes while it runs says so with set_grounded().
var enters_grounded := false
## Whether this move carries a flight on (a DfAirborneMove): a back landing
## armed earlier is kept through it.
var in_flight := false
## What the player is told while this move has the body, for the crosshair.
var cue := DfCue.Kind.NONE
## The move's flags and numbers. A move with its own sets
## `character.config.move(ItsConfig)` in _init().
var cfg: DfMoveConfig = default_config()
## Whether a body tucked about its centre stays tucked through this move. False
## for nearly everything: entering such a move gives the body back its feet
## and, when there is room, its height.
var keeps_centred_body := false

var character

func _init(p_character) -> void:
	character = p_character

## How far the view may be turned while this move has the body, or null for no
## limit. A limit is the reach of the neck in this pose and nothing more: the
## player still does all the looking. DO NOT use it to turn the view toward
## anything.
func look_limits() -> DfLookLimits:
	return null

## Whether the world pushes the body out of what it overlaps while this move
## runs. False while a move carries the body along a path of its own, which may
## graze the geometry it is climbing.
func collides() -> bool:
	return true

## Asked by the current move (`from`) whether this one will take the body now.
## Runs this move's own detection, keeps what it found for enter(), and answers.
## A buffered press is spent here, as the LAST check, so a refusal leaves it for
## the next move asked. Answer no with `return refuse(why)`.
##
## The machine has already checked the cooldown. An accepted offer is always
## followed by enter() in the same tick.
func offer(_from: DfMove) -> bool:
	return refuse("takes no offers")

## `payload` is what the leaving move passed with hand_to(), if it did.
func enter(_from: StringName, _payload: Variant = null) -> void:
	pass

## Advances one tick. Returns the move to switch to, or &"" to stay.
func tick(_dt: float) -> StringName:
	push_error("DfMove.tick() is abstract: %s" % name)
	return &""

func exit(_to: StringName) -> void:
	pass

## What a body DRAWN for this move needs beyond the move's name. Read by
## presentation only; no rule reads another move's pose. A move overrides it to
## say which of its forms it is in, which side, and how long a fixed action
## takes so a clip can be fitted to it.
func pose() -> DfMovePose:
	return no_pose()

## PKG: seconds this move cannot be re-entered for, armed when it exits.
func redo_cooldown() -> float:
	return cfg.redo_move_time

## What takes the body from this move before it ticks: an uncontrolled chute
## underfoot, then PKG's turn key where the move allows it (the half turn is
## offered the body).
func preempt() -> StringName:
	var c = character
	if c.grounded and (name == MoveNames.WALKING or name == MoveNames.CROUCH or name == MoveNames.SLIDE):
		var slide := chute(c.body.floor_hit)
		if slide != &"":
			return slide
	if not c.input.turn_pressed or not cfg.allows_turn or name == MoveNames.TURN_180:
		return &""
	return try_offers([MoveNames.TURN_180])

func chute(hit: DfShapeSweeper.Hit) -> StringName:
	if hit == null or hit.normal.y < 0.6 or hit.normal.y >= 0.9 or not DfSurfaces.has_tag(hit.body, DfSurfaces.UNCONTROLLED_SLIDE):
		return &""
	return hand_to(MoveNames.RAMP_SLIDE, hit.normal) if can_enter(MoveNames.RAMP_SLIDE) else &""

# --- for the move's own use ----------------------------------------------------

## Records why an offer is turned down, for the trace, and answers no.
func refuse(reason: String) -> bool:
	character.telemetry.note_offer(name, reason)
	return false

func has(move_name: StringName) -> bool:
	return character.moves.has(move_name)

## Registered and not cooling down.
func can_enter(move_name: StringName) -> bool:
	return character.moves.can_enter(move_name)

## Offers the body to each named move in turn; the name of the first to accept,
## or &"". Return it from tick().
func try_offers(names: Array) -> StringName:
	for move_name: StringName in names:
		if character.moves.offer(move_name, self):
			return move_name
	return &""

## Names the move to switch to and passes `payload` to its enter(). Return the
## result from tick().
func hand_to(move_name: StringName, payload: Variant) -> StringName:
	character.moves.carry(move_name, payload)
	return move_name

## The first of `names` that can be entered now. The last is the fallback and
## is returned regardless.
func first_available(names: Array) -> StringName:
	for move_name: StringName in names:
		if can_enter(move_name):
			return move_name
	return names[names.size() - 1]

func set_grounded(value: bool) -> void:
	character.set_grounded(value)

## PKG: how near the body's axis a face must be, horizontally, to count as
## touched: the body's radius, a margin, and one tick of travel. The radius is
## the body's own; DO NOT write it as a number.
func contact_reach() -> float:
	var c = character
	return c.body.shape_half_width + CONTACT_MARGIN + c.horizontal_speed * c.tick_seconds

## PKG: whether the body has reached `point` on a face, horizontally.
func touching(point: Variant) -> bool:
	if point == null:
		return false
	var here: Vector3 = character.body.position
	return sqrt((point.x - here.x) ** 2 + (point.z - here.z) ** 2) <= contact_reach()

## PKG: touching `point`, or moving toward it. What keeps a reach from holding a
## body that is not approaching.
func closing_on(point: Variant) -> bool:
	if point == null:
		return false
	var c = character
	var x: float = point.x - c.body.position.x
	var z: float = point.z - c.body.position.z
	if sqrt(x * x + z * z) <= contact_reach():
		return true
	return c.velocity.x * x + c.velocity.z * z > 0.0

## PKG: one tick of free flight under gravity alone, colliding, with the ground
## state declared from what the body met. The approach phase of a move that
## acts on contact.
func carry_ballistically(dt: float) -> DfKinematicBody.FallReport:
	var c = character
	c.velocity.y = maxf(c.velocity.y - c.effective_gravity * dt, -c.config.air.terminal_velocity)
	var report: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt)
	c.velocity = report.velocity
	if report.landed:
		c.velocity.y = 0.0
	c.set_grounded(report.landed)
	c.telemetry.wall = report.wall
	return report

## One tick on the floor under the player's control, by the speed model: walk,
## strafe or run as the input says, friction, the slope's share, then the body
## walked and the velocity read back from what it actually did.
## `cfg.speed_modifier` scales the speed limit and `cfg.friction_modifier` the
## braking. Says nothing about the ground state: the caller reads `on_floor` and
## decides.
func ground_step(dt: float, speed_modifier: float = NAN) -> DfKinematicBody.WalkReport:
	if is_nan(speed_modifier):
		speed_modifier = cfg.speed_modifier
	var c = character
	var speed_cfg: DfSpeedConfig = c.config.speed
	var t = c.telemetry

	var scale: float = speed_cfg.walk_key_scale if c.input.walk_held else 1.0
	var forward_in: float = c.input.move.y * scale
	var strafe_in: float = c.input.move.x * scale
	var state: DfLocomotion.State = c.locomotion_state(false)
	var wish: Vector3 = c.forward * forward_in + c.right * strafe_in
	var input_size := minf(wish.length(), 1.0)
	var wish_dir := wish * (1.0 / wish.length()) if input_size > 1e-4 else Vector3.ZERO

	# Running needs the stick well forward AND speed already along it, so a
	# standing start begins as a walk and a reversal is walked out of.
	var sprinting: bool = forward_in > speed_cfg.sprint_input_threshold and input_size > speed_cfg.sprint_input_threshold \
		and state.velocity.dot(wish_dir) > 0.0
	var acceleration := DfLocomotion.sprint_acceleration(state, speed_cfg, c.accel_curve, forward_in, strafe_in, c.turn_this_tick, dt) \
		if sprinting else DfLocomotion.walk_acceleration(state, speed_cfg, forward_in, strafe_in, dt)

	var limit := speed_cfg.ground_speed * speed_modifier
	c.sprint_energy = minf(state.sprint_energy, maxf(limit - speed_cfg.max_base_velocity, 0.0))

	var slope := DfLocomotion.slope_friction_modifier(state.velocity, c.body.floor_normal, speed_cfg)
	var friction := slope if input_size > 1e-4 else slope * cfg.friction_modifier
	var wanted := DfLocomotion.ground_velocity(state.velocity, acceleration, dt, friction, speed_cfg)
	var wanted_speed := wanted.length()
	var ceiling := minf(limit, c.speed_ceiling)
	if wanted_speed > ceiling:
		wanted *= ceiling / wanted_speed

	var before: Vector3 = c.body.position
	var report: DfKinematicBody.WalkReport = c.body.walk(wanted * dt)
	# The velocity is what the body actually did: a wall takes speed, a step or
	# a slope does not.
	var moved: Vector3 = c.body.position - before
	c.velocity = Vector3(moved.x / dt, 0.0, moved.z / dt)

	t.sprinting = sprinting
	t.acceleration = acceleration
	t.friction_modifier = friction
	t.wanted_speed = sqrt(wanted.x * wanted.x + wanted.z * wanted.z)
	t.stepped = report.stepped
	if report.stepped != 0.0:
		t.step_count += 1
	t.step_refusal = report.step_refusal
	t.wall = report.wall
	return report
