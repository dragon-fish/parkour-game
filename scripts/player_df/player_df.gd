class_name PlayerDf
extends CharacterBody3D

# The df player: a port of dfish-game-kit's parkour character, kept apart from
# the ME player (scripts/player/) and never importing from it -- see
# scripts/player_df/README.md for the folder layout and what it may reuse.
#
# WHAT IS HERE NOW IS THE SHARED CONTRACT (scripts/player_shared/
# player_contract.gd) ON A STAND-IN BODY. The movement below -- walk, jump,
# gravity, noclip flight, through move_and_slide -- is a PLACEHOLDER so a level
# can be walked through while the real port lands. It is replaced wholesale by
# body/ (dfgk's flat-bottomed cylinder sweep, which does not use move_and_slide)
# and moves/. DO NOT tune it, and DO NOT let anything outside this file depend
# on how it moves: only the contract survives the replacement.
#
# THE ORIGIN IS THE BODY'S CENTRE, as the contract requires, not its feet as in
# dfgk. A level hands over a body centre (spawn points, checkpoints); the port
# converts dfgk's feet-origin positions at this boundary.

signal move_changed(from: StringName, to: StringName)
signal died
signal died_from_fall

# --- placeholder numbers (none of these is dfgk's; see the header) ----------
const _WALK_SPEED := 5.0
const _JUMP_SPEED := 5.0
const _GRAVITY := 9.81
const _NOCLIP_SPEED := 12.0
const _PITCH_LIMIT := deg_to_rad(89.0)

# --- dfgk numbers the contract reports ---------------------------------------
## dfgk BodyConfig: an upright cylinder 1.8 m tall. See body/ once ported.
const STANDING_HEIGHT := 1.8
## dfgk ViewConfig.eyeHeight is 1.66 above the FEET; the contract measures from
## the body origin, half the standing height higher.
const EYE_ABOVE_FEET := 1.66
## dfgk ViewConfig.fovBase.
const FOV_BASE := 90.0
## dfgk ViewConfig.mouseSensitivity, radians per pixel; the settings page
## overrides it.
const DEFAULT_SENSITIVITY := 0.0022
## Health the bar starts at: the original's scale, 100 is a life.
const MAX_HP := 100.0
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

@onready var _view: Node3D = $View
@onready var _camera: Camera3D = $View/Camera3D
@onready var screen_effects: ScreenEffects = $ScreenEffects
@onready var toast: Toast = $Toast
@onready var subtitle: Subtitle = $Subtitle

var grounded: bool = false
var noclip: bool = false
var active_checkpoint: Checkpoint = null

var _input_source: InputSource = null
var _sensitivity := DEFAULT_SENSITIVITY
var _input_locked := false
var _hp := MAX_HP
var _dying := false
var _death_announced := false
var _move_name: StringName = &""
var _third_person := false

func _ready() -> void:
	add_to_group(PlayerContract.GROUP)
	_view.position = Vector3(0.0, eye_height(), 0.0)
	_camera.fov = FOV_BASE

# --- contract: level lifecycle ---------------------------------------------

## The ME preset is not read: this player runs dfgk's rules, not ME's.
func setup_for_level(_me_config: Resource) -> void:
	_input_source = KeyboardInputSource.new()
	apply_settings(SettingsStore.load_settings())
	_set_move(MoveNames.WALKING)

func respawn_reset() -> void:
	velocity = Vector3.ZERO
	grounded = false
	reset_health()
	_set_move(MoveNames.WALKING)

func reset_to_walking() -> void:
	_set_move(MoveNames.WALKING)

func reset_fall_height(_world_y: float) -> void:
	pass

func stop_ragdoll() -> void:
	pass

func body_world_position() -> Vector3:
	return global_position

func set_third_person(on: bool) -> void:
	_third_person = on

func set_dying(dying: bool) -> void:
	_dying = dying

func toggle_noclip() -> void:
	noclip = not noclip
	velocity = Vector3.ZERO
	_set_move(MoveNames.WALKING)

# --- contract: body ------------------------------------------------------------

func standing_height() -> float:
	return STANDING_HEIGHT

func current_capsule_height() -> float:
	return STANDING_HEIGHT

func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()

# --- contract: moves -----------------------------------------------------------

func current_move_name() -> StringName:
	return _move_name

