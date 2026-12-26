class_name DfTurn180Move
extends DfAirborneMove

# dfgk turn-180-move.ts (PKG): the turn key -- half a turn of the view,
# clockwise, over a fixed time. What else it does depends on where the body is
# when the key is pressed.
#
# - On a wall (one ahead along the facing, else one beside), ME: the body goes
#   on falling while the view comes round, and a jump pressed within the kick
#   window leaves at once, out along the wall's normal: a climb's jump off a
#   wall ahead, a wall kick off one beside. Otherwise it drops.
# - In the air off no wall (out of an airborne move): only for a body going the
#   way it faces, as ME; a jump on the spot has no turn in it and the key does
#   nothing. A passenger: no steering, nothing to catch; it ends by losing
#   control or by landing on the back.
# - On the ground: the entry velocity bleeds to nothing over the turn, and the
#   sprint budget is cut to the keep ceiling.
#
# The turn is half a turn exactly, NOT squared up with a wall: come in crooked
# and you leave crooked. The kick reads the wall's normal, not the facing, so it
# leaves square regardless.

## PKG HalfTurn: the turn is always clockwise seen from above, which is a
## falling yaw here (positive yaw turns left). DO NOT pick the side from the
## entry angle: head-on, the usual case, would leave it to float noise.
const CLOCKWISE := -1.0
## PKG FORWARD_TRAVEL_M_S: below this a body is not going forward, it is
## drifting (a standing jump has a few centimetres a second of its own), and is
## not turned in the air. Not a
## speed gate: any real forward jump clears it many times over.
const FORWARD_TRAVEL := 0.5

const MODE_GROUND := &"ground"
const MODE_WALL := &"wall"
const MODE_AIR := &"air"

## What offer() decided, kept for enter().
var _found_mode: StringName = MODE_GROUND
var _found_normal := Vector3.ZERO
var _found_ahead := false

var _mode: StringName = MODE_GROUND
## The wall's outward normal, horizontal and unit; zero off a wall.
var _normal := Vector3.ZERO
## The wall was ahead: a climb's turn, which leaves by the climb jump rather
## than the wall kick.
var _from_climb := false
var _entry_velocity := Vector3.ZERO
## The heading the turn ends on; the centre of the view's reach.
var _target_yaw := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.TURN_180
	cfg = character.config.move(DfTurn180MoveConfig)

func offer(from: DfMove) -> bool:
	var c = character
	var turn: DfTurn180MoveConfig = cfg
	# Along the FACING, not approach_direction(): part-way up a climb the body
	# has no horizontal speed left, and a turn asked for then must still find
	# its wall. Checked now, while the body still faces the way it was.
	var facing: Vector3 = c.forward
	var ray_height: float = c.standing_height / 2.0 + turn.ray_above_centre
	# Only whether a face is there is asked; passing the chest height as the
	# "tall enough" height keeps the query from needing a number this move does
	# not have.
	var ahead := DfWallAheadQuery.query(c.probes, facing, ray_height, ray_height, turn.ahead_reach)
	var beside: DfWallSideQuery.WallSideHit = null if ahead != null else DfWallSideQuery.query(c.probes, facing, ray_height, turn.side_reach)
	var wall_normal: Variant = ahead.normal if ahead != null else (beside.normal if beside != null else null)
	# The hang and its kick are for a body ON a wall. Standing beside one, the
	# key is a plain half turn: DO NOT let a grounded body take the wall turn,
	# or its kick is a 2.5 m jump from a standstill for the price of a key.
	if wall_normal != null and not c.grounded:
		_found_mode = MODE_WALL
		_found_normal = wall_normal
		_found_ahead = ahead != null
	else:
		_found_mode = MODE_AIR if from is DfAirborneMove and not c.grounded else MODE_GROUND
	# [ME:CONFIRMED decompile] TdMove_180TurnInAir.CanDoMove asks for the same.
	if _found_mode == MODE_AIR and c.velocity.dot(facing) <= FORWARD_TRAVEL:
		return refuse("not going forward")
	if not c.consume_buffered_turn():
		return refuse("no turn pressed")
	return true

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var turn: DfTurn180MoveConfig = cfg
	_mode = _found_mode
	_from_climb = _found_ahead
	# A climb's turn is UP all through: taken from the wall, its push would start
	# pointing back and swing right round with the view.
	cue = DfCue.Kind.NONE if _mode != MODE_WALL else (DfCue.Kind.UP if _from_climb else DfCue.Kind.PUSH_OFF)
	_entry_velocity = Vector3(c.velocity.x, 0.0, c.velocity.z)
	_normal = Vector3.ZERO
	_target_yaw = DfCharacter.wrap_angle(c.yaw + CLOCKWISE * PI)
	# PKG: turned round in the air, always while travelling the way it WAS
	# facing (offer()), the flight ends on the body's back (DfLayOnGroundMove).
	if _mode == MODE_AIR:
		c.back_landing_pending = true
	c.sweep_look(CLOCKWISE * PI, _duration())

	if _mode == MODE_WALL:
		_normal = Vector3(_found_normal.x, 0.0, _found_normal.z).normalized()
		# ME: nothing is done to the velocity: the turn is a turn of the body,
		# and the body goes on falling as it was.
		set_grounded(false)
	elif _mode == MODE_GROUND:
		# PKG: the speed budget is cut to the keep ceiling: after the turn the
		# body regains up to it quickly, and only ordinary running beyond.
		var kept := maxf(turn.speed_keep_ceiling - c.config.speed.max_base_velocity, 0.0)
		c.sprint_energy = minf(c.sprint_energy, kept)
		set_grounded(c.body.on_floor)

