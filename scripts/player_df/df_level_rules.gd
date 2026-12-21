class_name DfLevelRules
extends RefCounted

# dfgk packages/parkour/src/level-rules.ts, the half that belongs to the body:
# one life's health, its regeneration, and what a landing costs. Tick it right
# after the character.
#
# The level's half -- trigger zones, checkpoints, respawn points, lethal and
# damage volumes -- is this project's Arena and its volumes, which reach the
# player through the shared contract (take_damage(), die_in_volume(),
# touch_checkpoint()). dfgk's water exemption belongs to the swim mod, which is
# out of scope, and is not ported.
#
# Causes are the contract's (PlayerContract.CAUSE_*).

## dfgk's EPSILON: Havok solves in single precision, and a foot on a zero-height
## floor can be slightly below zero; Jolt is single precision too.
const EPSILON := 1e-4
## dfgk: what a hard landing that is not fatal takes.
const HARD_LANDING_DAMAGE := 15.0
## dfgk: seconds after a hit before health comes back, and how fast it does.
const REGEN_DELAY := 5.0
const REGEN_RATE := 20.0

var max_health := 100.0
var hp := 100.0
## The last cause that hurt, or -1.
var last_cause := -1
## Called with (amount, cause, impulse) on every blow that lands.
var on_damage: Callable = Callable()

var _character: DfCharacter
var _regen_delay := 0.0

func _init(character: DfCharacter) -> void:
	_character = character
	character.landed_listeners.append(_land)

var dead: bool:
	get:
		return hp <= 0.0

func damage(amount: float, cause: int = PlayerContract.CAUSE_HAZARD, impulse: Vector3 = Vector3.ZERO) -> void:
	if dead or _character.noclip or amount <= 0.0:
		return
	hp = maxf(0.0, hp - amount)
	last_cause = cause
	_regen_delay = REGEN_DELAY
	if on_damage.is_valid():
		on_damage.call(amount, cause, impulse)

func kill() -> void:
	damage(hp, PlayerContract.CAUSE_VOLUME)

func _land(height: float, rolled: bool) -> void:
	var c := _character
	var cfg := c.config.landing
	if c.last_landing_soft:
		return
	var fatal := c.moves.current_name == MoveNames.FALL_UNCONTROLLED or height + EPSILON >= cfg.uncontrolled_height
	if not fatal and (rolled or height + EPSILON < cfg.hard_height):
		return
	if fatal:
		damage(hp, PlayerContract.CAUSE_FALL)
	else:
		damage(HARD_LANDING_DAMAGE, PlayerContract.CAUSE_HARD_LANDING)

func tick(dt: float) -> void:
	if dead or _character.noclip:
		return
	hp = minf(max_health, hp + maxf(0.0, dt - _regen_delay) * REGEN_RATE)
	_regen_delay = maxf(0.0, _regen_delay - dt)

## A new life: full health, nothing owed.
func reset() -> void:
	hp = max_health
	last_cause = -1
	_regen_delay = 0.0
