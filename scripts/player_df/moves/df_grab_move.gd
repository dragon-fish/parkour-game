class_name DfGrabMove
extends DfScriptedMove

# dfgk grab-move.ts (PKG grab_move.gd): hanging from a ledge, and what is done
# from there: let go, jump off, travel along the ledge and round its corners,
# or pull up onto the top along a scripted path.
#
# The hang overlaps the ledge by construction (crown over the lip, a few
# centimetres into the face), so the world does not push the body for as long
# as it hangs, travels, rounds a corner or climbs.
#
# The body has no facing of its own: "turned off the wall" is the view's yaw
# against the face normal held here, which does not turn when the player looks
# along the wall. The move limits the view and never turns it.

## Radians a view may stand past the shimmy's limit and still shimmy. A corner
## leaves the view square to the new wall, exactly ON that limit, and rounding
## must not decide whether the next strafe works.
const SQUARE_TOLERANCE := 0.02
## Seconds the player goes on being told there is no room to climb, after asking.
const NO_ROOM_TOLD := 0.5

var _aborted := false
var _edge := Vector3.ZERO
## The WALL's normal, horizontal, pointing back at the body. Not the top's,
## which points up. "Along the ledge" is taken from this and never from the
## view, or the strafe keys would swap meaning when the player looks along the
## wall.
var _face_normal := Vector3(0, 0, 1)
## The facing at the moment the pull-up was committed; where it lands and
## exits. Never re-read after.
var _exit_direction := Vector3.ZERO

var _mantling := false
## The pull-up under way ends somewhere too low to stand.
var _low_ceiling := false
var _refusal_logged := false
var _no_room_left := 0.0
## Left for another hold.
var _transferring := false
## Seconds of hard-catch lockout left.
var _catch_left := 0.0

var _shimmy_lockout := 0.0
## A strafe is asked for this tick, granted or not, with the view near enough
## the wall to be one.
var _shimmy_wanted := false
## PKG _shimmy: the way the body is travelling along the ledge this tick, -1, 1,
## or 0 holding still. DO NOT report the asking instead: refused at a ledge's
## end the body would hang still playing hand over hand.
var _shimmy := 0
var _shimmy_report := "idle"

var _cornering := false
var _corner_time := 0.0
## The yaw between the old face and the new one, radians: what the swing turns
## the body through.
var _corner_turn := 0.0
## The way the body was travelling when it took the corner, -1 or 1.
var _corner_side := 0
var _corner_from := Vector3.ZERO
var _corner_to := Vector3.ZERO
var _corner_c1 := Vector3.ZERO
var _corner_c2 := Vector3.ZERO
## Where the hands and the face end up. Applied at COMPLETION, so the move
## describes the ledge the body is on until then.
var _corner_edge := Vector3.ZERO
var _corner_normal := Vector3.ZERO

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.GRAB
	group = HANDS
	enters_grounded = false
	cfg = character.config.move(DfGrabMoveConfig)

## 'mantle' pulling up, 'corner' going round one, else 'hang'; side is the way a
## shimmy is going.
func pose() -> DfMovePose:
	var grab: DfGrabMoveConfig = cfg
	# The body faces into the wall the whole time; only the head follows the
	# view. PKG pin_visual_yaw: round a corner it is swept from the old wall to
	# the new one with the swing. DO NOT leave it on the old wall until the swing
	# ends: the body is dragged round sideways and then snaps a quarter turn.
	var facing := _wall_yaw() + (_corner_turn * _corner_progress() if _cornering else 0.0)
	# The lip: the anchor sits ANCHOR_MARGIN back on the top from it.
	var ledge := {lip = _edge + _face_normal * DfLedgeQuery.ANCHOR_MARGIN, face_normal = _face_normal}
	var out: DfMovePose
	if _mantling:
		# PKG is_climbing_low: a pull-up that ends too low to stand is a
		# different body from one onto open ground.
		out = DfMovePose.of("mantle-low" if _low_ceiling else "mantle", 0, path_duration)
	elif _cornering:
		# PKG _shimmy held through a corner: the travel clip of the way the body
		# was going. DO NOT report the turn's sign: an inside corner turns the
		# other way and would play the opposite hand over hand.
		out = DfMovePose.of("corner", _corner_side, grab.corner_duration)
		out.corner_progress = _corner_phase()
		out.turn_ledge = {lip = _corner_edge + _corner_normal * DfLedgeQuery.ANCHOR_MARGIN, face_normal = _corner_normal}
	else:
		out = DfMovePose.of("hang", _shimmy, 0.0)
	out.facing = facing
	out.ledge = ledge
	return out