func look_limits() -> DfLookLimits:
	var turn: DfTurn180MoveConfig = cfg
	return DfLookLimits.yaw(_target_yaw, turn.look_yaw_half_span)

func tick(dt: float) -> StringName:
	if _mode == MODE_WALL:
		return _wall_tick(dt)
	if _mode == MODE_AIR:
		return _air_tick(dt)
	return _ground_tick(dt)

## The variant is the mode. In the air the whole body comes round with the
## view. Not PKG's: a body left to its own follow rule keeps its heading
## through a turn made with no key held, and lands on its back a quarter turn
## off the view.
func pose() -> DfMovePose:
	var out := DfMovePose.of(String(_mode))
	if _mode == MODE_AIR:
		out.facing = character.yaw
	elif _mode == MODE_WALL and not _from_climb:
		out.kick = _normal
	return out

func _duration() -> float:
	var turn: DfTurn180MoveConfig = cfg
	return turn.wall_turn_time if _mode == MODE_WALL else turn.turn_time

func _turn_finished() -> bool:
	return character.moves.time >= _duration()

## ME TdMove_WallClimb180TurnJump, as decompiled: the turn is only the body
## coming round, the physics is ordinary falling, and a jump pressed within the
## window from the key kicks off the wall AT ONCE, on the same tick as the key
## if it comes then. DO NOT hang the body through the turn and DO NOT hold the
## kick until the turn is done, as PKG does: the kick goes out along the wall's
## normal wherever the view has got to, so there is nothing to wait for, and the
## wait is felt as the body being held.
func _wall_tick(dt: float) -> StringName:
	var c = character
	var turn: DfTurn180MoveConfig = cfg
	# This tick's press only, as the original reads it. The buffer is spent with
	# it so the press is not answered a second time by what comes next.
	if c.input.jump_pressed and can_enter(MoveNames.JUMP):
		c.consume_buffered_jump()
		if _from_climb:
			c.velocity = _normal * turn.climb_jump_push_away_speed
			c.velocity.y = sqrt(2.0 * c.config.air.gravity * turn.climb_jump_off_height)
			c.walls_off = turn.climb_walls_off
		else:
			c.velocity = _normal * turn.wall_kick_speed_out
			c.velocity.y = turn.wall_kick_speed_up
		c.pre_jump_speed = c.horizontal_speed
		c.jumped = true
		# PKG: the wall just left will not take the body back: noted as a run's
		# wall is, so no run along it and no grab of its top. Noted on the LEFT:
		# the turn is clockwise, so part-way round the wall is on the body's
		# left, and that is where a run would find it as the keys carry the body
		# along it. DO NOT skip the note because PKG's turn does: PKG kicks only
		# once turned and facing away, this kicks part-way round.
		var run: DfWallRunMoveConfig = c.config.move(DfWallRunMoveConfig)
		c.note_wall_contact(_normal, -1, run.same_wall_lockout)
		var report: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt)
		c.velocity = report.velocity
		c.telemetry.wall = report.wall
		c.telemetry.log_event("turned off a climb and jumped" if _from_climb else "turned off a wall and kicked")
		# A kick off the wall on the left, as a run's kick is: the figure takes
		# off by WallRun_Jump_L.
		return hand_to(MoveNames.JUMP, {kick_side = -1})
	# Nothing is reached for meanwhile: the wall just let go of is right there.
	apply_air_physics(dt)
	var landed := lose_control()
	if landed == &"":
		landed = settle_landing(dt)
	if landed != &"":
		return landed
	return MoveNames.FALLING if c.moves.time >= turn.kick_window else &""

func _air_tick(dt: float) -> StringName:
	# A passenger: no steering, and nothing to catch hold of.
	apply_air_physics(dt, false)
	var lost := lose_control()
	return lost if lost != &"" else settle_landing(dt)

func _ground_tick(dt: float) -> StringName:
	var c = character
	var turn: DfTurn180MoveConfig = cfg
	# The old direction's momentum carries through the turn and is gone as it ends.
	var remaining := 1.0 - minf(maxf(c.moves.time / maxf(turn.slowdown_time, 0.001), 0.0), 1.0)
	c.velocity.x = _entry_velocity.x * remaining
	c.velocity.z = _entry_velocity.z * remaining
	if c.body.on_floor:
		c.velocity.y = 0.0
		var report: DfKinematicBody.WalkReport = c.body.walk(Vector3(c.velocity.x * dt, 0.0, c.velocity.z * dt))
		c.telemetry.wall = report.wall
		set_grounded(report.on_floor)
	else:
		carry_ballistically(dt)
	if not _turn_finished():
		return &""
	return MoveNames.WALKING if c.grounded else MoveNames.FALLING
