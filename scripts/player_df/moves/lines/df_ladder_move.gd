class_name DfLadderMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts Ladder: climbed with the forward key, facing the
# ladder; stepped off at the bottom onto a floor, or at the top onto the deck
# behind. Caught from the front only, with the hands at ladder_hands above the
# feet.
#
# THE DECK IS LOOKED FOR, not dfgk's: a steel ladder's rails go on most of a
# metre over its deck. DO NOT climb off at the height the ladder ends: the body
# is then lifted over the rails and dropped. A pipe up a wall has no deck, and
# the hands stop at its end.
#
# A LADDER IS SOLID (DfLevelLines.LADDER_LAYER), so nobody walks through one from
# behind. Its rails would then bar the way down it from the deck too: walked at
# from there, it is climbed onto over the top (_offer_from_deck()).

## ME IntoClimb.CanDoMove: the facing may point this far off the ladder (cosine)
## and still catch it.
const SIDE_ON := 0.1
## The same for a body not leaving the wall the ladder is on, faster than
## LEAVING m/s. Not ME's: a wall run lets the view out from the wall, and past
## SIDE_ON the pipe goes by within a hand's breadth.
const SIDE_ON_ALONG := 0.77
const LEAVING := 0.5
## [ME:CONFIRMED TdMove_IntoClimb] from the deck, how squarely the body walks out
## over the ladder (cosine).
const OUT_OVER := 0.85
## How far to either side of the ladder's middle it may do so, metres.
const DECK_SIDE := 0.45
## A floor no further under a ladder's foot than this is climbed down to, metres.
const FLOOR_UNDER := 0.5
## One no further than this is let go for at the end of the ladder. Over more, or
## over nothing, the body holds on.
const HOP_DOWN := 1.2
## How far short of a ladder's line the way to it has to be clear, metres.
const BEHIND := 0.2
## How fast a body caught with its feet under the ladder's foot is brought up, m/s.
const RISE_SPEED := 4.0

## Whether the ladder was caught from the deck over it, and until when the body is
## still on its way down onto it.
var _from_deck := false
var _entering := false
## Forward took the body off the deck: held on, it would climb straight back up.
var _forward_spent := false
var _exit_start: Variant = null
var _exit_time := 0.0
var _exit_whole := 0.0
## Where the feet come to on the deck.
var _deck := Vector3.ZERO
## How far off the ladder the body's axis hangs.
var _stand := 0.0
var _bottom_offset := 0.0
## Whether that is a floor to step off onto, and not the end of the ladder in the air.
var _to_floor := false
## m/s down the ladder while the body slides; 0 while it climbs.
var _slide := 0.0
var _grip: DfGrabMoveConfig

func _init(p_character, p_paths: Array) -> void:
	super(p_character, p_paths)
	name = MoveNames.LADDER
	group = HANDS
	_grip = character.config.move(DfGrabMoveConfig)

func _turned() -> float:
	return absf(DfCharacter.wrap_angle(character.yaw - DfLinePath.yaw_of(-path.front)))

func _climbing() -> bool:
	return absf(_push()) > 0.1 and _turned() <= deg_to_rad(_grip.shimmy_assist_angle_deg)

func _push() -> float:
	return minf(character.input.move.y, 0.0) if _forward_spent else character.input.move.y

func look_limits() -> DfLookLimits:
	if _entering:
		return null
	return _grip.grip_limits(DfLinePath.yaw_of(-path.front), _climbing(), _exit_start != null)

func _contact() -> Vector3:
	var hand: Vector3 = character.footing
	hand.y += line_cfg.ladder_hands
	return hand

func offer(from: DfMove) -> bool:
	_from_deck = false
	var before := _past_ladders()
	var taken := super(from) or _offer_from_deck(from)
	character.body.sweeper.collision_mask = before
	return taken

## Stops the queries seeing ladders; answers the mask to put back.
func _past_ladders() -> int:
	var sweeper = character.body.sweeper
	var before: int = sweeper.collision_mask
	sweeper.collision_mask = before & ~DfLevelLines.LADDER_LAYER
	return before

