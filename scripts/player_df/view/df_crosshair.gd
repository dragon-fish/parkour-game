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
# A STATE MACHINE OF ITS OWN: each frame one DfCue is in force (_choose()), each
# cue has one shape (SHAPES), and a shape comes and goes over its own time. It
# knows no move by name: a move says what it means by its `cue`. DO NOT test for a
# move here.
#   CHEVRON   down or up; for a push off a wall, the way it goes as seen: sideways
#             along the wall, up (ahead) turned to face off it
#   GAPPED    a ring with a gap round the dot; the gap goes round once as the view
#             does, and is back on top as the roll ends. The dot stays: a turning
#             thing is not one to look at.
#   RING      something to use is aimed at
#   BIG_DOT   [poolcore] with a halo: the view is not the player's
#   CROSS     hurt and not answering
#   ARC       [PKG] over the dot, with the beam's lean on it
# WHATEVER THE SHAPE, its point (a chevron's tip, a ring's middle) is the exact
# centre of the screen: the eyes hold on to that place.
#
# The level owns the buttons and the focus. A level with buttons puts one node
# in GROUP answering focused_button() -> Node3D (null when nothing is aimed
# at) and interact_label() -> String; with no such node the dot just stays a
# dot.

const GROUP := &"df_interaction"

enum Shape {DOT, ARC, CHEVRON, GAPPED, RING, BIG_DOT, CROSS}
const SHAPES := {
	DfCue.Kind.NONE: Shape.DOT,
	DfCue.Kind.BALANCING: Shape.ARC,
	DfCue.Kind.DOWN: Shape.CHEVRON,
	DfCue.Kind.UP: Shape.CHEVRON,
	DfCue.Kind.PUSH_OFF: Shape.CHEVRON,
	DfCue.Kind.ROLLING: Shape.GAPPED,
	DfCue.Kind.AIMING: Shape.RING,
	DfCue.Kind.HELD: Shape.BIG_DOT,
	DfCue.Kind.HELPLESS: Shape.CROSS,
}
## Seconds a shape takes to come and to go; none for one not named.
const SHAPE_SECONDS := {
	Shape.CHEVRON: GROW_SECONDS,
	Shape.GAPPED: GROW_SECONDS,
	Shape.RING: GROW_SECONDS,
	Shape.BIG_DOT: HELD_SECONDS,
}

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
## What the player is being told.
var cue := DfCue.Kind.NONE
## How far in each Shape is, 0 to 1.
var _amounts := PackedFloat32Array()
var _shown := 0.0
## How much of the roll is done.
var _rolled := 0.0
## The way the chevron points.
var _points := Vector2.DOWN
## The beam's lean and where it is going, -1 to 1, positive to the screen's right.
var _lean := 0.0
var _lean_rate := 0.0

func _ready() -> void:
	layer = LAYER
	_amounts.resize(Shape.size())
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
	var clear := 1.0 - _curtain()
	_mark.modulate.a = clear
	cue = _choose()
	_read(delta)
	for shape: Shape in Shape.values():
		var target := 1.0 if shape == SHAPES[cue] else 0.0
		# Drawn again while it is up, and once more as it goes: a canvas item keeps
		# its last drawing.
		if _amounts[shape] > 0.0 or target > 0.0:
			_mark.queue_redraw()
		var seconds: float = SHAPE_SECONDS.get(shape, 0.0)
		_amounts[shape] = move_toward(_amounts[shape], target, delta / seconds) if seconds > 0.0 else target
	_shown = move_toward(_shown, 1.0 if cue == DfCue.Kind.AIMING else 0.0, delta / PROMPT_FADE_SECONDS)
	_prompt.modulate.a = _shown * clear
	_prompt.visible = _shown > 0.0
	if _prompt.visible:
		_prompt.reset_size()
		var centre := _mark.size * 0.5
		var rise := PROMPT_RISE * (1.0 - _ease_out(_amounts[Shape.RING]))
		_prompt.position = Vector2(centre.x - _prompt.size.x * 0.5, centre.y + PROMPT_OFFSET - rise)