func current_move_holds_world_path() -> bool:
	return false

func _set_move(to: StringName) -> void:
	if to == _move_name:
		return
	var from := _move_name
	_move_name = to
	move_changed.emit(from, to)

# --- contract: input -----------------------------------------------------------

func lock_input() -> void:
	_input_locked = true

func unlock_input() -> void:
	_input_locked = false

func is_input_locked() -> bool:
	return _input_locked

# --- contract: health and death ----------------------------------------------

func current_hp() -> float:
	return _hp

func reset_health() -> void:
	_hp = MAX_HP
	_death_announced = false

func take_damage(amount: float, _cause: int, _impulse: Vector3 = Vector3.ZERO) -> bool:
	if _hp <= 0.0:
		return false
	_hp -= amount
	if _hp > 0.0:
		return false
	# Announced once per life; reset_health() re-arms it.
	if not _dying and not _death_announced:
		_death_announced = true
		died.emit()
	return true

func die_in_volume() -> void:
	if _dying:
		return
	take_damage(LETHAL_VOLUME_DAMAGE, PlayerContract.CAUSE_VOLUME)

func touch_fall_height_volume(_fall_height_y: float) -> void:
	pass

# --- contract: checkpoints ---------------------------------------------------

func touch_checkpoint(checkpoint: Checkpoint) -> void:
	# The dead do not save, and a lower rank cannot take over (Checkpoint.index):
	# both are the level's rules, not a body's, and hold for either player.
	if _dying:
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
	return EYE_ABOVE_FEET - STANDING_HEIGHT * 0.5

func base_fov() -> float:
	return FOV_BASE

func ambient_cold_strength() -> float:
	return AMBIENT_COLD_STRENGTH

func first_person_body_layers() -> int:
	return FIRST_PERSON_BODY_LAYERS

func third_person_body_layers() -> int:
	return THIRD_PERSON_BODY_LAYERS

func add_camera_shake(_amplitude: float, _frequency: float, _hold: float) -> void:
	pass

func apply_settings(settings: Dictionary) -> void:
	_sensitivity = float(settings.get("sensitivity", DEFAULT_SENSITIVITY))
	if _camera != null:
		_camera.fov = float(settings.get("fov", FOV_BASE))

# --- contract: body presentation -------------------------------------------

func adopt_body_profile(profile: Resource) -> void:
	body_profile = profile

func body_visual_root() -> Node3D:
	return null

func begin_direct_body_animation() -> AnimationPlayer:
	return null

func end_direct_body_animation() -> void:
	pass

# --- placeholder movement (replaced by body/ and moves/) ---------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_T:
		toggle_noclip()
		return
	var keyboard := _input_source as KeyboardInputSource
	if keyboard == null:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		keyboard.accumulate_look((event as InputEventMouseMotion).relative)
	elif event is InputEventKey or event is InputEventMouseButton:
		keyboard.accumulate_press(event)
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if _input_source == null:
		return
	var input: MoveInput = _input_source.poll()
	if _input_locked or _dying:
		input = MoveInput.new()
	rotation.y -= input.look.x * _sensitivity
	_view.rotation.x = clampf(_view.rotation.x - input.look.y * _sensitivity,
		-_PITCH_LIMIT, _PITCH_LIMIT)
	if noclip:
		var eye := _camera.global_transform.basis
		var fly := eye * Vector3(input.move.x, 0.0, -input.move.y)
		if input.jump_held:
			fly += Vector3.UP
		if input.crouch_held:
			fly += Vector3.DOWN
		global_position += fly.limit_length(1.0) * _NOCLIP_SPEED * delta
		velocity = Vector3.ZERO
		grounded = false
		return
	var wish := global_transform.basis * Vector3(input.move.x, 0.0, -input.move.y)
	velocity.x = wish.x * _WALK_SPEED
	velocity.z = wish.z * _WALK_SPEED
	if grounded and input.jump_pressed:
		velocity.y = _JUMP_SPEED
	else:
		velocity.y -= _GRAVITY * delta
	move_and_slide()
	grounded = is_on_floor()
	if grounded:
		_set_move(MoveNames.WALKING)
	else:
		_set_move(MoveNames.JUMP if velocity.y > 0.0 else MoveNames.FALLING)
