class_name DfSpringBoardMove
extends DfAirborneMove

# dfgk spring-board-move.ts (PKG spring_board_move.gd): two foot plants and the
# biggest vertical throw in the game. The terrain decides where one is: a first
# plant about 0.64 m up and a second 0.8-1.48 m up, about a metre beyond it,
# ahead (DfSpringBoardQuery, which also refuses two points the ground between
# does not break off the line of). The jump PRESS there is a spring board
# instead of a jump.
#
# One move through four phases: a driven walk up to the first plant, two
# scripted steps with no gravity, the throw, and the rise until its apex, when
# Falling takes over. The rise looks for what the config's flags say, not what
# Jump's do.
#
# The view stays the player's throughout and the throw goes where it points at
# the launch: turn round during the steps and the body is thrown backwards. DO
# NOT read the direction from the plants.

const APPROACH := "approach"
const STEP_1 := "step1"
const STEP_2 := "step2"
const RISE := "rise"

## The two steps' path. Composed, not inherited: SpringBoard's rise is free
## flight. Never registered.
class StepPath:
	extends DfScriptedMove

	func _init(p_character) -> void:
		super(p_character)
		name = MoveNames.SPRING_BOARD
		group = LEGS
		enters_grounded = true

	func tick(_dt: float) -> StringName:
		return &""

	func start(from: Vector3, to: Vector3, duration: float, options: Dictionary) -> void:
		begin(from, to, duration, options)

	func step(dt: float) -> bool:
		return advance(dt)

	func stop() -> void:
		abandon_path()

## How far over a plant the room to stand is asked for. A plant found on the side
## of a pipe or the lip of a rail reads lower than its top, and a body set at that
## height is in the pipe: without this the same run springs or not by where the
## press fell.
const ROOM_LIFT := Vector3(0.0, 0.1, 0.0)

var _path: StepPath
var _plants: DfSpringBoardQuery.Plants = null
var _phase := APPROACH
var _aborted := false
## Why the last pair of plants found was no good, or "".
var _no_room := ""
## Horizontal speed at entry, what the throw is priced against. Read before the
## steps zero the velocity.
var _entry_speed := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.SPRING_BOARD
	cfg = character.config.move(DfSpringBoardMoveConfig)
	_path = StepPath.new(p_character)

## "approach", "step1", "step2" or "rise".
func pose() -> DfMovePose:
	var spring: DfSpringBoardMoveConfig = cfg
	# PKG scripted_duration: the two steps are a body carried along a path.
	var stepping := _phase == STEP_1 or _phase == STEP_2
	return DfMovePose.of(_phase, 0, spring.step_time_1 + spring.step_time_2 if stepping else 0.0)

## No world push while a step's path runs; the plants were checked for room
## before it began.
func collides() -> bool:
	return _path.collides()

func offer(_from: DfMove) -> bool:
	var c = character
	# Asked on the press itself, and only from the ground: never from the air,
	# never off a buffered press.
	if not c.input.jump_pressed:
		return refuse("no jump pressed")
	if not c.grounded:
		return refuse("not on the ground")
	_no_room = ""
	var plants := DfSpringBoardQuery.query(c.probes, cfg, _room_on)
	if plants == null:
		return refuse(_no_room if _no_room != "" else "no two plants ahead")
	if not c.consume_jump():
		return refuse("jump press already spent")
	_plants = plants
	return true

## Whether the body has room on both plants. On the first it is asked for from the
## second's height up: what stands beside the first no higher than the second is
## stepped over on the way. DO NOT ask for it from the first's own height: crates
## stacked close together then never make a spring board.
func _room_on(plant_1: Vector3, plant_2: Vector3) -> bool:
	if not character.fits_standing_at(Vector3(plant_1.x, plant_2.y, plant_1.z) + ROOM_LIFT):
		_no_room = "no room on the first plant"
	elif not character.fits_standing_at(plant_2 + ROOM_LIFT):
		_no_room = "no room on the second plant"
	else:
		return true
	return false

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	_phase = APPROACH
	# Entered by name with nothing found: hand straight back.
	_aborted = _plants == null
	if _aborted:
		return
	_entry_speed = c.horizontal_speed
	# The feet are on things through the walk-up and both steps: declared, not
	# inferred.
	set_grounded(true)
	c.telemetry.log_event("spring board, plants %.2f / %.2f m" % [_plants.plant_1.y - c.footing.y, _plants.plant_2.y - c.footing.y])

