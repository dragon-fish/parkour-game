class_name DfMoveMachine
extends RefCounted

# dfgk moves/move.ts MoveMachine: holds the registered moves and runs the
# current one -- the cooldown gate, the offers, and what every transition does
# whichever moves it is between.

## name -> Array of registered moves of that name, the last one in use.
var _moves := {}
var _cooldowns := {}
## Seconds since each move last let go of the body.
var _exited := {}
var _off := {}
var _claims := {}
var _current: DfMove = null
var _carried: Dictionary = {}
var _character
## Seconds the current move has been running.
var time := 0.0
## Set by a move that hands over before it has moved the body: the move it hands to
## runs in what is left of this tick, all of it. See DfMove.jump_now().
var unspent := false
## Called with (from, to) after every switch, in switch order.
var on_changed: Callable = Callable()

func _init(p_character) -> void:
	_character = p_character

## Adds `move`, or replaces the move of its name. The returned Callable takes it
## out again and puts back what it replaced. A move that has the body when it is
## taken out finishes first.
func register(move: DfMove) -> Callable:
	var stack: Array = _moves.get(move.name, [])
	stack.append(move)
	_moves[move.name] = stack
	return func() -> void:
		var i := stack.find(move)
		if i < 0:
			return
		if stack.size() == 1 and (move.name == MoveNames.WALKING or move.name == MoveNames.FALLING):
			push_error("Cannot remove %s" % move.name)
			return
		stack.remove_at(i)
		if stack.is_empty():
			_moves.erase(move.name)

## Lets go of every move. The moves hold the character and the character holds
## this machine: without this the lot is a cycle no reference count frees.
func dispose() -> void:
	_moves.clear()
	_claims.clear()
	_current = null
	_carried = {}
	on_changed = Callable()
	_character = null

func has(name: StringName) -> bool:
	return _moves.has(name)

## The move in use under `name`, or null.
func registered(name: StringName) -> DfMove:
	return _top(name)

var names: Array:
	get:
		return _moves.keys()

func _top(name: StringName) -> DfMove:
	var stack: Array = _moves.get(name, [])
	return stack[stack.size() - 1] if not stack.is_empty() else null

## The current move's reach of the view, or null.
var look_limits: DfLookLimits:
	get:
		return _current.look_limits() if _current != null else null

## The current move's pose, for presentation.
var pose: DfMovePose:
	get:
		return _current.pose() if _current != null else DfMove.no_pose()

## What the current move has the player told.
var cue: DfCue.Kind:
	get:
		return _current.cue if _current != null else DfCue.Kind.NONE

var current_name: StringName:
	get:
		return _current.name if _current != null else &""

var current_group: StringName:
	get:
		return _current.group if _current != null else &""

## The current move, for what the character does to it; null before start().
var current: DfMove:
	get:
		return _current

var collides: bool:
	get:
		return _current.collides() if _current != null else true

## Whether the body counts as on the ground: what the current move last declared.
var grounded: bool:
	get:
		return _character.grounded

## PKG: registered, and its re-entry cooldown is not running.
func can_enter(name: StringName) -> bool:
	return _moves.has(name) and not _cooldowns.has(name) and not _off.has(name)

## Has `name` offered the body on EVERY tick, ahead of whatever move has it. For
## a move the WORLD puts the body in rather than a press: water that is deep
## enough is swum in, whatever the body was doing. The move's offer() is the
## whole condition, and is handed the current move so it can refuse to take the
## body off a path or off a ledge. Returns the release.
##
## DO NOT claim for a move a key starts: those are offered by the move that has
## the body, in the order DfAffordances gives.
func claim(name: StringName) -> Callable:
	var owners: Dictionary = _claims.get(name, {})
	var owner := RefCounted.new()
	owners[owner] = true
	_claims[name] = owners
	return func() -> void:
		if owners.erase(owner) and owners.is_empty():
			_claims.erase(name)

## Takes an ability away until enable(): the move stays registered and is simply
## never entered, by offer or by name. What a level's trigger, a story beat or a
## character that has not learnt it yet calls. A move that has the body when it
## is disabled finishes; it is not thrown out.
##
## Walking and Falling cannot be disabled: every move hands back to one of them,
## and without them the machine has nowhere to go.
func disable(name: StringName, owner: Variant = null) -> void:
	if name == MoveNames.WALKING or name == MoveNames.FALLING:
		push_error("\"%s\" cannot be disabled: the machine has nowhere else to go" % name)
		return
	var owners: Dictionary = _off.get(name, {})
	owners[self if owner == null else owner] = true
	_off[name] = owners

func enable(name: StringName, owner: Variant = null) -> void:
	var owners: Dictionary = _off.get(name, {})
	if owners.erase(self if owner == null else owner) and owners.is_empty():
		_off.erase(name)