## [ME:CONFIRMED TdMove_IntoClimb] a body on the deck a ladder leads to, walking
## out over the ladder, turns and climbs onto it. Not a pipe.
func _offer_from_deck(from: DfMove) -> bool:
	var c = character
	if from.name != MoveNames.WALKING or not c.grounded or c.input.move.y <= 0.0 \
			or c.input.crouch_held or c.input.jump_pressed or c.body.shape_height < c.standing_height - 0.001:
		return false
	for candidate: DfLinePath in paths:
		if candidate.pipe or candidate.ready_at > c.telemetry.tick or candidate.length < line_cfg.ladder_hands \
				or c.forward.dot(candidate.front) < OUT_OVER:
			continue
		var top := candidate.at(candidate.length).position
		var off: Vector3 = c.footing - top
		var behind := -off.dot(candidate.front)
		if behind < 0.0 or behind > line_cfg.deck_reach or absf(off.dot(DfLinePath.right_of(candidate.front))) > DECK_SIDE \
				or off.y < -line_cfg.deck_under or off.y > line_cfg.deck_over_rim:
			continue
		if not _is_open(candidate, top, c.footing) or not c.fits_standing_at(_footing_on(candidate, candidate.length)):
			continue
		path = candidate
		offset = candidate.length
		_from_deck = true
		return true
	return false

func _accepts(p_path: DfLinePath, point: Vector3, _tangent: Vector3, _offset: float) -> bool:
	var c = character
	if not _is_up_to(p_path):
		return false
	if c.grounded:
		return c.input.move.y > 0.0 and c.forward.dot(p_path.front) < -0.35 \
			and (c.footing - point).dot(p_path.front) > 0.0
	# In the air it takes no push either, only no pull away.
	return c.input.move.y >= 0.0 and _passes(p_path, point)

## [ME:CONFIRMED TdLadderVolume] whether the middle of the body is as high as where
## `p_path` begins. DO NOT ask the hands instead: a pipe that ends over the head is
## then caught by a jump from under it, and the way round to it is never needed.
func _is_up_to(p_path: DfLinePath) -> bool:
	return character.footing.y + character.standing_height * 0.5 >= p_path.at(0.0).position.y - p_path.drop

## Whether a body in the air goes by the front of `p_path` at `point`, side on or
## facing it, as ME's IntoClimb takes it. DO NOT ask for a facing into the wall:
## a wall run holds the view between along the wall and away from it. DO NOT ask
## for the body to be out past the line either: a pipe's stands off its wall by
## more than a body flat on that wall does.
func _passes(p_path: DfLinePath, point: Vector3) -> bool:
	var c = character
	var limit := SIDE_ON_ALONG if c.velocity.dot(p_path.front) < LEAVING else SIDE_ON
	return c.forward.dot(p_path.front) < limit \
		and (c.footing - point).dot(p_path.front) > -c.body.shape_half_width

## Not dfgk's: also out of the moves that throw the body at a wall. A spring
## board holds the body until its apex, a wall climb until its top.
func _accepts_from(from: DfMove) -> bool:
	if from.name in [MoveNames.SPRING_BOARD, MoveNames.WALL_CLIMB, MoveNames.DODGE_JUMP]:
		return not character.grounded
	return super._accepts_from(from)

## ME IntoGrab's last test: whether a lip at `edge` lies within reach of a ladder
## the body is in front of and may catch now. Such a lip is not grabbed: a pipe
## with a ledge behind it is there to be climbed.
func covers(edge: Vector3) -> bool:
	if character.input.move.y < 0.0:
		return false
	for candidate: DfLinePath in paths:
		if candidate.ready_at > character.telemetry.tick:
			continue
		# One that starts over the hands' reach cannot be caught from here.
		if candidate.at(0.0).position.y > _contact().y + candidate.reach or not _is_up_to(candidate):
			continue
		var on_line := candidate.at(candidate.nearest(edge)).position
		if on_line.distance_squared_to(edge) <= candidate.reach ** 2 \
				and _passes(candidate, on_line):
			return true
	return false

