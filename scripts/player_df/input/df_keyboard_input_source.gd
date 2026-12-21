class_name DfKeyboardInputSource
extends DfInputSource

# dfgk packages/browser/src/keyboard-input-source.ts: keyboard and mouse,
# active only while the mouse is captured. Reads physical key positions through
# DfBindings.current() every poll; the player hands it every input event
# (accept()).
#
# A press between two polls is never lost: every fresh press is kept as a TAP
# for the next poll, which DfMovementChannels reads as pressed and active for
# that poll even if the key is already up again. A wheel notch is only ever a
# tap.
#
# Mouse travel is the event's screen_relative, in physical pixels, as the
# browser's movementX/Y: the sensitivity (DfViewConfig.mouse_sensitivity,
# radians per pixel) was tuned against those, and Godot's relative is scaled by
# the window's stretch.

var _held := {}
var _taps := {}
var _look := Vector2.ZERO
var _channels := DfMovementChannels.new(DfBindings.parkour_actions())

static func _id(binding: Dictionary) -> String:
	match binding.kind:
		"key":
			return "key:" + String(binding.code)
		"mouse":
			return "mouse:%d" % int(binding.button)
	return "wheel:" + String(binding.direction)

## Every key, mouse button and mouse motion event the player receives.
func accept(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		if _is_captured():
			_look += (event as InputEventMouseMotion).screen_relative
		return
	if event is InputEventKey:
		var key_event := event as InputEventKey
		var code := DfBindings.code_of(key_event)
		if code == "":
			return
		var id := "key:" + code
		if key_event.pressed:
			_held[id] = true
			if not key_event.echo and _is_captured():
				_taps[id] = true
		else:
			_held.erase(id)
		return
	if event is InputEventMouseButton:
		var button_event := event as InputEventMouseButton
		var wheel := DfBindings.wheel_of(button_event.button_index)
		if wheel != "":
			if button_event.pressed and _is_captured():
				_taps["wheel:" + wheel] = true
			return
		var button := DfBindings.mouse_button_of(button_event.button_index)
		if button < 0:
			return
		var id := "mouse:%d" % button
		if not button_event.pressed:
			_held.erase(id)
		elif _is_captured():
			_held[id] = true
			_taps[id] = true

## Forgets every key: the window lost focus.
func reset() -> void:
	_held.clear()
	_taps.clear()
	_channels.reset()
	_look = Vector2.ZERO

func pending_look() -> Vector2:
	return _look if _is_captured() else Vector2.ZERO

func poll() -> DfMoveInput:
	var table := DfBindings.current()
	var out := _channels.read(
		func(action: String) -> bool: return _held_for(table, action),
		func(action: String) -> bool: return _tapped(table, action))
	_taps.clear()
	if not _is_captured():
		_look = Vector2.ZERO
		return DfMoveInput.new()
	out.look = _look
	_look = Vector2.ZERO
	return out

func _held_for(table: Dictionary, action: String) -> bool:
	for slot: Variant in table.get(action, []):
		if slot != null and slot.kind != "wheel" and _held.has(_id(slot)):
			return true
	return false

func _tapped(table: Dictionary, action: String) -> bool:
	for slot: Variant in table.get(action, []):
		if slot != null and _taps.has(_id(slot)):
			return true
	return false

func _is_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
