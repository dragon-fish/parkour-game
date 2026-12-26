class_name DfAirborneMove
extends DfMove

# dfgk moves/airborne-move.ts (PKG airborne_move.gd): what every move that has
# the body in free flight shares -- the air's physics, the ordered look for
# something to take hold of, and what touching down costs and leads to.
#
# A subclass's tick() is a few of these calls in an order of its own; the rule
# differences between airborne moves are the flags in their configs.

## PKG: what a fall of a given height is, for whoever shows it. Only `hard` and
## the roll change what the body does.
const TIER_FREE := &"free"
const TIER_SOFT := &"soft"
const TIER_ROLLABLE := &"rollable"
const TIER_HARD := &"hard"

func _init(p_character) -> void:
	super(p_character)
	group = LEGS
	enters_grounded = false
	in_flight = true

## PKG landing_tier(): which band a fall of `fall` metres is in.
static func landing_tier(fall: float, landing: DfLandingConfig) -> StringName:
	if fall < landing.skill_roll_height:
		return TIER_FREE
	if fall < landing.soft_height:
		return TIER_SOFT
	if fall < landing.hard_height:
		return TIER_ROLLABLE
	return TIER_HARD

## A soft_landing pad straight ahead along the body's fall, far enough below to
## be worth bracing for.
func pad_ahead() -> bool:
	var c = character
	if c.velocity.y < -4.0:
		var feet: Vector3 = c.body.feet
		var end: Vector3 = feet + c.velocity * 2.0
		end.y -= c.effective_gravity * 2.0
		var hit: DfShapeSweeper.Hit = c.body.sweeper.raycast(feet, end)
		return hit.normal.y > 0.9 and DfSurfaces.has_tag(hit.body, DfSurfaces.SOFT_LANDING) \
			and c.body.position.y - hit.point.y > c.body.shape_height
	return false

func preempt() -> StringName:
	if (name == MoveNames.FALLING or name == MoveNames.FALL_UNCONTROLLED or (name == MoveNames.TURN_180 and not character.grounded)) \
			and can_enter(MoveNames.SOFT_LANDING) and pad_ahead():
		return MoveNames.SOFT_LANDING
	return super.preempt()

## One tick of the air's effect on the velocity: the speed model's sliver of
## steering, and gravity. `steer` false is a body the player has no say over.
## Moves nothing; settle_landing() does.
func apply_air_physics(dt: float, steer: bool = true) -> void:
	var c = character
	var state: DfLocomotion.State = c.locomotion_state(true)
	var asked := DfLocomotion.sprint_acceleration(state, c.config.speed, c.accel_curve, c.input.move.y, c.input.move.x, c.turn_this_tick, dt) \
		if steer else Vector3.ZERO
	var acceleration := DfLocomotion.air_acceleration_bound(state.velocity, asked, dt, c.config.speed, c.config.air)
	c.velocity.x += acceleration.x * dt
	c.velocity.z += acceleration.z * dt
	c.velocity.y = maxf(c.velocity.y - c.effective_gravity * dt, -c.config.air.terminal_velocity)
	c.telemetry.acceleration = acceleration

## PKG: the tuck, for a move whose config looks for it. Asked BEFORE
## probe_transition(): a tuck suppresses vaults and grabs.
func coil_transition() -> StringName:
	return try_offers(character.movement.transitions.tuck) if cfg.check_for_coil else &""

## PKG: offers the body to whatever this move's flags let it take hold of, in
## the one fixed order. The move that accepts has already kept what it found;
## return the name.
func probe_transition() -> StringName:
	for entry: Dictionary in character.movement.transitions.airborne:
		if cfg.get(entry.flag) and character.moves.offer(entry.move, self):
			return entry.move
	return &""

## PKG: a fall past the height where control is lost goes to FallUncontrolled,
## mid-air, once that move exists.
func lose_control() -> StringName:
	var c = character
	if c.fall.fall_height < c.config.landing.uncontrolled_height:
		return &""
	return MoveNames.FALL_UNCONTROLLED if can_enter(MoveNames.FALL_UNCONTROLLED) else &""