## The ladder or pipe the flight is about to catch, for the hands to go out to:
## {point, way, time, solid}, as DfSwingMove.bar_ahead; empty when none is within `seconds`.
## DO NOT look for one with a ray instead: it goes between the rungs.
func ladder_ahead(seconds: float) -> Dictionary:
	var c = character
	if c.grounded or c.input.crouch_held or not can_enter(MoveNames.LADDER):
		return {}
	var hand := _contact()
	var speed: Vector3 = c.velocity
	var dt := 0.05
	var t := 0.0
	while t < seconds:
		t += dt
		speed.y -= c.effective_gravity * dt
		hand += speed * dt
		for candidate: DfLinePath in paths:
			if candidate.ready_at > c.telemetry.tick:
				continue
			var along := candidate.nearest(hand)
			var sample := candidate.at(along)
			if _within(candidate, hand, sample) and _accepts(candidate, sample.position, sample.tangent, along):
				var before := _past_ladders()
				var barred := _blocked(candidate, hand, sample.position)
				c.body.sweeper.collision_mask = before
				return {} if barred else {point = sample.position, way = -candidate.front, time = t, solid = true}
	return {}

## For a transfer to another hold; see DfGrabTransferMove.
func hold() -> Dictionary:
	return {normal = path.front, hand = path.at(offset).position, ladder = path}

## The nearest ladder other than `but` that lies `way` from `hand`, within
## `reach` and no more than `slack` off the line: {to, normal, ledge, ladder,
## offset}, `to` being the footing it is climbed from there; empty for none.
func beside(but: DfLinePath, hand: Vector3, way: Vector3, reach: float, slack: float) -> Dictionary:
	var best := reach
	var out := {}
	for candidate: DfLinePath in paths:
		if candidate == but or candidate.ready_at > character.telemetry.tick:
			continue
		var along := clampf(candidate.nearest(hand), minf(line_cfg.ladder_hands, candidate.length), candidate.length)
		var at := candidate.at(along).position
		var delta := at - hand
		var distance := delta.dot(way)
		if distance < 0.1 or distance > best or absf(delta.y) > slack \
				or absf(delta.dot(DfLinePath.right_of(way))) > slack or candidate.front.dot(way) > 0.5:
			continue
		best = distance
		out = {to = _footing_on(candidate, along), normal = candidate.front, ledge = null, ladder = candidate, offset = along}
	return out

## What stands right behind a pipe is no obstacle to catching it: the truss one is
## bolted to comes out past the pipe's own line. DO NOT ask for a clear way to the
## line itself: the body then slides off a pipe it is pressed against.
func _blocked(_path: DfLinePath, from: Vector3, to: Vector3) -> bool:
	var way := to - from
	var clear := way.length() - BEHIND
	return clear > 0.0 and character.body.sweeper.raycast(from, from + way.normalized() * clear).hit

func _footing_on(p_path: DfLinePath, p_offset: float) -> Vector3:
	var feet: Vector3 = p_path.at(p_offset).position + p_path.front * _stand_off(p_path, p_offset)
	feet.y -= minf(line_cfg.ladder_hands, p_path.length)
	return feet

## Goes on where only a slimmer body fits, close in: ME climbs 5 cm slimmer than it
## walks, and its shafts are cut to that.
## [ME:CONFIRMED decompile script TdMove_Climb.uc StartMove]
func _place(feet: Vector3, dt: float) -> bool:
	var c = character
	var from: Vector3 = c.footing
	if super(feet, dt):
		return true
	var close: float = c.body.shape_half_width + 0.05
	var slim: float = c.body.shape_half_width - line_cfg.ladder_slimmer
	for to: Vector3 in [feet, feet + path.front * (close - _stand)]:
		if c.moves.time > _attach_time and c.body.way_is_clear(from, to, c.body.shape_height, slim):
			_stand = (to - path.at(offset).position).dot(path.front)
			c.place_footing(to)
			c.velocity = (to - from) / dt
			c.fall.reset(c.body.feet.y)
			return true
	return false

## A body's width off the ladder, or as little further as clears a wall, a truss or
## a cage that comes out past that.
func _stand_off(p_path: DfLinePath, p_offset: float) -> float:
	var close: float = character.body.shape_half_width + 0.05
	var feet: Vector3 = p_path.at(p_offset).position
	feet.y -= minf(line_cfg.ladder_hands, p_path.length)
	var off := close
	while off < line_cfg.ladder_stand_off:
		if character.fits_standing_at(feet + p_path.front * off):
			return off
		off += 0.05
	return line_cfg.ladder_stand_off if character.fits_standing_at(feet + p_path.front * line_cfg.ladder_stand_off) else close

