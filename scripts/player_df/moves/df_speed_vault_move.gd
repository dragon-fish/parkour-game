class_name DfSpeedVaultMove
extends DfScriptedMove

# dfgk speed-vault-move.ts (PKG speed_vault_move.gd): over or onto a
# waist-to-chest obstacle out of the air. Offered the body by an airborne move
# that looks for vaults; Walking never asks.
#
# It commits up to a row's max_distance_time BEFORE contact, and the body is
# not moved by the vault until it touches the face: until then it flies on its
# own momentum. On contact one path carries it from where it actually is to
# where it lands. DO NOT begin the path at the commit: at a sprint that drags
# the body a metre through open air to the obstacle.
#
# The table rows and the choice between them are DfSpeedVaultMoveConfig's.

## Metres between the heights tried for the let-go of an over with a drop past it.
const LET_GO_STEP := 0.05
## How far under the feet a top has to be to hold the body up, metres.
const ON_TOP_WITHIN := 0.1
## The step the turn's cost is worked out in, seconds, and how many steps the
## velocity is given to come round after the view has.
const TURN_TICK := 1.0 / 60.0
const TURN_SETTLE_TICKS := 12

## What offer() decided, kept for enter(): {hit: DfVaultQuery.VaultHit,
## variant: Dictionary}, or null.
var _plan: Variant = null
## The table row this vault is running, or "" when it found none.
var _row := ""
## The body ends ON the obstacle rather than past it.
var _lands_on_top := false
var _aborted := false
var _touched := false
var _face_point := Vector3.ZERO
## Where the face meets the top, and the face's normal back at the body: the
## ledge a hand is planted on.
var _lip := Vector3.ZERO
var _face_normal := Vector3.ZERO
var _landing := Vector3.ZERO
var _exit_direction := Vector3.ZERO
var _exit_speed := 0.0
var _path_time := 0.0
var _row_time := 0.0
var _arrival_speed := 0.0
var _apex_y := 0.0
var _control_bias := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.SPEED_VAULT
	group = HANDS
	enters_grounded = false
	cfg = character.config.move(DfSpeedVaultMoveConfig)

## "step" for a row that is a leg up, "onto" for one the hands carry the body up
## onto the obstacle, "over" for one that carries it clean past. Onto and over
## are DIFFERENT bodies: a hand planted on a rail the legs swing past has
## nothing under it when the body is climbing to a higher floor.
func pose() -> DfMovePose:
	var step := _row.contains("step_up")
	var out := DfMovePose.of("step" if step else ("onto" if _lands_on_top else "over"), 0, _path_time)
	out.ledge = {lip = _lip, face_normal = _face_normal}
	return out

## The table row this vault is running, or "" when it found none. For a move
## built on this one.
var variant_name: String:
	get:
		return _row

## The horizontal speed this vault leaves with, m/s. For a move built on this one.
var leaving_speed: float:
	get:
		return _exit_speed

func offer(_from: DfMove) -> bool:
	var refusal := _detect()
	return true if refusal == "" else refuse(refusal)

