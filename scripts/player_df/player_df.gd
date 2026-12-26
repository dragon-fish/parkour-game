class_name PlayerDf
extends CharacterBody3D

# The df player: a port of dfish-game-kit's parkour character, kept apart from
# the ME player (scripts/player/) and never importing from it -- see
# scripts/player_df/README.md for the folder layout and what it may reuse.
#
# This node is the SHARED CONTRACT (scripts/player_shared/player_contract.gd)
# and the wiring between the parts: DfCharacter (the simulation), DfLevelRules
# (health and what a landing costs), DfViewRig and DfEye (the camera, which
# also drives the figure's frame). It ticks them in the order dfgk's engine Player.tick() does, once per
# physics frame at 60 Hz: the character, then the rules, then the view rig.
# Nothing here moves the body: DfKinematicBody's own sweeps do, and this node
# only mirrors where it ended up. DO NOT call move_and_slide() or
# move_and_collide() on it.
#
# THE ORIGIN IS THE BODY'S CENTRE STANDING, as the contract requires: the
# character's footing (the floor under the soles) plus half the standing
# height, whatever height a move has shrunk the body to. dfgk measures from the
# feet; every conversion happens in _feet_of() and _sync(), nowhere else.
#
# A LEVEL THAT MOVES THIS NODE moves the body with it. A teleport is followed
# by respawn_reset() or reset_to_walking(), which put the body there afresh; a
# lift or a wrap that only shifts global_position is carried over at the start
# of the next tick (_take_external_shift()).

signal move_changed(from: StringName, to: StringName)
signal died
signal died_from_fall

## What a lethal volume takes off: a blow no body survives.
const LETHAL_VOLUME_DAMAGE := 1000.0
## The flash of a hazard whose status names no tint of its own (the electric
## fence's is blue, its alpha its strength), and the seconds it takes to fade:
## the ME player's own.
const HAZARD_TINT := Color(0.6, 0.0, 0.0)
const HAZARD_FADE_S := 0.6
## A hard landing's red, and its blur: in, held, and out again, seconds.
## [ME:CONFIRMED DefaultHudEffects.ini TdHudEffect_FallDamage]
const FALL_FADE_S := 0.87
const FALL_BLUR_IN_S := 0.2
const FALL_BLUR_HOLD_S := 0.12
const FALL_BLUR_OUT_S := 0.75
## Dials: the red's alpha, and the blur at its strongest.
const FALL_TINT := Color(0.6, 0.0, 0.0, 0.6)
const FALL_BLUR := 0.6
## [PKG FallUncontrolledConfig.blur_scale] The blur of a fall out of control at the
## terminal velocity, less in proportion below it; and how fast it may change, 1/s:
## control is lost well into the fall, and its blur would cut in.
const PLUNGE_BLUR := 0.6
const PLUNGE_BLUR_RATE := 1.0
## The picture is the health bar: anything lost shows, in proportion, with no
## threshold but the alarm's below. [ME:CONFIRMED MirrorsEdge.exe HudEffectManager: on below 100
## health, its material given Health * 0.01] How much of each at no health is a
## dial: the original's is inside the material.
const WOUNDED_DESATURATION := 0.8
const WOUNDED_EDGE := 0.25
const WOUNDED_EDGE_COLOR := Color(0.6, 0.0, 0.0)
## How far in the red reaches, ScreenEffects.vignette_width: the rim only. DO NOT
## widen it to make the warning stronger, it then covers what is being run at.
const WOUNDED_EDGE_WIDTH := 0.3
## Dials: from this share of health down the red edge beats like a heart, a
## warning: seconds from one beat to the next, how much it adds to the edge at
## its brightest, the share of that it rests at, and the seconds it takes to come
## in and to go.
const ALARM_AT := 0.3
const ALARM_BEAT_S := 1.0
const ALARM_EDGE := 0.35
const ALARM_LOW := 0.2
## A beat is two thumps and a rest: when the second comes, how strong it is, and
## the seconds a thump takes to rise and to fall away. DO NOT even them out into
## one wave: it then reads as a lamp, not a heart.
const ALARM_SECOND_AT := 0.27
const ALARM_SECOND := 0.7
const ALARM_RISE_S := 0.06
const ALARM_FALL_S := 0.11
const ALARM_IN_S := 0.6
const ALARM_OUT_S := 1.2
const ALARM_COLOR := Color(0.75, 0.0, 0.0)
## Dials: from there to no health the picture itself gives out, on a square: the
## last of its colour goes, it dims, and its contrast steepens.
const FAILING_DESATURATION := 0.95
const FAILING_BRIGHTNESS := 0.75
const FAILING_CONTRAST := 2.1

## Render layers the body is on in only one view, the same convention the ME
## camera uses (layer 2 first person only, layer 3 third person only), so a
## mirror or a shadow pass treats both players alike.
const FIRST_PERSON_BODY_LAYERS := 2
const THIRD_PERSON_BODY_LAYERS := 4

