class_name CutsceneVeil
extends CanvasLayer

# How a cutscene is skipped: a quiet word in the top right corner that it can be, and a
# quick white over the cut when it is.
#
# THE SKIP HAPPENS UNDER THE FULL WHITE, never before it. It moves the camera, the body
# and everyone in the scene across the level in one tick, and hair and cloth on springs
# are thrown about by that: what is hidden is the cut and the moment they take to settle.
#
# KismetRunner calls offer() every physics tick a cutscene is on the screen.

## Under the pause menu (PauseUi, 200), over everything a level draws.
const LAYER := 150
const TO_WHITE := 0.15
const HELD := 0.3
const FROM_WHITE := 0.45
## From the screen's corner, pixels.
const MARGIN := Vector2(76.0, 48.0)
## How strongly the word shows, breathing between the two, and one breath in seconds.
const FAINT := 0.3
const CLEAR := 0.5
const BREATH := 3.2
const WORD_FADE := 0.6

enum { IDLE, WHITENING, WHITE, LIFTING }

var _word: Label
var _white: ColorRect
var _state := IDLE
var _left := 0.0
var _shown := 0.0
var _clock := 0.0
## The tick a scene last asked in.
var _asked_at := -1000
var _was_down := true
var _taken_at := -1


func _init() -> void:
	layer = LAYER
	_white = ColorRect.new()
	_white.color = Color(1.0, 1.0, 1.0, 0.0)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_white)
	_white.set_anchors_preset(Control.PRESET_FULL_RECT)
	_word = Label.new()
	_word.text = "按空格跳过"
	_word.theme = MeTheme.ui_theme()
	_word.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_word.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_word.add_theme_font_size_override("font_size", 22)
	_word.add_theme_color_override("font_color", Color.WHITE)
	_word.modulate.a = 0.0
	add_child(_word)
	_word.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_word.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_word.offset_right = -MARGIN.x
	_word.offset_top = MARGIN.y


## A cutscene is on the screen, and `down` says the skip key is. Whether it is to be
## taken to its end now: for every one asking in that one tick, and not for the scene
## that comes after it.
##
## A FRESH PRESS ONLY. Held on from the jump before the scene, or from skipping the last
## one, the key would skip a scene nobody has seen.
func offer(down: bool) -> bool:
	_asked_at = Engine.get_physics_frames()
	if _state == IDLE and down and not _was_down:
		_state = WHITENING
		_left = TO_WHITE
	if _state != WHITE:
		return false
	if _taken_at < 0:
		_taken_at = Engine.get_physics_frames()
	return _taken_at == Engine.get_physics_frames()


## After the runner, whose child this is.
func _physics_process(_delta: float) -> void:
	_was_down = Input.is_physical_key_pressed(KismetRunner.SKIP_KEY)


func _process(delta: float) -> void:
	_left -= delta
	match _state:
		WHITENING:
			_white.color.a = 1.0 - clampf(_left / TO_WHITE, 0.0, 1.0)
			if _left <= 0.0:
				_state = WHITE
				_left = HELD
				_taken_at = -1
		WHITE:
			if _left <= 0.0:
				_state = LIFTING
				_left = FROM_WHITE
		LIFTING:
			_white.color.a = smoothstep(0.0, 1.0, _left / FROM_WHITE)
			if _left <= 0.0:
				_state = IDLE
	_clock += delta
	_shown = move_toward(_shown, 1.0 if _state == IDLE and Engine.get_physics_frames() - _asked_at <= 2 else 0.0, delta / WORD_FADE)
	var breath := 0.5 - 0.5 * cos(_clock / BREATH * TAU)
	_word.modulate.a = _shown * lerpf(FAINT, CLEAR, breath)
