class_name MeSettingsMenu
extends Control

# ME-styled settings page: three-part composition per the spec -- a left
# column of TEXT_BLUE labels, a middle column of controls (a stepper pair for
# window_mode/window_size, red-filled HSliders for sensitivity/fov/volume), a
# top-right description Label that reflects whichever row is currently
# hovered, and a bottom-right row of three red skewed buttons (默认/保存设置/
# 取消). Pushed in place of PauseUi's menu list on 设置; the main menu is
# expected to reuse this same Control later.
#
# Edits happen on a WORKING COPY loaded fresh from SettingsStore each time the
# page opens (see reload()) -- nothing touches disk or the live engine until
# 保存设置 is pressed. 取消 and 默认 both leave the file untouched; 默认 only
# resets the in-memory copy and the on-screen controls, it does NOT save
# (spec: "不落盘").
#
# Key bindings are part of that same working copy (`bindings`): a rebind takes
# effect on 保存设置, 取消 throws it away, 默认 and 恢复默认按键 reset it without
# saving. The left column scrolls, because the binding section does not fit
# under the other rows.

signal closed

## window_mode row's option values, in stepper order. Godot's own
## WINDOW_MODE_FULLSCREEN is already borderless-fullscreen; "无边框" here is
## the other thing the word means -- a windowed window with no frame.
const WINDOW_MODES := ["windowed", "borderless", "fullscreen"]
const WINDOW_MODE_LABELS := {"windowed": "窗口化", "borderless": "无边框窗口", "fullscreen": "全屏"}

## window_size row's presets, in stepper order (ascending): 16:9 all the way
## up, 540p to 2K (✅ the owner). Every one is 1920x1080 scaled, so the
## viewport's stretch never has to letterbox or resample unevenly -- and
## 1440x810 is in the list because SettingsStore.defaults() ships it, and a
## never-saved page must display the size actually applied rather than the
## nearest lookalike.
const WINDOW_SIZES: Array[Vector2i] = [
	Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1440, 810),
	Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440),
]

## antialiasing row's option values, in stepper order (cheapest first).
const ANTIALIASING := ["off", "fxaa", "msaa_2x", "msaa_4x"]
const ANTIALIASING_LABELS := {
	"off": "关闭", "fxaa": "FXAA", "msaa_2x": "MSAA 2×", "msaa_4x": "MSAA 4×",
}

## lighting row's labels, in SettingsStore.LIGHTING_MODES order.
const LIGHTING_LABELS := {"classic": "经典 ME 光照", "hybrid": "混合光照", "modern": "现代光照"}

## player_model row's labels, in SettingsStore.PLAYER_MODELS order.
const PLAYER_MODEL_LABELS := {"me": "ME 原味", "df": "DF"}

## Whether the player_model row is built. ON ONLY FROM THE MAIN MENU, which
## sets it before adding the page: a level runs one player from load to exit,
## and the pause menu's copy of this page must not offer to change it.
var show_player_model := false

## Stepper rows that are an on/off switch.
const _SWITCH_KEYS := ["small_third_person_body", "ragdoll_first_person", "physics_props"]

## Rows that are a BUTTON rather than a value: they do something once and have
## nothing to save. THE THIRD ROW KIND -- before this there were only steppers
## and sliders, and the build loop below routes on this list.
const _ACTION_KEYS := ["replay_tutorial"]
const _ACTION_LABELS := {"replay_tutorial": "重玩新手教程"}