## Hanging, travelling, cornering and climbing alike: the hang overlaps the ledge.
func collides() -> bool:
	return _aborted

## PKG: the neck's reach while hanging: GrabConfig's constraint pair about the
## wall, and pull_up_look_yaw_deg during the pull-up.
##
## None while rounding a corner: the corner pairs' yaw reach is the full circle
## (ShimmyAroundCorner +-180), and the hang's own reach comes back about the NEW
## wall afterwards, closing in on a view left outside it rather than cutting it
## there.
func look_limits() -> DfLookLimits:
	if _aborted or _cornering:
		return null
	var grab: DfGrabMoveConfig = cfg
	return grab.grip_limits(_wall_yaw(), _shimmy_wanted, _mantling)

func enter(_from: StringName, payload: Variant = null) -> void:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	_mantling = false
	_cornering = false
	_shimmy_lockout = 0.0
	_shimmy_wanted = false
	_shimmy = 0
	_shimmy_report = "idle"
	# PKG: the reach hands its ledge over. DO NOT re-query when it did: from the
	# hang the column can no longer see the lip it was carried to. Entered
	# without one, the body looks for itself.
	var ledge: DfLedgeQuery.Ledge = payload if payload is DfLedgeQuery.Ledge \
		else DfLedgeQuery.query(c.probes, grab.min_wall_height, grab.ledge_max_height, grab.ledge_find_distance)
	# Nothing to hang from: there is no safe place to invent, so fall.
	_aborted = ledge == null
	_refusal_logged = false
	if ledge == null:
		return
	_edge = ledge.edge
	var face := Vector3(ledge.face_normal.x, 0.0, ledge.face_normal.z)
	# Square to the wall when there is no wall normal: the body's backward.
	_face_normal = face.normalized() if face.length_squared() > 1e-4 else -c.forward
	hold_on(ledge.body, _edge)
	# PKG: the body holds exactly where it is: no repositioning.
	c.velocity = Vector3.ZERO
	# The hang's floor from the start; a view below it is closed in on by the
	# character, as for any move whose reach the view starts outside.
	# Read before anything re-bases the fall.
	_catch_left = grab.hard_catch_lockout if c.fall.fall_height >= c.config.landing.hard_height else 0.0
	if _catch_left > 0.0:
		_tell_no_room(0.0)
		c.telemetry.log_event("hard catch after %.1f m: hanging %.1f s" % [c.fall.fall_height, _catch_left])

func carried(motion: Transform3D) -> void:
	super.carried(motion)
	_edge = motion * _edge
	_face_normal = motion.basis * _face_normal
	_exit_direction = motion.basis * _exit_direction
	_corner_from = motion * _corner_from
	_corner_to = motion * _corner_to
	_corner_c1 = motion * _corner_c1
	_corner_c2 = motion * _corner_c2
	_corner_edge = motion * _corner_edge
	_corner_normal = motion.basis * _corner_normal

## Seconds a hard catch still holds the body for.
func stunned() -> float:
	return _catch_left

## For a transfer to another hold; see DfGrabTransferMove.
func hold() -> Dictionary:
	return {normal = _face_normal, hand = _edge, ladder = null}

func has_room_above() -> bool:
	var c = character
	return DfLedgeQuery.open_over(c.probes, _edge, _face_normal) \
		and c.way_over(c.footing, _edge.y, c.footing, c.config.body.crouch_height) \
		and (_fits_on_top() or _way_through() != null)

