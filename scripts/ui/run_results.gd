class_name RunResults
extends Control

# What a chapter cost, on the white sheet between two chapters. PauseUi shows it, tells
# it when there is somewhere to go on to, and hands it the key that does.

signal dismissed

var _title: Label
var _time: Label
var _verdict: Label
var _details: Label
var _prompt: Label
var _open_for_keys := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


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
	_prompt = _label(self, 20, MeTheme.TEXT_BLUE)
	_prompt.text = "按任意键继续"
	_prompt.anchor_right = 1.0
	_prompt.anchor_top = 0.92
	_prompt.anchor_bottom = 0.92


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
## playthrough ended here.
func show_result(settled: Dictionary) -> void:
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
	_prompt.visible = false
	_open_for_keys = false
	visible = true


static func verdict(result: Dictionary, record: Dictionary) -> String:
	if result.assisted:
		return "使用了开发者工具，不计入纪录"
	if not record.counted:
		return "不是从头计时，不计入纪录"
	if record.before < 0.0:
		return "首个纪录"
	var difference := RunClock.format_difference(result.time - record.before)
	return ("新纪录  %s" % difference) if record.best else ("最佳 %s  %s" % [RunClock.format(record.before), difference])


## Somewhere to go on to: from here the next key does.
func offer() -> void:
	_prompt.visible = true
	_open_for_keys = true


func take(event: InputEvent) -> void:
	if not visible or not _open_for_keys:
		return
	var key: bool = event is InputEventKey and event.pressed and not event.echo
	var click: bool = event is InputEventMouseButton and event.pressed
	if key or click:
		_open_for_keys = false
		dismissed.emit()