const _ROWS := [
	{"key": "window_mode", "label": "窗口模式", "desc": "窗口化、无边框窗口，或全屏。"},
	{"key": "window_size", "label": "窗口大小", "desc": "选择窗口化模式下的分辨率，全屏时不可用。"},
	{"key": "antialiasing", "label": "抗锯齿", "desc": "消除画面边缘的锯齿。FXAA 性能开销小，但效果一般；MSAA 效果更好，倍数越高越清晰，也越吃性能。"},
	{"key": "sensitivity", "label": "鼠标灵敏度", "desc": "调整视角转动的鼠标灵敏度。"},
	{"key": "fov", "label": "视野 FOV", "desc": "调整摄像机基准视野角度。"},
	{"key": "volume", "label": "总音量", "desc": "调整主音量大小。"},
	{"key": "small_third_person_body", "label": "第三人称小体型", "desc": "第三人称下把角色模型缩小到 85%，人物与场景的比例会更舒服。只影响观感，不改变碰撞与动作，因此部分手部动作可能碰不到或穿过物体。"},
	{"key": "ragdoll_first_person", "label": "第一人称布娃娃", "desc": "在第一人称下死亡时，镜头留在角色头上，跟着身体一起摔。关闭后切到第三人称。第三人称下死亡始终是第三人称。死亡期间随时可以按切换视角键换过来，这个设置会跟着改。只对 DF 动作模型生效。"},
	{"key": "physics_props", "label": "物理模拟", "desc": "布料会随风飘动、被人推开，纸箱可以撞开。关闭后布料停在原本的形状，纸箱不再移动，能提高帧数。"},
	{"key": "lighting", "label": "光照", "desc": "只对镜之边缘的关卡生效。经典 ME 光照使用原版烘焙的光照贴图，还原原作的画面，开销也小。混合光照保留烘焙的灯光与环境光，太阳换成实时的，场景投下实时阴影，开销略高于经典。现代光照改用实时的太阳与灯光，加上全局光照，一切物体都投下实时阴影，但更吃性能。"},
	{"key": "player_model", "label": "动作模型", "desc": "进入关卡时使用的角色动作。ME 原味是对原版《镜之边缘》动作逻辑的移植；DF 是 dfish-game-kit 版的动作与手感。只能在主菜单里切换，从下一次进入关卡起生效。"},
	{"key": "replay_tutorial", "label": "新手教程", "desc": "回到开场画面重玩一次新手教程。这不会清除任何已保存的进度。"},
]

const _DEFAULT_DESCRIPTION := "将鼠标移到左侧设置项上查看说明。"
const _ROW_HEIGHT := 40.0

const _BINDING_HELP := "点击一个按键槽位，再按下新的按键、鼠标按键或滚动滚轮。Esc 取消，Delete / Backspace 清空该槽位。"
const _CAPTURE_PROMPT := "请按下按键…"
const _CAPTURE_HELP := "按下键盘按键、鼠标按键或滚动滚轮。Esc 取消，Delete / Backspace 清空该槽位。"
const _CAPTURE_TITLE := "请按下要绑定到「%s」的按键"
const _CAPTURE_HINT := "键盘按键、鼠标按键或滚轮均可
Esc 取消　　Delete / Backspace 清空"
const _RESERVED_HELP := "「%s」是保留按键，不能绑定。请换一个按键，或按 Esc 取消。"
const _EMPTY_SLOT := "—"
const _CONFLICT_QUESTION := "此按键已绑定「%s」，是否取代？"
const _SLOT_COLOR := Color(0.55, 0.62, 0.72)

var _working: Dictionary
## The display-change probation (see _on_save_pressed): the dialog, its
## countdown, and the settings to fall back to.
var _revert_dialog: Control
var _revert_countdown_label: Label
var _revert_left: float = 0.0
var _reverting_to: Dictionary = {}
var _description_label: Label
var _rows_parent: VBoxContainer
var _buttons_parent: Control
## key -> Label, the stepper rows' current-value display.
var _stepper_value_labels: Dictionary = {}
## key -> [left Button, right Button] -- window_size's pair gets dimmed/
## disabled while window_mode is fullscreen.
var _stepper_buttons: Dictionary = {}
## key -> HSlider, the three slider rows.
var _sliders: Dictionary = {}
## key -> Label, the sliders' current-value display.
var _slider_value_labels: Dictionary = {}
## action id -> [primary Button, secondary Button], the binding slots.
var _binding_buttons: Dictionary = {}
## The slot waiting for an input: {action, slot}, or {} when none is.
var _capture: Dictionary = {}
## The conflict being asked about: {action, slot, binding, holder}, or {}.
var _conflict: Dictionary = {}
var _conflict_dialog: Control
## The modal shown while a slot waits for an input, and its hint line (which
## turns into the reserved-key refusal when one is pressed).
var _capture_overlay: Control
var _capture_hint: Label

func _ready() -> void:
	theme = MeTheme.ui_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_working = SettingsStore.load_settings()
	_build_ui()
	_refresh_controls()

## Re-reads the settings file into a fresh working copy and syncs every
## control to it. Called by PauseUi each time the settings page is shown, so
## a previous visit's 取消/保存设置 is never stale on reopen.
func reload() -> void:
	_working = SettingsStore.load_settings()
	_capture = {}
	_hide_capture_overlay()
	_close_conflict()
	_refresh_controls()