func _fits_on_top() -> bool:
	return not is_nan(character.rise_to_fit(_edge, character.config.body.crouch_height))

## Where to stand behind a top that has no room on it, or null. ME takes the
## body off its collision for the climb, so what counts there is the place it
## comes down in: railings under a bridge or a pipe are crossed with less than a
## folded body over them.
func _way_through() -> Variant:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	var into := -_face_normal
	var over := _edge + Vector3.UP * grab.through_gap
	var d: float = c.body.shape_half_width
	while d <= grab.through_reach:
		if c.probes.ray(over - into * grab.through_gap, over + into * d) != null:
			return null
		var ground: DfProbeRig.ProbeHit = c.probes.ray_down(over + into * d, grab.through_gap + grab.through_drop)
		if ground != null and c.probes.is_walkable(ground.normal):
			var feet: Vector3 = ground.point + Vector3.UP * c.slope_allowance(ground.point)
			if c.fits_standing_at(feet):
				return feet
		d += 0.1
	return null

## None after a transfer: it hands the body back within the cooldown, to another
## ledge.
func redo_cooldown() -> float:
	return 0.0 if _transferring else super.redo_cooldown()

func exit(to_name: StringName) -> void:
	super.exit(to_name)
	_transferring = to_name == MoveNames.GRAB_TRANSFER
	_cornering = false
	_catch_left = 0.0
	_tell_no_room(0.0)
	# PKG: a request, not a restore: a pull-up can end under something low.
	# Costs nothing after a plain hang, which never shrank.
	character.posture.stand()

func tick(dt: float) -> StringName:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	if _aborted:
		return MoveNames.FALLING

	_tell_no_room(maxf(_no_room_left - dt, 0.0))

	# PKG: A HARD CATCH HANGS WITH NO INPUT until the lockout lets go. Nothing
	# can be under way yet: every phase below needs input to start.
	if _catch_left > 0.0:
		_catch_left = maxf(_catch_left - dt, 0.0)
		_tell_no_room(0.0)
		return &""

	# PKG: BEFORE EVERYTHING: a corner owns the body. A pull-up or a jump started
	# halfway round would leave from neither ledge.
	if _cornering:
		_advance_corner(dt)
		return &""

	if _mantling:
		if not advance(dt):
			return &""
		var way: Vector3 = c.wish_direction() if grab.mantle_exit_along_input else _exit_direction
		c.velocity = way * grab.mantle_exit_speed
		if not c.body.probe_floor(true):
			return MoveNames.FALLING
		# A climb into somewhere too low to stand arrived folded: it stays so.
		return MoveNames.WALKING if c.posture.can_stand() else first_available([MoveNames.CROUCH, MoveNames.WALKING])

	# Hanging: nothing moves the body, so there is nothing to hold still.
	var input: DfMoveInput = c.input
	if input.crouch_held:
		# PKG: one press, one action: the crouch that lets go must not also roll
		# when the drop lands.
		c.consume_down()
		return MoveNames.FALLING

	# Not PKG's: another hold within reach is asked for before either of the two
	# below, as ME does.
	if input.jump_pressed:
		var other := try_offers([MoveNames.GRAB_TRANSFER])
		if other != &"":
			return other

	# PKG: JUMP WITH THE BACK TURNED PUSHES OFF, asked BEFORE the pull-up below,
	# which takes the same key: whichever is asked first wins it. One arm is
	# enough to shove off with, so this is not two-handed.
	if input.jump_pressed and _turned_from_wall() > deg_to_rad(grab.jump_angle_deg):
		c.consume_buffered_jump()
		_push_off()
		return MoveNames.FALLING

	# PKG: pushing forward or jumping pulls up, and it needs both hands. DO NOT
	# drop the angle gate: forward-and-jump is one gesture, and an ungated
	# pull-up would win it every time and make the jump off unreachable.
	if (input.move.y > grab.pull_up_stick or input.jump_pressed) and _two_handed():
		# Refused for want of room, the hang stays and the hands do not travel
		# this tick: holding forward-and-sideways is a climb, not a shimmy.
		if _pull_up():
			c.consume_buffered_jump()
		return &""
	_advance_shimmy(dt)
	# Travelling keeps the view on the wall.
	if not _shimmy_wanted:
		grab.look_behind(c, _wall_yaw())
	return &""

