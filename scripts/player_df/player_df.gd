class_name PlayerDf
extends CharacterBody3D

# The df player: a port of dfish-game-kit's parkour character, kept apart from
# the ME player (scripts/player/) and never importing from it -- see
# scripts/player_df/README.md for the folder layout and what it may reuse.
#
# This node is the SHARED CONTRACT (scripts/player_shared/player_contract.gd)
# and the wiring between the parts: DfCharacter (the simulation), DfLevelRules
# (health and what a landing costs), DfViewRig and DfEye (the first-person
# eye). It ticks them in the order dfgk's engine Player.tick() does, once per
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

## Polls the source handed in, or an empty input while input is locked.
class _Gate:
	extends DfInputSource
	var source: DfInputSource = DfScriptedInputSource.new()
	var locked := false
	func poll() -> DfMoveInput:
		var input := source.poll()
		return DfMoveInput.new() if locked else input
	func pending_look() -> Vector2:
		return Vector2.ZERO if locked else source.pending_look()

var _gate := _Gate.new()
var _keyboard: DfKeyboardInputSource = null
var _dying := false
var _death_announced := false
var _third_person := false
var _shape := CylinderShape3D.new()
var _synced_position := Vector3.INF
## The lines mod, once setup_for_level() has installed it.
var lines: DfLines = null
## What DfLines reads: refilled in place by refresh_level_lines().
var _level_lines: Array = []
## ME InterestLine node -> the record made from it (DfLevelLines.read()).
var _line_records := {}

func _ready() -> void:
	add_to_group(PlayerContract.GROUP)
	# This instance's own shape: the scene's is shared by every instance, and
	# the body changes height.
	_shape.radius = config.body.half_width
	_shape.height = config.body.height
	_collision.shape = _shape
	sweeper = DfShapeSweeper.new(get_world_3d())
	sweeper.exclude = [get_rid()]
	sweeper.collision_mask = collision_mask
	character = DfCharacter.new(sweeper, config, _gate)
	character.on_move_changed = _on_move_changed
	rules = DfLevelRules.new(character)
	rules.on_damage = _on_damage
	view_rig = DfViewRig.new(character)
	_view.player = self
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
	refresh_level_lines()
	_mount_figure()
	_place_here()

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
		character.on_reset(lines.reset)
	else:
		lines.refresh()

## Drives the body from `source` instead of the keyboard: tests and the parity
## harness.
func use_input_source(source: DfInputSource) -> void:
	_keyboard = null
	_gate.source = source

func respawn_reset() -> void:
	rules.reset()
	_death_announced = false
	_place_here()

func reset_to_walking() -> void:
	_place_here()

## The fall is measured afresh from the body centre at `world_y`.
func reset_fall_height(world_y: float) -> void:
	if character != null:
		character.fall.reset(world_y - standing_height() * 0.5)

func stop_ragdoll() -> void:
	pass

func body_world_position() -> Vector3:
	return global_position

## The viewing preference. Kept for the chase camera; until it exists the view
## stays in the eye, so the character is not told it is watched from outside.
func set_third_person(on: bool) -> void:
	_third_person = on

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

# --- contract: input -----------------------------------------------------------

func lock_input() -> void:
	_gate.locked = true

func unlock_input() -> void:
	_gate.locked = false

func is_input_locked() -> bool:
	return _gate.locked

## Mouse travel the next tick has not taken yet, pixels. For the eye.
func pending_look() -> Vector2:
	return _gate.pending_look()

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

func take_damage(amount: float, cause: int, impulse: Vector3 = Vector3.ZERO) -> bool:
	if rules == null or rules.dead:
		return false
	rules.damage(amount, cause, impulse)
	return rules.dead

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
func _on_damage(_amount: float, cause: int, _impulse: Vector3) -> void:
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

func add_camera_shake(_amplitude: float, _frequency: float, _hold: float) -> void:
	pass

## The settings page's sensitivity is dfgk's own unit, radians per pixel, and
## its FOV is the view's base FOV, vertical degrees.
func apply_settings(settings: Dictionary) -> void:
	config.view.mouse_sensitivity = float(settings.get("sensitivity", config.view.mouse_sensitivity))
	config.view.fov_base = float(settings.get("fov", config.view.fov_base))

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
	if figure != null:
		figure.player = self

func begin_direct_body_animation() -> AnimationPlayer:
	return null

func end_direct_body_animation() -> void:
	pass

# --- the tick ----------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if _keyboard != null:
		_keyboard.accept(event)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_T:
		toggle_noclip()
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _keyboard != null:
		_keyboard.reset()
	elif what == NOTIFICATION_PREDELETE and character != null:
		character.dispose()

func _physics_process(delta: float) -> void:
	if character == null:
		return
	_take_external_shift()
	if rules.dead:
		character.tick_passive(delta)
	else:
		character.tick(delta)
		rules.tick(delta)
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