func _build_ui() -> void:
	# Full-screen wash behind the panel (the reference's pale field).
	var wash := ColorRect.new()
	wash.color = Color(0.93, 0.95, 0.98, 0.98)
	wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wash)

	# The reference's grey-blue page title, top-left of screen, above the
	# panel: 「设置」.
	var title := Label.new()
	title.text = "设置"
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.55, 0.62, 0.72))
	MeTheme.fit_shadow(title)
	title.position = Vector2(220.0, 90.0)
	add_child(title)

	# Centred, hairline-bordered panel -- the composition's anchor.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MeTheme.panel_style())
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -620.0
	panel.offset_right = 620.0
	panel.offset_top = -340.0
	panel.offset_bottom = 340.0
	add_child(panel)

	var inner := Control.new()
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(inner)

	# The left column scrolls: the binding section runs well past the panel.
	# Its height stops short of the bottom buttons' row, which sits to the
	# right of it anyway.
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_TOP_LEFT)
	scroll.position = Vector2(56.0, 40.0)
	scroll.size = Vector2(700.0, 600.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	inner.add_child(scroll)

	var rows_box := VBoxContainer.new()
	rows_box.custom_minimum_size = Vector2(640.0, 0.0)
	rows_box.add_theme_constant_override("separation", 26.0)
	rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scroll.add_child(rows_box)

	_description_label = Label.new()
	_description_label.text = _DEFAULT_DESCRIPTION
	_description_label.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
	MeTheme.fit_shadow(_description_label)
	_description_label.add_theme_font_size_override("font_size", 20)
	_description_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_description_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_description_label.position = Vector2(-400.0, 56.0)
	_description_label.custom_minimum_size = Vector2(344.0, 140.0)
	inner.add_child(_description_label)
	_rows_parent = rows_box
	_buttons_parent = inner

	for row in _ROWS:
		var key: String = row["key"]
		if key == "replay_tutorial" and not ProgressStore.tutorial_enabled:
			continue
		if key == "player_model" and not show_player_model:
			continue
		var desc: String = row["desc"]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 18.0)
		_rows_parent.add_child(line)

		var label := Label.new()
		label.text = row["label"]
		label.custom_minimum_size = Vector2(140.0, _ROW_HEIGHT)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
		MeTheme.fit_shadow(label)
		label.add_theme_font_size_override("font_size", 20)
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.mouse_entered.connect(_show_description.bind(desc))
		line.add_child(label)

		if key in _ACTION_KEYS:
			_build_action(line, key, desc)
		elif key in ["window_mode", "window_size", "antialiasing", "lighting", "player_model"] \
				or key in _SWITCH_KEYS:
			_build_stepper(line, key, desc)
		else:
			_build_slider(line, key, desc)

	_build_binding_section()

	var buttons := HBoxContainer.new()
	buttons.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	buttons.position = Vector2(-436.0, -100.0)
	buttons.custom_minimum_size = Vector2(400.0, 48.0)
	buttons.add_theme_constant_override("separation", 12.0)
	_buttons_parent.add_child(buttons)

	buttons.add_child(_make_bottom_button("默认", _on_default_pressed))
	buttons.add_child(_make_bottom_button("保存设置", _on_save_pressed))
	buttons.add_child(_make_bottom_button("取消", _on_cancel_pressed))