## PKG _push_off(): leaves the ledge along the view, never flatter than
## jump_min_pitch_deg, with jump_speed_up added on top.
##
## DO NOT project the into-wall component out of the heading. Just past
## jump_angle_deg the view still points half into the wall, and that component
## throws the body over its own ledge where the airborne vault catches the top:
## the original's pull-up-to-vault speedrun technique.
func _push_off() -> void:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	c.velocity = grab.jump_velocity(c.forward, c.pitch)
	c.telemetry.log_event("jump off the ledge, %d deg off the wall" % roundi(rad_to_deg(_turned_from_wall())))

## PKG: commits to the climb. The facing is sampled HERE, at the moment of
## commitment, not at grab time: the player may hang and turn first. False when
## there is no room on top and the hang stays.
func _pull_up() -> bool:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	# PKG: NOWHERE TO GO IS NOT A MANTLE. Measured for the CROUCHED body the
	# climb folds to, with its feet on the edge: gating on a standing body
	# refuses every duct a crouched one fits through. Refused, the hang stays: it
	# is still a perfectly good hang, and can travel to room.
	if not has_room_above():
		return _no_room()
	_exit_direction = c.forward
	var from: Vector3 = c.footing
	# Over a thin top straight down onto the deck behind it, where there is one:
	# let go level with the top, the body carries on to the railing opposite.
	var past: Variant = _past_a_thin_top()
	var through: Variant = _way_through() if past != null or not _fits_on_top() else null
	if through != null:
		past = through
	var to: Vector3 = past if past != null else _edge + _exit_direction * _landing_offset()
	# The top need not be level: the path ends on the surface where it comes
	# down, not at the height of the edge it left.
	var surface: DfProbeRig.ProbeHit = c.probes.ray_down(Vector3(to.x, to.y + grab.top_probe_lift, to.z),
		grab.top_probe_lift + c.config.body.max_step_down_height)
	if past == null and surface != null and c.probes.is_walkable(surface.normal):
		# Lifted by what a flat base needs to clear a slope: set down at the
		# surface's height it would be standing IN the uphill side.
		to.y = surface.point.y
		to.y += c.slope_allowance(to)
		# Onto whatever stands up from it by less than a step.
		var over: float = c.rise_to_fit(to, c.config.body.crouch_height)
		if not is_nan(over):
			to.y += over
	if through == null and not c.way_over(from, _edge.y, to, c.config.body.crouch_height):
		return _no_room()
	var rise := maxf((_edge.y if through != null else to.y) - from.y, 0.0)
	var duration := grab.pull_up_time_base + grab.pull_up_time_per_metre * rise
	begin(from, to, duration, {
		apex_y = _edge.y + grab.mantle_apex_above_top - c.standing_height / 2.0,
		control_bias = grab.mantle_control_bias,
		ease = grab.mantle_path_ease,
	})
	# Decided HERE, before the path, by whether a standing body fits where it
	# ends. Into a duct the body folds for the WHOLE climb, so the eye rides low
	# all the way in. DO NOT climb standing and fold on arrival: the eye goes
	# through the wall over the duct and then drops. And DO NOT fold every climb:
	# onto open ground that only dips the eye and lifts it.
	_low_ceiling = not _fits_on_top() or not c.fits_standing_at(to)
	if _low_ceiling:
		c.posture.set_height(c.config.body.crouch_height)
	_mantling = true
	c.telemetry.log_event("pull-up %.2f m in %.2f s" % [rise, duration])
	return true

