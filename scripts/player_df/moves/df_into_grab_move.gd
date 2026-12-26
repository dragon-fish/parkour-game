class_name DfIntoGrabMove
extends DfMove

# dfgk into-grab-move.ts (PKG into_grab_move.gd): the reach between catching a
# ledge and hanging from it. Taken out of the air, with no press: a ledge in the
# band, near enough, and being closed on is caught.
#
# Two phases. Until a hand TOUCHES the face the body flies its own arc and
# nothing pulls it: DO NOT start carrying it when the ledge is first seen, which
# reads as a magnet. From contact it is carried straight to a FIXED hang pose at
# a fixed SPEED, so every hang looks the same however it was caught; the
# reach's duration is a consequence of the distance, which is why this is not a
# DfScriptedMove.
#
# The view is the player's throughout: the hang is placed square to the face
# from the face's normal, and the body's facing is never turned.

## PKG SAFE_ZONE_SAMPLES: offsets tried on each side when sliding the grab off a
## corner.
const SAFE_ZONE_SAMPLES := 4
## How far down a face the body may go from where it met it to the lip it takes, metres.
const SLID_DOWN := 0.8
## Heights above the feet at which a lip in front of a fence is looked for, metres.
const LIP_HEIGHTS := [0.2, 0.6, 1.0, 1.4]

## What offer() found, kept for enter().
var _found: DfLedgeQuery.Ledge = null
## The ledge handed to Grab: the found one, slid into its safe zone.
var _ledge: DfLedgeQuery.Ledge = null
var _target := Vector3.ZERO
var _aborted := false
var _touched := false
var _reach_time := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.INTO_GRAB
	group = HANDS
	enters_grounded = false
	cfg = character.config.move(DfIntoGrabMoveConfig)

## The carry places the body overlapping the ledge, so the world lets go of it
## from contact on.
func collides() -> bool:
	return not _touched

func offer(from: DfMove) -> bool:
	var c = character
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	# PKG: gated on GRAB's cooldown, not this move's: Grab is what a drop leaves,
	# and what must not be re-entered at once.
	if not can_enter(MoveNames.GRAB):
		return refuse("grab cooling down, %.2f s" % c.moves.cooldown_left(MoveNames.GRAB) if has(MoveNames.GRAB) else "no Grab to hand to")
	var ledge := _query()
	if ledge == null:
		return refuse("no ledge in reach")
	# Checked here, not in enter(): refused in the reach, a ledge merely in view
	# would send the body in and out of it every tick.
	if ledge.face_distance > reach_cfg.max_reach_distance:
		return refuse("%.2f m too far" % (ledge.face_distance - reach_cfg.max_reach_distance))
	# PKG: a reach that nothing will close burns its whole max duration and
	# commits again on a ledge that has not moved: a soft lock.
	if not closing_on(ledge.face_point) and not _held_off(ledge.face_point):
		return refuse("not closing on it")
	# PKG: not onto the top of the wall just pushed off: the legs are on it.
	if c.recent_wall_refuses_climb_onto(ledge.edge):
		return refuse("behind the wall just left")
	# ME IntoGrab CanDoMoveNative: taken hold of on the way down, or on a climb once
	# the crown is level with the edge.
	if c.velocity.y >= 0.0 and not (from.name == MoveNames.WALL_CLIMB and ledge.edge.y <= c.footing.y + c.standing_height):
		return refuse("still rising")
	if c.moves.registered(MoveNames.SWING) != null and c.moves.registered(MoveNames.SWING).covers(ledge.edge):
		return refuse("that is a bar to swing on")
	if can_enter(MoveNames.SWING) and c.moves.registered(MoveNames.SWING).flown_to(reach_cfg.bar_ahead_time):
		return refuse("a bar to swing on is ahead")
	if can_enter(MoveNames.LADDER) and c.moves.registered(MoveNames.LADDER).covers(ledge.edge):
		return refuse("a ladder to climb is in front of it")
	# ME flies to the hang with its collision on. Carried without it, the body has
	# to be asked: a pipe a hand's breadth from another, or from the wall, has a lip
	# in reach and no room to hang from it. Only from the waist up: the legs hang
	# over whatever sill is under a railing.
	var tall: float = c.config.body.crouch_height
	var waist: Vector3 = hanging_footing(slid_into_safe_zone(ledge)) + Vector3.UP * (c.standing_height - tall)
	if not c.body.fits_at(waist, tall, c.body.shape_half_width - DfCharacter.CARRIED_SLIMMER):
		return refuse("no room to hang there")
	_found = ledge
	return true

