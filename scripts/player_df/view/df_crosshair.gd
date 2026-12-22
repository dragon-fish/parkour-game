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
# eyes on, which is what keeps a tumbling view bearable.
#
# A small cross means hurt and not answering: dead, or in one of HELPLESS. DO NOT
# give it to a move that still reads a key, such as lying on the back, which
# waits for one to get up.
#
# It also says what the body is doing:
#   wall run                  a chevron the way a jump pushes off the wall, as seen:
#                             sideways along the wall, up (ahead) turned to face off it
#   wall climb                a chevron pointing up, and still while turned round
#                             for as long as a jump would kick
#   slide, ramp, crouch       a chevron pointing down
#   roll                      a ring with a gap round the dot; the gap goes round
#                             once as the view does, and is back on top as it ends.
#                             The dot stays: a turning thing is not one to look at.
#   the input locked          [poolcore] a bigger dot with a halo: a scene or an
#                             interaction has the player
#   beam                      [PKG] an arc over the dot with the lean on it
# WHATEVER THE SHAPE, its point (a chevron's tip, a ring's middle) is the exact
# centre of the screen: the eyes hold on to that place.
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
## [poolcore] The dot while the view is taken over, px across, the halo's width
## around it, and how long the change takes, seconds.
const HELD_SIZE := 8.0
const HELD_HALO := 4.0
const HELD_SECONDS := 0.25
## The roll's ring, px across, and its gap, radians.
const ROLL_SIZE := 22.0
const ROLL_GAP := PI * 0.4
## A chevron: the length of an arm, px, and its angle off the axis.
const CHEVRON_ARM := 11.0
const CHEVRON_HALF_ANGLE := PI * 0.25
## How fast a shown chevron comes round to a new direction, 1/s.
const CHEVRON_TURN_RATE := 25.0
## [PKG] The beam's arc: its radius, px, how far it spans to either side, and the
## widths of the track and of the lean on it.
const ARC_RADIUS := 34.0
const ARC_SPAN := PI / 3.0
const ARC_TRACK_WIDTH := 2.0
const ARC_MARK_WIDTH := 4.0
const LAYER := 101
## The moves that read no input at all, for having gone wrong.
const HELPLESS: Array[StringName] = [MoveNames.FALL_UNCONTROLLED, MoveNames.LANDING, MoveNames.STUMBLE]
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
## 0 = dot, 1 = the bigger dot of a view taken over.
var _held := 0.0
## 0 = dot, 1 = the roll's ring round it, and how much of the roll is done.
var _roll := 0.0
var _rolled := 0.0
## 0 = dot, 1 = chevron, and the way it points.
var _chevron := 0.0
var _points := Vector2.DOWN
## The beam's lean and where it is going, -1 to 1, positive to the screen's right.
var _balancing := false
var _lean := 0.0
var _lean_rate := 0.0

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
	var move: StringName = player.current_move_name() if player != null else &""
	var helpless := dead or move in HELPLESS
	if helpless != _cross:
		_cross = helpless
		_mark.queue_redraw()
	var focus := get_tree().get_first_node_in_group(GROUP)
	var ready := not helpless and focus != null and focus.focused_button() != null
	if ready:
		_prompt_label.text = focus.interact_label()
	var target := 1.0 if ready else 0.0
	_grow = move_toward(_grow, target, delta / GROW_SECONDS)
	var held := 1.0 if player != null and player.is_input_locked() and not helpless else 0.0
	if _held != held:
		_held = move_toward(_held, held, delta / HELD_SECONDS)
		_mark.queue_redraw()
	var rolling := move == MoveNames.SKILL_ROLL and not helpless
	if rolling:
		var moves: DfMoveMachine = player.character.moves
		_rolled = clampf((moves.time + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / float(moves.pose.spin.over), 0.0, 1.0)
	if rolling or _roll > 0.0:
		_roll = move_toward(_roll, 1.0 if rolling else 0.0, delta / GROW_SECONDS)
		_mark.queue_redraw()
	_follow_move(move, not ready, delta)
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

## The chevron and the beam's arc, from what the body is doing.
func _follow_move(move: StringName, free: bool, delta: float) -> void:
	var points := Vector2.ZERO
	var balancing := false
	match move:
		MoveNames.SLIDE, MoveNames.RAMP_SLIDE, MoveNames.CROUCH:
			points = Vector2.DOWN
		MoveNames.WALL_CLIMB:
			points = Vector2.UP
		MoveNames.WALL_RUN:
			points = _on_screen(player.character.moves.pose.kick, player.character.yaw)
		MoveNames.TURN_180:
			var pose: DfMovePose = player.character.moves.pose
			# A climb's turn, with no kick told, points up all through: taken from
			# the wall it would start pointing back and swing right round.
			if pose.kick != null:
				points = _on_screen(pose.kick, player.character.yaw)
			elif pose.variant == "wall":
				points = Vector2.UP
		MoveNames.BALANCE:
			var pose: DfMovePose = player.character.moves.pose
			balancing = not is_nan(pose.lean)
			# The lean is the body's; the view may look back along the beam.
			var ahead := Vector3(-sin(pose.facing), 0.0, -cos(pose.facing))
			var turned := -1.0 if player.character.forward.dot(ahead) < 0.0 else 1.0
			_lean = clampf(pose.lean / DfFootLineMove.FALL_LEAN, -1.0, 1.0) * turned
			_lean_rate = clampf(pose.lean_rate * DfFootLineMove.LEAN_TIME / DfFootLineMove.FALL_LEAN, -1.0, 1.0) * turned
	# One more redraw after the beam: a canvas item keeps its last drawing.
	if balancing or _balancing:
		_mark.queue_redraw()
	_balancing = balancing
	var shown := 1.0 if free and points != Vector2.ZERO else 0.0
	if points != Vector2.ZERO and not points.is_equal_approx(_points):
		# One already up turns to it; one still to come starts there.
		var turn := _points.angle_to(points) * (1.0 - exp(-delta * CHEVRON_TURN_RATE))
		_points = points if _chevron <= 0.0 else _points.rotated(turn)
		_mark.queue_redraw()
	if _chevron != shown:
		_chevron = move_toward(_chevron, shown, delta / GROW_SECONDS)
		_mark.queue_redraw()

## A flat world direction as seen from above with the view's heading up.
static func _on_screen(direction: Vector3, yaw: float) -> Vector2:
	var seen := direction.rotated(Vector3.UP, -yaw)
	return Vector2(seen.x, seen.z).normalized()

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
	if _balancing:
		_draw_lean(centre)
	if _roll > 0.0:
		_draw_roll(centre)
	if _chevron > 0.0:
		_draw_chevron(centre)
		return
	if _held > 0.0 and _grow <= 0.0:
		var share := _ease_out(_held)
		var radius := lerpf(DOT_SIZE + BORDER, HELD_SIZE, share) * 0.5
		_mark.draw_circle(centre, radius + HELD_HALO * share, Color(1.0, 1.0, 1.0, 0.35 * share), true, -1.0, true)
		_mark.draw_circle(centre, radius + 1.5, Color(0.0, 0.0, 0.0, 0.5), true, -1.0, true)
		_mark.draw_circle(centre, radius, Color.WHITE, true, -1.0, true)
		return
	var outer := _drawn_size * 0.5
	var ring := outer - BORDER * 0.5
	var halo := Color(0.0, 0.0, 0.0, 0.55 if _grow > 0.0 else 0.75)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, halo, BORDER + 2.0, true)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, Color.WHITE, BORDER, true)