## No cold tint: dfgk has no such dial, and its sandbox is lit neutrally.
const AMBIENT_COLD_STRENGTH := 0.0

## The ME player's BodyProfile, held untyped: which model to wear is the
## level's choice, and this player does not read the ME mount tuning in it.
@export var body_profile: Resource

@onready var _view: DfEye = $View
@onready var _camera: Camera3D = $View/Camera3D
@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var screen_effects: ScreenEffects = $ScreenEffects
@onready var toast: Toast = $Toast
@onready var subtitle: Subtitle = $Subtitle

## dfgk's config, all of it: the body, the speed model, every move's numbers.
var config := DfTraversalConfig.new()
var character: DfCharacter = null
var rules: DfLevelRules = null
var view_rig: DfViewRig = null
var sweeper: DfShapeSweeper = null
## The body drawn for the character (DfFigure), or null with no body profile.
var figure: DfFigure = null

var grounded: bool = false
var active_checkpoint: Checkpoint = null

## PKG noclip, the character's own.
var noclip: bool:
	get:
		return character != null and character.noclip
	set(value):
		if character != null and value != character.noclip:
			toggle_noclip()

## Polls the source handed in, or an empty input while input is locked. For
## JUMP_MUTE_TICKS after that the jump key is still not passed on: it is also what
## skips a scene, and the body would jump on the spot at the end of every one.
const JUMP_MUTE_TICKS := 20
class _Gate:
	extends DfInputSource
	var source: DfInputSource = DfScriptedInputSource.new()
	var locked := false:
		set(value):
			if locked and not value:
				_mute = JUMP_MUTE_TICKS
			locked = value
	var _mute := 0
	func poll() -> DfMoveInput:
		var input := source.poll()
		if locked:
			return DfMoveInput.new()
		if _mute > 0:
			_mute -= 1
			input.jump_pressed = false
			input.jump_held = false
		return input
	func pending_look() -> Vector2:
		return Vector2.ZERO if locked else source.pending_look()

var _gate := _Gate.new()
var _keyboard: DfKeyboardInputSource = null
var _dying := false
## The STAGGER the next tick takes, or null, and how strong its flash still is.
var _hazard: StatusSpec = null
var _hazard_source: Object = null
## A script has knocked the body down: taken on the next tick.
var _knocked_down := false
var _flash := 0.0
var _flash_fade := HAZARD_FADE_S
## Seconds since a fall last hurt, landed or caught by the hands; INF when its
## blur is over. And the seconds that blur takes to go.
var _fall_blur := INF
var _fall_blur_out := FALL_BLUR_OUT_S
## Whether the hands were still held by a hard catch.
var _caught_hard := false
var _plunge_blur := 0.0
## The blur all of these come to.
var _haze := 0.0
var _wound_shown := 0.0
## Seconds the alarm has been flickering, and how far it has come in, 0..1.
var _alarm := 0.0
var _alarm_shown := 0.0
## The beam's lean the picture is darkened for, a share of the full one, 0 to 1.
var _fear := 0.0
var _fear_time := 0.0
var _death_announced := false
## Seconds since the body died; zero alive. The death camera and grade read it.
var death_time := 0.0
var _shape := CylinderShape3D.new()
var _synced_position := Vector3.INF
## What the figure's feet and hands find in the level, once it is mounted.
var _figure_ground: DfFigureGround = null
## The lines mod, once setup_for_level() has installed it.
var lines: DfLines = null
## What DfLines reads: refilled in place by refresh_level_lines().
var _level_lines: Array = []
## ME InterestLine node -> the record made from it (DfLevelLines.read()).
var _line_records := {}
## Taking the lines mod off again (DfCharacter.on_reset()'s undo).
var _lines_reset_off: Callable = Callable()
## The F1 panel and the debug aids (DfDebugTools), once setup_for_level() made them.
var debug_tools: DfDebugTools = null
## dfgk session.ragdollDeath (F1 「死亡布娃娃」): a death leaves a ragdoll; off,
## the body falls as its death clips play it, pushed by a killing blow.
var ragdoll_death := true
## dfgk session.physicalDeath: this life's death ragdoll, from the death to
## the respawn. Its `corpse` exists once the doll has the body.
var death_ragdoll: DfDeathRagdoll = null
var _death_started := false
var _ragdoll_model: DfRagdollModel = null

## The camera and the figure's frame (DfEye).
var view: DfEye:
	get:
		return _view