## The lip the flight is about to take hold of, for the hands to go out to: {point, way,
## time, solid}, as DfSwingMove.bar_ahead; empty when none is within `seconds`.
##
## Only a wall come to on the way down. DO NOT promise one the body meets still rising: a
## wall climb or a vault takes it there.
func ledge_ahead(seconds: float) -> Dictionary:
	var c = character
	if c.moves.current_name == name:
		return {} if _aborted or _ledge == null else _held_out_to(_ledge, 0.0 if _touched else _time_to(_ledge))
	if c.grounded or c.input.crouch_held or c.input.move.y < 0.0 or not can_enter(MoveNames.GRAB):
		return {}
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	var wall: Dictionary = c.wall_in_flight(seconds)
	if wall.is_empty():
		# Up against the face already, which has stopped the flight, and going down it.
		var chest: Vector3 = c.footing + Vector3.UP * (c.standing_height * 0.75)
		var face = c.probes.ray(chest, chest + c.forward * reach_cfg.max_reach_distance)
		if face == null or absf(face.normal.y) > 0.5:
			return {}
		wall = {time = 0.0, way = -Vector3(face.normal.x, 0.0, face.normal.z).normalized()}
	var t: float = wall.time
	var fall: float = c.velocity.y - c.effective_gravity * t
	if fall > 0.0 or c.forward.dot(wall.way) < 0.5:
		return {}
	var feet: Vector3 = c.footing + Vector3(c.velocity.x, (c.velocity.y + fall) * 0.5, c.velocity.z) * t
	var ledge := DfLedgeQuery.query(c.probes, reach_cfg.min_wall_height - SLID_DOWN, reach_cfg.ledge_max_height,
		reach_cfg.max_reach_distance, feet, null, true)
	if ledge == null or c.recent_wall_refuses_climb_onto(ledge.edge):
		return {}
	# Met with the lip still too low to take, the body goes on down the face to it.
	var over: float = feet.y - (ledge.edge.y - reach_cfg.min_wall_height)
	if over > 0.0:
		t += (fall + sqrt(fall * fall + 2.0 * c.effective_gravity * over)) / c.effective_gravity
		if t > seconds or c.body.sweeper.raycast(feet + Vector3.UP * 0.1, feet + Vector3.DOWN * over).hit:
			return {}
	return _held_out_to(ledge, t)

func _held_out_to(ledge: DfLedgeQuery.Ledge, time: float) -> Dictionary:
	var out := Vector3(ledge.face_normal.x, 0.0, ledge.face_normal.z).normalized()
	return {point = ledge.edge + out * DfLedgeQuery.ANCHOR_MARGIN, way = -out, time = time, solid = true}

## Seconds until the body touches the face of `ledge`, as it moves now.
func _time_to(ledge: DfLedgeQuery.Ledge) -> float:
	var c = character
	var off := Vector3(ledge.face_point.x - c.footing.x, 0.0, ledge.face_point.z - c.footing.z)
	var closing: float = c.velocity.dot(off.normalized())
	return maxf(off.length() - contact_reach(), 0.0) / maxf(closing, 0.5)