func _make_bottom_button(text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(120.0, 44.0)
	button.add_theme_stylebox_override("normal", MeTheme.button_style(MeTheme.BRAND_RED))
	button.add_theme_stylebox_override("hover", MeTheme.button_style(MeTheme.BRAND_RED.lightened(0.12)))
	button.add_theme_stylebox_override("pressed", MeTheme.button_style(MeTheme.BRAND_RED.darkened(0.12)))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.pressed.connect(handler)
	return button

func _build_stepper(line: HBoxContainer, key: String, desc: String) -> void:
	var left := _arrow_button("←")
	left.pressed.connect(_on_stepper_step.bind(key, -1))
	left.mouse_entered.connect(_show_description.bind(desc))
	line.add_child(left)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(160.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.add_theme_font_size_override("font_size", 22)
	value_label.add_theme_color_override("font_color", Color(0.16, 0.28, 0.45))
	MeTheme.fit_shadow(value_label)
	value_label.mouse_filter = Control.MOUSE_FILTER_STOP
	value_label.mouse_entered.connect(_show_description.bind(desc))
	line.add_child(value_label)
	_stepper_value_labels[key] = value_label

	var right := _arrow_button("→")
	right.pressed.connect(_on_stepper_step.bind(key, 1))
	right.mouse_entered.connect(_show_description.bind(desc))
	line.add_child(right)

	_stepper_buttons[key] = [left, right]

## The reference's red arrow glyphs: no box, red text, brightening on hover.
func _arrow_button(glyph: String) -> Button:
	var button := Button.new()
	button.text = glyph
	button.flat = true
	button.custom_minimum_size = Vector2(40.0, 0.0)
	button.add_theme_font_size_override("font_size", 26)
	button.add_theme_color_override("font_color", MeTheme.BRAND_RED)
	MeTheme.fit_shadow(button)
	button.add_theme_color_override("font_hover_color", MeTheme.BRAND_RED.lightened(0.25))
	button.add_theme_color_override("font_pressed_color", MeTheme.BRAND_RED.darkened(0.2))
	button.add_theme_color_override("font_disabled_color", Color(0.6, 0.65, 0.72))
	return button

func _build_slider(line: HBoxContainer, key: String, desc: String) -> void:
	var slider := HSlider.new()
	slider.custom_minimum_size = Vector2(220.0, 0.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match key:
		"sensitivity":
			slider.min_value = 0.0005
			slider.max_value = 0.01
			slider.step = 0.0001
		"fov":
			slider.min_value = 60.0
			slider.max_value = 110.0
			slider.step = 1.0
		"volume":
			# The slider carries AMPLITUDE, and the log curve to decibels
			# happens in SettingsStore.apply_global(). A slider that moved
			# decibels evenly would spend its top half between "loud" and
			# "slightly less loud".
			slider.min_value = 0.0
			slider.max_value = 1.0
			slider.step = 0.01

	MeTheme.dress_slider(slider)
	# The page scrolls now; a wheel notch over a slider must scroll the page,
	# not change the value the pointer happened to rest on.
	slider.scrollable = false

	slider.mouse_entered.connect(_show_description.bind(desc))
	slider.value_changed.connect(_on_slider_changed.bind(key))
	line.add_child(slider)
	_sliders[key] = slider

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(80.0, 0.0)
	value_label.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
	MeTheme.fit_shadow(value_label)
	line.add_child(value_label)
	_slider_value_labels[key] = value_label

## 按键绑定: a heading with 恢复默认按键 beside it, then one row per
## InputBindings action -- its name and its two slots.
func _build_binding_section() -> void:
	var heading_line := HBoxContainer.new()
	heading_line.add_theme_constant_override("separation", 18.0)
	_rows_parent.add_child(heading_line)

	var heading := Label.new()
	heading.text = "按键绑定"
	heading.custom_minimum_size = Vector2(140.0, _ROW_HEIGHT)
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 26)
	heading.add_theme_color_override("font_color", Color(0.55, 0.62, 0.72))
	MeTheme.fit_shadow(heading)
	heading.mouse_filter = Control.MOUSE_FILTER_STOP
	heading.mouse_entered.connect(_show_description.bind(_BINDING_HELP))
	heading_line.add_child(heading)

	var reset := _make_bottom_button("恢复默认按键", _on_reset_bindings_pressed)
	reset.custom_minimum_size = Vector2(200.0, _ROW_HEIGHT)
	reset.mouse_entered.connect(_show_description.bind("把所有按键恢复为默认值。保存设置后生效。"))
	heading_line.add_child(reset)

	for action in InputBindings.ACTIONS:
		var desc: String = "%s\n\n%s" % [action.desc, _BINDING_HELP]
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 18.0)
		_rows_parent.add_child(line)

		var label := Label.new()
		label.text = action.label
		label.custom_minimum_size = Vector2(140.0, _ROW_HEIGHT)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
		MeTheme.fit_shadow(label)
		label.add_theme_font_size_override("font_size", 20)
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		label.mouse_entered.connect(_show_description.bind(desc))
		line.add_child(label)

		var slots: Array[Button] = []
		for slot in InputBindings.SLOTS:
			var button := Button.new()
			button.custom_minimum_size = Vector2(200.0, _ROW_HEIGHT)
			button.add_theme_font_size_override("font_size", 18)
			button.add_theme_color_override("font_color", Color.WHITE)
			button.add_theme_color_override("font_hover_color", Color.WHITE)
			button.add_theme_color_override("font_pressed_color", Color.WHITE)
			button.add_theme_color_override("font_focus_color", Color.WHITE)
			# ON RELEASE, which is Button's default but is load-bearing here:
			# the capture then starts after the click that asked for it has
			# finished, and the next press is the binding -- never that click.
			button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
			# Keyboard focus would let Enter or Space re-trigger a slot once
			# capture ends, and Space is a key a player binds.
			button.focus_mode = Control.FOCUS_NONE
			button.pressed.connect(_begin_capture.bind(action.id, slot))
			button.mouse_entered.connect(_show_description.bind(desc))
			line.add_child(button)
			slots.append(button)
		_binding_buttons[action.id] = slots

## An action row: one red button, no value, nothing saved. It runs the moment
## it is pressed -- 保存设置 has nothing to do with it.
func _build_action(line: HBoxContainer, key: String, desc: String) -> void:
	var button := _make_bottom_button(_ACTION_LABELS.get(key, key), _action_handler(key))
	button.custom_minimum_size = Vector2(200.0, _ROW_HEIGHT)
	button.mouse_entered.connect(_show_description.bind(desc))
	line.add_child(button)

func _action_handler(key: String) -> Callable:
	if key == "replay_tutorial":
		return _on_replay_tutorial_pressed
	return func() -> void: pass

## 重玩新手教程: back to the click-to-start screen, with the next click there
## pointed at the tutorial instead of the menu.
##
## THE ARMING IS PER SESSION, NEVER SAVED. Written to disk it would send the
## player into the tutorial on every launch from then on, with the settings row
## that caused it three screens away.
func _on_replay_tutorial_pressed() -> void:
	ProgressStore.replay_requested = true
	closed.emit()
	# The same route the pause menu's own row takes, so there is one way back
	# to the front door rather than two that can drift apart.
	PauseUi.go_to_main_menu()

## Esc anywhere on this page = 取消 (✅ the owner could not find a way back
## from the main menu's settings). Runs on the page itself so BOTH hosts get
## it; child controls see unhandled input before the PauseUi autoload, so
## its own Esc fallback never double-fires.
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey and (event as InputEventKey).pressed \
			and not (event as InputEventKey).echo \
			and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		_on_cancel_pressed()
		get_viewport().set_input_as_handled()

## Binding capture and the conflict dialog take input in _input(), AHEAD of
## the GUI and of every _unhandled_input(): the input being captured must do
## nothing else -- a click must not press a button under the pointer, a wheel
## notch must not scroll the page, and Esc must cancel the capture, not close
## this page (_unhandled_input above) or the pause menu (PauseUi).
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if not _conflict.is_empty():
		# The dialog's own buttons take the mouse; Esc answers 取消.
		if event is InputEventKey:
			var key_event := event as InputEventKey
			if key_event.pressed and not key_event.echo \
					and key_event.physical_keycode == KEY_ESCAPE:
				_close_conflict()
			get_viewport().set_input_as_handled()
		return
	if _capture.is_empty():
		return
	if event is InputEventKey:
		get_viewport().set_input_as_handled()
		var key_event := event as InputEventKey
		if not key_event.pressed or key_event.echo:
			return
		match key_event.physical_keycode:
			KEY_ESCAPE:
				_end_capture()
			KEY_DELETE, KEY_BACKSPACE:
				_assign(_capture.action, _capture.slot, {})
				_end_capture()
			_:
				_offer(InputBindings.from_event(key_event))
	elif event is InputEventMouseButton:
		# Releases too: the release of a captured click must not land on
		# whatever is under the pointer.
		get_viewport().set_input_as_handled()
		if (event as InputEventMouseButton).pressed:
			_offer(InputBindings.from_event(event))

func _begin_capture(action: String, slot: int) -> void:
	_capture = {action = action, slot = slot}
	_show_description(_CAPTURE_HELP)
	_show_capture_overlay(action)
	_refresh_bindings()

func _end_capture() -> void:
	_capture = {}
	_hide_capture_overlay()
	_refresh_bindings()

## A modal over the whole page while a slot waits for its input. The input
## itself is taken in _input() before the GUI either way; the overlay is what
## makes that visible -- with only the slot's own label changing, a wheel
## notch meant as a binding reads as "the list should have scrolled", and a
## click meant as one reads as a press on whatever is under the pointer.
func _show_capture_overlay(action: String) -> void:
	_hide_capture_overlay()
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var dim := ColorRect.new()
	dim.color = MeTheme.BACKDROP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", MeTheme.panel_style())
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -280.0
	panel.offset_right = 280.0
	panel.offset_top = -90.0
	panel.offset_bottom = 90.0
	overlay.add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18.0)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(column)

	var title := Label.new()
	title.text = _CAPTURE_TITLE % InputBindings.action_label(action)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
	MeTheme.fit_shadow(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	_capture_hint = Label.new()
	_capture_hint.text = _CAPTURE_HINT
	_capture_hint.add_theme_font_size_override("font_size", 18)
	_capture_hint.add_theme_color_override("font_color", MeTheme.TEXT_BLUE)
	MeTheme.fit_shadow(_capture_hint)
	_capture_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_capture_hint)

	_capture_overlay = overlay
	add_child(overlay)

