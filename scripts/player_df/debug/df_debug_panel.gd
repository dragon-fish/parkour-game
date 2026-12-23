class_name DfDebugPanel
extends CanvasLayer

# dfgk browser/debug-panel.ts ([PKG] TuningPanel), the df player's F1 panel:
# debug switches, choices and actions on its first page, then one page of
# sliders per group of dials, laid out from what DfDials holds, so a dial added
# to a group shows here with no more work. A search box above the pages filters
# every page at once. What is off its default has its name in green, and so has
# the tab of the page it is on. Laid out again when what is registered changes, at the
# latest when opened.
#
# F1 IS TAKEN IN _input(), before ME's TuningPanel (which reads
# _unhandled_input()) can see it: while the df player is in the level this panel
# opens instead, and ME's is left exactly as it is.
#
# Controls other than the text fields take no keyboard focus: a focused
# checkbox would toggle on the jump key.

signal opened

## A slider runs from zero to this many times the dial's default (dfgk RANGE_FACTOR); one starting at zero runs to 1.
const RANGE_FACTOR := 3.0
const WIDTH := 440.0
const NAME_WIDTH := 170.0
const BACKGROUND := Color(20 / 255.0, 22 / 255.0, 26 / 255.0, 0.92)
const TAB_ON := Color(0x5a / 255.0, 0x6f / 255.0, 0x8a / 255.0)
const HIT := " •"
## The name of a control or a page off its default.
const CHANGED := Color(0.35, 1.0, 0.45)

var dials: DfDials

var _root: PanelContainer
var _search: LineEdit
var _bar: HFlowContainer
var _body: VBoxContainer
var _pages: Array[ScrollContainer] = []
var _tabs: Array[Button] = []
## Every group row with what the search box matches it against: "group/field",
## lowercase.
var _rows: Array[Dictionary] = []
## Per page, the callables bringing its controls back in line with what they
## control.
var _syncs: Array = []
## Per page, its names: {label: Label, changed: Callable}.
var _names: Array = []
var _dirty := true
var _shown := 0

func _init(p_dials: DfDials) -> void:
	dials = p_dials
	name = "DfDebugPanel"
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	dials.on_registered = func() -> void: _dirty = true
	dials.on_synced = sync

func _ready() -> void:
	_root = PanelContainer.new()
	var theme := Theme.new()
	theme.default_font_size = 12
	_root.theme = theme
	var style := StyleBoxFlat.new()
	style.bg_color = BACKGROUND
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	_root.add_theme_stylebox_override("panel", style)
	_root.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_root.offset_left = 12.0
	_root.offset_right = 12.0 + WIDTH
	_root.offset_top = 10.0
	_root.offset_bottom = -10.0
	add_child(_root)
	_body = VBoxContainer.new()
	_root.add_child(_body)
	_search = LineEdit.new()
	_search.placeholder_text = "search dials"
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_text: String) -> void: _filter())
	_body.add_child(_search)
	_bar = HFlowContainer.new()
	_bar.add_theme_constant_override("h_separation", 3)
	_bar.add_theme_constant_override("v_separation", 3)
	_body.add_child(_bar)
	_set_open(false)

var open: bool:
	get:
		return visible

func toggle() -> void:
	_set_open(not visible)
	# Released to drag the sliders; taken back for the game.
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if visible else Input.MOUSE_MODE_CAPTURED

func _set_open(on: bool) -> void:
	visible = on
	# A CanvasLayer's visibility does not reach its Controls' own checks.
	_root.visible = on
	if on:
		sync()
		opened.emit()

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.physical_keycode != KEY_F1 or not key.pressed:
		return
	get_viewport().set_input_as_handled()
	if key.echo or key.alt_pressed or key.meta_pressed or key.ctrl_pressed or key.shift_pressed:
		return
	if get_tree().paused and not visible:
		return
	toggle()

