class_name RunTimerHud
extends CanvasLayer

# The clock on screen while a chapter is played, for whoever switched it on
# (SettingsStore.run_timer_on), and how a checkpoint just reached compares with the best
# run of the chapter.

const SPLIT_HOLD := 3.0
const SPLIT_FADE := 0.5
const AHEAD := Color(0.45, 0.95, 0.55)
const BEHIND := Color(1.0, 0.5, 0.42)

var _time: Label
var _under: Label
var _split: Label
var _split_left := 0.0
var _best_arrivals := {}
var _scene := ""


func _init() -> void:
	name = "RunTimerHud"
	# Over the level, under the death's blackout (ScreenEffects, 100).
	layer = 50
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	column.offset_top = 14.0
	_time = _label(column, 30)
	_under = _label(column, 16)
	_split = _label(column, 22)


func _label(column: Control, font_size: int) -> Label:
	var label := Label.new()
	label.theme = MeTheme.ui_theme()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	MeTheme.dress_over_anything(label)
	column.add_child(label)
	return label


func _process(delta: float) -> void:
	var clock := RunClock.current
	visible = SettingsStore.run_timer_on and clock != null
	if not visible:
		return
	if clock.scene != _scene:
		_scene = clock.scene
		_best_arrivals = RecordStore.best_chapter(_scene).get("arrivals", {})
	_time.text = RunClock.format(clock.time)
	_under.text = "死亡 %d" % clock.deaths
	if clock.saved and clock.run_whole:
		_under.text += "  ·  整轮 " + RunClock.format(clock.run_time)
	_split_left = maxf(0.0, _split_left - delta)
	_split.modulate.a = minf(1.0, _split_left / SPLIT_FADE)


## `arrival`: the chapter's clock at `checkpoint`, first reached just now.
func show_split(checkpoint: String, arrival: float) -> void:
	if not _best_arrivals.has(checkpoint):
		return
	var difference: float = arrival - _best_arrivals[checkpoint]
	_split.text = RunClock.format_difference(difference)
	_split.add_theme_color_override("font_color", BEHIND if difference > 0.0 else AHEAD)
	_split_left = SPLIT_HOLD
