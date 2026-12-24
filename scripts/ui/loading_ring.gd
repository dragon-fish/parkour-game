class_name LoadingRing
extends Node2D

## The turning ring in the bottom left corner while a level loads.

const RADIUS := 20.0
const WIDTH := 6.0
## From the corner of the screen.
const MARGIN := Vector2(80.0, 80.0)

var _angle := 0.0


func _draw() -> void:
	draw_arc(Vector2.ZERO, RADIUS, 0.0, TAU * 0.75, 40, MeTheme.BRAND_RED, WIDTH, true)


func _process(delta: float) -> void:
	if visible:
		turn(delta)


## Straight to the renderer: a node's own transform waits for the end of the frame,
## and BuildFrames draws without one.
func turn(delta: float) -> void:
	var screen := get_viewport_rect().size
	_angle = fposmod(_angle + delta * TAU, TAU)
	RenderingServer.canvas_item_set_transform(get_canvas_item(),
		Transform2D(_angle, Vector2(MARGIN.x, screen.y - MARGIN.y)))