func _process(_delta: float) -> void:
	if not visible:
		return
	# The pause menu takes the screen.
	if get_tree().paused:
		_set_open(false)
		return
	if _shown < _syncs.size():
		_refresh(_shown)

## Shows every control's value again: after a change made from outside the panel.
func sync() -> void:
	if not visible:
		return
	if _dirty:
		_build()
	for i in _syncs.size():
		_refresh(i)

func _refresh(page: int) -> void:
	for refresh: Callable in _syncs[page]:
		refresh.call()
	var any := false
	for entry: Dictionary in _names[page]:
		var changed: bool = (entry.changed as Callable).call()
		any = any or changed
		_tint(entry.label, changed)
	_tint(_tabs[page], any)

func _tint(control: Control, changed: bool) -> void:
	if changed == control.has_theme_color_override("font_color"):
		return
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		if changed:
			control.add_theme_color_override(state, CHANGED)
		else:
			control.remove_theme_color_override(state)

## The pages' titles, in order.
func page_titles() -> PackedStringArray:
	var out := PackedStringArray()
	for tab in _tabs:
		out.append(tab.text.trim_suffix(HIT))
	return out

## Shows page `index`.
func show_page(index: int) -> void:
	_shown = clampi(index, 0, _pages.size() - 1)
	for i in _pages.size():
		_pages[i].visible = i == _shown
		_tabs[i].set_pressed_no_signal(i == _shown)

## Filters every page by `query`, as the search box does.
func search(query: String) -> void:
	_search.text = query
	_filter()

func _build() -> void:
	_dirty = false
	for page in _pages:
		page.queue_free()
		_body.remove_child(page)
	for tab in _tabs:
		tab.queue_free()
		_bar.remove_child(tab)
	_pages.clear()
	_tabs.clear()
	_rows.clear()
	_syncs.clear()
	_names.clear()

	var first := _page("debug")
	for s: Dictionary in dials.switches:
		var box := _checkbox()
		box.toggled.connect(func(on: bool) -> void: dials.change(s, on))
		_sync_on(func() -> void: box.set_pressed_no_signal((s.get as Callable).call()))
		first.add_child(_row(s.label, [box], DfDials.control_changed.bind(s), "on" if s.default else "off"))
	for c: Dictionary in dials.choices:
		var select := OptionButton.new()
		select.focus_mode = Control.FOCUS_NONE
		for option: String in c.options:
			select.add_item(option)
		select.item_selected.connect(func(index: int) -> void: dials.change(c, c.options[index]))
		_sync_on(func() -> void: select.select(c.options.find((c.get as Callable).call())))
		first.add_child(_row(c.label, [select], DfDials.control_changed.bind(c), c.default))
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 6)
	for a: Dictionary in dials.actions:
		var button := Button.new()
		button.text = a.label
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(a.run)
		buttons.add_child(button)
	first.add_child(buttons)

	for group: Dictionary in dials.groups:
		var page := _page(group.title)
		var index := _pages.size() - 1
		var changed: Callable = group.changed
		for field: Dictionary in group.fields:
			var start: Variant = field.target.get(field.property)
			var row: Control
			if typeof(start) == TYPE_BOOL:
				var box := _checkbox()
				box.toggled.connect(func(on: bool) -> void:
					field.target.set(field.property, on)
					if changed.is_valid():
						changed.call())
				_sync_on(func() -> void: box.set_pressed_no_signal(field.target.get(field.property)))
				row = _row(field.label, [box], DfDials.field_changed.bind(field), "on" if field.default else "off")
			else:
				row = _slider(field, float(field.default), typeof(start) == TYPE_INT, changed)
			page.add_child(row)
			_rows.append({row = row, key = ("%s/%s" % [group.title, field.label]).to_lower(), page = index})
	show_page(mini(_shown, _pages.size() - 1))
	_filter()