func _hide_capture_overlay() -> void:
	if _capture_overlay != null and is_instance_valid(_capture_overlay):
		_capture_overlay.queue_free()
	_capture_overlay = null
	_capture_hint = null

## The captured input, applied to the slot being captured: assigned, refused
## as reserved, or put to the player as a conflict.
func _offer(binding: Dictionary) -> void:
	if binding.is_empty():
		return
	if InputBindings.is_reserved(binding):
		# Stays in capture: the player was asked for a key and has not given
		# one that can be used.
		var refusal := _RESERVED_HELP % InputBindings.binding_label(binding)
		_show_description(refusal)
		if _capture_hint != null:
			_capture_hint.text = refusal
		return
	var action: String = _capture.action
	var slot: int = _capture.slot
	var holder := InputBindings.owner_of(_working.bindings, binding)
	if holder == action:
		# Already this action's, in this slot or the other: nothing to change.
		_end_capture()
		return
	if holder.is_empty():
		_assign(action, slot, binding)
		_end_capture()
		return
	_ask_to_replace(action, slot, binding, holder)

func _assign(action: String, slot: int, binding: Dictionary) -> void:
	_working.bindings[action][slot] = binding.duplicate()

## The conflict rule: the input already belongs to another action. 确定 takes
## it from that action and gives it to this one; 取消 changes nothing at all.
func _ask_to_replace(action: String, slot: int, binding: Dictionary, holder: String) -> void:
	_close_conflict()
	_capture = {}
	_hide_capture_overlay()
	_conflict = {action = action, slot = slot, binding = binding, holder = holder}
	_conflict_dialog = MeTheme.confirm_dialog(
		_CONFLICT_QUESTION % InputBindings.action_label(holder), "取消", "确定",
		_on_conflict_confirmed)
	# 取消 and a click on the backdrop both just hide the overlay (MeTheme's
	# own behaviour); hidden is answered here, as a refusal.
	_conflict_dialog.visibility_changed.connect(func() -> void:
		if _conflict_dialog != null and not _conflict_dialog.visible:
			_close_conflict())
	add_child(_conflict_dialog)
	_refresh_bindings()

