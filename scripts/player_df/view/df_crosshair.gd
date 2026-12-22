class_name DfCrosshair
extends CanvasLayer

# dfgk's crosshair and interact prompt (packages/browser/src/interaction.ts):
# a 4 px white dot at the centre, a 20 px ring while a button is aimed at within
# reach, with the interact key in a small box under it.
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
#   CHEVRON   out beside the dot, pointing away from it, and going round it to a new
#             direction: down or up; for a push off a wall, the way it goes as seen:
#             sideways along the wall, up (ahead) turned to face off it
#   GAPPED    a ring with a gap; the gap goes round once as the view does, and is
#             back on top as the roll ends
#   RING      something to use is aimed at
#   BIG_DOT   [poolcore] with a halo: the view is not the player's
#   CROSS     the dot itself turned into one: hurt and not answering. DO NOT leave
#             the dot on it: the two run together into a blot.
#   LEVEL     two pieces of a ring, left and right, tilting about the dot with the
#             beam's lean as a horizon does; the low one reddens toward the fall
#   LID       a bar over the dot: no room up there
#
# THE DOT ITSELF CHANGES ONLY WHILE THE CONTROLS ARE GONE: BIG_DOT and CROSS, both
# as solid as it is. DO NOT resize it for anything the player can still act in.
#
# But for the cross, DO NOT draw a shape in its place or ask the eyes to rest on a
# shape's own point: a chevron's tip on the centre is no centre to look at.
#
# The level owns the buttons and the focus. A level with buttons puts one node
# in GROUP answering focused_button() -> Node3D (null when nothing is aimed
# at) and interact_label() -> String; with no such node the dot just stays a
# dot.

const GROUP := &"df_interaction"

enum Shape {DOT, LEVEL, CHEVRON, LID, GAPPED, RING, BIG_DOT, CROSS}
const SHAPES := {
	DfCue.Kind.NONE: Shape.DOT,
	DfCue.Kind.BALANCING: Shape.LEVEL,
	DfCue.Kind.DOWN: Shape.CHEVRON,
	DfCue.Kind.UP: Shape.CHEVRON,
	DfCue.Kind.PUSH_OFF: Shape.CHEVRON,
	DfCue.Kind.NO_ROOM_ABOVE: Shape.LID,
	DfCue.Kind.ROLLING: Shape.GAPPED,
	DfCue.Kind.AIMING: Shape.RING,
	DfCue.Kind.HELD: Shape.BIG_DOT,
	DfCue.Kind.HELPLESS: Shape.CROSS,
}
## How solid the shapes are beside the dot. Given to the group they are drawn in and
## never to a stroke: the edge, the line and its round ends overlap, and each
## overlap of see-through strokes shows.
const SHAPE_ALPHA := 0.75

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
const ROLL_SIZE := 28.0
const ROLL_GAP := PI * 0.4
## A chevron: how far out its corner is and the length of an arm, px, and the
## arm's angle off the axis.
const CHEVRON_REACH := 13.0
const CHEVRON_ARM := 11.0
const CHEVRON_HALF_ANGLE := PI * 0.3
## How fast a shown chevron comes round to a new direction, 1/s.
const CHEVRON_TURN_RATE := 25.0
## The beam's level: each piece's length and how far the pair tilts at the fall,
## radians.
const LEVEL_PIECE := PI * 0.4
const LEVEL_TILT := PI / 3.0
const LEVEL_FALL := Color(0.95, 0.2, 0.15)
## The lid: how far over the centre, and half its width, px.
const LID_REACH := 11.0
const LID_HALF := 9.0
## Px a round end is drawn smaller than its line is wide: an antialiased circle
## comes out wider than an antialiased line of the same size.
const CAP_INSET := 0.5
const LAYER := 101
const GROW_SECONDS := 0.14
const PROMPT_OFFSET := 17.0
const PROMPT_FADE_SECONDS := 0.12
const PROMPT_RISE := 4.0
const PROMPT_BACKGROUND := Color("#101924ce")
const PROMPT_BORDER := Color("#ffffffdd")

@export var player: CharacterBody3D

## The dot, and what it turns into.
var _mark: Control
## The shapes round it.
var _group: CanvasGroup
var _shapes: Node2D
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
## The beam's lean, -1 to 1, positive to the screen's right.
var _lean := 0.0

func _ready() -> void:
	layer = LAYER
	_amounts.resize(Shape.size())
	_group = CanvasGroup.new()
	_group.name = "Shapes"
	add_child(_group)
	_shapes = Node2D.new()
	_shapes.draw.connect(_draw_shapes)
	_group.add_child(_shapes)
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
	get_viewport().size_changed.connect(_redraw)

func _redraw() -> void:
	_mark.queue_redraw()
	_shapes.queue_redraw()