func _page(title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_body.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)
	var tab := Button.new()
	tab.text = title
	tab.toggle_mode = true
	tab.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover"]:
		tab.add_theme_stylebox_override(state, _tab_style(false))
	for state in ["pressed", "hover_pressed"]:
		tab.add_theme_stylebox_override(state, _tab_style(true))
	var index := _pages.size()
	tab.pressed.connect(func() -> void: show_page(index))
	_bar.add_child(tab)
	_pages.append(scroll)
	_tabs.append(tab)
	_syncs.append([])
	_names.append([])
	return column

func _tab_style(on: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = TAB_ON if on else Color(0.2, 0.2, 0.2)
	style.border_color = Color(0.27, 0.27, 0.27)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	return style

func _sync_on(refresh: Callable) -> void:
	(_syncs[_syncs.size() - 1] as Array).append(refresh)

func _checkbox() -> CheckBox:
	var box := CheckBox.new()
	box.focus_mode = Control.FOCUS_NONE
	# The theme's unticked box is all but black on this background.
	box.modulate = Color(1.8, 1.8, 1.8)
	return box

func _row(text: String, controls: Array, changed: Callable, default: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var label := Label.new()
	label.text = text
	label.tooltip_text = "%s (default %s)" % [text, default]
	(_names[_names.size() - 1] as Array).append({label = label, changed = changed})
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.custom_minimum_size = Vector2(NAME_WIDTH, 0)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	for control: Control in controls:
		row.add_child(control)
	return row

func _slider(field: Dictionary, start: float, whole: bool, changed: Callable) -> HBoxContainer:
	var target: Object = field.target
	var property: String = field.property
	var span := 1.0 if start == 0.0 else absf(start) * RANGE_FACTOR
	var range_bar := HSlider.new()
	range_bar.focus_mode = Control.FOCUS_NONE
	range_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	range_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	range_bar.min_value = -span if start < 0.0 else 0.0
	range_bar.max_value = 0.0 if start < 0.0 else span
	range_bar.step = span / 300.0
	var number := LineEdit.new()
	number.custom_minimum_size = Vector2(64, 0)
	var reset := Button.new()
	reset.text = "↺"
	reset.focus_mode = Control.FOCUS_NONE
	reset.tooltip_text = "back to %s" % String.num(start, 4)
	var shown := func() -> void:
		var value := float(target.get(property))
		range_bar.set_value_no_signal(value)
		if not number.has_focus():
			number.text = String.num(value, 4)
		# Hidden but still taking its room, as dfgk's visibility: hidden.
		var differs := DfDials.field_changed(field)
		reset.modulate.a = 1.0 if differs else 0.0
		reset.disabled = not differs
	var write := func(value: float) -> void:
		if not is_finite(value) or value == float(target.get(property)):
			return
		target.set(property, roundi(value) if whole else value)
		if changed.is_valid():
			changed.call()
		shown.call()
	range_bar.value_changed.connect(write)
	number.text_submitted.connect(func(text: String) -> void:
		number.release_focus()
		if text.is_valid_float():
			write.call(text.to_float()))
	number.focus_exited.connect(func() -> void:
		if number.text.is_valid_float():
			write.call(number.text.to_float()))
	reset.pressed.connect(func() -> void: write.call(start))
	_sync_on(shown)
	shown.call()
	return _row(field.label, [range_bar, number, reset], DfDials.field_changed.bind(field), String.num(start, 4))

## [PKG] Every page filtered at once; a page with a match is marked on its tab.
func _filter() -> void:
	var q := _search.text.strip_edges().to_lower()
	var hits := {}
	for entry: Dictionary in _rows:
		var hit := q.is_empty() or (entry.key as String).contains(q)
		(entry.row as Control).visible = hit
		if hit and not q.is_empty():
			hits[entry.page] = true
	for i in _tabs.size():
		var title := _tabs[i].text.trim_suffix(HIT)
		_tabs[i].text = title + HIT if hits.has(i) else title