func _on_conflict_confirmed() -> void:
	if _conflict.is_empty():
		return
	var slots: Array = _working.bindings[_conflict.holder]
	for i in slots.size():
		if InputBindings.same(slots[i], _conflict.binding):
			slots[i] = {}
	_assign(_conflict.action, _conflict.slot, _conflict.binding)
	_close_conflict()

## Ends the conflict, whatever its answer was: the dialog goes away and the
## slots show the working copy as it now stands.
func _close_conflict() -> void:
	_conflict = {}
	if _conflict_dialog != null and is_instance_valid(_conflict_dialog):
		var dialog := _conflict_dialog
		_conflict_dialog = null
		dialog.queue_free()
	_conflict_dialog = null
	if not _binding_buttons.is_empty():
		_refresh_bindings()

## 恢复默认按键: the bindings back to their defaults, and nothing else -- NOT
## saved until 保存设置, like 默认.
func _on_reset_bindings_pressed() -> void:
	_capture = {}
	_hide_capture_overlay()
	_working.bindings = InputBindings.defaults()
	_refresh_bindings()

func _refresh_bindings() -> void:
	for action_id in _binding_buttons:
		var buttons: Array = _binding_buttons[action_id]
		for slot in buttons.size():
			var button: Button = buttons[slot]
			var capturing: bool = not _capture.is_empty() \
				and _capture.action == action_id and _capture.slot == slot
			var text := InputBindings.binding_label(_working.bindings[action_id][slot])
			if capturing:
				text = _CAPTURE_PROMPT
			elif text.is_empty():
				text = _EMPTY_SLOT
			button.text = text
			var bg: Color = MeTheme.BRAND_RED if capturing else _SLOT_COLOR
			button.add_theme_stylebox_override("normal", MeTheme.button_style(bg))
			button.add_theme_stylebox_override("hover", MeTheme.button_style(bg.lightened(0.12)))
			button.add_theme_stylebox_override("pressed", MeTheme.button_style(bg.darkened(0.12)))

func _show_description(desc: String) -> void:
	_description_label.text = desc