func _ready() -> void:
	add_to_group(PlayerContract.GROUP)
	# This instance's own shape: the scene's is shared by every instance, and
	# the body changes height.
	_shape.radius = config.body.half_width
	_shape.height = config.body.height
	_collision.shape = _shape
	sweeper = DfShapeSweeper.new(get_world_3d())
	sweeper.exclude = [get_rid()]
	sweeper.collision_mask = collision_mask | DfLevelLines.LADDER_LAYER
	character = DfCharacter.new(sweeper, config, _gate)
	character.on_move_changed = _on_move_changed
	rules = DfLevelRules.new(character)
	rules.on_damage = _on_damage
	view_rig = DfViewRig.new(character)
	_view.attach(self)
	# The body goes where this node was put, but the node itself is left where
	# it is until the first tick: whoever is placing it (PlayerSwap, a level)
	# may read its transform back before then.
	character.teleport(_feet_of(global_position), rotation.y)
	_synced_position = global_position

# --- contract: level lifecycle ---------------------------------------------

## The ME preset is not read: this player runs dfgk's rules, not ME's.
func setup_for_level(_me_config: Resource) -> void:
	_keyboard = DfKeyboardInputSource.new()
	_gate.source = _keyboard
	apply_settings(SettingsStore.load_settings())
	# A headless run (the tests) starts from the defaults: the chase view changes
	# what some moves do, and a preference saved by play must not.
	if DisplayServer.get_name() != "headless":
		_view.restore_framing()
	# The panel's move switches name the parkour moves, not the lines mod's
	# (dfgk lists them before its mods are plugged).
	var move_names := character.moves.names.duplicate()
	refresh_level_lines()
	_mount_figure()
	_place_here()
	if debug_tools == null:
		debug_tools = DfDebugTools.new(self)
		# Same rule as the framing above: a headless run neither reads nor
		# writes what play kept.
		debug_tools.dials.keep = DisplayServer.get_name() != "headless"
		add_child(debug_tools)
		DfPanelDials.register(self, debug_tools, move_names)

## The lines mod (DfLines), on as dfgk's sandbox has it: installed on the first
## call, and the level's lines read again on every call. A level that changes
## which lines are in the world calls this, as dfgk's mod rereads them on
## level/changed.
func refresh_level_lines() -> void:
	if character == null:
		return
	_level_lines.clear()
	_level_lines.append_array(DfLevelLines.read(get_tree(), _line_records))
	if lines == null:
		lines = DfLines.install(character, _level_lines)
		_lines_reset_off = character.on_reset(lines.reset)
	else:
		lines.refresh()
	if _figure_ground != null:
		_figure_ground.mark_dirty()

## Whether the lines mod is on: dfgk's "mod: lines" switch. Off takes its moves
## away (one that has the body finishes first); on puts them back, the level's
## lines read again.
var lines_installed: bool:
	get:
		return lines != null

func set_lines_installed(on: bool) -> void:
	if on == (lines != null):
		return
	if on:
		refresh_level_lines()
		return
	lines.uninstall()
	_lines_reset_off.call()
	lines = null

## Forgets every key held: keys let go of while this node took no input.
func reset_input() -> void:
	if _keyboard != null:
		_keyboard.reset()

## Drives the body from `source` instead of the keyboard: tests and the parity
## harness.
func use_input_source(source: DfInputSource) -> void:
	_keyboard = null
	_gate.source = source

func respawn_reset() -> void:
	clear_death()
	rules.reset()
	_death_announced = false
	death_time = 0.0
	_hazard = null
	_knocked_down = false
	_hazard_source = null
	_flash = 0.0
	_fall_blur = INF
	_caught_hard = false
	_plunge_blur = 0.0
	# The picture too: _show_falls() clears only a blur it still counts.
	_haze = 0.0
	screen_effects.set_blur(0.0)
	_view.reset()
	_place_here()

func reset_to_walking() -> void:
	_place_here()

## The fall is measured afresh from the body centre at `world_y`.
func reset_fall_height(world_y: float) -> void:
	if character != null:
		character.fall.reset(world_y - standing_height() * 0.5)

func stop_ragdoll() -> void:
	clear_death()

## A doll's pelvis while one has the body.
func body_world_position() -> Vector3:
	if death_ragdoll != null and death_ragdoll.corpse != null:
		return death_ragdoll.corpse.bodies[0].global_position
	return global_position

## The viewing preference: the chase view, or the eye. Not saved: a level
## that starts in third person does not choose for the next one.
func set_third_person(on: bool) -> void:
	_view.chase = on
	_view.framing.on = on

func set_dying(dying: bool) -> void:
	_dying = dying

func toggle_noclip() -> void:
	if character == null:
		return
	character.toggle_noclip()
	_sync()

# --- contract: body ------------------------------------------------------------

func standing_height() -> float:
	return config.body.height

func current_capsule_height() -> float:
	return character.body.shape_height if character != null else config.body.height

func horizontal_speed() -> float:
	return character.horizontal_speed if character != null else 0.0

# --- contract: moves -----------------------------------------------------------

