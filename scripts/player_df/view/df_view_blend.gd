class_name DfViewBlend
extends RefCounted

# [PKG CameraRig._advance_view_blend, view_blur] The journey between the eye (0)
# and the chase camera (1). A change of view is the camera travelling, not a cut.
#
# THE CURVE RIDES THE PROGRESS, NOT THE POSITION: eased on the position it would
# start slow one way and fast the other. A view changed back half way starts
# from where it had got to.

## [PKG view_blend_time] Seconds the journey takes.
static var TIME := 0.12
## [PKG view_blend_blur] The blur at its most. It covers the body swapping its
## headless copy for the whole one, so it peaks where that happens (SWAP).
static var BLUR := 0.4
## [PKG view_blend_body_swap] How far out the body is drawn as seen from outside.
## DO NOT put it at an end: the camera is inside the head there.
const SWAP := 0.35

## Where the view is. Negative until the first frame, which takes its end at once.
var at := -1.0

var _from := 0.0
var _to := 0.0
var _progress := 1.0

func snap(to: float) -> void:
	at = to
	_from = to
	_to = to
	_progress = 1.0

func advance(to: float, seconds: float) -> float:
	if at < 0.0:
		snap(to)
	if to != _to:
		_from = at
		_to = to
		_progress = 0.0
	_progress = move_toward(_progress, 1.0, seconds / maxf(TIME, 1e-3))
	at = lerpf(_from, _to, curve(_progress))
	return at

## Quintic: it clings to where it was, then leaves in a rush.
static func curve(progress: float) -> float:
	return pow(progress, 5.0)

## The blur a view `blend` of the way out carries; none at either end.
static func blur(blend: float) -> float:
	var rise := blend / SWAP if blend < SWAP else (1.0 - blend) / (1.0 - SWAP)
	return BLUR * sin(PI * 0.5 * rise)