func _process(delta: float) -> void:
	var clear := 1.0 - _curtain()
	_mark.modulate.a = clear
	_group.self_modulate.a = SHAPE_ALPHA * clear
	cue = _choose()
	_read(delta)
	for shape: Shape in Shape.values():
		var target := 1.0 if shape == SHAPES[cue] else 0.0
		# Drawn again while it is up, and once more as it goes: a canvas item keeps
		# its last drawing.
		if _amounts[shape] > 0.0 or target > 0.0:
			_redraw()
		_amounts[shape] = move_toward(_amounts[shape], target, delta / (HELD_SECONDS if shape == Shape.BIG_DOT else GROW_SECONDS))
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

func _draw_mark() -> void:
	var centre := (_mark.size * 0.5).round()
	var crossed := _ease_out(_amounts[Shape.CROSS])
	if crossed < 1.0:
		_draw_dot(centre, _ease_out(_amounts[Shape.BIG_DOT]), 1.0 - crossed)
	if crossed > 0.0:
		_draw_cross(centre, crossed)

## Square ends, unlike the shapes': at this size round ones make a knot of it.
func _draw_cross(centre: Vector2, share: float) -> void:
	var arm := Vector2.ONE * CROSS_SIZE * 0.5 * share
	for over: float in [1.0, 0.0]:
		for along: Vector2 in [arm, Vector2(arm.x, -arm.y)]:
			var end := along + along.normalized() * over
			_mark.draw_line(centre - end, centre + end,
				Color(0.0, 0.0, 0.0, 0.75) if over > 0.0 else Color.WHITE, BORDER + 2.0 * over, true)

## The dot, `held` of the way to the bigger one with a halo, at `size` of itself.
func _draw_dot(centre: Vector2, held: float, size: float) -> void:
	var radius := lerpf(DOT_SIZE, HELD_SIZE, held) * 0.5 * size
	if held > 0.0:
		_mark.draw_circle(centre, radius + HELD_HALO * held, Color(1.0, 1.0, 1.0, 0.35 * held), true, -1.0, true)
	_mark.draw_circle(centre, radius + lerpf(1.0, 1.5, held), Color(0.0, 0.0, 0.0, lerpf(0.75, 0.5, held)), true, -1.0, true)
	_mark.draw_circle(centre, radius, Color.WHITE, true, -1.0, true)

func _draw_shapes() -> void:
	var centre := (_mark.size * 0.5).round()
	for shape: Shape in Shape.values():
		if _amounts[shape] <= 0.0:
			continue
		var share := _ease_out(_amounts[shape])
		var ring := (lerpf(DOT_SIZE, ROLL_SIZE, share) - BORDER) * 0.5
		match shape:
			Shape.LEVEL:
				for side: float in [1.0, -1.0]:
					var middle := LEVEL_TILT * _lean + (0.0 if side > 0.0 else PI)
					var low := maxf(_lean * side, 0.0)
					_stroke(_shapes, [_arc(centre, ring, middle - LEVEL_PIECE * 0.5, middle + LEVEL_PIECE * 0.5)], Color.WHITE.lerp(LEVEL_FALL, low))
			Shape.CHEVRON:
				var corner := centre + _points * CHEVRON_REACH * share
				var arm := -_points * CHEVRON_ARM * share
				_stroke(_shapes, [PackedVector2Array([corner + arm.rotated(CHEVRON_HALF_ANGLE), corner, corner + arm.rotated(-CHEVRON_HALF_ANGLE)])])
			Shape.LID:
				var over := centre + Vector2.UP * LID_REACH * share
				var half := Vector2.RIGHT * LID_HALF * share
				_stroke(_shapes, [PackedVector2Array([over - half, over + half])])
			Shape.GAPPED:
				# Turned as DfEye turns the view: once over, eased at both ends.
				var from := -PI * 0.5 + TAU * _rolled * _rolled * (3.0 - 2.0 * _rolled) + ROLL_GAP * 0.5
				_stroke(_shapes, [_arc(centre, ring, from, from + TAU - ROLL_GAP)])
			Shape.RING:
				_stroke(_shapes, [_arc(centre, (lerpf(DOT_SIZE, READY_SIZE, share) - BORDER) * 0.5, 0.0, TAU)])

static func _arc(centre: Vector2, radius: float, from: float, to: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 49:
		out.append(centre + Vector2.from_angle(lerpf(from, to, i / 48.0)) * radius)
	return out

## Lines with round ends and sharp corners, over a dark edge that keeps them
## legible on a white wall.
static func _stroke(on: CanvasItem, lines: Array, colour := Color.WHITE) -> void:
	for edge: float in [1.0, 0.0]:
		var width := BORDER + 2.0 * edge
		var ink := Color(0.25, 0.25, 0.27) if edge > 0.0 else colour
		for line: PackedVector2Array in lines:
			on.draw_polyline(line, ink, width, true)
			for end: Vector2 in [line[0], line[line.size() - 1]]:
				on.draw_circle(end, width * 0.5 - CAP_INSET, ink, true, -1.0, true)