func _on_stepper_step(key: String, delta: int) -> void:
	if key == "window_mode":
		var index := WINDOW_MODES.find(_working.window_mode)
		if index < 0:
			index = 0
		_working.window_mode = WINDOW_MODES[wrapi(index + delta, 0, WINDOW_MODES.size())]
	elif key == "window_size":
		if _working.window_mode == "fullscreen":
			return
		var index := _window_size_index(_working.window_size)
		_working.window_size = WINDOW_SIZES[wrapi(index + delta, 0, WINDOW_SIZES.size())]
	elif key == "antialiasing":
		var index := ANTIALIASING.find(_working.antialiasing)
		if index < 0:
			index = 0
		_working.antialiasing = ANTIALIASING[wrapi(index + delta, 0, ANTIALIASING.size())]
	elif key == "lighting":
		var modes := SettingsStore.LIGHTING_MODES
		var index := maxi(modes.find(_working.lighting), 0)
		_working.lighting = modes[wrapi(index + delta, 0, modes.size())]
	elif key == "player_model":
		var models := SettingsStore.PLAYER_MODELS
		var index := maxi(models.find(_working.player_model), 0)
		_working.player_model = models[wrapi(index + delta, 0, models.size())]
	elif key in _SWITCH_KEYS:
		_working[key] = not bool(_working[key])
	_refresh_controls()

func _on_slider_changed(value: float, key: String) -> void:
	_working[key] = value
	_refresh_slider_label(key)

## 默认: resets the working copy (and every control) to SettingsStore.defaults()
## -- NOT saved until 保存设置 is pressed afterwards.
func _on_default_pressed() -> void:
	_working = SettingsStore.defaults()
	_refresh_controls()

## Seconds the display change is on probation before it reverts itself.
const DISPLAY_REVERT_SECONDS := 15.0
## The keys whose change can leave a player unable to see the screen they
## would have to click to undo it.
const DISPLAY_KEYS := ["window_mode", "window_size"]

## 保存设置: writes the working copy to disk and applies it live -- except
## that a DISPLAY change goes on probation first (✅ the owner: 改分辨率或
## 窗口化/全屏时进入 15 秒倒计时，没点确定就回退). A mode the monitor cannot
## show, or a window larger than the screen, otherwise leaves nothing on
## screen to click, and the settings on disk keep it that way at the next
## launch too.
func _on_save_pressed() -> void:
	var previous := SettingsStore.load_settings()
	var display_changed := false
	for key in DISPLAY_KEYS:
		if previous.get(key) != _working.get(key):
			display_changed = true
	SettingsStore.save_settings(_working)
	SettingsStore.apply_global(_working)
	_sync_window_memory()
	_apply_to_live_player()
	if display_changed and DisplayServer.get_name() not in ["headless", "embedded"]:
		_ask_to_keep_display(previous)
		return
	closed.emit()

## The probation dialog: keep the new display settings, or have them undone
## for you. Closing the page is deferred until the answer, so the player is
## never left looking at a menu they cannot read.
func _ask_to_keep_display(previous: Dictionary) -> void:
	if _revert_dialog != null and is_instance_valid(_revert_dialog):
		_revert_dialog.queue_free()
	_revert_left = DISPLAY_REVERT_SECONDS
	_reverting_to = previous
	var dialog := MeTheme.confirm_dialog(
		"", "保持此设置", "还原",
		func() -> void: _finish_display_probation(previous))
	# The stay button (MeTheme's own) hides the overlay; here it must also
	# end the probation, so the countdown does not fire into a closed page.
	_revert_dialog = dialog
	_revert_countdown_label = _find_first_label(dialog)
	_update_revert_label()
	add_child(dialog)
	for button in _find_buttons(dialog):
		if button.text == "保持此设置":
			button.pressed.connect(func() -> void: _keep_display())
	set_process(true)

func _process(delta: float) -> void:
	if _revert_dialog == null or not is_instance_valid(_revert_dialog) \
			or not _revert_dialog.visible:
		set_process(false)
		return
	_revert_left -= delta
	_update_revert_label()
	if _revert_left <= 0.0:
		_finish_display_probation(_reverting_to)

func _update_revert_label() -> void:
	if _revert_countdown_label != null and is_instance_valid(_revert_countdown_label):
		_revert_countdown_label.text = "保持这些显示设置吗？\n%d 秒后自动还原" \
			% maxi(ceili(_revert_left), 0)

## Accepted: the probation ends and the page closes as a normal save would.
func _keep_display() -> void:
	set_process(false)
	if _revert_dialog != null and is_instance_valid(_revert_dialog):
		_revert_dialog.queue_free()
		_revert_dialog = null
	closed.emit()

## Refused, or timed out: put back what was on disk before the save, apply
## it, and leave the page open on the restored values.
func _finish_display_probation(previous: Dictionary) -> void:
	set_process(false)
	if _revert_dialog != null and is_instance_valid(_revert_dialog):
		_revert_dialog.queue_free()
		_revert_dialog = null
	if previous.is_empty():
		closed.emit()
		return
	SettingsStore.save_settings(previous)
	SettingsStore.apply_global(previous)
	_working = previous.duplicate(true)
	_sync_window_memory()
	_refresh_controls()