## Where a body climbing off the top comes to stand, the nearest place first, or
## null: no deck there, or something between it and the ladder.
func _deck_behind() -> Variant:
	var c = character
	var top := path.at(path.length).position
	var back: float = c.body.shape_half_width + 0.05
	while back <= line_cfg.deck_reach:
		var at: Variant = _deck_at(top, back)
		if at != null and _is_open(path, top, at):
			if at.y - top.y <= line_cfg.deck_over_rim:
				return at
			var further: Variant = _deck_at(top, back + 2.0 * c.body.shape_half_width)
			if further != null and absf(further.y - at.y) <= c.body.max_step_height:
				return at
		back += 0.15
	return null

## Where a standing body comes to rest `back` behind the ladder, or null.
func _deck_at(top: Vector3, back: float) -> Variant:
	var c = character
	var base := top - path.front * back + Vector3.DOWN * line_cfg.deck_under
	# From lower down where there is a ceiling.
	for over: float in [line_cfg.deck_over, 0.0, -0.5]:
		var rise: float = c.body.rest_over(base, c.standing_height, line_cfg.deck_under + over)
		if is_nan(rise):
			continue
		var at := base + Vector3.UP * rise
		# Found past the ladder, which a deck level with its top would else be
		# taken for, but clear of it: the body stands there once it lets go.
		var sweeper = c.body.sweeper
		var before: int = sweeper.collision_mask
		sweeper.collision_mask = before | DfLevelLines.LADDER_LAYER
		var fits: bool = rise > 0.0 and c.fits_standing_at(at)
		sweeper.collision_mask = before
		return at if fits else null
	return null

## Whether nothing stands between the ladder and a body on the deck at `at`. Asked
## of rays from just behind the ladder: its own rails are no obstacle to it.
func _is_open(p_path: DfLinePath, top: Vector3, at: Vector3) -> bool:
	for up: float in [0.5, 1.1]:
		var from := Vector3(top.x, at.y + up, top.z) - p_path.front * 0.1
		if character.probes.buried(from) or character.body.sweeper.raycast(from, Vector3(at.x, from.y, at.z)).hit:
			return false
	return true

## Handed over by a transfer, it is on the ladder that found.
func enter(from: StringName, payload: Variant = null) -> void:
	if payload != null:
		path = payload.ladder
		offset = payload.offset
		_from_deck = false
	_past_ladders()
	super.enter(from, payload)
	_entering = _from_deck
	# On and off at the top the body is carried and reads no key.
	cue = DfCue.Kind.HELD if _entering else DfCue.Kind.NONE
	_forward_spent = _from_deck
	if _from_deck:
		_attach_time = line_cfg.deck_time
		character.sweep_look(DfCharacter.wrap_angle(DfLinePath.yaw_of(-path.front) - character.yaw), _attach_time)

func exit(to: StringName) -> void:
	character.body.sweeper.collision_mask |= DfLevelLines.LADDER_LAYER
	_entering = false
	super(to)

func _attach() -> void:
	_exit_start = null
	_exit_time = 0.0
	_stand = _stand_off(path, offset)
	# [ME:DERIVED 15 §15.12] the original's lowest step but one, where climbing down
	# ends, leaves the feet level with the ladder's foot, give or take 0.3 m. DO NOT
	# go on until the hands are there: the body then hangs under a pipe by one hand.
	var body = character.body
	var bottom: Vector3 = path.at(0.0).position + path.front * _stand
	var height := minf(line_cfg.ladder_hands, path.length)
	var floor_hit: DfShapeSweeper.Hit = body.sweeper.raycast(bottom + Vector3(0.0, 0.1, 0.0), bottom - Vector3(0.0, HOP_DOWN, 0.0))
	_to_floor = floor_hit.hit
	_bottom_offset = height
	if _to_floor and bottom.y - floor_hit.point.y <= FLOOR_UNDER:
		_bottom_offset = clampf(height + floor_hit.point.y - bottom.y, 0.0, height)
	_slide = 0.0
	_attach_time = maxf(ATTACH_TIME, (_bottom_offset - offset) / RISE_SPEED)

## Puts into `out` what a figure's hands and feet need to hold `p_path`.
func show_hold(out: DfMovePose, p_path: DfLinePath, p_offset: float) -> void:
	out.anchor = p_path.at(p_offset).position
	out.bar = DfLinePath.right_of(-p_path.front)
	out.ladder = {bottom = p_path.at(0.0).position.y, top = p_path.at(p_path.length).position.y, spacing = p_path.spacing,
		pipe = p_path.pipe, depth = p_path.depth}