func _no_room() -> bool:
	# Once per hang, not once per tick the key is held.
	if not _refusal_logged:
		character.telemetry.log_event("no room on top to pull up")
	_refusal_logged = true
	_tell_no_room(NO_ROOM_TOLD)
	return false

func _tell_no_room(seconds: float) -> void:
	_no_room_left = seconds
	if _catch_left > 0.0:
		cue = DfCue.Kind.HELPLESS
	else:
		cue = DfCue.Kind.NO_ROOM_ABOVE if seconds > 0.0 else DfCue.Kind.NONE

## Where a climb OVER a thin top lets the body go, falling, clear of its far
## face; null for a top to climb onto. DO NOT set the feet on a fence instead:
## the body stops on it and then walks off the other side.
func _past_a_thin_top() -> Variant:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	var into := -_face_normal
	var face := _edge - into * DfLedgeQuery.ANCHOR_MARGIN
	var step: float = c.config.body.max_step_down_height
	# The far face: the last of the top, walked from the near one.
	var depth := 0.0
	var d := 0.02
	while d <= grab.heave_over_depth:
		var hit: DfProbeRig.ProbeHit = c.probes.ray_down(face + into * d + Vector3.UP * grab.top_probe_lift, grab.top_probe_lift + step)
		if hit != null:
			depth = d
		d += 0.03
	if depth > grab.heave_over_depth - 0.04:
		return null
	var to: Vector3 = face + into * (depth + c.body.shape_half_width + grab.heave_over_gap)
	# Down to where there is room to stand up, under something low.
	for i in ceili((c.standing_height - c.config.body.crouch_height) / 0.05):
		if c.fits_standing_at(to):
			break
		to.y -= 0.05
	if not c.fits_standing_at(to):
		return null
	return to if c.probes.ray_down(to + Vector3.UP * 0.05, 0.05 + step) == null else null

## How far past the anchor the feet come down: mantle_forward_offset where the
## top runs that far, else the middle of what top there is. PKG lands at the
## fixed offset whatever is there; DO NOT go back to that, it walks the body
## straight off the far side of a wall thinner than the offset.
func _landing_offset() -> float:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	var step := 0.05
	var reach := 0.0
	var d := step
	while d <= grab.mantle_forward_offset + 1e-6:
		var above := _edge + _exit_direction * d
		above.y += grab.top_probe_lift
		var hit: DfProbeRig.ProbeHit = c.probes.ray_down(above, grab.top_probe_lift + c.config.body.max_step_down_height)
		if hit == null or not c.probes.is_walkable(hit.normal):
			break
		reach = d
		d += step
	if reach >= grab.mantle_forward_offset - step:
		return grab.mantle_forward_offset
	# The top spans from the face (ANCHOR_MARGIN behind the anchor) to `reach`.
	return (reach - DfLedgeQuery.ANCHOR_MARGIN) / 2.0