func current_move_name() -> StringName:
	return character.moves.current_name if character != null else &""

## A move carrying the body along a path of its own lets go of the world.
func current_move_holds_world_path() -> bool:
	return character != null and not character.moves.collides

func _on_move_changed(from: StringName, to: StringName) -> void:
	move_changed.emit(from, to)
	_view.nod.on_move_changed(from, to)

# --- contract: input -----------------------------------------------------------

func lock_input() -> void:
	_gate.locked = true

func unlock_input() -> void:
	_gate.locked = false

func is_input_locked() -> bool:
	return _gate.locked

func is_acting() -> bool:
	if character == null or is_input_locked():
		return false
	var input := character.input
	return input.move != Vector2.ZERO or input.jump_pressed or input.crouch_pressed or input.turn_pressed

## Mouse travel the next tick has not taken yet, pixels. For the eye.
func pending_look() -> Vector2:
	return _gate.pending_look()

## The turn input while dead, taken from the source whether or not input is
## locked, so it cannot turn the next life or the next camera. The death camera
## decides whether it turns anything.
func dead_look() -> Vector2:
	return _gate.source.poll().look

## Where the view looks on a frame `alpha` of the way between the last two
## ticks, [yaw, pitch]: the eye and the figure both draw from this.
func frame_look(alpha: float) -> PackedFloat64Array:
	var pending := Vector2.ZERO if rules.dead or is_input_locked() else pending_look()
	return view_rig.direction(pending, alpha)

# --- contract: health and death ----------------------------------------------

func current_hp() -> float:
	return rules.hp if rules != null else 0.0

func reset_health() -> void:
	rules.reset()
	_death_announced = false
	death_time = 0.0

func take_damage(amount: float, cause: int, impulse: Vector3 = Vector3.ZERO) -> bool:
	if rules == null or rules.dead:
		return false
	rules.damage(amount, cause, impulse)
	return rules.dead

# --- contract: volume statuses --------------------------------------------------

## A ModifierVolume's status. STAGGER, barbed wire's and the electric fence's,
## is played only for a body walking in: a renewal is the body still inside,
## which pain_pop() answers. KNOCKDOWN, the original's SeqAct_TdFallOnBack, puts
## the body on its back. Kept for the next tick: the volume reports from inside
## the physics step.
func apply_status(spec: StatusSpec, source: Object, _priority: int, fresh_contact: bool = false) -> void:
	if spec == null or not fresh_contact:
		return
	if spec.effect == Status.Effect.STAGGER:
		_hazard = spec
		_hazard_source = source
	elif spec.effect == Status.Effect.KNOCKDOWN:
		_knocked_down = true

func remove_status(_effect: int, _subject: StringName) -> void:
	pass

## A pain-causing volume's clock with the body still inside: it hurts again,
## and does not stumble again.
func pain_pop(source: Object) -> void:
	for spec: StatusSpec in source.apply:
		if spec != null and spec.effect == Status.Effect.STAGGER:
			_hurt_by(spec)

func _take_knockdown() -> void:
	if not _knocked_down:
		return
	_knocked_down = false
	if not rules.dead and not noclip and current_move_name() != MoveNames.LAY_ON_GROUND:
		character.moves.force(MoveNames.LAY_ON_GROUND)

func _take_hazard() -> void:
	var spec := _hazard
	var source := _hazard_source
	_hazard = null
	_hazard_source = null
	if spec == null or rules.dead or noclip or current_move_name() in [MoveNames.STUMBLE, MoveNames.FALL_UNCONTROLLED]:
		return
	_hurt_by(spec)
	if rules.dead or not spec.knocks:
		return
	# Off the face of what hurt it. DO NOT take the view or the way of travel
	# where there is a face: run at a slant into a fence, the body is then driven
	# along the wire and not off it. Over the top of one, back the way it came.
	var away := DfHazardSide.away_from(source, character.body.position)
	if away == Vector3.ZERO:
		var travel := Vector3(character.velocity.x, 0.0, character.velocity.z)
		away = -travel.normalized() if travel.length() > 0.5 else -character.forward
	character.moves.force(MoveNames.STUMBLE, away)

func _hurt_by(spec: StatusSpec) -> void:
	if rules.dead or noclip:
		return
	take_damage(spec.amount, PlayerContract.CAUSE_HAZARD)
	_flash = 1.0
	_flash_fade = HAZARD_FADE_S
	screen_effects.set_tint(spec.tint if spec.tint.a > 0.0 else HAZARD_TINT, _flash)

## Leaves the tint alone once dead: the death sequence draws with it.
func _fade_flash(delta: float) -> void:
	if _flash <= 0.0 or rules.dead or _dying:
		return
	_flash = maxf(_flash - delta / _flash_fade, 0.0)
	screen_effects.set_tint(screen_effects.tint_color(), _flash)