## Runs the vault's detection and keeps the plan; "" when it would vault, else
## why not.
func _detect() -> String:
	var c = character
	if c.dropping_in:
		return "dropping into a gap"
	var vault: DfSpeedVaultMoveConfig = cfg
	_plan = null
	# ME TdMove_SpeedVault CanDoMove: MoveActionHint Up. A body that asks for
	# nothing is not carried over what it rises past; the ledge is caught on the
	# way down. DO NOT ask it of a fall alone: the query looks along the facing, so
	# a jump straight up beside a wall ends on top of it, and a body backing off a
	# ledge vaults back onto it.
	if c.wish_direction().dot(c.forward) <= 0.0:
		return "not pushing into it"
	var falling: bool = c.velocity.y < 0.0
	var limits := DfVaultQuery.Limits.new()
	limits.reach = maxf(vault.vault_reach, c.horizontal_speed * vault.commit_time())
	limits.max_edge_above_feet = vault.max_edge_above_feet
	limits.table_ceiling = vault.table_ceiling()
	limits.surface_origin_height = vault.surface_origin_height
	limits.over_probe_distance = vault.over_probe_distance
	limits.deep_over_distance = vault.deep_over_distance(c.horizontal_speed)
	limits.deep_over_drop = vault.deep_over_drop
	limits.across_height = vault.pass_height * 0.5
	limits.slabs = not c.grounded
	limits.fall_drop = -c.velocity.y * c.tick_seconds if falling else 0.0
	var hit := DfVaultQuery.query(c.probes, limits)
	if hit == null:
		return "nothing to vault"
	if c.moves.registered(MoveNames.SWING) != null and c.moves.registered(MoveNames.SWING).covers(hit.top):
		return "that is a bar to swing on"
	# A lip with a railing on it: the railing is what there is to go over.
	if is_nan(c.rise_to_fit(hit.top, vault.pass_height)):
		var fence := DfVaultQuery.fence_behind(c.probes, hit, limits)
		if fence == null or is_nan(c.rise_to_fit(fence.top, vault.pass_height)):
			return "no room over the top"
		hit = fence
	if c.recent_wall_refuses_climb_onto(hit.top):
		return "behind the wall just left"
	var speed: float = c.horizontal_speed
	if falling:
		var refusal := _met_in_the_air(hit, speed)
		if refusal != "":
			return refusal
	if hit.over and not c.fits_standing_at(_landing_for(hit, _direction())):
		_past_the_gap(hit, limits)
	var variant := vault.pick_variant(hit.height, hit.over, c.velocity.y, speed)
	if variant.is_empty():
		return "no row for %.2f m %s at %.1f m/s, vz %.1f" % [hit.height, "over" if hit.over else "onto", speed, c.velocity.y]
	# A jump that clears it by itself is faster than any vault.
	if not falling and not touching(hit.face_point) and _feet_when_met(hit, speed) >= hit.top.y - vault.edge_catch:
		return "clears it"
	# From further off only what stands on the ground jumped from, by a row that keeps
	# the body's speed. A slow one may still turn into a fast one as the jump rises.
	# DO NOT look that far for anything else: the ledge or the pipe a leap across a gap
	# is meant for is then vaulted instead of caught.
	if hit.distance > vault.vault_reach:
		var stands: float = hit.top.y - c.ground_reference_y
		if not c.jumped or stands > float(variant.max_height) or variant.clamp_speed_max != null:
			return "%.2f m off" % hit.distance
	# Every vault carries the body through the space over the top, and has to
	# leave it somewhere it can stand.
	var landing := _landing_for(hit, _direction())
	if not c.fits_standing_at(landing):
		return "no room where it lands"
	var lip := hit.lip + Vector3(hit.face_normal.x, 0.0, hit.face_normal.z) * DfProbeRig.CEILING_PROBE_INSET
	if not DfVaultQuery.open_across(c.probes, lip, landing, limits.across_height):
		return "a wall in the way across"
	if not c.way_over(c.footing, hit.top.y, landing, vault.pass_height):
		return "something over the way"
	# Committed ahead of contact by time, or already touching on the way up (a
	# climb topping out has no speed to divide by). DO NOT drop the rise: a body
	# merely resting against a face would vault from a standstill, end where it
	# began, fall, and vault again every few ticks.
	var closing := speed > 0.01 and hit.distance / speed <= float(variant.max_distance_time)
	# Falling against it, only for the rescue: that ends past the face or on top, and
	# the face is what took the body's speed.
	var contact: bool = touching(hit.face_point) and (c.velocity.y > 0.0 or falling)
	if not closing and not contact:
		return "%.2f m short" % (hit.distance - contact_reach())
	_plan = {hit = hit, variant = variant}
	return ""

## "" when a falling body will meet this face with its side, below the top and
## still in the air: the edge it would otherwise bounce off, which is what the
## rescue row is for. Else why not, from where the body is predicted to be when
## its side reaches the face.
##
## DO NOT rescue a body that comes down on the top by itself, nor one that lands
## short on a floor the top is within a step of: the first is a landing at full
## speed and the second the body layer's step-up, and either is better than a
## row that caps the speed at 3 m/s.
func _met_in_the_air(hit: DfVaultQuery.VaultHit, speed: float) -> String:
	var c = character
	# PKG _vault_speed_z: a rescue, not a second way to play. A fall about to
	# hurt is not one to rescue.
	if c.fall.fall_height >= c.config.landing.hard_height:
		return "falling too far to rescue"
	var against := touching(hit.face_point)
	if speed <= 0.01 and not against:
		return "falling with no speed toward it"
	var feet_at_contact: float = c.footing.y if against else _feet_when_met(hit, speed)
	var vault: DfSpeedVaultMoveConfig = cfg
	if feet_at_contact >= hit.top.y - vault.edge_catch:
		return "comes down on top of it"
	var floor_before: Variant = hit.floor_before
	if floor_before != null and floor_before.y >= feet_at_contact and hit.top.y - floor_before.y <= c.body.max_step_height:
		return "lands short of it, a step below the top"
	return ""

## How high the feet are when the body's side reaches the face, flying on as it is.
func _feet_when_met(hit: DfVaultQuery.VaultHit, speed: float) -> float:
	var c = character
	var t := _time_to(hit.distance, speed)
	return c.footing.y + c.velocity.y * t - 0.5 * c.effective_gravity * t * t

