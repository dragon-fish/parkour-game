class_name DfPosture
extends RefCounted

# dfgk packages/parkour/src/posture.ts: who owns the body's height. Shape
# ownership lasts beyond a move: a tucked fall and a blocked stand both span
# transitions.

var _body: DfKinematicBody
var _config: DfBodyConfig
var _centred := false
var _restoring := false

func _init(body: DfKinematicBody, config: DfBodyConfig) -> void:
	_body = body
	_config = config

var height: float:
	get:
		return _body.shape_height
var tucked: bool:
	get:
		return _centred
var low: bool:
	get:
		return height < _config.height
var standing_blocked: bool:
	get:
		return _restoring and low
var progress: float:
	get:
		var span := _config.height - _config.crouch_height
		return clampf((_config.height - height) / span, 0.0, 1.0) if span > 0.0 else 0.0

func reset() -> void:
	_centred = false
	_restoring = false

func set_height(value: float, anchor: StringName = &"feet") -> void:
	_restoring = false
	_centred = anchor == &"centre"
	_body.set_height(value, anchor)

func can_stand() -> bool:
	return _body.fits_at(_body.feet, _config.height)

func stand() -> void:
	_centred = false
	if can_stand():
		set_height(_config.height)
	else:
		_restoring = true

func tick() -> void:
	if _restoring:
		stand()