func _find_first_label(node: Node) -> Label:
	for child in node.get_children():
		if child is Label:
			return child as Label
		var found := _find_first_label(child)
		if found != null:
			return found
	return null

func _find_buttons(node: Node) -> Array[Button]:
	var out: Array[Button] = []
	for child in node.get_children():
		if child is Button:
			out.append(child as Button)
		out.append_array(_find_buttons(child))
	return out

## The settings-page half of the window-size ownership rule (see
## settings_store.gd's apply_global() and window_memory.gd's own header
## comment): a deliberate 保存设置 choice has to update WindowMemory's own
## file too, or the very next boot would see user://window.cfg still holding
## the OLD dragged size, defer to it per that rule, and silently discard the
## choice just made here. Writes only the "size" key WindowMemory owns --
## "position" is left alone, since this page has no opinion on where the
## window sits on screen.
##
## Guarded the same way WindowMemory._ready() and apply_global() are: skipped
## in headless (no window to speak of, and this is also what keeps the
## headless test suite from ever touching the author's real
## user://window.cfg when these save/cancel/default tests run).
func _sync_window_memory() -> void:
	if DisplayServer.get_name() in ["headless", "embedded"]:
		return
	var cfg := ConfigFile.new()
	cfg.load(WindowMemory.PATH)  # preserve "position" if present; ignored on first run
	cfg.set_value("window", "size", _working.window_size)
	cfg.save(WindowMemory.PATH)

## 取消: discards the working copy by reloading from disk (a no-op if nothing
## was ever saved) -- the file itself is never touched.
func _on_cancel_pressed() -> void:
	_working = SettingsStore.load_settings()
	_capture = {}
	_hide_capture_overlay()
	_close_conflict()
	closed.emit()

## Nice-to-have: Arena (the only level type so far) exports its Player
## directly, so the live camera can pick up the new sensitivity/FOV without
## waiting for a respawn. Duck-typed so a level without that shape (or no
## current scene at all, e.g. headless tests) is silently skipped -- Player.
## setup() already applies SettingsStore.load_settings() on its own, so a
## level that reloads/respawns picks this up regardless. is_instance_valid()
## guards the same way arena.gd itself guards this exact reference -- the
## player may have been freed (e.g. a reset mid-flight) without Arena's
## `player` export having been cleared to null.
func _apply_to_live_player() -> void:
	var current := get_tree().current_scene
	if current == null or not ("player" in current):
		return
	var player = current.player
	if not is_instance_valid(player) or not player.has_method("apply_settings"):
		return
	player.apply_settings(_working)

func _window_size_index(size: Vector2i) -> int:
	var index := WINDOW_SIZES.find(size)
	return index if index >= 0 else 0

func _refresh_controls() -> void:
	_stepper_value_labels["window_mode"].text = WINDOW_MODE_LABELS.get(_working.window_mode, _working.window_mode)
	_stepper_value_labels["window_size"].text = "%d×%d" % [_working.window_size.x, _working.window_size.y]
	for key in _SWITCH_KEYS:
		_stepper_value_labels[key].text = "开启" if bool(_working[key]) else "关闭"
	_stepper_value_labels["antialiasing"].text = 			ANTIALIASING_LABELS.get(_working.antialiasing, _working.antialiasing)
	_stepper_value_labels["lighting"].text = LIGHTING_LABELS.get(_working.lighting, _working.lighting)
	if _stepper_value_labels.has("player_model"):
		_stepper_value_labels["player_model"].text = \
			PLAYER_MODEL_LABELS.get(_working.player_model, _working.player_model)

	for key in ["sensitivity", "fov", "volume"]:
		(_sliders[key] as HSlider).set_value_no_signal(_working[key])
		_refresh_slider_label(key)

	_update_window_size_enabled()
	_refresh_bindings()

func _refresh_slider_label(key: String) -> void:
	var label: Label = _slider_value_labels[key]
	match key:
		"sensitivity":
			label.text = "%.4f" % _working.sensitivity
		"fov":
			label.text = "%.0f°" % _working.fov
		"volume":
			label.text = "%d%%" % roundi(float(_working.volume) * 100.0)

func _update_window_size_enabled() -> void:
	var enabled: bool = _working.window_mode != "fullscreen"
	var buttons: Array = _stepper_buttons["window_size"]
	var target_modulate := Color(1.0, 1.0, 1.0, 1.0) if enabled else Color(1.0, 1.0, 1.0, 0.4)
	for button in buttons:
		(button as Button).disabled = not enabled
		(button as Button).modulate = target_modulate
	(_stepper_value_labels["window_size"] as Label).modulate = target_modulate