func _time_to(distance: float, speed: float) -> float:
	return maxf(distance - character.body.shape_half_width, 0.0) / maxf(speed, 0.01)

## Seconds the path from `from` takes when it begins `spent` seconds into the vault:
## what is left of `duration`, but no faster than the body runs, no slower than the
## config's slowest, and never more than `duration`.
func _path_seconds(from: Vector3, spent: float, duration: float, speed: float) -> float:
	var vault: DfSpeedVaultMoveConfig = cfg
	var travel := from.distance_to(_landing)
	var wanted := minf(maxf(travel / maxf(speed, 0.5), duration * vault.duration_floor_pct - spent), duration)
	var seconds := minf(wanted, travel / maxf(_exit_speed * vault.slowest_share, 0.5))
	# Whole ticks: a last one with next to nothing left of the path is a tick stood
	# still at a run.
	var tick: float = character.tick_seconds
	return maxf(roundf(seconds / tick), 1.0) * tick - 1e-5

## Not dfgk's: what `hit` is when the floor found past its top is a gap too narrow
## for the body, as between pipes lying side by side: carried on past the gap, else
## put on top. Left as it was when neither has room. DO NOT refuse the vault for the
## gap: whether the look past the top falls into one depends on the side it is
## taken from.
func _past_the_gap(hit: DfVaultQuery.VaultHit, limits: DfVaultQuery.Limits) -> void:
	var c = character
	var far: Variant = hit.far_point
	var past := hit.over_distance
	if DfVaultQuery.look_deeper(c.probes, hit, limits) and c.fits_standing_at(_landing_for(hit, _direction())):
		return
	hit.far_point = far
	hit.over_distance = past
	hit.over = false
	var onto := _landing_for(hit, _direction())
	# Held up by something there, or it is the air past a thin obstacle.
	hit.over = not hit.standable or not c.fits_standing_at(onto) or c.fits_standing_at(onto + Vector3.DOWN * ON_TOP_WITHIN)

## The way the vault carries the body: the way it is going, else its facing.
func _direction() -> Vector3:
	var c = character
	var speed: float = c.horizontal_speed
	return Vector3(c.velocity.x, 0.0, c.velocity.z) * (1.0 / speed) if speed > 0.01 else c.forward

## Where the vault puts the feet. An over lands on the far side, not on the
## obstacle: its path never gets on top. With no floor within reach beyond, it is
## let go past the far face at the top's height, and falls; under something low,
## from as far below that as it needs to stand up in. DO NOT ask for standing room
## at the top's height there: a gate with a crouch's gap under the ceiling is then
## a wall for good.
func _landing_for(hit: DfVaultQuery.VaultHit, direction: Vector3) -> Vector3:
	var vault: DfSpeedVaultMoveConfig = cfg
	if not hit.over or hit.far_point != null:
		# What lies there may be a little higher: a deck laid on a beam, a plank on
		# the floor behind a duct. DO NOT ask for the found height itself: the body is
		# then in the deck, or the plank turns an over into an onto.
		var down: Vector3 = (hit.far_point if hit.over else hit.top) + direction * vault.exit_forward
		var rise: float = character.rise_to_fit(down, character.standing_height)
		return down if is_nan(rise) else down + Vector3.UP * rise
	var out := hit.top + direction * (hit.over_distance + vault.exit_forward)
	# DO NOT loop until out.y reaches a limit: a Vector3 is single precision, and
	# rounded up at a height of hundreds of metres it never gets there.
	for i in ceili((character.standing_height - vault.pass_height) / LET_GO_STEP):
		if character.fits_standing_at(out):
			break
		out.y -= LET_GO_STEP
	return out

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var vault: DfSpeedVaultMoveConfig = cfg
	_aborted = false
	_touched = false
	_row = ""
	# Entered by name rather than through an offer: detect afresh.
	if _plan == null and _detect() != "":
		_aborted = true
		return
	var hit: DfVaultQuery.VaultHit = _plan.hit
	var variant: Dictionary = _plan.variant
	_plan = null
	_row = variant.name
	_lands_on_top = variant.onto

	# The body keeps its standing height throughout. DO NOT shorten it for the
	# tuck: the path runs with collision off and ends where a standing body was
	# checked to fit, so the short body bought nothing and took the eye down and
	# up again with it.

	var horizontal := Vector3(c.velocity.x, 0.0, c.velocity.z)
	var speed := horizontal.length()
	# The sweet spot pays: it gives back speed lost since the body was last at
	# its limit, never speed beyond it. The high rows are held down.
	var limit: float = c.config.speed.ground_speed * vault.speed_modifier
	var clamp_max: float = limit if variant.clamp_speed_max == null else float(variant.clamp_speed_max)
	var top_speed := minf(clamp_max, limit)
	_exit_speed = minf(maxf(speed + float(variant.speed_addition), float(variant.clamp_speed_min)), top_speed)
	_exit_direction = _direction()
	_landing = _landing_for(hit, _exit_direction)

	_row_time = float(variant.duration)
	_arrival_speed = speed
	var approach := 0.0 if touching(hit.face_point) else minf(_time_to(hit.distance, speed), vault.approach_timeout)
	var met: Vector3 = c.footing + horizontal * approach
	# The approach and the path, for the figure to spread the vault over.
	_path_time = approach + _path_seconds(met, approach, _row_time, speed)
	_apex_y = hit.top.y + (vault.over_apex_above_top if hit.over else vault.onto_apex_above_top)
	_control_bias = vault.over_control_bias if hit.over else vault.onto_control_bias
	_face_point = hit.face_point
	_lip = hit.lip
	_face_normal = Vector3(hit.face_normal.x, 0.0, hit.face_normal.z).normalized()
	hold_on(hit.body, hit.top)
	c.telemetry.log_event("vault %s, %.2f m %s" % [variant.name, hit.height, "over" if hit.over else "onto"])