func pose() -> DfMovePose:
	var front := path.front
	var v: float = character.velocity.y
	var variant := "exit" if _exit_start != null else "down" if _entering else "slide" if _slide > 0.0 else ("idle" if absf(v) < 0.05 else ("up" if v > 0.0 else "down"))
	var lip := path.at(path.length).position
	if _exit_start != null:
		lip.y = _deck.y
	var out := DfMovePose.of(variant, 0, _exit_whole if _exit_start != null else 0.0)
	out.facing = DfLinePath.yaw_of(-front)
	show_hold(out, path, offset)
	if _exit_start != null:
		out.ledge = {lip = lip, face_normal = front}
	return out

## [ME:CONFIRMED TdMove_Climb] a ladder is slid down, not climbed: with the key all
## the way down and `left` metres to go, half of gravity takes the body.
func _slide_speed(left: float, dt: float) -> float:
	var held := _push() < -0.95
	if _slide <= 0.0:
		return line_cfg.climb_speed if held and _climbing() and left > line_cfg.slide_from else 0.0
	var v := _slide + (line_cfg.slide_accel if held else -line_cfg.slide_brake) * dt
	v = minf(v, sqrt(2.0 * line_cfg.slide_brake * maxf(left, 0.0)))
	return v if v > line_cfg.climb_speed else 0.0

## The body `share` of the way between the ladder and its deck, on one curve that
## goes up and down at `out`, clear of the deck's edge, and level over it. Placed,
## not swept: the way was asked before it began, and the rails stand beside it.
func _carry(from: Vector3, to: Vector3, out: Vector3, share: float, dt: float) -> void:
	var c = character
	var t := clampf(share, 0.0, 1.0)
	t = t * t * (3.0 - 2.0 * t)
	var over := Vector3(out.x, maxf(from.y, to.y), out.z)
	var feet := from.lerp(over, t).lerp(over.lerp(to, t), t)
	c.velocity = (feet - c.footing) / dt
	c.place_footing(feet)
	c.fall.reset(c.body.feet.y)

func tick(dt: float) -> StringName:
	var c = character
	var front := path.front
	var jump: bool = c.consume_buffered_jump()
	if _exit_start != null:
		_exit_time += dt
		_carry(_exit_start, _deck, _exit_start, _exit_time / _exit_whole, dt)
		if _exit_time < _exit_whole:
			return &""
		c.velocity = c.wish_direction() * _grip.mantle_exit_speed
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if _entering:
		var hang := _footing_on(path, offset)
		_carry(_entry, hang, hang, c.moves.time / _attach_time, dt)
		_entering = c.moves.time < _attach_time
		if not _entering:
			cue = DfCue.Kind.NONE
		return &""
	_forward_spent = _forward_spent and c.input.move.y > 0.1
	if c.consume_down():
		return _release(front * 1.0, false)
	if jump:
		var other := try_offers([MoveNames.GRAB_TRANSFER])
		if other != &"":
			return other
	if jump and can_enter(MoveNames.JUMP) and _turned() > deg_to_rad(_grip.jump_angle_deg):
		return _release(_grip.jump_velocity(c.forward, c.pitch), false)
	var speed: float = _push() * line_cfg.climb_speed if _climbing() else 0.0
	if not _climbing():
		_grip.look_behind(c, DfLinePath.yaw_of(-front))
	var low := _bottom_offset
	_slide = _slide_speed(offset - low, dt)
	if _slide > 0.0:
		speed = -_slide
	offset = clampf(offset + speed * dt, low, path.length)
	var feet: Vector3 = path.at(offset).position + front * _stand
	feet.y -= minf(line_cfg.ladder_hands, path.length)
	if not _place(feet, dt):
		return MoveNames.FALLING
	# In the air it holds on, as the original does: only the down key lets go.
	if speed < 0.0 and offset == low and _to_floor:
		return MoveNames.WALKING if c.body.probe_floor(true) else MoveNames.FALLING
	if speed > 0.0 and offset == path.length and c.moves.time >= ATTACH_TIME:
		var deck: Variant = _deck_behind()
		if deck != null:
			_deck = deck
			_exit_start = feet
			_exit_time = 0.0
			_exit_whole = line_cfg.deck_time
			cue = DfCue.Kind.HELD
	return &""