func enter(_from: StringName, _payload: Variant = null) -> void:
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	var found := _found if _found != null else _query()
	_found = null
	_touched = false
	_reach_time = 0.0
	# PKG: NO velocity change here: nothing has been touched yet, and the body
	# keeps its own arc until something is.
	_aborted = found == null or found.face_distance > reach_cfg.max_reach_distance
	if found == null or _aborted:
		return
	_ledge = slid_into_safe_zone(found)
	_target = hanging_footing(_ledge)
	hold_on(_ledge.body, _ledge.edge)

func carried(motion: Transform3D) -> void:
	super.carried(motion)
	_ledge = _ledge.moved(motion)
	_target = motion * _target

func exit(_to: StringName) -> void:
	_touched = false

func tick(dt: float) -> StringName:
	var c = character
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	if _aborted:
		return MoveNames.FALLING

	# PKG: a reach cannot save a body that has already dropped too far. The
	# approach measures horizontal distance only, so a body dropping down a face
	# stays "approaching" all the way down without this.
	if c.fall.fall_height >= c.config.landing.uncontrolled_height and can_enter(MoveNames.FALL_UNCONTROLLED):
		var report: DfKinematicBody.FallReport = c.body.fall(c.velocity, dt)
		c.velocity = report.velocity
		set_grounded(report.landed)
		return MoveNames.FALL_UNCONTROLLED

	_reach_time += dt
	var ledge := _ledge

	if not _touched:
		if _reach_time >= reach_cfg.max_duration:
			return MoveNames.FALLING
		if not touching(ledge.face_point) and not _held_off(ledge.face_point):
			carry_ballistically(dt)
			# PKG: DO NOT drop this: the height band is measured from the feet,
			# so a ledge in it stays valid from the floor forever, and a jump too
			# weak to reach it would wait out the whole max duration on the
			# floor. FALLING, not WALKING: the landing is Falling's to judge.
			if c.grounded and c.velocity.y <= 0.0:
				return MoveNames.FALLING
			# PKG: committed while approaching is not still approaching: a tap
			# toward the wall decays and would leave the reach waiting for
			# nothing.
			if not closing_on(ledge.face_point):
				return MoveNames.FALLING
			return &""
		# CONTACT. The carry starts from wherever the body has got to.
		_touched = true
		_reach_time = 0.0

	set_grounded(false)
	c.velocity = Vector3.ZERO
	var here: Vector3 = c.footing
	var to_target := _target - here
	var distance := to_target.length()
	var step := reach_cfg.align_speed * dt
	if distance <= reach_cfg.arrive_distance or step >= distance:
		c.place_footing(_target)
		return _settle()
	# PKG: something is in the way and the reach will never land.
	if _reach_time >= reach_cfg.max_duration:
		return MoveNames.FALLING
	c.place_footing(here + to_target * (step / distance))
	return &""

## Whether the body is up against a lip that keeps it from `point`, on a fence set
## back behind that lip within the hands' reach. The body never touches such a
## fence, and is not moving toward it either once the lip has stopped it. DO NOT
## widen contact_reach() for it: every ledge would then pull from that far.
func _held_off(point: Vector3) -> bool:
	var c = character
	var way := Vector3(point.x - c.footing.x, 0.0, point.z - c.footing.z)
	var distance := way.length()
	if distance < 1e-3 or distance > contact_reach() + DfVaultQuery.FENCE_SETBACK:
		return false
	way *= contact_reach() / distance
	for height: float in LIP_HEIGHTS:
		var from: Vector3 = c.footing + Vector3.UP * height
		if from.y < point.y and c.probes.ray(from, from + way) != null:
			return true
	return false

## The hand-over. Grab's cooldown was clear at the offer; if it is not now,
## falling is the honest outcome.
func _settle() -> StringName:
	if not can_enter(MoveNames.GRAB):
		return MoveNames.FALLING
	character.telemetry.log_event("hanging %.2f m below the lip" % (_ledge.edge.y - _target.y))
	return hand_to(MoveNames.GRAB, _ledge)

