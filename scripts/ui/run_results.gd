class_name RunResults
extends Control

# What a chapter cost, on the white sheet between two chapters, and the way on: back to
# the menu at any moment, or to the next chapter once PauseUi says it can be played.
#
# THE MOUSE IS FREE WHILE THIS IS UP. DO NOT let a level take it as it starts behind the
# sheet (Arena asks `showing`): the way back is then a button nobody can click.

## The way on, or back. Both end in `answered`.
signal answered
signal left

const WAITING := Color(0.55, 0.62, 0.72)
const BUTTON := Vector2(190.0, 50.0)
## The next chapter is in: the button blinks this often, each way this long, seconds.
const BLINKS := 2
const BLINK_TIME := 0.13

static var showing := false

var _title: Label
var _time: Label
var _verdict: Label
var _details: Label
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
	# The runner has the middle of the sheet.
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 2)
	add_child(column)
	column.anchor_right = 1.0
	column.anchor_top = 0.06
	column.anchor_bottom = 0.06
	_title = _label(column, 24, MeTheme.TEXT_BLUE)
	_time = _label(column, 64, MeTheme.BRAND_RED)
	_verdict = _label(column, 24, MeTheme.TEXT_BLUE)
	_details = _label(column, 20, MeTheme.TEXT_BLUE)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	add_child(row)
	row.anchor_right = 1.0
	row.anchor_top = 0.9
	row.anchor_bottom = 0.9
	_back = _button(row, "< 返回", WAITING, _go_back)
	_next = _button(row, "", MeTheme.BRAND_RED, _go_on)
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
	parent.add_child(button)
	return button


func _label(parent: Control, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	MeTheme.fit_shadow(label)
	return label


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
	visible = true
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