## One thump of the heart, 0 to 1, `t` seconds after it starts: up at once, away slower.
static func _thump(t: float) -> float:
	if t <= 0.0:
		return 0.0
	return smoothstep(0.0, 1.0, t / ALARM_RISE_S) if t < ALARM_RISE_S else exp(-(t - ALARM_RISE_S) / ALARM_FALL_S)

## How much a fall blurs the picture. Dead, it is the death camera's to add.
func fall_blur() -> float:
	return _haze

## The red and the blur of a fall that hurt.
func _ache(red_s: float, blur_out_s: float) -> void:
	_flash = 1.0
	_flash_fade = red_s
	_fall_blur = 0.0
	_fall_blur_out = blur_out_s
	screen_effects.set_tint(FALL_TINT, _flash)

func _show_falls(delta: float) -> void:
	# [PKG HardCatch] A catch as hard as a hard landing hurts as one, for as long
	# as the hands answer to nothing.
	var held: float = character.moves.registered(MoveNames.GRAB).stunned() if character.moves.has(MoveNames.GRAB) else 0.0
	if held > 0.0 and not _caught_hard:
		_ache(held, held - FALL_BLUR_IN_S - FALL_BLUR_HOLD_S)
	_caught_hard = held > 0.0
	var plunge := 0.0
	if current_move_name() == MoveNames.FALL_UNCONTROLLED:
		plunge = PLUNGE_BLUR * clampf(-character.velocity.y / character.config.air.terminal_velocity, 0.0, 1.0)
	_plunge_blur = move_toward(_plunge_blur, plunge, delta * PLUNGE_BLUR_RATE)
	var haze := _plunge_blur
	if _fall_blur < INF:
		_fall_blur += delta
		var out := (_fall_blur - FALL_BLUR_IN_S - FALL_BLUR_HOLD_S) / _fall_blur_out
		haze = maxf(haze, FALL_BLUR * clampf(minf(_fall_blur / FALL_BLUR_IN_S, 1.0 - out), 0.0, 1.0))
		if out >= 1.0:
			_fall_blur = INF
	# Once more as it ends, to leave the picture sharp.
	if haze > 0.0 or _haze > 0.0:
		screen_effects.set_blur(haze)
	_haze = haze

## The dark closes in the further a beam leans the body.
func _show_fear(delta: float) -> void:
	var wanted := 0.0 if rules.dead or _dying else absf(DfBeamView.share(character.moves.pose.lean))
	if wanted == 0.0 and _fear == 0.0:
		_fear_time = 0.0
		return
	_fear_time += delta
	_fear += (wanted - _fear) * (1.0 - exp(-delta / maxf(DfBeamView.FEAR_EASE, 1e-3)))
	if wanted == 0.0 and _fear < 0.005:
		_fear = 0.0
	DfBeamView.show_fear(screen_effects, _fear, _fear_time)

## The blur of a fall and the picture of the health left. Silent once dead, as
## _fade_flash().
func _show_wounds(delta: float) -> void:
	if rules.dead or _dying:
		_fall_blur = INF
		_plunge_blur = 0.0
		_haze = move_toward(_haze, 0.0, delta * PLUNGE_BLUR_RATE)
		_wound_shown = 0.0
		_alarm = 0.0
		_alarm_shown = 0.0
		return
	_show_falls(delta)
	var lost := 1.0 - clampf(rules.hp / rules.max_health, 0.0, 1.0)
	var left := 1.0 - lost
	var alarmed := left <= ALARM_AT + 1e-4
	if lost == _wound_shown and not alarmed and _alarm_shown == 0.0:
		return
	# Eased on, so a blow drains the picture instead of cutting it.
	_wound_shown = move_toward(_wound_shown, lost, delta * 2.0)
	# Of the health shown, not the health left, so it comes and goes with the rest.
	var failing := pow(clampf(1.0 - (1.0 - _wound_shown) / ALARM_AT, 0.0, 1.0), 2.0)
	screen_effects.set_desaturation(lerpf(WOUNDED_DESATURATION * _wound_shown, FAILING_DESATURATION, failing))
	screen_effects.set_grade(lerpf(1.0, FAILING_BRIGHTNESS, failing), lerpf(1.0, FAILING_CONTRAST, failing))
	_alarm_shown = move_toward(_alarm_shown, 1.0 if alarmed else 0.0, delta / (ALARM_IN_S if alarmed else ALARM_OUT_S))
	_alarm = _alarm + delta if _alarm_shown > 0.0 else 0.0
	var beat := fmod(_alarm, ALARM_BEAT_S)
	var flicker := lerpf(ALARM_LOW, 1.0, maxf(_thump(beat), ALARM_SECOND * _thump(beat - ALARM_SECOND_AT)))
	var eased := smoothstep(0.0, 1.0, _alarm_shown)
	screen_effects.set_vignette(WOUNDED_EDGE_COLOR.lerp(ALARM_COLOR, eased),
		WOUNDED_EDGE * _wound_shown + ALARM_EDGE * flicker * eased, WOUNDED_EDGE_WIDTH)

