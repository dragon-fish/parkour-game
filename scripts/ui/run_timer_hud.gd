class_name RunTimerHud
extends CanvasLayer

# The clock and the ground speed in the bottom right corner while a chapter is played,
# for whoever switched them on (SettingsStore.run_timer_on), and how a checkpoint just
# reached compares with the best run of the chapter. After the original's race HUDs: white
# with a shadow, the speed in km/h, and the time blinking whenever its clock stands still.

const SPLIT_HOLD := 3.0
const SPLIT_FADE := 0.5
## From the screen's corner, pixels: inside the pause menu's red strip.
const MARGIN := Vector2(76.0, 36.0)
## Over the level, under the death's blackout (ScreenEffects, 100); and over the pause
## menu (PauseUi, 200), whose strip stands in this corner.
const LAYER := 50
const LAYER_OVER_MENU := 201
## [ME:CONFIRMED TdSPLevelRaceHUD.DrawLivingHUD] Shown for the first half of each second.
const BLINK_SHOWN := 0.5
const AHEAD := Color(0.45, 0.95, 0.55)
const BEHIND := Color(1.0, 0.5, 0.42)

## Whether the pause menu's list is up (PauseUi). Its settings page and the chapter's
## results fill the screen, and the clock stays under those.
static var over_menu := false

## The player's horizontal speed, m/s. The Arena sets it.
var speed := 0.0

var _time: Label
var _speed: Label
var _split: Label
var _split_left := 0.0
var _best_arrivals := {}
var _scene := ""


func _init() -> void:
	name = "RunTimerHud"
	# It blinks through the pause menu too.
	process_mode = Node.PROCESS_MODE_ALWAYS
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	column.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	column.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_right = -MARGIN.x
	column.offset_bottom = -MARGIN.y
	_split = _label(column, 22)
	_time = _label(column, 34)
	_speed = _label(column, 22)


func _label(column: Control, font_size: int) -> Label:
	var label := Label.new()
	label.theme = MeTheme.ui_theme()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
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
	layer = LAYER_OVER_MENU if over_menu else LAYER
	var stands := not clock.running or get_tree().paused
	_time.modulate.a = 0.0 if stands and fmod(Time.get_ticks_msec() / 1000.0, 1.0) >= BLINK_SHOWN else 1.0
	_speed.text = "%d km/h" % roundi(speed * 3.6)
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