## The weightiest of what the move, the rules and the level have to say.
func _choose() -> DfCue.Kind:
	if player == null or player.character == null:
		return DfCue.Kind.NONE
	if player.current_hp() <= 0.0:
		return DfCue.Kind.HELPLESS
	var chosen: DfCue.Kind = player.character.moves.cue
	if player.is_input_locked():
		chosen = maxi(chosen, DfCue.Kind.HELD) as DfCue.Kind
	var focus := get_tree().get_first_node_in_group(GROUP)
	if focus != null and focus.focused_button() != null:
		chosen = maxi(chosen, DfCue.Kind.AIMING) as DfCue.Kind
	if chosen == DfCue.Kind.AIMING:
		_prompt_label.text = focus.interact_label()
	return chosen

## What the cue in force is drawn from. A shape on its way out keeps the last.
func _read(delta: float) -> void:
	match cue:
		DfCue.Kind.DOWN:
			_point(Vector2.DOWN, delta)
		DfCue.Kind.UP:
			_point(Vector2.UP, delta)
		DfCue.Kind.PUSH_OFF:
			_point(_on_screen(player.character.moves.pose.kick, player.character.yaw), delta)
		DfCue.Kind.ROLLING:
			var moves: DfMoveMachine = player.character.moves
			_rolled = clampf((moves.time + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / float(moves.pose.spin.over), 0.0, 1.0)
		DfCue.Kind.BALANCING:
			var pose: DfMovePose = player.character.moves.pose
			# The lean is the body's; the view may look back along the beam.
			var ahead := Vector3(-sin(pose.facing), 0.0, -cos(pose.facing))
			var turned := -1.0 if player.character.forward.dot(ahead) < 0.0 else 1.0
			_lean = clampf(pose.lean / DfFootLineMove.FALL_LEAN, -1.0, 1.0) * turned
			_lean_rate = clampf(pose.lean_rate * DfFootLineMove.LEAN_TIME / DfFootLineMove.FALL_LEAN, -1.0, 1.0) * turned

## A chevron already up turns to `points`; one still to come starts there.
func _point(points: Vector2, delta: float) -> void:
	if _amounts[Shape.CHEVRON] <= 0.0:
		_points = points
	else:
		_points = _points.rotated(_points.angle_to(points) * (1.0 - exp(-delta * CHEVRON_TURN_RATE)))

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
	if _amounts[Shape.CROSS] > 0.0:
		var arm := Vector2.ONE * CROSS_SIZE * 0.5
		for pass_index in 2:
			for along: Vector2 in [arm, Vector2(arm.x, -arm.y)]:
				var over := along.normalized() if pass_index == 0 else Vector2.ZERO
				_mark.draw_line(centre - along - over, centre + along + over,
					Color(0.0, 0.0, 0.0, 0.75) if pass_index == 0 else Color.WHITE, BORDER + 2.0 * (1 - pass_index), true)
		return
	if _amounts[Shape.ARC] > 0.0:
		_draw_lean(centre)
	if _amounts[Shape.GAPPED] > 0.0:
		_draw_roll(centre)
	if _amounts[Shape.CHEVRON] > 0.0:
		_draw_chevron(centre)
		return
	var open := _amounts[Shape.RING]
	if _amounts[Shape.BIG_DOT] > 0.0 and open <= 0.0:
		var share := _ease_out(_amounts[Shape.BIG_DOT])
		var radius := lerpf(DOT_SIZE + BORDER, HELD_SIZE, share) * 0.5
		_mark.draw_circle(centre, radius + HELD_HALO * share, Color(1.0, 1.0, 1.0, 0.35 * share), true, -1.0, true)
		_mark.draw_circle(centre, radius + 1.5, Color(0.0, 0.0, 0.0, 0.5), true, -1.0, true)
		_mark.draw_circle(centre, radius, Color.WHITE, true, -1.0, true)
		return
	var outer := lerpf(DOT_SIZE, READY_SIZE, _ease_out(open)) * 0.5
	var ring := outer - BORDER * 0.5
	var halo := Color(0.0, 0.0, 0.0, 0.55 if open > 0.0 else 0.75)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, halo, BORDER + 2.0, true)
	_mark.draw_arc(centre, ring, 0.0, TAU, 48, Color.WHITE, BORDER, true)

## Turned as DfEye turns the view: once over, eased at both ends.
func _draw_roll(centre: Vector2) -> void:
	var share := _ease_out(_amounts[Shape.GAPPED])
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
	var arm := -_points * lerpf(DOT_SIZE * 0.5, CHEVRON_ARM, _ease_out(_amounts[Shape.CHEVRON]))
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