## dfgk Player.strike(): takes `amount` of `cause` with `forces` ([{part,
## point, impulse}] on the parts of `pose`, a DfRagdollPose from pose()). A
## killing blow throws the doll by them; with the death ragdoll off it pushes
## the body by their sum. Survived, the view is kicked the way they push.
func strike(amount: float, cause: int, forces: Array = [], pose_now: DfRagdollPose = null) -> void:
	if rules == null or rules.dead:
		return
	var net := Vector3.ZERO
	for force: Dictionary in forces:
		net += force.impulse
	rules.damage(amount, cause, net)
	if rules.dead:
		begin_death({pose = pose_now, forces = forces} if pose_now != null else null)

## The worn body as it is posed now, as a ragdoll pose: what shots are aimed
## at. Null while dead or with no figure.
func pose() -> DfRagdollPose:
	if rules.dead or figure == null or ragdoll_model() == null:
		return null
	return DfDeathRagdoll.player_pose(figure, ragdoll_model())

## The worn body fitted for a ragdoll, made once per figure; null with none.
func ragdoll_model() -> DfRagdollModel:
	if _ragdoll_model == null and figure != null:
		_ragdoll_model = DfRagdollModel.make(figure.worn, figure.worn.skeleton, "beriul", figure.worn.head_scale)
		if _ragdoll_model != null:
			_ragdoll_model.spring_groups = figure.worn.springs.groups
	return _ragdoll_model

## dfgk PlayerSession.beginDeath(): once the rules say the body is dead, the
## death starts, once: a ragdoll when the death ragdoll is on and there is a
## figure, else a push by `impact`'s forces. `impact` is {pose, forces} or null.
func begin_death(impact: Variant = null) -> void:
	if _death_started or rules == null or not rules.dead:
		return
	_death_started = true
	if ragdoll_death and figure != null and ragdoll_model() != null:
		death_ragdoll = DfDeathRagdoll.new(self)
		_view.ragdoll = death_ragdoll
		death_ragdoll.begin(character, rules.last_cause, impact)
	elif impact != null:
		DfDeathRagdoll.knockback(character, impact.pose, impact.forces)

## dfgk PlayerSession.clearDeath(): the ragdoll goes and the body is the
## figure's again. Before a respawn.
func clear_death() -> void:
	_death_started = false
	if death_ragdoll != null:
		death_ragdoll.dispose()
		death_ragdoll = null
	if _view != null:
		_view.ragdoll = null

func die_in_volume() -> void:
	if _dying or rules == null:
		return
	take_damage(LETHAL_VOLUME_DAMAGE, PlayerContract.CAUSE_VOLUME)

## A FallHeightVolume: the fall is measured from `fall_height_y`.
func touch_fall_height_volume(fall_height_y: float) -> void:
	if character != null:
		character.fall.reset(fall_height_y)

## Announced once per life; reset_health() re-arms it. A fatal fall is
## died_from_fall, any other death died, as the ME player reports them.
func _on_damage(_amount: float, cause: int, impulse: Vector3) -> void:
	# dfgk Player: a killing blow clears the kicks; one survived kicks the view
	# the way it pushed, measured against the view the body had then.
	if rules.dead:
		_view.damage.reset()
	elif _view.damage_shake and impulse != Vector3.ZERO:
		_view.damage.hit(false, impulse, 1.0, character.yaw, character.pitch)
	if cause == PlayerContract.CAUSE_HARD_LANDING and not rules.dead and not _dying:
		_ache(FALL_FADE_S, FALL_BLUR_OUT_S)
	if not rules.dead or _dying or _death_announced:
		return
	_death_announced = true
	if cause == PlayerContract.CAUSE_FALL:
		died_from_fall.emit()
	else:
		died.emit()

# --- contract: checkpoints ---------------------------------------------------

func touch_checkpoint(checkpoint: Checkpoint) -> void:
	# The dead do not save, and a lower rank cannot take over (Checkpoint.index):
	# both are the level's rules, not a body's, and hold for either player.
	# dfgk also refuses a save while control is lost in the air.
	if _dying or (rules != null and rules.dead) or current_move_name() == MoveNames.FALL_UNCONTROLLED:
		return
	if active_checkpoint != null and checkpoint.index < active_checkpoint.index:
		return
	var changed: bool = checkpoint != active_checkpoint
	active_checkpoint = checkpoint
	if changed and checkpoint.display_name != "" and toast != null:
		toast.show_text("检查点 %s 已保存" % checkpoint.display_name)

# --- contract: camera and screen -----------------------------------------------

func get_camera() -> Camera3D:
	return _camera

