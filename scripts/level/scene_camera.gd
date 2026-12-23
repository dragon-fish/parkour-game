extends "res://scripts/level/puppet.gd"

# The camera a cutscene is FILMED with, standing in its sequence's cast: the Shard's
# closing shot leaves the two sisters on their helicopter and flies off over the city.
# It lends its view as a first-person puppet does; what differs is only where that
# view is from.

const Sequence := preload("res://scripts/level/matinee.gd")
## The original's camera looks along its own X.
const CAMERA_IN_ACTOR := Basis(Vector3(0.0, 0.0, 1.0), Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0))
## [ME:CONFIRMED UE3 CameraActor.FOVAngle] across the picture, not up it.
const FOV_DEG := 90.0

## Curves in Matinee.sample()'s form, by prefix: pos_ and rot_ the camera's own, fov_
## its angle in x, at_ what it is kept pointed at, in the frame at_from.
@export var film: Dictionary = {}


func pose(_plays: Array, time: float) -> void:
	if _viewer == null and not _gave_way:
		_take_the_view()
	if _camera == null:
		return
	var from := _at("pos_", time)
	var turned := Sequence.basis_from_euler(_at("rot_", time)) * CAMERA_IN_ACTOR
	_camera.global_transform = Transform3D(turned, from)
	if film.has("at_from"):
		var target: Vector3 = (film["at_from"] as Transform3D) * _at("at_", time)
		if not from.is_equal_approx(target):
			_camera.look_at(target)
	_camera.fov = _at("fov_", time).x if not (film["fov_times"] as PackedFloat32Array).is_empty() else FOV_DEG


## What the level stops drawing with distance, and from how far: everything, while
## this camera has the view. The distances are set for eyes inside the level, and a
## camera half a kilometre off saw the towers lose their pieces one by one.
var _ranges: Dictionary[GeometryInstance3D, float] = {}


func _take_the_view() -> void:
	super()
	if _viewer == null or not _ranges.is_empty():
		return
	var level := get_parent()
	while level.get_parent() != null and level.get("player") == null:
		level = level.get_parent()
	for node: Node in level.find_children("*", "GeometryInstance3D", true, false):
		var drawn := node as GeometryInstance3D
		# One with a beginning is a level of detail: they take turns by distance.
		if drawn.visibility_range_end > 0.0 and drawn.visibility_range_begin <= 0.0:
			_ranges[drawn] = drawn.visibility_range_end
			drawn.visibility_range_end = 0.0


func _hand_back() -> void:
	super()
	for drawn: GeometryInstance3D in _ranges:
		if is_instance_valid(drawn):
			drawn.visibility_range_end = _ranges[drawn]
	_ranges.clear()


## Not somewhere to stand.
func view_transform() -> Variant:
	return null


func _have_a_camera() -> bool:
	if _camera == null:
		_camera = Camera3D.new()
		_camera.top_level = true
		_camera.near = 0.05
		_camera.keep_aspect = Camera3D.KEEP_WIDTH
		add_child(_camera)
	return true


func _at(prefix: String, time: float) -> Vector3:
	return Sequence.sample(film[prefix + "times"], film[prefix + "values"], film[prefix + "arrive"],
			film[prefix + "leave"], film[prefix + "modes"], time)
