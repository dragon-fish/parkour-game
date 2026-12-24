class_name MeRecordsScreen
extends Control

# 纪录: the player's best times, an overlay over the main menu's column like
# MeCreditsScreen. The chapters first; a chapter opens its stretches.

signal closed

const NONE := "—"

var _title: Label
var _rows: GridContainer
var _scroll: ScrollContainer
var _back: Button
## The chapter whose stretches are shown, or "" for the list of chapters.
var _chapter := ""


func _ready() -> void:
	theme = MeTheme.ui_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()


func open() -> void:
	visible = true
	show_chapters()


func close() -> void:
	visible = false
	closed.emit()


func show_chapters() -> void:
	var opened := _chapter
	_chapter = ""
	_title.text = "纪录"
	_clear(4)
	for heading in ["章节", "最佳用时", "死亡", "日期"]:
		_cell(heading, MeTheme.BRAND_RED)
	_record_row(_cell("完整通关"), RecordStore.best_run())
	_back.grab_focus()
	for scene in Story.CHAPTERS:
		var button := _chapter_button(scene)
		_record_row(button, RecordStore.best_chapter(scene))
		if scene == opened:
			button.grab_focus()


func show_stretches(scene: String) -> void:
	_chapter = scene
	_title.text = Story.title(scene) + "  分段最佳"
	_clear(3)
	for heading in ["从", "到", "最佳用时"]:
		_cell(heading, MeTheme.BRAND_RED)
	var known := RecordStore.stretches(scene)
	for stretch: Dictionary in known:
		_cell(stretch.from_name)
		_cell(stretch.to_name)
		_cell(RunClock.format(stretch.time))
	if known.is_empty():
		_cell("还没有纪录")
	_back.grab_focus()


func _record_row(_name: Control, best: Dictionary) -> void:
	_cell(RunClock.format(best.time) if not best.is_empty() else NONE)
	_cell(str(best.deaths) if not best.is_empty() else NONE)
	_cell(best.date if not best.is_empty() else NONE)


func _go_back() -> void:
	if _chapter != "":
		show_chapters()
	else:
		close()


func _clear(columns: int) -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_rows.columns = columns
	_scroll.scroll_vertical = 0


func _cell(text: String, color: Color = MeTheme.TEXT_BLUE) -> Label:
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", color)
	_rows.add_child(label)
	MeTheme.fit_shadow(label)
	return label


func _chapter_button(scene: String) -> Button:
	var button := Button.new()
	button.text = Story.title(scene) + "  ›"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	for state in ["hover", "pressed", "focus"]:
		var under := StyleBoxFlat.new()
		under.bg_color = Color(MeTheme.TEXT_BLUE, 0.14)
		button.add_theme_stylebox_override(state, under)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, MeTheme.TEXT_BLUE)
	button.pressed.connect(show_stretches.bind(scene))
	_rows.add_child(button)
	MeTheme.fit_shadow(button)
	return button


func _build_ui() -> void:
	var wash := ColorRect.new()
	wash.color = Color(0.93, 0.95, 0.98, 0.98)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# By fraction, as the credits are: it must fit the smallest window.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MeTheme.panel_style())
	add_child(panel)
	panel.anchor_left = 0.1
	panel.anchor_right = 0.9
	panel.anchor_top = 0.08
	panel.anchor_bottom = 0.92

	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)

	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", Color(0.55, 0.62, 0.72))
	MeTheme.fit_shadow(_title)
	column.add_child(_title)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	column.add_child(_scroll)
	_rows = GridContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("h_separation", 24)
	_rows.add_theme_constant_override("v_separation", 10)
	_scroll.add_child(_rows)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	_back = MeTheme.confirm_button("返回", MeTheme.BRAND_RED, _go_back)
	buttons.add_child(_back)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_ESCAPE:
		_go_back()
		get_viewport().set_input_as_handled()
