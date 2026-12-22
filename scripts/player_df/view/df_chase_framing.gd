class_name DfChaseFraming
extends RefCounted

# dfgk engine/player/chase-framing.ts and browser/chase-mouse.ts: the player's
# own framing of the chase view -- which shoulder, an offset dragged with the
# middle button, the distance wheeled -- and whether the chase view is chosen
# at all (dfgk keeps that as a persisted dial). ADDITIVE: a wall run and a
# narrow passage only borrow the shoulder; what is kept here is the player's.
#
# Kept in its own file under user://, apart from the ME camera's: the two
# players' framings are different numbers. Saved whenever it changes, not on
# quit: a crash or the editor's stop button must not lose it.
#
# dfgk's CHASE dials: RIGHT, UP, MIN_FRACTION and SHOULDER_TIME are static vars,
# tuned live from the F1 panel (DfPanelDials); its `back` is the framing's own.

## Metres right of the view the chase camera sits over the shoulder chosen
## (dfgk CHASE.right).
static var RIGHT := 0.6
## Metres up, in the view's own frame.
static var UP := 0.35
## The camera is never pulled in closer than this share of its arm.
static var MIN_FRACTION := 0.15
## [PKG third_person_shoulder_time] Seconds a change of shoulder takes.
static var SHOULDER_TIME := 0.25
## The wheel's range, metres.
const MIN_BACK := 1.2
const MAX_BACK := 6.0
## Metres per wheel notch.
const WHEEL_STEP := 0.35
## Metres of offset per pixel dragged.
const DRAG_SCALE := 0.004
## A middle press that moved less than this many pixels is a click: it cycles
## the shoulder instead of ending a drag.
const CLICK_TRAVEL := 6.0

## Injectable, as CameraRig.prefs_path is: a test points it at its own file.
static var prefs_path := "user://df_camera_prefs.cfg"

## 1 right shoulder, -1 left, 0 centred.
var side := 1
var x := 0.0
var y := 0.0
## Metres behind the pivot (dfgk CHASE.back).
var back := 3.0
## The chase view chosen.
var on := false

var _dragging := false
var _travel := 0.0

func restore() -> void:
	var file := ConfigFile.new()
	if file.load(prefs_path) != OK:
		return
	var saved_side: Variant = file.get_value("chase", "side", side)
	var saved_x: Variant = file.get_value("chase", "x", x)
	var saved_y: Variant = file.get_value("chase", "y", y)
	var saved_back: Variant = file.get_value("chase", "back", back)
	on = bool(file.get_value("chase", "on", on))
	if not (saved_side in [1, -1, 0]):
		return
	for value: Variant in [saved_x, saved_y, saved_back]:
		if not (value is float or value is int) or not is_finite(float(value)):
			return
	side = int(saved_side)
	x = float(saved_x)
	y = float(saved_y)
	back = clampf(float(saved_back), MIN_BACK, MAX_BACK)

func save() -> void:
	back = clampf(back, MIN_BACK, MAX_BACK)
	var file := ConfigFile.new()
	file.set_value("chase", "on", on)
	file.set_value("chase", "side", side)
	file.set_value("chase", "x", x)
	file.set_value("chase", "y", y)
	file.set_value("chase", "back", back)
	file.save(prefs_path)

## Right shoulder, left, centred, round again; the dragged offset goes.
func cycle_side() -> void:
	side = -1 if side == 1 else (0 if side == -1 else 1)
	x = 0.0
	y = 0.0
	save()

## The dragged offset, by a mouse movement in pixels. Saved when the drag ends.
func drag(dx: float, dy: float) -> void:
	x += dx * DRAG_SCALE
	y -= dy * DRAG_SCALE

## One notch of the wheel: out for a positive `notches`.
func wheel(notches: float) -> void:
	back += notches * WHEEL_STEP
	save()

## The mouse, while the chase view frames: the wheel pulls it in and out, a
## middle-button drag shifts it, a middle click changes shoulder. Returns true
## for an event it took, which must then not turn the view.
func handle(event: InputEvent, enabled: bool) -> bool:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if not enabled or not button.pressed or button.ctrl_pressed or button.meta_pressed:
				return false
			wheel(1.0 if button.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0)
			return false
		if button.button_index == MOUSE_BUTTON_MIDDLE:
			if button.pressed:
				if enabled:
					_dragging = true
					_travel = 0.0
			else:
				end(enabled)
		return false
	if event is InputEventMouseMotion and _dragging:
		var motion := event as InputEventMouseMotion
		if not enabled or not (motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE):
			end(false)
			return false
		_travel += motion.screen_relative.length()
		drag(motion.screen_relative.x, motion.screen_relative.y)
		return true
	return false

## Ends a drag: a short one is a click.
func end(click: bool) -> void:
	if not _dragging:
		return
	_dragging = false
	if click and _travel <= CLICK_TRAVEL:
		cycle_side()
	else:
		save()
