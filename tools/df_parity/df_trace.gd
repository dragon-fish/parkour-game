extends SceneTree

# The df half of the parity harness: runs each scenario of scenarios.json
# through the df player's DfCharacter on Jolt, headless, and writes one trace
# per scenario, row for row the shape dfgk_trace.ts writes.
#
#   <engine> --headless --path . --script res://tools/df_parity/df_trace.gd -- \
#       <scenarios.json> <out dir> [scenario name ...]
#
# The world is the one dfgk_trace.ts builds: a 400 x 1 x 400 floor with its top
# at y = 0 and the scenario's static boxes, each with a margin of BOX_MARGIN.
# The steps drive a DfScriptedInputSource exactly as shared.ts drives dfgk's.

## Jolt rounds a box's edges by its margin; Havok rounds dfgk's by about this
## much, whatever the box's size (README.md). Jolt caps the margin at 8 % of a
## box's shortest half-extent, so a box thinner than 0.375 m keeps sharper edges
## than dfgk's.
const BOX_MARGIN := DfShapeSweeper.HAVOK_CONVEX_RADIUS
const TICK := 1.0 / 60.0

## Run from the first frame, not _initialize(): until the main loop has started
## the physics space has no query state to ask.
var _done := false

func _process(_delta: float) -> bool:
	if _done:
		return true
	_done = true
	_run()
	return true

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("df_trace.gd: expected <scenarios.json> <out dir> [names...]")
		quit(2)
		return
	var text := FileAccess.get_file_as_string(args[0])
	var data: Dictionary = JSON.parse_string(text)
	var wanted := args.slice(2)
	DirAccess.make_dir_recursive_absolute(args[1])
	for scenario: Dictionary in data.scenarios:
		if not wanted.is_empty() and not wanted.has(scenario.name):
			continue
		var rows := _trace(scenario)
		var out := FileAccess.open("%s/%s.df.json" % [args[1], scenario.name], FileAccess.WRITE)
		out.store_string(JSON.stringify({name = scenario.name, trace = rows}, "", false, true))
		out.close()
		print("df_trace: %s, %d ticks" % [scenario.name, rows.size()])
	quit(0)

func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _trace(scenario: Dictionary) -> Array:
	var level := Node3D.new()
	root.add_child(level)
	_box(level, Vector3(0, -0.5, 0), Vector3(400, 1, 400))
	for b: Dictionary in scenario.get("boxes", []):
		_box(level, _v(b.centre), _v(b.size), b.get("tilt_x", 0.0), b.get("turn_y", 0.0), b.get("tags", []))
	for r: Dictionary in scenario.get("ramps", []):
		var a := deg_to_rad(float(r.degrees))
		var length: float = r.get("length", 12.0)
		var width: float = r.get("width", 40.0)
		var x: float = r.get("x", 0.0)
		_box(level, Vector3(x, (sin(a) * length) / 2.0 - cos(a) * 0.25, float(r.foot) - (cos(a) * length) / 2.0 - sin(a) * 0.25),
			Vector3(width, 0.5, length), a, 0.0, r.get("tags", []))
	for p: Dictionary in scenario.get("pillars", []):
		var body := StaticBody3D.new()
		var shape := DfHavokCylinder.collider(p.radius, p.height)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		body.position = Vector3(p.x, float(p.height) / 2.0, p.z)
		level.add_child(body)

	var config := DfTraversalConfig.new()
	# Not dfgk's: off, so that the hang and the swing are still compared.
	(config.move(DfSpeedVaultMoveConfig) as DfSpeedVaultMoveConfig).rising_still = INF
	(config.move(DfIntoGrabMoveConfig) as DfIntoGrabMoveConfig).bar_ahead_time = 0.0
	var line_config := config.move(DfLineMoveConfig) as DfLineMoveConfig
	line_config.swing_launch_min = 0.0
	line_config.swing_launch_max = 90.0
	line_config.swing_pkg_launch = false
	line_config.swing_aim_range = 6.0
	line_config.swing_grab_margin = 0.4
	line_config.swing_grab_push = 0.5
	line_config.swing_jump_wait = 0.0
	if scenario.has("shape"):
		config.body.shape = scenario.shape
	var input := DfScriptedInputSource.new()
	var character := DfCharacter.new(DfShapeSweeper.new(level.get_world_3d()), config, input)
	if scenario.has("lines"):
		DfLines.install(character, scenario.lines)
	character.teleport(_v(scenario.start.feet), scenario.start.yaw)

	var rows: Array = []
	var tick := 0
	for step: Dictionary in scenario.steps:
		_step_start(step, input)
		for i in int(step.get("ticks", 0)):
			if step.has("look"):
				input.look(step.look[0], step.look[1])
			character.tick(TICK)
			tick += 1
			var f := character.footing
			var v := character.velocity
			rows.append([tick, f.x, f.y, f.z, v.x, v.y, v.z, 1 if character.grounded else 0,
				String(character.moves.current_name), character.yaw, character.pitch, character.body.shape_height])
	character.dispose()
	root.remove_child(level)
	level.free()
	return rows

func _step_start(step: Dictionary, input: DfScriptedInputSource) -> void:
	if step.has("move"):
		input.set_move(step.move[0], step.move[1])
	match step.get("jump", ""):
		"press":
			input.press_jump()
		"release":
			input.release_jump()
	match step.get("crouch", ""):
		"press":
			input.press_crouch()
		"release":
			input.release_crouch()
	if step.has("walk"):
		input.state.walk_held = step.walk
	if step.get("turn", false):
		input.press_turn()

func _box(level: Node3D, centre: Vector3, size: Vector3, tilt_x: float = 0.0, turn_y: float = 0.0, tags: Array = []) -> void:
	var body := StaticBody3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	shape.margin = BOX_MARGIN
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.transform = Transform3D(Basis.from_euler(Vector3(tilt_x, turn_y, 0.0)), centre)
	if not tags.is_empty():
		body.set_meta(DfLevelData.META_TAGS, tags.duplicate())
	level.add_child(body)
