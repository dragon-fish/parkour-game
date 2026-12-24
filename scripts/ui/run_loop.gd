class_name RunLoop
extends Control

## The menu's loading run without the menu: the figure is played from pictures, one
## stride recorded by tools/capture_run_loop.gd, over the menu's own ground and paper
## noise. Shown while a chapter loads. The figure is what costs to draw; the other two
## are a shader each, and recorded they would repeat with every stride.

const SHEET := "res://assets/ui/run_loop.png"
## What capture_run_loop.gd laid out. Keep the two the same.
const COLUMNS := 5
const FRAMES := 20
const FPS := 30.0
## How far through the clip the first picture is.
const FIRST_STRIDE := 0.898
## Where the figure stands, in fractions of the screen's height: its picture's, and
## how far down its feet are. The second follows from the first and the ground's
## camera: enlarged without being lowered, it runs above the ground.
const HEIGHT := 0.45
const FEET := 0.776
## The ground's camera and pace, as the menu's loading run ends up with them.
const EYE_HEIGHT := 0.8
const HALF_FOV_TAN := 0.52
const GROUND_SPACING := 4.0
const GROUND_SPEED := 6.0

## Her reflection, as the menu's floor shows it: turned over about her feet, and gone
## by REFLECTION_LENGTH of her height.
const REFLECTION_ALPHA := 0.28
const REFLECTION_LENGTH := 0.8
const REFLECTION_STRIPS := 12

var _sheet: Texture2D
var _ground: ShaderMaterial
var _figure: Control
var _clock := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	if ResourceLoader.exists(SHEET):
		_sheet = load(SHEET)
	var paper := ColorRect.new()
	paper.color = BootRouter.PLATE_COLOUR
	add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(MeTheme.paper_noise_layer())
	var floor_rect := ColorRect.new()
	_ground = MeTheme.dot_grid_material()
	_ground.set_shader_parameter("eye_height", EYE_HEIGHT)
	_ground.set_shader_parameter("tan_v", HALF_FOV_TAN)
	_ground.set_shader_parameter("spacing", GROUND_SPACING)
	# The pictures run to the left.
	_ground.set_shader_parameter("flow_dir", Vector2.LEFT)
	floor_rect.material = _ground
	add_child(floor_rect)
	floor_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	floor_rect.anchor_top = 0.5
	_figure = Control.new()
	add_child(_figure)
	_figure.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_figure.draw.connect(_draw_figure)
	for child: Control in get_children():
		child.mouse_filter = Control.MOUSE_FILTER_IGNORE


## `stride`: how far through her stride whoever hands over to her is, 0 to 1.
func enter(stride := 0.0) -> void:
	visible = true
	_clock = fposmod(stride - FIRST_STRIDE, 1.0) * FRAMES / FPS


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# Building the level holds the main thread for whole seconds: she goes on from
	# where she stood, rather than jumping ahead by them.
	_clock += minf(delta, 0.05)
	_ground.set_shader_parameter("tan_h", HALF_FOV_TAN * size.x / maxf(size.y, 1.0))
	_ground.set_shader_parameter("flow_phase", _clock * GROUND_SPEED)
	_figure.queue_redraw()


func _draw_figure() -> void:
	if _sheet == null:
		return
	var frame := int(_clock * FPS) % FRAMES
	@warning_ignore("integer_division")
	var cell := Vector2(_sheet.get_width() / COLUMNS, _sheet.get_height() / ceili(float(FRAMES) / COLUMNS))
	@warning_ignore("integer_division")
	var at := Vector2(frame % COLUMNS, frame / COLUMNS) * cell
	var shown := cell * (size.y * HEIGHT / cell.y)
	var corner := Vector2((size.x - shown.x) * 0.5, size.y * FEET - shown.y)
	_draw_reflection(Rect2(corner, shown), Rect2(at, cell))
	_figure.draw_texture_rect_region(_sheet, Rect2(corner, shown), Rect2(at, cell))


## In strips, for a fade that is not a straight line.
func _draw_reflection(shown: Rect2, cell: Rect2) -> void:
	var sheet := _sheet.get_size()
	for strip in REFLECTION_STRIPS:
		var points := PackedVector2Array()
		var colours := PackedColorArray()
		var uvs := PackedVector2Array()
		for edge: Vector2 in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			var down := (strip + edge.y) / REFLECTION_STRIPS
			var along := Vector2(edge.x, down * REFLECTION_LENGTH)
			points.append(Vector2(shown.position.x, shown.end.y) + along * shown.size)
			uvs.append((Vector2(cell.position.x, cell.end.y) + along * Vector2(cell.size.x, -cell.size.y)) / sheet)
			colours.append(Color(1.0, 1.0, 1.0, REFLECTION_ALPHA * (1.0 - down) * (1.0 - down)))
		_figure.draw_polygon(points, colours, uvs, _sheet)