## A fence's edge only once the body no longer rises: on the way up it is vaulted,
## which is faster than hanging from it. DO NOT catch it at once.
func _query() -> DfLedgeQuery.Ledge:
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	return DfLedgeQuery.query_wide(character.probes, reach_cfg.min_wall_height, reach_cfg.ledge_max_height,
		reach_cfg.ledge_find_distance, reach_cfg.side_reach,
		character.velocity.y <= 0.0)

## PKG hanging_pose(), as a FOOTING: back from the edge along the WALL's normal,
## not along the approach (that leaves the hang skewed by the angle it was
## caught at), with the crown `crown_above_lip` over the lip.
func hanging_footing(ledge: DfLedgeQuery.Ledge) -> Vector3:
	var c = character
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	var back := Vector3(ledge.face_normal.x, 0.0, ledge.face_normal.z)
	if back.length_squared() < 1e-4:
		# No wall normal to work from: back along the approach.
		back = Vector3(c.body.position.x - ledge.edge.x, 0.0, c.body.position.z - ledge.edge.z)
	if back.length_squared() < 1e-4:
		back = -c.forward
	var stand_off: float = DfLedgeQuery.ANCHOR_MARGIN + c.body.shape_half_width - reach_cfg.face_overlap
	var footing := ledge.edge + back.normalized() * stand_off
	footing.y = ledge.edge.y + reach_cfg.crown_above_lip - c.standing_height
	return footing

## PKG _slid_into_the_safe_zone(): moves the caught edge along the wall, nearest
## first and alternating sides, to the first place there is lip a radius either
## side and a crouched body fits on top. Hands landing in a corner's bleed zone
## hang half inside the wall, unable to pull up.
##
## The search reaches exactly one radius: the bleed zone's width. DO NOT widen
## it: dragging a player who aimed at a corner into the middle reads as a
## magnet. Finding nothing leaves the ledge as it was: an awkward hang beats a
## refused one.
func slid_into_safe_zone(ledge: DfLedgeQuery.Ledge) -> DfLedgeQuery.Ledge:
	var c = character
	var normal := Vector3(ledge.face_normal.x, 0.0, ledge.face_normal.z)
	if normal.length_squared() < 1e-4:
		return ledge
	normal = normal.normalized()
	# Along the ledge is across the wall.
	var sideways := (-normal).cross(Vector3.UP)
	var reach: float = c.body.shape_half_width
	for offset in _search_offsets(reach, SAFE_ZONE_SAMPLES):
		var candidate := ledge.edge + sideways * offset
		if _hangable(candidate, sideways, normal, reach):
			if offset == 0.0:
				return ledge
			var slid := DfLedgeQuery.Ledge.new()
			slid.edge = candidate
			slid.normal = ledge.normal
			slid.face_point = ledge.face_point
			slid.face_normal = ledge.face_normal
			slid.face_distance = ledge.face_distance
			slid.body = ledge.body
			return slid
	return ledge

func _hangable(edge: Vector3, sideways: Vector3, normal: Vector3, reach: float) -> bool:
	var c = character
	var reach_cfg: DfIntoGrabMoveConfig = cfg
	for side in [1.0, -1.0]:
		if DfLedgeQuery.ledge_beside(c.probes, edge, sideways * (side * reach), normal, reach_cfg.probe_lift, reach_cfg.edge_tolerance) == null:
			return false
	return not is_nan(c.rise_to_fit(edge, c.config.body.crouch_height))

## PKG search_offsets(): 0, then +-step, +-2 step, ... out to `limit`.
static func _search_offsets(limit: float, samples: int) -> Array[float]:
	var out: Array[float] = [0.0]
	if limit <= 0.0 or samples <= 0:
		return out
	var step := limit / samples
	for i in range(1, samples + 1):
		out.append(step * i)
		out.append(-step * i)
	return out
