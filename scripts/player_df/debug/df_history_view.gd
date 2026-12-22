class_name DfHistoryView
extends Control

# dfgk browser/hud.ts, its F8 half: the character's latest events, top right,
# and the speed over the last ten seconds, bottom right. Everything is read from
# the telemetry and from the samples DfDebugTools records; nothing is worked
# out here but units.

const KMH := 3.6
## Ticks kept: ten seconds (dfgk debug.ts HISTORY).
const HISTORY := 600
const GRAPH_SIZE := Vector2(520, 130)

var player: PlayerDf
## Each {speed, path, wanted, grounded}, oldest first.
var history: Array[Dictionary] = []

var _events: Label
var _graph: Control

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_events = Label.new()
	_events.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_events.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_events.position = Vector2(-12, 10)
	_events.add_theme_font_size_override("font_size", 12)
	_events.add_theme_constant_override("outline_size", 4)
	_events.add_theme_color_override("font_outline_color", Color.BLACK)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.35)
	back.set_corner_radius_all(4)
	back.set_content_margin_all(6)
	_events.add_theme_stylebox_override("normal", back)
	add_child(_events)
	_graph = Control.new()
	_graph.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_graph.offset_left = -12 - GRAPH_SIZE.x
	_graph.offset_top = -10 - GRAPH_SIZE.y
	_graph.offset_right = -12
	_graph.offset_bottom = -10
	_graph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_graph.draw.connect(_draw_graph)
	add_child(_graph)

## Once a rendered frame while shown.
func refresh() -> void:
	if player == null or player.character == null:
		return
	var lines := PackedStringArray()
	for event: Dictionary in player.character.telemetry.events:
		lines.append("%6d  %s" % [event.tick, event.text])
	_events.text = "\n".join(lines)
	_events.visible = not lines.is_empty()
	_graph.queue_redraw()

func _draw_graph() -> void:
	if player == null or player.character == null:
		return
	var speed_config := player.character.config.speed
	var top := speed_config.ground_speed
	var base := speed_config.max_base_velocity
	var w := GRAPH_SIZE.x
	var h := GRAPH_SIZE.y
	var top_of_scale := top * 1.25
	var y := func(speed: float) -> float:
		return h - 1.0 - minf(speed, top_of_scale) / top_of_scale * (h - 2.0)
	_graph.draw_rect(Rect2(Vector2.ZERO, GRAPH_SIZE), Color(0, 0, 0, 0.45))
	var font := get_theme_default_font()
	for mark: Array in [[top, "%.1f top" % (top * KMH)], [base, "%.1f base" % (base * KMH)]]:
		var at: float = y.call(mark[0])
		_graph.draw_line(Vector2(0, at), Vector2(w, at), Color(1, 1, 1, 0.25))
		_graph.draw_string(font, Vector2(3, at - 2), mark[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.6))
	# One-second gridlines.
	for s in range(1, 10):
		_graph.draw_line(Vector2(s / 10.0 * w, 0), Vector2(s / 10.0 * w, h), Color(1, 1, 1, 0.08))
	var x := func(i: int) -> float:
		return float(HISTORY - history.size() + i) / HISTORY * w
	for plot: Array in [["wanted", Color(1, 200 / 255.0, 60 / 255.0, 0.7)], ["path", Color(90 / 255.0, 200 / 255.0, 1, 0.9)],
			["speed", Color.WHITE]]:
		var points := PackedVector2Array()
		for i in history.size():
			points.append(Vector2(x.call(i), y.call(history[i][plot[0]])))
		if points.size() > 1:
			_graph.draw_polyline(points, plot[1])
	# Airborne spans, along the bottom.
	for i in history.size():
		if not history[i].grounded:
			_graph.draw_rect(Rect2(x.call(i), h - 3, ceilf(w / HISTORY), 3), Color(1, 90 / 255.0, 90 / 255.0, 0.9))
	_graph.draw_string(font, Vector2(3, 10), "km/h over 10 s   white speed   blue along path   amber asked   red airborne",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1, 1, 1, 0.7))

## A tick's sample, after the character has ticked (dfgk DebugData.record()).
func record() -> void:
	var t := player.character.telemetry
	history.append({speed = t.speed, path = t.path_speed, wanted = t.wanted_speed, grounded = player.character.moves.grounded})
	if history.size() > HISTORY:
		history.pop_front()