## Turned as DfEye turns the view: once over, eased at both ends.
func _draw_roll(centre: Vector2) -> void:
	var share := _ease_out(_roll)
	var radius := lerpf(DOT_SIZE, ROLL_SIZE, share) * 0.5 - BORDER * 0.5
	var from := -PI * 0.5 + TAU * _rolled * _rolled * (3.0 - 2.0 * _rolled) + ROLL_GAP * 0.5
	var to := from + TAU - ROLL_GAP
	_mark.draw_arc(centre, radius, from, to, 48, Color(0.0, 0.0, 0.0, 0.55 * share), BORDER + 2.0, true)
	_mark.draw_arc(centre, radius, from, to, 48, Color(1.0, 1.0, 1.0, share), BORDER, true)

## Two arms back from the centre, growing out of the dot. The stroke's outer
## corner reaches half its width / sin(half angle) past the line's own corner, so
## the line stands that much back and the sharp point is what is on the centre.
func _draw_chevron(centre: Vector2) -> void:
	var tip := centre - _points * (BORDER * 0.5 / sin(CHEVRON_HALF_ANGLE))
	var arm := -_points * lerpf(DOT_SIZE * 0.5, CHEVRON_ARM, _ease_out(_chevron))
	var line := PackedVector2Array([tip + arm.rotated(CHEVRON_HALF_ANGLE), tip, tip + arm.rotated(-CHEVRON_HALF_ANGLE)])
	_mark.draw_polyline(line, Color(0.0, 0.0, 0.0, 0.6), BORDER + 2.0, true)
	_mark.draw_polyline(line, Color.WHITE, BORDER, true)

## [PKG] The lean as a band from the top of the arc, redder toward the fall, and a
## green spur from its end for where it is going: back to the middle is winning.
func _draw_lean(centre: Vector2) -> void:
	var top := -PI * 0.5
	var at := top + ARC_SPAN * _lean
	_mark.draw_arc(centre, ARC_RADIUS, top - ARC_SPAN, top + ARC_SPAN, 48, Color(0.0, 0.0, 0.0, 0.35), ARC_TRACK_WIDTH + 2.0, true)
	_mark.draw_arc(centre, ARC_RADIUS, top - ARC_SPAN, top + ARC_SPAN, 48, Color(1.0, 1.0, 1.0, 0.5), ARC_TRACK_WIDTH, true)
	if absf(_lean) > 0.01:
		_mark.draw_arc(centre, ARC_RADIUS, minf(top, at), maxf(top, at), 32,
			Color.WHITE.lerp(Color(0.9, 0.2, 0.15), absf(_lean)), ARC_MARK_WIDTH, true)
	if absf(_lean_rate) > 0.01:
		var to := at + ARC_SPAN * _lean_rate * 0.5
		_mark.draw_arc(centre, ARC_RADIUS + ARC_MARK_WIDTH, minf(at, to), maxf(at, to), 24,
			Color(0.35, 0.85, 0.4, 0.95), ARC_TRACK_WIDTH, true)