## The abilities taken away just now.
var disabled: Array:
	get:
		return _off.keys()

## Seconds since `name` last let go of the body; INF if it never had it.
func since_exit(name: StringName) -> float:
	return _exited.get(name, INF)

## Seconds before `name` can be entered again; 0 when it can.
func cooldown_left(name: StringName) -> float:
	return _cooldowns.get(name, 0.0)

## Offers the body to `name` on behalf of `from`. A move that is not registered
## is simply not there to ask; one that is cooling down is not asked.
func offer(name: StringName, from: DfMove) -> bool:
	var move := _top(name)
	if move == null or move == from:
		return false
	var t = _character.telemetry
	if _off.has(name):
		t.note_offer(name, "disabled")
		return false
	if _cooldowns.has(name):
		t.note_offer(name, "cooling down, %.2f s" % float(_cooldowns[name]))
		return false
	t.note_offer(name, "refused")
	if not move.offer(from):
		return false
	t.note_offer(name, "")
	return true

## Keeps `payload` for the enter() of `name`, if that is what the current move
## switches to this tick.
func carry(name: StringName, payload: Variant) -> void:
	_carried = {name = name, payload = payload}

## Puts the body in `name` from nowhere: no cooldown is armed and none survives.
func start(name: StringName) -> void:
	_cooldowns.clear()
	_carried = {}
	_switch_to(name, false)

## An external lift interrupts the grounded move without clearing re-entry
## cooldowns.
func lift_off() -> void:
	if not _character.grounded or _character.noclip:
		return
	_carried = {}
	_switch_to(MoveNames.FALLING, true)

## Takes the body from whatever has it and gives it to `name`: a blow, which
## nothing the body is doing may decline. False when `name` cannot be entered or
## already has the body.
func force(name: StringName, payload: Variant = null) -> bool:
	if _character.noclip or _current == null or _current.name == name or not can_enter(name):
		return false
	var held_off := not _current.collides()
	_carried = {}
	_switch_to(name, true, payload)
	# A move that carries the body along a path may have it inside something.
	if held_off:
		_character.body.resolve_penetration()
	return true

func tick(dt: float) -> void:
	if _current == null:
		push_error("DfMoveMachine.tick() before start()")
		return
	for name: StringName in _cooldowns.keys():
		var left: float = _cooldowns[name]
		if left - dt <= 0.0:
			_cooldowns.erase(name)
		else:
			_cooldowns[name] = left - dt
	for name: StringName in _exited.keys():
		_exited[name] = float(_exited[name]) + dt
	time += dt
	unspent = false
	var next := _claimed()
	if next == &"":
		next = _current.preempt()
	if next == &"":
		next = _current.tick(dt)
	if _hand_over(next) and unspent:
		unspent = false
		time = dt
		_hand_over(_current.tick(dt))

## Switches to `next`, what a tick returned; false when the current move keeps the body.
func _hand_over(next: StringName) -> bool:
	var carried := _carried
	_carried = {}
	if next == &"" or next == _current.name:
		return false
	if not _moves.has(next):
		push_error("move \"%s\" is not registered" % next)
		return false
	# PKG: a move still cooling down, or disabled, is not entered and the intent
	# is dropped, not redirected: the current move keeps the body.
	if _cooldowns.has(next) or _off.has(next):
		return false
	_switch_to(next, true, carried.payload if carried.get("name") == next else null)
	return true

func _claimed() -> StringName:
	for name: StringName in _claims.keys():
		if name != _current.name and offer(name, _current):
			return name
	return &""

func _switch_to(name: StringName, arm: bool, payload: Variant = null) -> void:
	var next := _top(name)
	if next == null:
		push_error("move \"%s\" is not registered" % name)
		return
	var c = _character
	var leaving := _current
	var from: StringName = leaving.name if leaving != null else &""
	if leaving != null:
		leaving.exit(name)
		leaving.holding = null
		_exited[from] = 0.0
		var cooldown := leaving.redo_cooldown() if arm else 0.0
		if cooldown > 0.0:
			_cooldowns[from] = cooldown
		if arm and leaving.cfg.fall_counts_from_exit:
			c.fall.reset(c.body.feet.y)
	if not next.keeps_centred_body and c.posture.tucked:
		c.posture.stand()
	_current = next
	time = 0.0
	c.set_grounded(next.enters_grounded)
	next.enter(from, payload)
	# PKG: the flight a back landing was armed for ended some other way. After
	# enter(): the turn that arms it is itself a flight.
	if c.back_landing_pending and not next.in_flight and name != MoveNames.LAY_ON_GROUND:
		c.back_landing_pending = false
	if on_changed.is_valid():
		on_changed.call(from, name)