## PKG _advance_shimmy(): one tick of travel along the ledge.
##
## THE BODY AND THE ANCHOR MOVE TOGETHER OR NEITHER MOVES. Every refusal returns
## without touching either: an anchor that crept past the ledge would pull up
## onto thin air, and a body that crept past its anchor would hang from a point
## the ledge no longer occupies.
func _advance_shimmy(dt: float) -> void:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	var wanted: float = c.input.move.x
	var asked := absf(wanted) >= grab.shimmy_deadzone
	_shimmy_wanted = asked and _turned_from_wall() <= deg_to_rad(grab.shimmy_assist_angle_deg) + SQUARE_TOLERANCE
	# PKG: travelling needs both hands too, but the band is wider than the
	# pull-up's: a glance along the ledge before travelling it must not cancel
	# the travel. Past it the turn is read as lining up a jump.
	if asked and _turned_from_wall() > deg_to_rad(grab.shimmy_assist_angle_deg) + SQUARE_TOLERANCE:
		_stop("turned too far: reading this as a jump, not a shimmy")
		return
	if _shimmy_lockout > 0.0 and not is_zero_approx(_shimmy_lockout):
		_shimmy_lockout -= dt
		_stop("corner lockout")
		return
	if not asked:
		_stop("idle")
		return
	var side := int(signf(wanted))
	# Along the ledge is across the wall: the player's right as they hang facing
	# it. _face_normal is horizontal by construction, so there is always an
	# "along".
	var travel := _onward(_face_normal, side)
	var step := travel * (grab.shimmy_speed * dt)
	# Every question is asked of the LEADING side: probed from the centre line,
	# the ledge runs out while half the body is already past it.
	var lead := travel * grab.shimmy_body_half_width
	var probes: DfProbeRig = c.probes
	probes.begin("shimmy")

	# Is the top still there, and is the FACE? On a deep block the top runs on
	# past an outside corner while the face ends there.
	var reach_ahead := lead + step
	var top_ahead: Variant = DfLedgeQuery.ledge_beside(probes, _edge, reach_ahead, _face_normal, grab.shimmy_probe_lift, grab.shimmy_edge_tolerance)
	var face_ahead := DfLedgeQuery.face_beside(probes, _edge, reach_ahead, _face_normal, grab.corner_probe_drop)
	if top_ahead == null and face_ahead and _top_resumes(reach_ahead, travel):
		top_ahead = _edge + reach_ahead
	if top_ahead == null or not face_ahead:
		# THE OUTSIDE CORNER, looked for from the lead point, not the anchor:
		# from the anchor the probe would spend its reach on the half-width and
		# start short of the corner, where it finds the face it just left.
		var around := DfLedgeQuery.corner_beyond(probes, _edge + lead, travel, _face_normal, grab.corner_probe_reach,
			grab.corner_probe_drop, grab.shimmy_edge_tolerance)
		# Nothing round the corner: the ledge simply ends, and holding on is right.
		if around == null:
			_stop("%s ran out, nothing perpendicular beyond" % ("face" if top_ahead != null else "ledge"))
			return
		_turn_onto(around, side, "outside corner")
		return

	# Is there room for the body? Two rays, neither the body's shape: one along
	# the chest at the hanging body's width, one along the lip at hand height,
	# where the grip is going. DO NOT ask fits_at() here: a hanging body overlaps
	# the ledge it hangs from and would never fit.
	var reach := grab.shimmy_body_half_width + step.length()
	var blocked := DfLedgeQuery.side_hit(probes, c.body.position, travel, reach)
	if blocked == null:
		# Just outside the face plane, not at the anchor: the anchor is where a
		# railing on the ledge stands, and a probe from inside one is blocked
		# before it moves.
		var grip := _edge + _face_normal * (DfLedgeQuery.ANCHOR_MARGIN + 0.02)
		grip.y += grab.shimmy_grip_lift
		blocked = DfLedgeQuery.side_hit(probes, grip, travel, reach)
		if blocked != null and _top_resumes(travel * maxf((blocked.point - grip).dot(travel), 0.0), travel):
			blocked = null
	if blocked != null:
		# THE INSIDE CORNER is the same hit: a wall across the way either carries
		# a ledge at this height to turn onto, or is an obstacle.
		var turned := _ledge_on(blocked)
		if turned == null:
			_stop("blocked, and it carries no ledge at this height")
			return
		_turn_onto(turned, side, "inside corner")
		return

	# Where the anchor itself lands: on a ledge that is not level, the height a
	# half-width ahead is not the height under the hands.
	var anchor: Variant = DfLedgeQuery.ledge_beside(probes, _edge, step, _face_normal, grab.shimmy_probe_lift, grab.shimmy_edge_tolerance)
	# Under a post the hands are astride it, at the height they had.
	if anchor == null and (_top_resumes(step, travel) or _top_resumes(step, -travel)):
		anchor = _edge + step
	if anchor == null:
		_stop("no ledge under the anchor's own next step")
		return

	c.place_footing(c.footing + step)
	# The top the probe found, not edge + step: the anchor tracks the real
	# surface. _face_normal is NOT taken from this hit, which is the top's.
	_edge = anchor
	_shimmy = side
	_report("travelling")

