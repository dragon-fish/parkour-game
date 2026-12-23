class_name DfWallClimbMove
extends DfAirborneMove

# dfgk wall-climb-move.ts (PKG): running (or pressing) straight at a tall wall
# out of a rising jump and kicking up it, under reduced gravity, to a set height
# above where the wall was touched. On the way it may still catch a lip or vault
# an obstacle (the airborne order, behind this move's own flags); it ends in a
# fall at its top, when it stops rising, when the wall is gone, or when it has
# drifted off.
#
# The view is free throughout. Once on the wall, the wall is tracked along the
# normal captured from it, not along the view: looking away does not drop the
# climb.

## PKG: the engine tick PKG's per-tick wall_stick_force was written against, seconds.
const PKG_TICK := 1.0 / 60.0

## How high a slit in the wall is climbed past, metres.
const SLIT := 0.25

## What offer() found, kept for enter().
var _found: DfWallAheadQuery.WallAhead = null
## The wall's outward normal, refreshed every tick; a climb that loses its wall ends.
var _normal := Vector3.ZERO
var _aborted := false
## Where the climb started, horizontally. Only max_drift reads it.
var _anchor_x := 0.0
var _anchor_z := 0.0
## The footing height this climb ends at, fixed on entry as the CONTACT point
## plus the climb's height. DO NOT measure it from the take-off: touching the
## wall later in the jump reaches higher, as in the original.
var _ceiling := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.WALL_CLIMB
	cue = DfCue.Kind.UP
	cfg = character.config.move(DfWallClimbMoveConfig)

## PKG climb_height_for(): how high above the contact point a climb started at
## `run_speed` ends.
static func climb_height_for(run_speed: float, climb: DfWallClimbMoveConfig) -> float:
	var earned := minf(maxf(run_speed / maxf(climb.run_speed_limit, 0.001), 0.0), 1.0)
	return climb.climb_height + (climb.climb_height_running - climb.climb_height) * earned

## PKG rise_speed(): the upward speed a climb started at `run_speed` is given.
## The base is derived, not chosen: the speed that, under the climb's own
## reduced gravity, arrives at climb_height_for() with nothing left. Only the
## bonus is a knob.
static func rise_speed(run_speed: float, climb: DfWallClimbMoveConfig, gravity: float) -> float:
	var climb_gravity := maxf(gravity * climb.gravity_scale, 0.001)
	var base := sqrt(2.0 * climb_gravity * maxf(climb_height_for(run_speed, climb), 0.0))
	var earned := minf(maxf(run_speed / maxf(climb.run_speed_limit, 0.001), 0.0), 1.0)
	return base + climb.rise_speed_bonus * earned

func pose() -> DfMovePose:
	var out := DfMovePose.of()
	out.facing = atan2(_normal.x, _normal.z)
	return out

func _chest_height() -> float:
	var climb: DfWallClimbMoveConfig = cfg
	return character.standing_height / 2.0 + climb.chest_above_centre

func _query(heading: Vector3, direction: Variant = null, higher := 0.0) -> DfWallAheadQuery.WallAhead:
	var climb: DfWallClimbMoveConfig = cfg
	return DfWallAheadQuery.query(character.probes, heading, _chest_height() + higher, climb.min_wall_height, climb.check_distance, direction)

