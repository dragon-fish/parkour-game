class_name RunResults
extends Control

# What a chapter cost, on a slanted white board at the right of the mirror between two
# chapters (MirrorRun), and the way on: back to the menu at any moment, or to the next
# chapter once PauseUi says it can be played.
#
# THE MOUSE IS FREE WHILE THIS IS UP. DO NOT let a level take it as it starts behind the
# sheet (Arena asks `showing`): the way back is then a button nobody can click.

## The way on, or back. Both end in `answered`.
signal answered
signal left

const INK := Color("#10151f")
const WAITING := Color(0.55, 0.62, 0.72)
const BUTTON := Vector2(236.0, 62.0)
## The board's left edge, in fractions of the screen's width: at the top, at the bottom.
const EDGE := Vector2(0.655, 0.555)
## What is on it leans back with it, degrees, and stands this far in from the edge.
const LEAN := -4.0
const SLANT := Vector2(0.25, 0.0)
const INDENT := 64.0
## Where each line starts, in fractions of the screen's height.
const TITLE_AT := 0.13
const TIME_AT := 0.225
const VERDICT_AT := 0.43
const DETAILS_AT := 0.52
const BUTTONS_AT := 0.83
const GHOST_AT := 0.575
## They come in from the right, one after another.
const SLIDE := 900.0
const SLIDE_TIME := 0.42
const SLIDE_APART := 0.07
## The next chapter is in: the button blinks this often, each way this long, seconds.
const BLINKS := 2
const BLINK_TIME := 0.13

static var showing := false

var _board: Control
var _ghost: Label
var _title: Label
var _time: Label
var _verdict: Label
var _details: Label
var _row: HBoxContainer
var _back: Button
var _next: Button
var _ring: LoadingRing
var _open := false


func _init() -> void:
	# Nothing under the sheet is to be clicked, and anywhere on it is the way on.
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	visibility_changed.connect(func() -> void: showing = visible)


func _ready() -> void:
	theme = MeTheme.ui_theme()
	_board = Control.new()
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_board)
	_board.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board.draw.connect(_draw_board)
	_ghost = _label(205, Color(0.90, 0.93, 0.97))
	_ghost.text = "CLEAR"
	_title = _label(30, Color.WHITE)
	_slab(_title, MeTheme.BRAND_RED)
	_time = _label(132, INK)
	_verdict = _label(32, Color.WHITE)
	_slab(_verdict, INK)
	_details = _label(26, MeTheme.TEXT_BLUE)
	_details.add_theme_constant_override("line_spacing", 10)
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", 26)
	_board.add_child(_row)
	resized.connect(_lay_out)
	_back = _button(_row, "< 返回", WAITING, _go_back)
	_next = _button(_row, "", MeTheme.BRAND_RED, _go_on)
	_ring = LoadingRing.new()
	_ring.radius = 8.0
	_ring.width = 3.0
	_ring.colour = Color.WHITE
	_ring.spot = Vector2(BUTTON.x - 32.0, BUTTON.y * 0.5)
	_next.add_child(_ring)


func _button(parent: Control, text: String, colour: Color, handler: Callable) -> Button:
	var button := MeTheme.confirm_button(text, colour, handler)
	button.custom_minimum_size = BUTTON
	# The keys are take()'s.
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_stylebox_override("disabled", MeTheme.button_style(Color(WAITING, 0.55)))
	button.add_theme_color_override("font_disabled_color", Color.WHITE)
	button.add_theme_font_size_override("font_size", 26)
	for state in ["normal", "hover", "pressed", "disabled"]:
		(button.get_theme_stylebox(state) as StyleBoxFlat).skew = SLANT
	parent.add_child(button)
	return button


func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	_board.add_child(label)
	return label


## White words on a block of colour.
func _slab(label: Label, colour: Color) -> void:
	var slab := StyleBoxFlat.new()
	slab.bg_color = colour
	slab.skew = SLANT
	slab.content_margin_left = 26.0
	slab.content_margin_right = 30.0
	slab.content_margin_top = 4.0
	slab.content_margin_bottom = 6.0
	label.add_theme_stylebox_override("normal", slab)


func _edge_at(down: float) -> float:
	return size.x * lerpf(EDGE.x, EDGE.y, down)


## The board runs off the screen on three sides. Behind it a red one, turned a little
## further, and one of ink.
func _draw_board() -> void:
	for layer: Array in [[INK, 34.0, 4.0], [MeTheme.BRAND_RED, 12.0, 20.0], [Color.WHITE, 0.0, 0.0]]:
		_board.draw_colored_polygon(PackedVector2Array([
			Vector2(_edge_at(0.0) - layer[1], -10.0), Vector2(size.x + SLIDE, -10.0),
			Vector2(size.x + SLIDE, size.y + 10.0), Vector2(_edge_at(1.0) - layer[2], size.y + 10.0)]), layer[0])