## Whether the top is there again within a hand's reach on from `at`, a step from
## the edge held. What stands on the lip for less than that is passed. DO NOT
## stop at it: a fence's post on a roof's edge then ends the edge.
func _top_resumes(at: Vector3, onward: Vector3) -> bool:
	var grab: DfGrabMoveConfig = cfg
	var d := 0.05
	while d <= grab.shimmy_gap + 1e-6:
		if DfLedgeQuery.ledge_beside(character.probes, _edge, at + onward * d, _face_normal, grab.shimmy_probe_lift, grab.shimmy_edge_tolerance) != null:
			return true
		d += 0.05
	return false

## Holds still, and says why.
func _stop(why: String) -> void:
	_shimmy = 0
	_report(why)

## The shimmy's reason, logged when it changes rather than every tick.
func _report(why: String) -> void:
	if why == _shimmy_report:
		return
	_shimmy_report = why
	if why != "idle":
		character.telemetry.log_event("shimmy: %s" % why)

## PKG _ledge_on(): the ledge on a wall met sideways, or null when it carries
## none at this height. The height check is what tells a corner from a pillar
## or a parapet at the wrong height.
func _ledge_on(blocked: DfLedgeQuery.SideHit) -> DfLedgeQuery.LedgeTurn:
	var grab: DfGrabMoveConfig = cfg
	var normal := Vector3(blocked.normal.x, 0.0, blocked.normal.z)
	if normal.length_squared() < 1e-4:
		return null
	normal = normal.normalized()
	# A wall still facing this one's way is the same wall at a glancing angle,
	# not a corner: the 60 degree test corner_beyond() applies too.
	if normal.dot(_face_normal) > 0.5:
		return null
	var candidate := Vector3(blocked.point.x, _edge.y, blocked.point.z) - normal * DfLedgeQuery.ANCHOR_MARGIN
	var top: Variant = DfLedgeQuery.ledge_beside(character.probes, candidate, Vector3.ZERO, normal, grab.shimmy_probe_lift, grab.shimmy_edge_tolerance)
	if top == null:
		return null
	var out := DfLedgeQuery.LedgeTurn.new()
	out.edge = top
	out.face_normal = normal
	return out

## PKG _corner_landing() and _begin_corner(): turns onto `turn`'s face if there
## is a body's width of it to hang along. ONE expression for both kinds of
## corner: the held strafe goes on meaning the same thing, and that direction is
## also the way the new face runs away from the corner.
##
## The landing is the probe's own hit, half a body along the new face: the
## handed-over anchor sits on the top's very corner and would leave the body
## straddling it.
func _turn_onto(turn: DfLedgeQuery.LedgeTurn, side: int, kind: String) -> void:
	var c = character
	var grab: DfGrabMoveConfig = cfg
	var onward := _onward(turn.face_normal, side)
	var lead := onward * grab.shimmy_body_half_width
	var top: Variant = DfLedgeQuery.ledge_beside(c.probes, turn.edge, lead, turn.face_normal, grab.shimmy_probe_lift, grab.shimmy_edge_tolerance)
	if top == null or not DfLedgeQuery.face_beside(c.probes, turn.edge, lead, turn.face_normal, grab.corner_probe_drop):
		_stop("%s, too narrow to hang along" % kind)
		return

	# Hung from the new ledge exactly as from this one: the same stand-off from
	# the edge and the same drop below it. PKG re-derives the pose from
	# IntoGrab's numbers; the hang the body already has is that pose.
	var footing: Vector3 = c.footing
	var stand_off := (footing.x - _edge.x) * _face_normal.x + (footing.z - _edge.z) * _face_normal.z
	_corner_from = footing
	_corner_to = top + turn.face_normal * stand_off
	_corner_to.y = top.y + (footing.y - _edge.y)

	# PKG _shape_corner_path(): a cubic with both control points toward L, where
	# the two hang lines cross. DO NOT lerp the two poses: they sit on
	# perpendicular faces and the chord cuts the corner, through the wall.
	var l := _hang_lines_cross(_onward(_face_normal, side), onward)
	_corner_c1 = _corner_from + (l - _corner_from) * grab.corner_sweep
	_corner_c2 = _corner_to + (l - _corner_to) * grab.corner_sweep
	_corner_edge = top
	_corner_normal = turn.face_normal
	_corner_time = 0.0
	_cornering = true
	# The body swings from facing the old wall to facing the new one, and takes
	# the head with it: the turn between the two faces, spread over the swing.
	_corner_turn = c.wrap_angle(atan2(turn.face_normal.x, turn.face_normal.z) - atan2(_face_normal.x, _face_normal.z))
	_corner_side = side
	_report(kind)