func tick(dt: float) -> StringName:
	var c = character
	if _aborted:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	match _phase:
		APPROACH:
			return _approach(dt)
		STEP_1, STEP_2:
			return _step(dt)
		_:
			return _rise(dt)

func exit(to_name: StringName) -> void:
	_path.stop()
	_plants = null
	super.exit(to_name)

## The walk to the first plant, until the feet are within plant_reach of it.
## DRIVEN: movement keys are not read, so a press from a standstill still gets
## there. At no less than xy_min and never below the speed the body arrived
## with: a run is not braked on its way in.
func _approach(dt: float) -> StringName:
	var c = character
	var spring: DfSpringBoardMoveConfig = cfg
	var plant_1 := _plants.plant_1
	var feet: Vector3 = c.footing
	var gap := Vector3(plant_1.x - feet.x, 0.0, plant_1.z - feet.z)
	if gap.length() <= spring.plant_reach:
		_begin_step(plant_1, spring.step_time_1)
		_phase = STEP_1
		return &""
	if c.moves.time >= spring.approach_timeout:
		return MoveNames.WALKING
	var speed := maxf(_entry_speed, spring.xy_min)
	var along := gap.normalized() * speed
	var before: Vector3 = c.body.position
	var report: DfKinematicBody.WalkReport = c.body.walk(along * dt)
	var moved: Vector3 = c.body.position - before
	c.velocity = Vector3(moved.x / dt, 0.0, moved.z / dt)
	c.telemetry.wall = report.wall
	set_grounded(true)
	return &""

## One step: a small arc of the footing from where it is onto `plant`, peaking
## plant_arc_height over the higher end.
func _begin_step(plant: Vector3, duration: float) -> void:
	var c = character
	var spring: DfSpringBoardMoveConfig = cfg
	var from: Vector3 = c.footing
	_path.start(from, plant, duration, {apex_y = maxf(from.y, plant.y) + spring.plant_arc_height, control_bias = spring.plant_arc_bias})
	# No gravity through the steps: the path owns the body.
	c.velocity = Vector3.ZERO

func _step(dt: float) -> StringName:
	var spring: DfSpringBoardMoveConfig = cfg
	set_grounded(true)
	if not _path.step(dt):
		return &""
	if _phase == STEP_1:
		_begin_step(_plants.plant_2, spring.step_time_2)
		_phase = STEP_2
		return &""
	_launch()
	return &""

## The throw, the tick the second step lands: along the VIEW as it is now, at
## the arriving speed plus xy_add but never under xy_min, and jump_z up. Not a
## jump(): it is not capped on landing.
func _launch() -> void:
	var c = character
	var spring: DfSpringBoardMoveConfig = cfg
	var xy := maxf(_entry_speed + spring.xy_add, spring.xy_min)
	c.velocity = c.forward * xy
	c.velocity.y = spring.jump_z
	# The fall counts from the launch, not from the floor the walk-up began on.
	c.fall.reset(c.body.feet.y)
	set_grounded(false)
	_phase = RISE
	c.telemetry.log_event("spring board throw at %.1f km/h" % (xy * 3.6))

## The rise, kept here until the apex: air physics, a tuck, the config's probes,
## then Falling once going no higher.
func _rise(dt: float) -> StringName:
	apply_air_physics(dt)
	var taken := coil_transition()
	if taken == &"":
		taken = probe_transition()
	if taken != &"":
		return taken
	var landed := settle_landing(dt)
	if landed != &"":
		return landed
	return MoveNames.FALLING if character.velocity.y <= 0.0 else &""