func eye_height() -> float:
	return config.view.eye_height - standing_height() * 0.5

func base_fov() -> float:
	return config.view.fov_base

func ambient_cold_strength() -> float:
	return AMBIENT_COLD_STRENGTH

func first_person_body_layers() -> int:
	return FIRST_PERSON_BODY_LAYERS

func third_person_body_layers() -> int:
	return THIRD_PERSON_BODY_LAYERS

func add_camera_shake(amplitude: float, frequency: float, hold: float) -> void:
	_view.shake.add(amplitude, frequency, hold)

## The settings page's sensitivity is dfgk's own unit, radians per pixel, and
## its FOV is the view's base FOV, vertical degrees.
func apply_settings(settings: Dictionary) -> void:
	config.view.mouse_sensitivity = float(settings.get("sensitivity", config.view.mouse_sensitivity))
	config.view.fov_base = float(settings.get("fov", config.view.fov_base))
	_view.ragdoll_eye = bool(settings.get("ragdoll_first_person", false))
	_view.ragdoll_eye_from_chase = bool(settings.get("ragdoll_first_person_from_chase", false))

# --- contract: body presentation -------------------------------------------

func adopt_body_profile(profile: Resource) -> void:
	if profile == null:
		return
	body_profile = profile
	_mount_figure()

func body_visual_root() -> Node3D:
	return figure.worn.model if figure != null else null

## Draws the body body_profile names, once. A profile the level scene named (or
## PlayerSwap carried over) is mounted when the level sets this player up; one
## the level adopts later, when it does.
func _mount_figure() -> void:
	if figure != null or body_profile == null or character == null:
		return
	figure = DfFigure.mount(body_profile, character, self, FIRST_PERSON_BODY_LAYERS, THIRD_PERSON_BODY_LAYERS)
	_ragdoll_model = null
	if figure != null:
		# The feet stand on what is drawn and the hands grip it (DfFigureGround).
		_figure_ground = DfFigureGround.new(get_world_3d(), get_tree(), collision_mask, [get_rid()])
		figure.ik.set_world(_figure_ground.ray, _figure_ground.ground, _figure_ground.surface)

func begin_direct_body_animation() -> AnimationPlayer:
	return null

func end_direct_body_animation() -> void:
	pass