## PKG _hang_lines_cross(): the old hang line along `travel` meets the new one
## along `onward`, flat, height split between the ends.
func _hang_lines_cross(travel: Vector3, onward: Vector3) -> Vector3:
	var from := _corner_from
	var to := _corner_to
	var det := onward.x * travel.z - travel.x * onward.z
	if absf(det) < 1e-4:
		return from.lerp(to, 0.5)
	var d := to - from
	var along := (onward.x * d.z - d.x * onward.z) / det
	var at := from + travel * along
	at.y = (from.y + to.y) / 2.0
	return at

## PKG _advance_corner(): one tick of the swing. The view is carried round with
## the body, at the swing's own pace, on top of whatever the player does with
## the mouse. DO NOT leave it behind: it comes out square to the new wall or
## further, where neither the shimmy nor the pull-up will act.
func _advance_corner(dt: float) -> void:
	var grab: DfGrabMoveConfig = cfg
	var before := _corner_progress()
	_corner_time += dt
	var t := _corner_progress()
	character.carry_look(_corner_turn * (t - before))
	var u := 1.0 - t
	var at := _corner_from * (u * u * u) + _corner_c1 * (3.0 * u * u * t) + _corner_c2 * (3.0 * u * t * t) + _corner_to * (t * t * t)
	character.place_footing(at)
	if t < 1.0:
		return
	_cornering = false
	_edge = _corner_edge
	_face_normal = _corner_normal
	# PKG: without it a wobble on the stick walks the hands straight back round
	# the corner just rounded.
	_shimmy_lockout = grab.corner_lockout

## Hand timing uses elapsed time. Easing it again with the body would
## compress the second reach as the torso picks up speed.
func _corner_phase() -> float:
	var grab: DfGrabMoveConfig = cfg
	return minf(_corner_time / maxf(grab.corner_duration, 1e-3), 1.0)

func _corner_progress() -> float:
	var t := _corner_phase()
	return lerpf(t, smoothstep(0.0, 1.0, t), 0.65)

## PKG _onward_on(): the player's right as they hang facing `normal`'s wall,
## times `side`.
func _onward(normal: Vector3, side: int) -> Vector3:
	return Vector3(-normal.x, 0.0, -normal.z).normalized().cross(Vector3.UP) * side

## The yaw of looking square into the wall: the view's yaw convention, applied
## to -_face_normal.
func _wall_yaw() -> float:
	return atan2(_face_normal.x, _face_normal.z)

## PKG _turned_from_wall(): how far the view is turned off looking into the
## wall, radians: 0 square to it, PI with the back to it. Measured against the
## face held here, never against the facing at grab time.
func _turned_from_wall() -> float:
	var facing: Vector3 = character.forward
	var cosine := -(facing.x * _face_normal.x + facing.z * _face_normal.z)
	return acos(clampf(cosine, -1.0, 1.0))

## PKG _two_handed(): within pull_up_angle_deg of looking into the wall. Past it
## the body hangs by one arm and cannot pull up.
func _two_handed() -> bool:
	var grab: DfGrabMoveConfig = cfg
	return _turned_from_wall() <= deg_to_rad(grab.pull_up_angle_deg)
