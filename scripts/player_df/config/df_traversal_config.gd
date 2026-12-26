class_name DfTraversalConfig
extends Resource

# dfgk config.ts TraversalConfig: every number the framework's behaviour hangs
# on, in one object, so a tuning panel or a preset can swap the lot.
#
# What belongs to ONE move is not here: each move declares a config class of
# its own (config/moves/), and move() keeps the one instance of it.

@export var body := DfBodyConfig.new()
@export var speed := DfSpeedConfig.new()
@export var air := DfAirConfig.new()
@export var jump := DfJumpConfig.new()
@export var intent := DfIntentConfig.new()
@export var landing := DfLandingConfig.new()
@export var view := DfViewConfig.new()
@export var probe := DfProbeConfig.new()

## Move config script -> its one instance.
var _move_configs := {}

## The one instance of a move's own config class, made the first time it is
## asked for. A move reads its numbers through this, and so does anyone tuning
## them: `config.move(DfSlideMoveConfig).some_field = 3`.
func move(kind: GDScript) -> DfMoveConfig:
	var found: DfMoveConfig = _move_configs.get(kind)
	if found == null:
		found = kind.new()
		found.scale_body(body.height / DfMoveConfig.REFERENCE_HEIGHT)
		_move_configs[kind] = found
	return found

## Every move's config made so far: the moves a character has read theirs. For
## a tuning panel.
func move_config_list() -> Array:
	return _move_configs.values()

## Makes this the config of a body `height` tall: the body, its crouch and its
## eyes and its step in proportion, and every move's body lengths with them.
## Call it BEFORE the character is built and before any move's config is read;
## it fails afterwards, because those configs are scaled as they are made.
func set_body_height(height: float) -> void:
	assert(_move_configs.is_empty(), "set_body_height() after a move config was read: set the height first")
	var k := height / body.height
	body.height = height
	body.crouch_height *= k
	view.eye_height *= k
	body.max_step_height *= k
	jump.clears_edge *= k
	body.max_step_down_height *= k