## The world height up to which an edge does not stop the body: a jump's, over the
## ground it left. DO NOT measure it from the feet: near the top of the arc that is
## half a metre more of wall got up for free.
func _clears_to() -> float:
	var c = character
	return c.ground_reference_y + c.config.jump.clears_edge if c.jumped else -INF

## Moves the body one tick through the air and, if it came down on a floor,
## settles the landing: &"" while still airborne, else the move to go to.
##
## PKG: the fall is judged by its height below the launch point: under
## skill_roll_height it is free; from there up a crouch press made in time turns
## it into a roll; from hard_height up, unrolled, it takes all the body's speed.
## ME: a landing from a jump is also capped at the speed the jump was taken at,
## less speed_reduction.
func settle_landing(dt: float, uncontrolled: bool = false) -> StringName:
	var c = character
	var t = c.telemetry
	var report: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt, _clears_to())
	c.velocity = report.velocity
	t.stepped = report.stepped
	t.wall = report.wall
	t.wanted_speed = c.horizontal_speed
	var contact := report.contact
	var slide := &"" if uncontrolled else chute(contact)
	if slide != &"":
		return slide
	if not report.landed:
		c.set_grounded(false)
		return &""

	c.impact_velocity = c.velocity
	c.fall.update(c.body.feet.y)
	var fall: float = c.fall.fall_height
	var landing: DfLandingConfig = c.config.landing
	# PKG: asked FIRST: a body coming down on its back does not roll, and must
	# not spend the roll's press finding that out. Prediction never grants
	# immunity: resolve the actual impact surface.
	var soft: bool = contact != null and contact.normal.y > 0.9 and DfSurfaces.has_tag(contact.body, DfSurfaces.SOFT_LANDING)
	var on_back: bool = not uncontrolled and c.consume_back_landing() and can_enter(MoveNames.LAY_ON_GROUND)
	# The press is spent LAST, and only on a landing that rolls: a press still
	# buffered on a short drop is Walking's, for a slide.
	var rolled: bool = not uncontrolled and not on_back and not (soft and fall >= landing.hard_height) \
		and fall >= landing.skill_roll_height and can_enter(MoveNames.SKILL_ROLL) and c.roll_on_landing()

	if c.jumped:
		# A jump keeps none of what its take-off added, and costs what the dial
		# says. A cap, not a subtraction: speed lost in the air is not charged twice.
		var cap := maxf(c.pre_jump_speed - landing.speed_reduction, 0.0)
		var speed: float = c.horizontal_speed
		if speed > cap:
			c.velocity.x *= cap / speed
			c.velocity.z *= cap / speed
	if fall >= landing.hard_height and not rolled:
		c.velocity.x = 0.0
		c.velocity.z = 0.0
		c.sprint_energy = 0.0

	c.set_grounded(true)
	c.land(fall, rolled, soft)
	if uncontrolled:
		return first_available([MoveNames.LANDING, MoveNames.WALKING])
	# PKG: the height still costs what it costs; only where the body ends up differs.
	if on_back:
		return MoveNames.LAY_ON_GROUND
	return landing_destination(fall, rolled)

## PKG: where a settled landing leads. A move that lands differently overrides this.
func landing_destination(fall: float, rolled: bool) -> StringName:
	var c = character
	if rolled:
		return MoveNames.SKILL_ROLL
	if fall >= c.config.landing.hard_height and can_enter(MoveNames.LANDING):
		return MoveNames.LANDING
	# A crouch key HELD through the landing is a crouch asked for: Crouch's own
	# offer wants a fresh press, and a key held since before the fall (a slide
	# that ran off its platform) has none to give. DO NOT take a press still
	# pending this way: pressed just before touchdown it is the ground's to
	# spend, on a slide if the body has the speed.
	var held_through: bool = c.input.crouch_held and not c.crouch_pending
	if (c.posture.tucked or held_through) and can_enter(MoveNames.CROUCH):
		return MoveNames.CROUCH
	return MoveNames.WALKING