func offer(_from: DfMove) -> bool:
	if character.walls_off > 0.0:
		return refuse("just turned off a climb")
	var climb: DfWallClimbMoveConfig = cfg
	# No speed gate: standing pressed against a wall, forward and jump climbs.
	# What gates it is intent, and a body going nowhere and asking for nothing
	# has no approach.
	var heading: Vector3 = character.approach_direction()
	if heading.length_squared() == 0.0:
		return refuse("no approach")
	var wall := _query(heading)
	if wall == null:
		return refuse("no wall ahead")
	if not wall.tall_enough:
		return refuse("wall under %.1f m" % climb.min_wall_height)
	if wall.incidence > climb.vertical_start_angle:
		return refuse("%.0f deg off head-on" % rad_to_deg(wall.incidence))
	_found = wall
	return true

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var climb: DfWallClimbMoveConfig = cfg
	_aborted = false
	_anchor_x = c.body.position.x
	_anchor_z = c.body.position.z
	# Entered by name rather than offered: look for the wall here.
	var wall := _found if _found != null else _query(c.approach_direction())
	_found = null
	if wall == null:
		_aborted = true
		return
	_normal = wall.normal

	# Both priced off the run-up BEFORE the friction below spends it. max, not
	# assignment: a body already rising faster keeps what it had.
	var run_up: float = c.horizontal_speed
	c.velocity.y = maxf(c.velocity.y, rise_speed(run_up, climb, c.config.air.gravity))
	_ceiling = c.footing.y + climb_height_for(run_up, climb)

	# The run-up's momentum into the wall is spent on it, not carried into a
	# shove along it.
	var into: float = c.velocity.dot(_normal)
	if into < 0.0:
		c.velocity -= _normal * into
	c.telemetry.log_event("wall climb from %.2f m to %.2f m" % [c.footing.y, _ceiling])

func tick(dt: float) -> StringName:
	var c = character
	var climb: DfWallClimbMoveConfig = cfg
	if _aborted:
		return MoveNames.FALLING

	# The wall is tracked along its own normal, not the view: the player may
	# look anywhere while climbing.
	var into := Vector3(-_normal.x, 0.0, -_normal.z).normalized()
	var wall := _query(c.approach_direction(), into)
	# Not past a slit between two parts of one wall, a fence and the wall over it.
	# Looked for ABOVE the chest only: below, a climb would run on past a wall's top.
	if wall == null:
		wall = _query(c.approach_direction(), into, SLIT)
	if wall == null:
		return MoveNames.FALLING
	_normal = wall.normal

	if _jumps_aside():
		return hand_to(MoveNames.DODGE_JUMP, _side_jump())

	# A lip to catch or an obstacle to clear beats carrying on up a blank wall.
	var taken := probe_transition()
	if taken != &"":
		return taken

	# Horizontal only: the climb turns the run into height; vertical is gravity's.
	var h: float = c.horizontal_speed
	if h > 0.0:
		var kept := maxf(h - climb.horizontal_friction * dt, 0.0) / h
		c.velocity.x *= kept
		c.velocity.z *= kept
	c.velocity.y -= c.config.air.gravity * climb.gravity_scale * dt
	c.velocity -= _normal * (climb.wall_stick_force * (dt / PKG_TICK))

	var landed := settle_landing(dt)
	if landed != &"":
		return landed
	# Over the moment it stops going up: there is no slide back down a wall.
	if c.velocity.y <= 0.0:
		return MoveNames.FALLING
	# Or at its set height, with nothing left over. DO NOT carry the residual
	# past the top: speed buys a faster climb, not a higher one.
	if c.footing.y >= _ceiling:
		c.velocity.y = 0.0
		return MoveNames.FALLING
	var here: Vector3 = c.body.position
	if sqrt((here.x - _anchor_x) ** 2 + (here.z - _anchor_z) ** 2) > climb.max_drift:
		return MoveNames.FALLING
	return &""

## This tick's press only: the one that began the climb may still be buffered.
func _jumps_aside() -> bool:
	var c = character
	var climb: DfWallClimbMoveConfig = cfg
	return c.input.jump_pressed and absf(c.input.strafe_axis) >= climb.side_jump_stick and can_enter(MoveNames.DODGE_JUMP)

## ME TdMove_WallClimbDodgeJump: along the wall to the key's side, keeping what
## speed there is, with the view brought round that way. Returns what DodgeJump
## is told.
func _side_jump() -> Dictionary:
	var c = character
	var climb: DfWallClimbMoveConfig = cfg
	var side := int(signf(c.input.strafe_axis))
	var way := DfLinePath.right_of(DfLinePath.flat(-_normal)) * side
	c.consume_buffered_jump()
	c.velocity += way * climb.side_jump_aside
	c.velocity.y = climb.side_jump_up
	c.sweep_look(DfCharacter.wrap_angle(DfLinePath.yaw_of(way) - c.yaw), climb.side_jump_turn_time)
	c.telemetry.log_event("jumped aside off a climb")
	return {side = side}
