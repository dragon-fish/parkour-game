class_name DfLookLimits
extends RefCounted

# dfgk moves/move.ts LookLimits: the reach of the view in a pose. Angles are
# radians. Yaw is limited to `yaw_half_span` either side of the world heading
# `yaw_centre` (the character's yaw convention: 0 faces -Z); leave both NAN for
# no yaw limit. Pitch is positive looking up; a bound left at its infinity is
# the view's own.

## A scripted turn carries the view. Ignore both polled and pending mouse input.
var locked := false
var yaw_centre := NAN
var yaw_half_span := NAN
var pitch_min := -INF
var pitch_max := INF

func has_yaw() -> bool:
	return not is_nan(yaw_centre) and not is_nan(yaw_half_span)

static func yaw(centre: float, half_span: float) -> DfLookLimits:
	var out := DfLookLimits.new()
	out.yaw_centre = centre
	out.yaw_half_span = half_span
	return out

static func pitch(min_pitch: float, max_pitch: float = INF) -> DfLookLimits:
	var out := DfLookLimits.new()
	out.pitch_min = min_pitch
	out.pitch_max = max_pitch
	return out

static func held() -> DfLookLimits:
	var out := DfLookLimits.new()
	out.locked = true
	return out

## This reach with a pitch range added; returns itself.
func with_pitch(min_pitch: float, max_pitch: float = INF) -> DfLookLimits:
	pitch_min = min_pitch
	pitch_max = max_pitch
	return self