# --- the tick ----------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _keyboard == null:
		return
	# Typed into a text field (the F1 panel's search, a dial's number): not the
	# body's. Releases still go through, so no key is left held.
	if event is InputEventKey and (event as InputEventKey).pressed \
			and get_viewport().gui_get_focus_owner() is LineEdit:
		return
	_keyboard.accept(event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_T:
		toggle_noclip()
		return
	if _presses(event, "melee") and not is_input_locked():
		kick()
	# A death locks the input, and the view is still the player's to change.
	if _presses(event, "toggle_view") and (rules.dead or not is_input_locked()):
		_view.toggle_chase()
		if debug_tools != null:
			debug_tools.dials.sync()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and not (debug_tools != null and debug_tools.panel.open) \
			and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## How long a kick waits for something to come within reach, so it can be asked
## for on the run-up. The original's shoulder looks the same half second ahead.
const KICK_WAIT_S := 0.5
## From the body's centre, as the original's standing kick (BargeMinTraceDistance).
const KICK_REACH_M := 0.9
var _kick_left := 0.0

## Breaks what a barge breaks (BargeMove.hit_object) once it is within reach.
## It has no move or animation of its own: the body runs on as it was.
func kick() -> void:
	_kick_left = KICK_WAIT_S

## A door opens for whoever runs at the side it can be kicked from: there is no kick
## to see, so nothing would tell the player to press one. Asked this far ahead, in
## seconds, so that a door is out of the way by the time a sprint is at it.
const DOOR_LEAD_S := 0.4
## And from this close, standing against it. From the body's centre.
const DOOR_TOUCH_M := 0.7
## Looked for this far to either side: what the original has kicked is on some doors
## no more than half as wide as the door, and nothing shows which half.
const DOOR_WIDTH_M: Array[float] = [0.0, -0.3, 0.3, -0.6, 0.6]
## A door run past is not run at.
const DOOR_FACING_COS := 0.6
## One door is not asked again while it is still swinging.
const DOOR_AGAIN_S := 1.0
## How deep in a door's leaf its kick target may lie. Some doors' stand 3 cm inside
## the hull a body meets. DO NOT raise it to the leaf's own thickness: which side a
## door opens from is which face its target is at.
const DOOR_SKIN_M := 0.05
var _door: Object = null
var _door_wait := 0.0

func _open_the_door_ahead(delta: float) -> void:
	_door_wait = maxf(_door_wait - delta, 0.0)
	var going := Vector3(velocity.x, 0.0, velocity.z)
	var speed := going.length()
	var ahead := going / speed if speed > 1.0 else -global_basis.z
	var reach := ahead * maxf(speed * DOOR_LEAD_S, DOOR_TOUCH_M)
	var space := get_world_3d().direct_space_state
	for aside: float in DOOR_WIDTH_M:
		var from := global_position + ahead.cross(Vector3.UP) * aside
		var hit := _trace_kick(space, from, from + reach)
		if hit.is_empty() or not hit.collider is KickTarget or -ahead.dot(hit.normal) < DOOR_FACING_COS \
				or (hit.collider == _door and _door_wait > 0.0):
			continue
		_door = hit.collider
		_door_wait = DOOR_AGAIN_S
		BargeMove.hit_object(self, hit.collider, hit.position, hit.normal)
		return

## The first thing on the line, or the door target just under its surface.
func _trace_kick(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(from, to)
	ray.exclude = [get_rid()]
	# Only what stops the body, and what is there to be kicked. A lamp's housing
	# keeps the sun off and stops nobody; asked of every layer, it took the kick
	# meant for the door behind it.
	ray.collision_mask = collision_mask | KickTarget.LAYER
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or BargeMove.is_interactable(hit.collider):
		return hit
	ray.to = hit.position + (to - from).normalized() * DOOR_SKIN_M
	ray.collision_mask = KickTarget.LAYER
	var under := space.intersect_ray(ray)
	return hit if under.is_empty() else under

func _try_kick(delta: float) -> void:
	if _kick_left <= 0.0:
		return
	_kick_left -= delta
	var ahead := -global_basis.z
	# What the body covers this tick is added, or a sprint meets the pane first.
	var reach := KICK_REACH_M + maxf(velocity.dot(ahead), 0.0) * delta
	var hit := _trace_kick(get_world_3d().direct_space_state, global_position, global_position + ahead * reach)
	if hit.is_empty() or not BargeMove.is_interactable(hit.collider):
		return
	_kick_left = 0.0
	BargeMove.hit_object(self, hit.collider, hit.position, hit.normal)

## A button's UseZone asks for the press. Refused in the air and when turned
## away from it, as in the original; taken, it is pressed at once, there being
## no press animation to wait for.
func use_trigger(zone: UseZone) -> bool:
	if not grounded or rules.dead or is_input_locked():
		return false
	var off := rad_to_deg((-global_basis.z).angle_to(-zone.global_basis.x))
	if off > zone.angle_limit * 0.5:
		return false
	zone.used.emit()
	return true

## A fresh press of one of `action`'s bindings; a mouse button or the wheel only
## while the mouse is captured. A held modifier does not matter: walk is held on
## one, and one can be bound itself.
func _presses(event: InputEvent, action: String) -> bool:
	if not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventMouseButton and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	return DfBindings.matches(event, action)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _keyboard != null:
		_keyboard.reset()
	elif what == NOTIFICATION_PREDELETE and character != null:
		character.dispose()

func _physics_process(delta: float) -> void:
	if character == null:
		return
	_take_external_shift()
	_take_hazard()
	_take_knockdown()
	_fade_flash(delta)
	_show_wounds(delta)
	_show_fear(delta)
	if rules.dead:
		begin_death()
		# dfgk: the body is the doll's once it has one, and the character waits.
		if death_ragdoll != null and death_ragdoll.corpse != null:
			death_ragdoll.step(delta)
		else:
			character.tick_passive(delta)
		death_time += delta
	else:
		_try_kick(delta)
		_open_the_door_ahead(delta)
		character.tick(delta)
		rules.tick(delta)
		begin_death()
	view_rig.tick(delta)
	_sync()

## The body's feet for a body centre at `origin`.
func _feet_of(origin: Vector3) -> Vector3:
	return origin - Vector3(0.0, standing_height() * 0.5, 0.0)

## Puts the body at rest where this node stands, facing its yaw.
func _place_here() -> void:
	if character == null:
		return
	character.teleport(_feet_of(global_position), rotation.y)
	view_rig.reset()
	if figure != null:
		figure.reset()
	_sync()

## What a level did to global_position since the last tick, done to the body.
func _take_external_shift() -> void:
	if _synced_position == Vector3.INF or global_position == _synced_position:
		return
	var offset := global_position - _synced_position
	character.body.position += offset
	character.shift_records(offset)

## This node and its collision shape where the body is.
func _sync() -> void:
	var feet := character.footing
	global_position = feet + Vector3(0.0, standing_height() * 0.5, 0.0)
	rotation = Vector3(0.0, character.yaw, 0.0)
	velocity = character.velocity
	grounded = character.grounded
	var body := character.body
	if _shape.height != body.shape_height:
		_shape.height = body.shape_height
	if _shape.radius != body.shape_half_width:
		_shape.radius = body.shape_half_width
	_collision.position = Vector3(0.0, body.position.y - global_position.y, 0.0)
	_synced_position = global_position
