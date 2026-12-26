extends GutTest

# dfgk apps/sandbox/test/combos.test.ts: the df player driven through the six
# move chains of the arena's combos group, on the stations' own solid boxes
# (DfArenaBuilder.combo_stations(), the arena's data table) and nothing else.
#
# The inputs are relative to the stations' markings, never to a particular
# tick of the run. A chain may pick up extra links on the way; skipping a
# required one fails.

const TICK := 1.0 / 60.0
const MISSED_CUE_TICKS := 600

const RUNS := [
	{chain = [&"WallRun", &"Jump", &"Grab"], kick = 15.5},
	{chain = [&"WallRun", &"Jump", &"Grab"], turn = 15.4, delay = 6},
	{chain = [&"WallClimb", &"Turn180", &"Jump", &"SpeedVault"], climb = 10, settle = 135},
	{chain = [&"WallRun", &"Jump", &"WallClimb", &"Grab"], kick = 14.6},
	{chain = [&"WallRun", &"Jump", &"WallClimb", &"Turn180", &"Jump", &"SpeedVault", &"Grab"], turn = 14.1, delay = 4, climb = 6},
	{chain = [&"Grab", &"Crouch", &"Walking", &"Jump", &"Coil", &"Crouch"], window = true},
]

var _level: Node3D
var _character: DfCharacter
var _rules: DfLevelRules
var _input: DfScriptedInputSource
var _chain: Array[StringName] = []
var _start := Vector3.ZERO
var _missed := false

func after_each() -> void:
	if _character != null:
		_character.dispose()
		_character = null
	if _level != null:
		_level.free()
		_level = null

func test_station_1() -> void:
	_run_station(0)

func test_station_2() -> void:
	_run_station(1)

func test_station_3() -> void:
	_run_station(2)

func test_station_4() -> void:
	_run_station(3)

func test_station_5() -> void:
	_run_station(4)

func test_station_6() -> void:
	_run_station(5)

func _run_station(index: int) -> void:
	var plan: Dictionary = RUNS[index]
	var station: Dictionary = DfArenaBuilder.combo_stations()[index]
	_build(index, station)
	_rules.reset()
	_character.teleport(_start, 0.0)
	_advance(30)
	_input.set_move(0, 1)
	var marks: Array = station.boxes.filter(func(b: Array) -> bool: return b[0] == "jump")
	_at(marks[0][2])
	_jump(20 if plan.has("window") else 8)
	if plan.has("kick"):
		_at(plan.kick)
		_jump()
	if plan.has("turn"):
		_at(plan.turn)
		_input.press_turn()
		_advance(plan.delay)
		_jump()
	if plan.has("climb"):
		_until(func() -> bool: return _character.moves.current_name == MoveNames.WALL_CLIMB)
		_advance(plan.climb)
		_input.press_turn()
		_advance(4)
		_jump()
	if plan.has("window"):
		_at(marks[1][2])
		_jump()
		_advance(6)
		_input.press_crouch()
		_advance(10)
		_input.release_crouch()
	# The forward key stays down: longer, and a body on the target walks off its far edge.
	_advance(120 if plan.has("window") else plan.get("settle", 155))
	if _missed:
		fail_test("%s: missed cue: %s" % [station.name, " -> ".join(_chain)])
		return

	var matched := 0
	for move_name in _chain:
		if matched < plan.chain.size() and move_name == plan.chain[matched]:
			matched += 1
	var trail := " -> ".join(_chain)
	assert_eq(matched, plan.chain.size(), "%s: %s" % [station.name, trail])
	var target: Array = []
	for b: Array in station.boxes:
		if b[0] == "target":
			target = b
			break
	if target.is_empty():
		for b: Array in station.boxes:
			if b[0] == "finish":
				target = b
				break
	var feet := _character.footing
	assert_false(_rules.dead, "%s: %s" % [station.name, trail])
	assert_true(_character.grounded, "%s: %s" % [station.name, trail])
	assert_lt(absf(feet.x - _start.x - target[1]), target[3] / 2.0, "%s: x, %s" % [station.name, trail])
	assert_lt(absf(_start.z - feet.z - target[2]), target[4] / 2.0, "%s: distance, %s" % [station.name, trail])
	assert_lt(absf(feet.y - _start.y - target[6]), 0.03, "%s: height, %s" % [station.name, trail])

func _build(index: int, station: Dictionary) -> void:
	_level = Node3D.new()
	add_child(_level)
	_start = DfArenaBuilder.combo_start(index)
	for b: Array in station.boxes:
		if not DfArenaBuilder.SOLID_PARTS.has(b[0]):
			continue
		var bottom: float = b[5]
		var top: float = b[6]
		_box(Vector3(_start.x + b[1], _start.y + (bottom + top) / 2.0, _start.z - b[2]), Vector3(b[3], top - bottom, b[4]))
	_input = DfScriptedInputSource.new()
	_character = DfCharacter.new(DfShapeSweeper.new(_level.get_world_3d()), DfTraversalConfig.new(), _input)
	_rules = DfLevelRules.new(_character)
	_chain = []
	_missed = false

func _box(centre: Vector3, size: Vector3) -> void:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape.margin = DfShapeSweeper.HAVOK_CONVEX_RADIUS
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = centre
	_level.add_child(body)

func _advance(frames: int) -> void:
	for i in frames:
		_character.tick(TICK)
		_rules.tick(TICK)
		var current := _character.moves.current_name
		if _chain.is_empty() or _chain[_chain.size() - 1] != current:
			_chain.append(current)

## Ticks until `condition` holds; a cue not met within MISSED_CUE_TICKS, or a
## death on the way, marks the run missed and stops waiting.
func _until(condition: Callable) -> void:
	if _missed:
		return
	var i := 0
	while not condition.call():
		if i >= MISSED_CUE_TICKS or _rules.dead:
			_missed = true
			return
		_advance(1)
		i += 1

func _at(distance: float) -> void:
	_until(func() -> bool: return _start.z - _character.footing.z >= distance)

func _jump(frames: int = 8) -> void:
	_input.press_jump()
	_advance(frames)
	_input.release_jump()
