class_name DfCrosshair
extends CanvasLayer

# dfgk's crosshair and interact prompt (packages/browser/src/interaction.ts):
# a 4 px white dot at the centre that opens into a 20 px ring while a button
# is aimed at within reach, with the interact key in a small box under it.
#
# ABOVE ScreenEffects (layer 100), below the tutorial's plates and the pause menu
# (150, 200): it is what the eyes rest on against motion sickness, so no blur and
# no wound's flash may ever soften or tint it. DO NOT put it back under them. A
# curtain (a death's blackout, a respawn's or a teleport's cover) still takes it
# away: see _curtain(). NOT hidden while the cursor is released for the F1 panel,
# as in dfgk.
#
# NEVER HIDDEN BY A DEATH, unlike dfgk's: there is still something to rest the
# eyes on, which is what keeps a tumbling view bearable. Dead and seen from the
# head it is a small cross, which says that the controls are gone.
#
# The level owns the buttons and the focus. A level with buttons puts one node
# in GROUP answering focused_button() -> Node3D (null when nothing is aimed
# at) and interact_label() -> String; with no such node the dot just stays a
# dot.

const GROUP := &"df_interaction"

## dfgk CSS: the dot is 4 px across with a 2 px border, the ring 20 px; both
## ease out over 140 ms. The prompt sits 17 px under the centre and fades in
## over 120 ms while rising the last 4 px over 140 ms.
const DOT_SIZE := 4.0
const READY_SIZE := 20.0
const BORDER := 2.0
## The cross's size, px, corner to corner of the square it fills.
const CROSS_SIZE := 9.0
const LAYER := 101
const GROW_SECONDS := 0.14
const PROMPT_OFFSET := 17.0
const PROMPT_FADE_SECONDS := 0.12
const PROMPT_RISE := 4.0
const PROMPT_BACKGROUND := Color("#101924ce")
const PROMPT_BORDER := Color("#ffffffdd")

@export var player: CharacterBody3D

var _mark: Control
var _prompt: PanelContainer
var _prompt_label: Label
## 0 = dot, 1 = ring; eased toward the target at 1 / GROW_SECONDS per second.
var _grow := 0.0
var _shown := 0.0
var _drawn_size := -1.0
var _cross := false

func _ready() -> void:
	layer = LAYER
	_mark = Control.new()
	_mark.name = "Mark"
	_mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mark.draw.connect(_draw_mark)
	add_child(_mark)
	_prompt = PanelContainer.new()
	_prompt.name = "Prompt"
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = PROMPT_BACKGROUND
	box.border_color = PROMPT_BORDER
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	box.content_margin_left = 7.0
	box.content_margin_right = 7.0
	box.content_margin_top = 4.0
	box.content_margin_bottom = 4.0
	_prompt.add_theme_stylebox_override("panel", box)
	_prompt_label = Label.new()
	_prompt_label.add_theme_font_size_override("font_size", 14)
	_prompt_label.add_theme_color_override("font_color", Color.WHITE)
	var font := SystemFont.new()
	font.font_weight = 600
	_prompt_label.add_theme_font_override("font", font)
	_prompt.add_child(_prompt_label)
	_prompt.modulate.a = 0.0
	add_child(_prompt)
	get_viewport().size_changed.connect(_mark.queue_redraw)

func _process(delta: float) -> void:
	var dead: bool = player != null and player.current_hp() <= 0.0
	var clear := 1.0 - _curtain()
	_mark.modulate.a = clear
	var cross: bool = dead and not player.view.outside
	if cross != _cross:
		_cross = cross
		_mark.queue_redraw()
	var focus := get_tree().get_first_node_in_group(GROUP)
	var ready := not dead and focus != null and focus.focused_button() != null
	if ready:
		_prompt_label.text = focus.interact_label()
	var target := 1.0 if ready else 0.0
	_grow = move_toward(_grow, target, delta / GROW_SECONDS)
	_shown = move_toward(_shown, target, delta / PROMPT_FADE_SECONDS)
	var size := lerpf(DOT_SIZE, READY_SIZE, _ease_out(_grow))
	if size != _drawn_size:
		_drawn_size = size
		_mark.queue_redraw()
	_prompt.modulate.a = _shown * clear
	_prompt.visible = _shown > 0.0
	if _prompt.visible:
		_prompt.reset_size()
		var centre := _mark.size * 0.5
		var rise := PROMPT_RISE * (1.0 - _ease_out(_grow))
		_prompt.position = Vector2(centre.x - _prompt.size.x * 0.5, centre.y + PROMPT_OFFSET - rise)

## How far a curtain is drawn over the picture, 0 to 1. The curtains and the
## wounds' flashes share ScreenEffects' tint; a curtain is black, white or grey
## and a flash is coloured.
func _curtain() -> float:
	var effects: ScreenEffects = player.screen_effects if player != null else null
	return effects.tint_amount if effects != null and effects.tint_color().s < 0.1 else 0.0

## CSS ease-out, cubic-bezier(0, 0, 0.58, 1), close enough at this size.
static func _ease_out(t: float) -> float:
	return 1.0 - (1.0 - t) * (1.0 - t)

## A ring of BORDER px whose outer edge is half the size across, with a dark
## halo for dfgk's box-shadow; at the dot's size the ring closes into a disc.
func _draw_mark() -> void:
	var centre := (_mark.size * 0.5).round()
	if _cross:
		var arm := Vector2.ONE * CROSS_SIZE * 0.5
		for pass_index in 2:
			for along: Vector2 in [arm, Vector2(arm.x, -arm.y)]:
				var over := along.normalized() if pass_index == 0 else Vector2.ZERO
				_mark.draw_line(centre - along - over, centre + along + over,
					Color(0.0, 0.0, 0.0, 0.75) if pass_index == 0 else Color.WHITE, BORDER + 2.0 * (1 - pass_index), true)
		return
	var outer := _drawn_size * 0.5
	var ring := outer - BORDER * 0.5
	var halo := Color(0.0, 0.0, 0.0, 0.55 if _grow > 0.0 else 0.75)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, halo, BORDER + 2.0, true)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, Color.WHITE, BORDER, true)