func carried(motion: Transform3D) -> void:
	super.carried(motion)
	_face_point = motion * _face_point
	_lip = motion * _lip
	_face_normal = motion.basis * _face_normal
	_landing = motion * _landing
	_exit_direction = motion.basis * _exit_direction
	_apex_y += motion.origin.y

func tick(dt: float) -> StringName:
	var c = character
	var vault: DfSpeedVaultMoveConfig = cfg
	if _aborted:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING

	if not _touched:
		if not touching(_face_point):
			# The contact the commit predicted never came: jumped short, or the
			# obstacle was elsewhere. Hand back rather than wait in the air.
			if c.moves.time >= vault.approach_timeout:
				return MoveNames.WALKING if c.grounded else MoveNames.FALLING
			carry_ballistically(dt)
			return &""
		# From where the body actually is at contact.
		_touched = true
		begin(c.footing, _landing, _path_seconds(c.footing, c.moves.time, _row_time, _arrival_speed), {apex_y = _apex_y, control_bias = _control_bias, ease = vault.path_ease})

	if not advance(dt):
		return &""
	c.velocity = _exit_direction * _exit_speed
	# Not declared grounded here: past a thin obstacle the end may be over open
	# air. The floor is asked for, not assumed.
	if not c.body.probe_floor(true):
		return MoveNames.FALLING
	if _lands_on_top and vault.onto_exit_along_input:
		c.velocity = _onto_exit_velocity()
	return MoveNames.WALKING

## The speed left of the vault's after turning from the way in to `way`: what a
## run on the ground keeps through that turn made in onto_turn_time, by the
## ground's own speed model.
##
## Settled ONCE, on the angle between the two. DO NOT charge the view tick by
## tick on the way up: looking about and back again then adds up to a dead stop,
## though the body leaves the way it came.
func _speed_after_turning_to(way: Vector3) -> float:
	var c = character
	var vault: DfSpeedVaultMoveConfig = cfg
	var turn := _exit_direction.signed_angle_to(way, Vector3.UP)
	var ticks := maxi(roundi(vault.onto_turn_time / TURN_TICK), 1)
	var run := _exit_direction * _exit_speed
	var state := DfLocomotion.State.new()
	for i in ticks + TURN_SETTLE_TICKS:
		var turning := i < ticks
		state.forward = _exit_direction.rotated(Vector3.UP, turn * minf(float(i + 1) / ticks, 1.0))
		state.velocity = run
		var asked := DfLocomotion.sprint_acceleration(state, c.config.speed, c.accel_curve, 1.0, 0.0,
			DfLocomotion.turn_units(turn / ticks) if turning else 0.0, TURN_TICK)
		# Never faster for it: what the turn took is not won back here.
		run = DfLocomotion.ground_velocity(run, asked, TURN_TICK, 1.0, c.config.speed).limit_length(run.length())
	return run.length()

## What a body set down on top leaves with: the speed the turn leaves it, the way
## the keys point NOW, and without the forward key only what of it goes along the
## view. DO NOT hand it back along the way in whatever the view: a jump on landing
## adds next to nothing of its own, so with the view turned on the way up it goes
## off sideways, as if shoved.
func _onto_exit_velocity() -> Vector3:
	var c = character
	if c.input.move.y > 0.0:
		var way: Vector3 = c.wish_direction()
		return way * _speed_after_turning_to(way)
	return c.forward * maxf(_exit_direction.dot(c.forward), 0.0) * _exit_speed

func exit(to_name: StringName) -> void:
	super.exit(to_name)
	_plan = null
