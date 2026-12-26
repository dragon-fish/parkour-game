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
## What the body has hold of while this move has it, and where, world space; null
## for nothing. A lift, a crane or a train takes the body and the move's own
## places along with it: see DfCharacter._ride_base() and carried(). A move that
## goes by a point, an edge or a path found on something names it here. DO NOT
## leave it out because levels stand still: the climb then goes on up the air
## where the hook was.
var holding: Node3D = null
var holding_at := Vector3.ZERO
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

## What the move holds has moved by `motion` since the last tick, a shift and a
## turn about the vertical: every place in the world the move remembers goes
## with it. The body has been taken along already, if the move carries it.
func carried(motion: Transform3D) -> void:
	holding_at = motion * holding_at

## Takes hold of `body` at `at`: of nothing when it is not a node.
func hold_on(body: Object, at: Vector3) -> void:
	holding = body as Node3D if is_instance_valid(body) else null
	holding_at = at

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

## Return it from tick() for a jump taken before this tick has moved the body: the
## jump's first tick is run at once. DO NOT return JUMP bare there: the body then
## stands still in the air for a tick, a hitch at every take-off. A move that has
## moved the body itself (a kick off a wall) does return it bare.
func jump_now() -> StringName:
	character.moves.unspent = character.config.jump.moves_at_once
	return MoveNames.JUMP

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

## Rays round the rim of the base, asked where it rests.
const FOOTING_RAYS := 16

## ground_step() for a move that stands, with ME's TdPlayerPawn.SlideOffLedge: a
## body out over a drop, or on something too narrow to stand on, for
## `slide_off_delay` is slid off it. Returns whether it still has a floor.
##
## Only a slow one: a run along a handrail is kept up for as long as it runs.
##
## Once it slides the stick is not asked. DO NOT let it be: a player holding
## forward against a wall walks back in as fast as they slide, and hangs on a trim
## for good. A jump still gets away.
func standing_step(dt: float, speed_modifier: float = NAN) -> bool:
	var c = character
	var body: DfBodyConfig = c.config.body
	if body.slide_off_ledges and c.off_balance > body.slide_off_delay:
		var off: Vector3 = c.off_balance_way
		var before: Vector3 = c.body.position
		var want := off * body.slide_off_speed * dt
		c.body.walk(want)
		c.velocity = off * body.slide_off_speed
		if not c.body.on_floor:
			c.off_balance = 0.0
			set_grounded(false)
			c.telemetry.log_event("slid off an edge")
			return false
		# A wall in the way, or something under it after all: it stands.
		if (c.body.position - before).dot(off) < want.length() * 0.5 or _overhang() == Vector3.ZERO:
			c.off_balance = 0.0
			c.velocity = Vector3.ZERO
		return true
	ground_step(dt, speed_modifier)
	var flat := Vector2(c.velocity.x, c.velocity.z).length()
	var way := _overhang() if body.slide_off_ledges and c.body.on_floor and flat < body.slide_off_below else Vector3.ZERO
	c.off_balance = c.off_balance + dt if way != Vector3.ZERO else 0.0
	c.off_balance_way = way
	return c.body.on_floor

## The way the body would tip, or zero for one that stands. It stands with
## something under its centre wider than twice `slide_off_margin`, or something on
## both sides of it, as over a gap or a grating.
func _overhang() -> Vector3:
	var c = character
	var margin: float = c.config.body.slide_off_margin
	var rim: float = c.body.shape_half_width - 0.01
	var half := FOOTING_RAYS / 2
	c.probes.begin("footing")
	# Flat ground answers here, for eight rays.
	var flat := true
	for i in half:
		flat = flat and _footing_at(_footing_way(i) * margin)
	if flat:
		return Vector3.ZERO
	var under: Variant = _footing_under(margin)
	if under != null:
		# Measured from what it stands on, just in from its edge. DO NOT measure from
		# the body's centre: out past a long edge, that reads as a rail lying across.
		var on: Vector3 = under - c.footing
		on.y = 0.0
		on += on.normalized() * 0.01
		# Across the rail is the middle of the ways that find nothing on either side;
		# an axis has no sign, so the angles are averaged doubled.
		var axis := Vector2.ZERO
		for i in half:
			var way := _footing_way(i)
			if not (_footing_at(on + way * margin) or _footing_at(on - way * margin) \
					or _footing_at(way * rim) or _footing_at(-way * rim)):
				axis += Vector2.from_angle(2.0 * atan2(way.z, way.x))
		if axis.length_squared() < 1e-6:
			return Vector3.ZERO
		var across := Vector2.from_angle(axis.angle() * 0.5)
		var out := Vector3(across.x, 0.0, across.y)
		return -out if on.dot(out) > 0.0 else out
	var held: Array[int] = []
	for i in FOOTING_RAYS:
		if _footing_at(_footing_way(i) * rim):
			held.append(i)
	if held.is_empty():
		# Too thin for the rays: away from where the base touches.
		var touch: Vector3 = c.footing - c.body.floor_hit.point if c.body.floor_hit != null else Vector3.ZERO
		touch.y = 0.0
		return touch.normalized() if touch.length_squared() > 1e-6 else Vector3.ZERO
	# The widest stretch of rim with nothing under it: past half the way round, the
	# body tips toward its middle.
	var widest := 0
	var toward := 0.0
	for i in held.size():
		var next: int = held[i + 1] if i + 1 < held.size() else held[0] + FOOTING_RAYS
		if next - held[i] > widest:
			widest = next - held[i]
			toward = held[i] + widest * 0.5
	return _footing_way(toward) if widest > half else Vector3.ZERO

func _footing_way(i: float) -> Vector3:
	var angle := TAU * i / FOOTING_RAYS
	return Vector3(cos(angle), 0.0, sin(angle))

## Whether anything is within a step under the base at `offset` from its centre. As
## deep as a step: a body on its way up one has its centre behind the edge.
func _footing_at(offset: Vector3) -> bool:
	var at: Vector3 = character.footing + offset
	return character.probes.ray(at + Vector3.UP * 0.05, at + Vector3.DOWN * _footing_depth(), true) != null

## Where something is within `radius` of the middle of the base, or null.
func _footing_under(radius: float) -> Variant:
	var at: Vector3 = character.footing
	var hit = character.probes.sphere_cast(radius, at + Vector3.UP * (radius + 0.05), at + Vector3.DOWN * (_footing_depth() - radius), true)
	return hit.point if hit != null else null

func _footing_depth() -> float:
	var body: DfBodyConfig = character.config.body
	return maxf(body.max_step_height, body.max_step_down_height) + 0.05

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
