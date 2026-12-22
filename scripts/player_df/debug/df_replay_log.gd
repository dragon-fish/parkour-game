class_name DfReplayLog
extends RefCounted

# The last ten seconds of play, kept all the time and written out on a key: what
# was asked of the body each tick, where that left it, what it looked like, and
# why every move offered was refused.
#
# STATE AND INPUT BOTH. The input alone does not bring a run back: the physics is
# not promised to come out the same twice. DO NOT keep whole skeletons: the clip
# and its time give the pose back, at a hundredth of the size.
#
# The file is JSON lines: a header naming the build, the level and the columns,
# then one array a tick. A refusal is a number into the last line's `texts`.

const TICKS := 600
const DIR := "user://replays"
## Files kept; the oldest go first.
const KEEP := 30
const COLUMNS := ["tick", "strafe", "forward", "look_x", "look_y", "buttons", "x", "y", "z", "vx", "vy", "vz",
	"yaw", "pitch", "move", "variant", "move_time", "grounded", "height", "body_yaw", "clip", "clip_time", "offers"]
const BUTTONS := ["jump_pressed", "jump_held", "crouch_pressed", "crouch_held", "turn_pressed", "walk_held"]

## A ring: `_next` is where the next tick goes, and the oldest once it is full.
var _rows: Array = []
var _next := 0

func clear() -> void:
	_rows.clear()
	_next = 0

## Once a tick, the character as the tick left it.
func record(c: DfCharacter, figure: DfFigure) -> void:
	var input: DfMoveInput = c.input
	var buttons := 0
	for i in BUTTONS.size():
		if input.get(BUTTONS[i]):
			buttons |= 1 << i
	var refused: Array = []
	for offer: Dictionary in c.telemetry.offers:
		refused.append([offer.move, offer.refusal])
	var feet: Vector3 = c.footing
	var v: Vector3 = c.velocity
	var pose := c.moves.pose
	var row := [c.telemetry.tick, input.move.x, input.move.y, input.look.x, input.look.y, buttons,
		feet.x, feet.y, feet.z, v.x, v.y, v.z, c.yaw, c.pitch, c.moves.current_name, pose.variant, c.moves.time,
		c.grounded, c.body.shape_height, figure.body_yaw if figure != null else c.yaw,
		figure.clip if figure != null else "", figure.clip_time if figure != null else 0.0, refused]
	if _rows.size() < TICKS:
		_rows.append(row)
	else:
		_rows[_next] = row
	_next = (_next + 1) % TICKS

## The ticks kept, oldest first.
func rows() -> Array:
	return _rows.duplicate() if _rows.size() < TICKS else _rows.slice(_next) + _rows.slice(0, _next)

## Writes them out for the level `scene`. Returns the file's path, "" when there is
## nothing to write or it cannot be written.
func save(scene: String, dir: String = DIR) -> String:
	if _rows.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("T", "-")
	var path := "%s/%s-%s.jsonl" % [dir, stamp, scene.get_file().get_basename()]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("replay: cannot write %s" % path)
		return ""
	file.store_line(JSON.stringify({build = BuildStamp.text(), scene = scene, ticks_per_second = 60,
		buttons = BUTTONS, columns = COLUMNS}, "", false))
	var texts := {}
	for row: Array in rows():
		var out := row.duplicate()
		for i in out.size():
			if out[i] is float:
				out[i] = snappedf(out[i], 0.0001)
		var refused: Array = []
		for offer: Array in row[-1]:
			var text := "%s: %s" % [offer[0], offer[1]]
			if not texts.has(text):
				texts[text] = texts.size()
			refused.append(texts[text])
		out[-1] = refused
		file.store_line(JSON.stringify(out))
	file.store_line(JSON.stringify({texts = texts.keys()}))
	file.close()
	_prune(dir)
	return path

static func _prune(dir: String) -> void:
	var names := Array(DirAccess.get_files_at(dir)).filter(func(n: String) -> bool: return n.ends_with(".jsonl"))
	names.sort()
	while names.size() > KEEP:
		DirAccess.remove_absolute(dir.path_join(names.pop_front()))
