class_name LoadingRing
extends Node2D

## The turning ring while a level loads: in the bottom left corner, or at `spot` of
## whatever it is a child of.

const RADIUS := 20.0
const WIDTH := 6.0
## From the corner of the screen.
const MARGIN := Vector2(80.0, 80.0)

var radius := RADIUS
var width := WIDTH
var colour := MeTheme.BRAND_RED
## INF: the corner of the screen.
var spot := Vector2.INF
var _angle := 0.0


func _draw() -> void:
	draw_arc(Vector2.ZERO, radius, 0.0, TAU * 0.75, 40, colour, width, true)


func _process(delta: float) -> void:
	if visible:
		turn(delta)


## Straight to the renderer: a node's own transform waits for the end of the frame,
## and BuildFrames draws without one.
func turn(delta: float) -> void:
	_angle = fposmod(_angle + delta * TAU, TAU)
	RenderingServer.canvas_item_set_transform(get_canvas_item(),
		Transform2D(_angle, spot if spot.is_finite() else Vector2(MARGIN.x, get_viewport_rect().size.y - MARGIN.y)))