func _lines() -> Array[Control]:
	return [_title, _time, _verdict, _details, _row, _ghost]


func _lay_out() -> void:
	var downs := [TITLE_AT, TIME_AT, VERDICT_AT, DETAILS_AT, BUTTONS_AT, GHOST_AT]
	var lines := _lines()
	for i in lines.size():
		lines[i].reset_size()
		lines[i].rotation_degrees = LEAN
		lines[i].position = Vector2(_edge_at(downs[i]) + INDENT, size.y * downs[i])
	_board.queue_redraw()


## The board, then what is on it.
func _slide_in() -> void:
	_lay_out()
	_board.position.x = SLIDE
	var slide := create_tween().set_parallel()
	slide.tween_property(_board, "position:x", 0.0, SLIDE_TIME) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	var lines := _lines()
	for i in lines.size():
		var rest := lines[i].position.x
		lines[i].position.x = rest + SLIDE
		slide.tween_property(lines[i], "position:x", rest, SLIDE_TIME) \
			.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT).set_delay(SLIDE_APART * (i + 1))


## Off to the right, for the mirror to have the screen.
func slide_out() -> void:
	showing = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var slide := create_tween()
	slide.tween_property(_board, "position:x", SLIDE + size.x * 0.2, 0.3) \
		.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN)
	await slide.finished
	visible = false


## `settled`: RecordStore's answers beside RunClock's results, {chapter, chapter_record,
## run, run_record}; `run` is {} for a chapter picked from the list, and `over` says the
## playthrough ended here. `more`: a next chapter is being loaded.
func show_result(settled: Dictionary, more: bool) -> void:
	_title.text = Story.title(settled.chapter.scene)
	_time.text = RunClock.format(settled.chapter.time)
	_verdict.text = verdict(settled.chapter, settled.chapter_record)
	var lines: Array[String] = ["死亡 %d 次" % settled.chapter.deaths]
	var run: Dictionary = settled.run
	if not run.is_empty() and settled.over:
		lines.append("完整通关  %s  ·  死亡 %d 次" % [RunClock.format(run.time), run.deaths])
		lines.append(verdict(run, settled.run_record))
	elif not run.is_empty() and run.whole:
		lines.append("整轮累计  %s  ·  死亡 %d 次" % [RunClock.format(run.time), run.deaths])
	_details.text = "\n".join(lines)
	_back.text = "< 返回"
	_back.disabled = false
	_next.visible = more
	_next.disabled = true
	_next.text = "加载中"
	_next.modulate.a = 1.0
	_ring.visible = more
	_open = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = true
	modulate.a = 1.0
	_slide_in()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


static func verdict(result: Dictionary, record: Dictionary) -> String:
	if result.assisted:
		return "使用了开发者工具，不计入纪录"
	if not record.counted:
		return "不是从头计时，不计入纪录"
	if record.before < 0.0:
		return "首个纪录"
	var difference := RunClock.format_difference(result.time - record.before)
	return ("新纪录  %s" % difference) if record.best else ("最佳 %s  %s" % [RunClock.format(record.before), difference])


## Somewhere to go on to: from here any click or key does.
func offer() -> void:
	_open = true
	_ring.visible = false
	_next.disabled = false
	_next.text = "下一关 →"
	if not _next.visible:
		return
	var blink := create_tween()
	for i in BLINKS:
		blink.tween_property(_next, "modulate:a", 0.15, BLINK_TIME)
		blink.tween_property(_next, "modulate:a", 1.0, BLINK_TIME)


## For the frames drawn while the main thread is held.
func turn_ring(delta: float) -> void:
	_ring.turn(delta)


## A click that is on neither button.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		_go_on()


func take(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.physical_keycode == KEY_ESCAPE:
		_go_back()
	# On the way to another window, not to the next chapter.
	elif event.physical_keycode not in [KEY_ALT, KEY_META]:
		_go_on()


func _go_on() -> void:
	if _open:
		_open = false
		answered.emit()


## At once where it can be: PauseUi may be in the middle of a load, and the button says
## that it was heard.
func _go_back() -> void:
	if _back.disabled:
		return
	_back.disabled = true
	_back.text = "正在返回…"
	_next.disabled = true
	_open = false
	left.emit()
	answered.emit()
