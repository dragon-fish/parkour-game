class_name DfDoll
extends CanvasLayer

# dfgk PlayerView's doll: the whole figure in the bottom-left corner of the
# first-person view (F9), so the body can be watched while played from the
# eye. A second camera in a SubViewport over the same world, drawn over the
# view with no background and no depth of the world's, seeing only the whole
# body: its full copy (the third-person layers, which the eye's camera hides)
# and its other meshes, which adopt() also puts on DOLL_LAYER (dfgk's). DO NOT
# let it see layer 1 instead: that is the world.
#
# Seen from the BODY's front quarter, not the view's, so a turn of the head
# shows as one. Unlit: it is there for the pose.

## dfgk's viewport: x, y from the bottom-left, width, height, shares of the screen.
const VIEWPORT := Rect2(0.0, 0.06, 0.2, 0.36)
## Render layer 19: the body's meshes outside the head split, for this camera
## alone. Layer 20 is the mirrors'.
const DOLL_LAYER := 1 << 18
## Vertical field of view, degrees.
const FOV := 40.0
## Metres ahead of and beside the hips, and above them, the camera sits.
const AHEAD := 3.4
const BESIDE := 1.6
const ABOVE := 0.5

var camera: Camera3D
var _container: SubViewportContainer
var _viewport: SubViewport
## The head split's two copies, both layer masks together.
var _split_layers := 0
var _adopted: Node = null

## `first_layers` and `third_layers` are the body's copies for the eye and for
## outside.
func _init(first_layers: int, third_layers: int) -> void:
	_split_layers = first_layers | third_layers
	layer = 5
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.anchor_left = VIEWPORT.position.x
	_container.anchor_right = VIEWPORT.position.x + VIEWPORT.size.x
	_container.anchor_top = 1.0 - VIEWPORT.position.y - VIEWPORT.size.y
	_container.anchor_bottom = 1.0 - VIEWPORT.position.y
	add_child(_container)
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	# The levels' lights are as bright as their exposure undoes, which does not run here.
	_viewport.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_container.add_child(_viewport)
	camera = Camera3D.new()
	camera.near = 0.05
	camera.fov = FOV
	camera.cull_mask = third_layers | DOLL_LAYER
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	camera.environment = environment
	# DO NOT leave these to the world's: its compositor (me_tone_map.gd) keeps ONE
	# adapted exposure, and a second camera running it feeds that this dark inset,
	# so the player's own view flickers.
	camera.compositor = Compositor.new()
	camera.attributes = CameraAttributesPractical.new()
	_viewport.add_child(camera)
	visible = false

## Puts the meshes of `model` that are in neither copy of the head split (drawn
## in both views, on the world's layers) on DOLL_LAYER as well, once per model.
## DO NOT tag a mesh of the split: one drawn only from outside (the hair, the
## halo) would then be in the eye's view too.
func adopt(model: Node) -> void:
	if model == _adopted or model == null:
		return
	_adopted = model
	for node in model.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		if visual.layers & _split_layers == 0:
			visual.layers |= DOLL_LAYER

## Shows the doll for this frame, or not, looking at the hips from the front
## quarter of a body facing `body_yaw`.
func show_at(shown: bool, hips: Vector3, body_yaw: float) -> void:
	visible = shown
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if shown else SubViewport.UPDATE_DISABLED
	if not shown:
		return
	var ahead := Vector3(-sin(body_yaw), 0.0, -cos(body_yaw))
	var beside := Vector3(cos(body_yaw), 0.0, -sin(body_yaw))
	camera.global_position = hips + ahead * AHEAD + beside * BESIDE + Vector3(0.0, ABOVE, 0.0)
	camera.look_at(hips, Vector3.UP)
