class_name DfClipTuning
extends RefCounted

# dfgk body/clip-tuning.ts: per-clip corrections for one figure and one clip
# library, read from the same tracked JSON PKG tunes its bodies with
# (scenes/player/tuning/<model>.json, default.json as the fallback; see
# BodyTuning). dfgk copied its numbers from those files.
#
# A clip is authored around its own idea of where the ground, the wall or the
# ledge is; the body the logic moves is a cylinder that knows none of it. Left
# alone, the wall-run clips lean the figure INTO the wall and the step-up
# plants its foot short of the edge. A CONSTANT offset lines up one instant of
# a moving clip: right for a wall run or a hang, a compromise for a vault.

## Where the figure sits while a clip plays, metres in the world as PKG tuned
## them on that body: x to the body's right, y up, z BEHIND it (-0.2 is 0.2 m
## ahead). {clip: Vector3}. Eased in and out over the clips' cross-fade. The
## JSON's rotation half is not read: dfgk has none.
var offsets := {}
## Seconds skipped at the head of a clip, {clip: float}. The library authors a
## whole action, run-up included; a move starts at the moment of contact, so
## un-skipped the approach plays while the body is already going over. What is
## left is what gets fitted to the move's duration. The JSON's length half is
## not read: dfgk fits the rest to the move instead.
var starts := {}
## [PKG eye_forward] Metres the eye sits ahead of the body's axis for this body.
var eye_forward := 0.0

static func for_model(model_path: String) -> DfClipTuning:
	var out := DfClipTuning.new()
	var tuning: Dictionary = BodyTuning.load_for(model_path)
	var offsets: Variant = tuning.get("clip_offsets", {})
	if offsets is Dictionary:
		for clip: String in offsets:
			var pair: Variant = offsets[clip]
			if pair is Array and (pair as Array).size() >= 1 and pair[0] is Array and (pair[0] as Array).size() >= 3:
				out.offsets[clip] = Vector3(float(pair[0][0]), float(pair[0][1]), float(pair[0][2]))
	var timings: Variant = tuning.get("clip_timings", {})
	if timings is Dictionary:
		for clip: String in timings:
			var pair: Variant = timings[clip]
			if pair is Array and (pair as Array).size() >= 1:
				out.starts[clip] = float(pair[0])
	out.eye_forward = float(tuning.get("eye_forward", 0.0))
	return out
