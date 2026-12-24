class_name BuildFrames
extends RefCounted

# Frames drawn from INSIDE the building of a level. A scene entering the tree is one
# call that holds the main thread for seconds, but it announces every node on the way,
# and a frame can be drawn between two of them.
#
# What moves in those frames has to be moved by `advance`, by hand: nothing is processed
# until the call is over.

## The least time between two of them. Each one makes the build longer.
const EVERY_MS := 30

var drawn := 0
var _tree: SceneTree
var _advance: Callable
var _drawing := false
var _last := 0


## `advance` takes the seconds since the last frame.
func start(tree: SceneTree, advance: Callable) -> void:
	_tree = tree
	_advance = advance
	_last = Time.get_ticks_msec()
	# Half a level is not to be drawn.
	tree.root.disable_3d = true
	tree.node_added.connect(_on_node_added)
	tree.process_frame.connect(_on_process_frame)


## Safe to call twice.
func stop() -> void:
	if not _tree.node_added.is_connected(_on_node_added):
		return
	_tree.node_added.disconnect(_on_node_added)
	_tree.process_frame.disconnect(_on_process_frame)
	_tree.root.disable_3d = false


func _on_node_added(node: Node) -> void:
	node.ready.connect(_draw, CONNECT_ONE_SHOT)
	_draw()


## The first ordinary frame with the level in it: the call is over.
func _on_process_frame() -> void:
	if _tree.current_scene != null:
		stop()


func _draw() -> void:
	var now := Time.get_ticks_msec()
	# Drawing can add nodes of its own.
	if _drawing or now - _last < EVERY_MS or not _tree.root.disable_3d:
		return
	_drawing = true
	var delta := minf((now - _last) / 1000.0, 0.1)
	_advance.call(delta)
	RenderingServer.force_draw(true, delta)
	drawn += 1
	_last = Time.get_ticks_msec()
	_drawing = false
