extends SceneTree

# Screenshots the df player's figure in the df arena from a third-person camera,
# while scripted input drives it through one scenario: for checking the
# animation by eye without playing.
#
# Run with (no --headless: a real rendering context is required; the df player
# is chosen by the environment):
#   PARKOUR_PLAYER_MODEL=df .engine\Godot_v4.7.1-stable_win64_console.exe --path . \
#       --resolution 960x540 --fixed-fps 60 --script res://tools/capture_df_anim.gd -- \
#       <scenario> <output_dir>
#
# <scenario> is one of SCENARIOS' keys, "all", one of CAMERA_SCENARIOS' keys,
# or "camera" for all of those. Each shot is written as
# <output_dir>/<scenario>_<n>_<move>_<clip>.png. Needs a body profile on this
# machine (scenes/player/local/profiles/local.cfg): without one there is no
# figure.
#
# The camera scenarios shoot through the player's own camera (DfEye), each run
# twice: once from the eye (<scenario>_fp_...) and once in the chase view
# (<scenario>_tp_...).
#
# The IK scenarios ("ik", or one of IK_SCENARIOS' keys) shoot the figure's
# contacts from outside and from the eye (<scenario>_<n>_eye_...), and print the
# IK's cost per frame.

const SCENARIOS := ["idle", "run", "sprint", "slide", "vault", "wallrun", "hang", "ladder", "swing", "duct", "eye", "stumble", "transfer"]
const CAMERA_SCENARIOS := ["cam_lookdown", "cam_slide", "cam_wallrun", "cam_vault", "cam_hang", "cam_hardland", "cam_wounds", "cam_death"]
## The figure's IK: each shot from outside (_snap) and, where it shows, from the
## player's own eye (_eye_shot). "ik" runs them all; each prints the IK's
## per-frame cost at its end.
const IK_SCENARIOS := ["ik_stairs", "ik_slope", "ik_sprint", "ik_hang", "ik_hangturn", "ik_vault", "ik_pullup",
	"ik_ladder", "ik_beam", "ik_swing", "ik_zipline", "ik_ledge", "ik_lying"]

var _arena: Node
var _player: Node
var _input: RefCounted
## Loaded at run time, not named: a --script tool that names a project class
## compiles it before the autoloads exist, and SettingsStore (which the df
## player reads) names one.
var _builder: GDScript
var _camera: Camera3D
var _out := ""
var _scenario := ""
var _shot := 0
var _start := Vector3.ZERO
## "fp" or "tp" in a camera scenario, else "".
var _view := ""

func _initialize() -> void:
	_main()

func _main() -> void:
	# The autoloads (PlayerSwap among them) join the tree after _initialize().
	await process_frame
	var args := OS.get_cmdline_user_args()
	var which := args[0] if args.size() > 0 else "all"
	_out = args[1] if args.size() > 1 else "user://anim-shots"
	DirAccess.make_dir_recursive_absolute(_out)
	_arena = (load("res://scenes/generated/df_arena.tscn") as PackedScene).instantiate()
	_arena.capture_mouse = false
	root.add_child(_arena)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _ticks(5)
	_player = _arena.player
	_builder = load("res://tools/df_arena_builder.gd")
	if _player == null or _player.figure == null:
		push_error("capture_df_anim: no df player with a figure (PARKOUR_PLAYER_MODEL=df, and a body profile?)")
		quit(1)
		return
	_input = (load("res://scripts/player_df/input/df_scripted_input_source.gd") as GDScript).new()
	_player.use_input_source(_input)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.fov = 55.0
	_camera.near = 0.05
	_camera.far = 400.0
	# Seen from outside: the whole body, not the eye's headless copy.
	_camera.cull_mask = (_camera.cull_mask | _player.THIRD_PERSON_BODY_LAYERS) & ~_player.FIRST_PERSON_BODY_LAYERS
	_camera.make_current()
	var list: Array = SCENARIOS if which == "all" else (CAMERA_SCENARIOS if which == "camera" else (IK_SCENARIOS if which == "ik" else [which]))
	for name: String in list:
		var views: Array = ["fp", "tp"] if name.begins_with("cam_") else [""]
		for view: String in views:
			_scenario = name
			_view = view
			_shot = 0
			_input.set_move(0, 0)
			_input.release_jump()
			_input.release_crouch()
			if view != "":
				_player.set_third_person(view == "tp")
				_player.get_camera().make_current()
			await call("_s_" + name)
			if view != "":
				_player.set_third_person(false)
				_camera.make_current()
				# A death leaves the arena's curtain running: let it finish.
				await _ticks(330)
			if name.begins_with("ik_"):
				_report_cost()
	root.remove_child(_arena)
	_arena.free()
	quit(0)

# --- scenarios -----------------------------------------------------------------

func _s_idle() -> void:
	await _hub()
	await _ticks(90)
	await _snap(Vector3(1.6, 0.4, -2.6))
	await _snap(Vector3(-2.6, 0.3, 0.8))
	# The view turned past a quarter turn: the feet step round.
	_input.look(-900.0, 0.0)
	await _ticks(1)
	_input.look(0.0, 0.0)
	await _ticks(8)
	await _snap(Vector3(2.4, 0.3, -1.6))

func _s_transfer() -> void:
	# Two pipes and an edge under a rail, built here: no course has them.
	await _hub()
	var solids: Array[Node] = []
	for b: Array in [[Vector3(0, 4, -12.7), Vector3(8, 8, 0.4)], [Vector3(20, 1.5, -14.5), Vector3(6, 3, 4)], [Vector3(20, 3.5, -12.85), Vector3(6, 1, 0.1)]]:
		var solid := CSGBox3D.new()
		solid.size = b[1]
		solid.position = b[0]
		solid.use_collision = true
		_arena.add_child(solid)
		solids.append(solid)
	for x: float in [0.0, -2.0]:
		_player._level_lines.append({kind = "ladder", points = [Vector3(x, 0, -12.4), Vector3(x, 7.5, -12.4)]})
	_player.lines.refresh()
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.current_move_name() == &"Ladder")
	await _ticks(70)
	_input.set_move(-1, 0)
	_input.press_jump()
	for i in 5:
		await _ticks(9)
		_input.release_jump()
		_input.set_move(0, 0)
		await _snap(Vector3(1.6, 0.6, 2.6))
	await _place(Vector3(20, 0, -9.0), 0.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.character.footing.z <= -11.4)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"Grab", 120)
	_input.set_move(0, 0)
	await _ticks(20)
	_input.press_jump()
	for i in 6:
		await _ticks(10)
		_input.release_jump()
		await _snap(Vector3(2.8, 0.6, 1.2))
	for solid in solids:
		solid.queue_free()


## An electric fence's blow: running, from outside; in the air; and from the eye.
func _s_stumble() -> void:
	for airborne: bool in [false, true]:
		await _hub()
		_input.set_move(0, 1)
		await _ticks(40)
		if airborne:
			_input.press_jump()
			await _ticks(14)
		_shock()
		for wait: int in [4, 8, 10, 12]:
			await _ticks(wait)
			await _snap(Vector3(2.6, 0.3, -1.2))
		_input.release_jump()
		await _ticks(60)
	await _hub()
	_input.set_move(0, 1)
	await _ticks(40)
	_shock()
	_player.get_camera().make_current()
	for wait: int in [3, 12, 20]:
		await _ticks(wait)
		await process_frame
		await RenderingServer.frame_post_draw
		var path := "%s/%s_%d_eye.png" % [_out, _scenario, _shot]
		root.get_texture().get_image().save_png(path)
		print("capture: %s" % path)
		_shot += 1
	_camera.make_current()

func _shock() -> void:
	var spec: Resource = (load("res://scripts/player/status/status_spec.gd") as GDScript).new()
	spec.effect = Status.Effect.STAGGER
	spec.amount = 25.0
	spec.tint = Color(0.35, 0.65, 1.0, 0.5)
	_player.reset_health()
	_player.apply_status(spec, null, 0, true)

func _s_run() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(40)
	await _snap(Vector3(2.6, 0.2, -0.8))
	await _ticks(9)
	await _snap(Vector3(2.6, 0.2, -0.8))

func _s_sprint() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(170)
	await _snap(Vector3(2.8, 0.2, -0.6))
	await _ticks(10)
	await _snap(Vector3(-2.2, 0.6, -2.4))

func _s_slide() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(150)
	_input.press_crouch()
	await _ticks(6)
	await _snap(Vector3(2.6, 0.3, -1.0))
	await _ticks(14)
	await _snap(Vector3(2.0, 0.6, -2.2))
	await _ticks(14)
	await _snap(Vector3(-2.2, 0.4, -1.6))
	_input.release_crouch()

## combos station 3: run at the wall, climb it, turn, kick back and vault.
func _s_vault() -> void:
	await _station(2)
	_input.set_move(0, 1)
	await _at(9.5 - 1.0)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"WallClimb")
	await _snap(Vector3(2.8, -0.4, 1.2))
	await _ticks(10)
	_input.press_turn()
	await _ticks(4)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"SpeedVault")
	await _ticks(4)
	await _snap(Vector3(2.6, 0.3, 0.6))
	await _ticks(8)
	await _snap(Vector3(2.6, 0.3, 0.6))
	await _ticks(8)
	await _snap(Vector3(2.6, 0.3, 0.6))

## combos station 1: the wall run along the left wall.
func _s_wallrun() -> void:
	await _station(0)
	_input.set_move(0, 1)
	await _at(_marks(0)[0])
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"WallRun")
	await _ticks(10)
	await _snap(Vector3(3.0, 0.6, 1.0))
	await _ticks(14)
	await _snap(Vector3(2.2, 0.4, -2.6))

## combos station 1 to its end: the kick, the catch, the hang, the shimmy.
func _s_hang() -> void:
	await _station(0)
	_input.set_move(0, 1)
	await _at(_marks(0)[0])
	await _jump()
	await _at(15.5)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"Grab")
	_input.set_move(0, 0)
	await _ticks(30)
	await _snap(Vector3(1.6, 0.0, 2.6))
	_input.set_move(1, 0)
	await _ticks(20)
	await _snap(Vector3(1.6, 0.0, 2.6))
	_input.set_move(0, 0)
	await _ticks(20)
	_input.set_move(0, 1)
	await _ticks(10)
	await _snap(Vector3(2.4, 0.2, 1.0))

func _s_ladder() -> void:
	await _lines(-39.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.current_move_name() == &"Ladder")
	await _ticks(50)
	await _snap(Vector3(2.4, 0.2, 2.0))
	await _ticks(20)
	await _snap(Vector3(-2.4, 0.4, 1.4))

func _s_swing() -> void:
	await _lines(0.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _start.z - _player.character.footing.z <= -9.25 or _player.character.footing.z - _start.z <= -9.25)
	await _jump(1)
	await _until(func() -> bool: return _player.current_move_name() == &"Swing")
	await _ticks(10)
	await _snap(Vector3(3.2, 0.0, 0.0))
	await _ticks(10)
	await _snap(Vector3(3.2, 0.0, 0.0))

## combos station 6: the climb into the duct, folded.
func _s_duct() -> void:
	await _station(5)
	_input.set_move(0, 1)
	await _at(_marks(5)[0])
	await _jump(20)
	await _until(func() -> bool: return _player.current_move_name() == &"Grab")
	await _until(func() -> bool: return String(_player.character.moves.pose.variant).begins_with("mantle"))
	await _ticks(8)
	await _snap(Vector3(2.6, 0.2, 1.0))

## The player's own eye: the headless copy drawn, the head not, looking down
## standing and while sliding (the wings held back).
func _s_eye() -> void:
	await _hub()
	var eye: Camera3D = _player.get_camera()
	eye.make_current()
	_input.look(0.0, 260.0)
	await _ticks(1)
	_input.look(0.0, 0.0)
	await _ticks(30)
	await _frame_shot()
	_input.set_move(0, 1)
	await _ticks(150)
	_input.press_crouch()
	await _ticks(12)
	await _frame_shot()
	_input.release_crouch()
	_input.set_move(0, 0)
	_input.look(0.0, -260.0)
	await _ticks(1)
	_input.look(0.0, 0.0)
	_camera.make_current()

# --- the player's own camera ------------------------------------------------

## Turns the view by `pitch_deg` (negative down) in one tick.
func _pitch_by(pitch_deg: float) -> void:
	var sensitivity: float = _player.config.view.mouse_sensitivity
	_input.look(0.0, -deg_to_rad(pitch_deg) / sensitivity)
	await _ticks(1)
	_input.look(0.0, 0.0)

## Standing and walking, looking far down: no collar, no chest from inside.
func _s_cam_lookdown() -> void:
	await _hub()
	await _pitch_by(-80.0)
	await _ticks(30)
	await _frame_shot()
	# The doll in the corner of the eye view (F9), looking ahead.
	_player.get_node("View").show_doll = true
	await _pitch_by(80.0)
	await _ticks(2)
	await _frame_shot()
	_player.get_node("View").show_doll = false
	await _pitch_by(-80.0)
	_input.set_move(0, 1)
	await _ticks(40)
	await _frame_shot()
	_input.set_move(0, 0)
	await _pitch_by(30.0)
	await _ticks(20)
	await _frame_shot()
	await _pitch_by(50.0)

## Sliding, looking ahead and down: no wings in view, no collar.
func _s_cam_slide() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(150)
	_input.press_crouch()
	await _ticks(8)
	await _frame_shot()
	await _pitch_by(-40.0)
	await _ticks(8)
	await _frame_shot()
	await _ticks(16)
	await _frame_shot()
	_input.release_crouch()
	await _pitch_by(40.0)

## On the wall: the eye off it, the roll.
func _s_cam_wallrun() -> void:
	await _station(0)
	_input.set_move(0, 1)
	await _at(_marks(0)[0])
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"WallRun")
	await _ticks(12)
	await _frame_shot()
	await _ticks(14)
	await _frame_shot()

## The vault: the eye not through the box, the bank.
func _s_cam_vault() -> void:
	await _station(2)
	_input.set_move(0, 1)
	await _at(9.5 - 1.0)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"WallClimb")
	await _frame_shot()
	await _ticks(10)
	_input.press_turn()
	await _ticks(4)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"SpeedVault")
	await _ticks(4)
	await _frame_shot()
	await _ticks(8)
	await _frame_shot()
	await _ticks(8)
	await _frame_shot()

## Hanging, shimmying and pulling up: the eye off the wall.
func _s_cam_hang() -> void:
	await _station(0)
	_input.set_move(0, 1)
	await _at(_marks(0)[0])
	await _jump()
	await _at(15.5)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"Grab")
	_input.set_move(0, 0)
	await _ticks(30)
	await _frame_shot()
	_input.set_move(0, 1)
	await _ticks(12)
	await _frame_shot()
	await _ticks(12)
	await _frame_shot()
	_input.set_move(0, 0)

## A drop past the hard landing's height: the 20 degree press, coming back.
## The picture at 85, 60, 40 and 15 health, then through one flash of the alarm.
func _s_cam_wounds() -> void:
	await _station(2)
	for amount: float in [15.0, 25.0, 20.0, 25.0]:
		_player.take_damage(amount, 2)
		await _ticks(60)
		await _frame_shot()
	for i in 4:
		await _ticks(12)
		await _frame_shot()
	# Nearly none left, then the edge going as the health comes back.
	_player.take_damage(11.0, 2)
	await _ticks(60)
	await _frame_shot()
	_player.rules.hp = 60.0
	for i in 3:
		await _ticks(20)
		await _frame_shot()
	_player.reset_health()

func _s_cam_hardland() -> void:
	await _hub()
	await _place(Vector3(0.0, 6.5, -8.0), 0.0)
	await _until(func() -> bool: return _player.current_move_name() == &"Landing")
	for wait: int in [2, 10, 24, 40, 14, 20, 14]:
		await _ticks(wait)
		await _frame_shot()
	_input.set_move(0, 0)

## A blow that kills the body standing before a wall: the wall death and the
## camera's swing out; then a fatal fall, kept in the eye.
func _s_cam_death() -> void:
	await _station(2)
	_input.set_move(0, 1)
	await _at(9.5 - 1.6)
	_input.set_move(0, 0)
	await _ticks(30)
	_player.take_damage(1000.0, 2)
	await _ticks(4)
	await _frame_shot()
	await _ticks(20)
	await _frame_shot()
	await _ticks(70)
	await _frame_shot()
	await _ticks(330)
	await _hub()
	await _place(Vector3(0.0, 14.0, -8.0), 0.0)
	await _until(func() -> bool: return _player.rules.dead)
	await _ticks(10)
	await _frame_shot()
	await _ticks(60)
	await _frame_shot()

# --- the figure's IK ---------------------------------------------------------

## basics: the real stairs, the stairs drawn over a ramp collider, walked up and
## stood on.
func _s_ik_stairs() -> void:
	for x in [12.0, 18.0]:
		_arena.travel_to("basics")
		await _ticks(3)
		await _place(Vector3(x, 0.0, -33.0), 0.0)
		_input.set_move(0, 1)
		await _ticks(45)
		await _snap_feet(Vector3(3.0, 0.4, 0.6))
		_input.set_move(0, 0)
		await _ticks(50)
		await _snap_feet(Vector3(2.6, 0.2, 0.8))
		await _pitch_by(-60.0)
		await _ticks(10)
		await _eye_shot()
		await _pitch_by(60.0)

## basics: the 15 degree ramp, walked up and stood on.
func _s_ik_slope() -> void:
	_arena.travel_to("basics")
	await _ticks(3)
	await _place(Vector3(24.0, 0.0, -33.0), 0.0)
	_input.set_move(0, 1)
	await _ticks(60)
	await _snap_feet(Vector3(3.0, 0.3, 0.0))
	_input.set_move(0, 0)
	await _ticks(50)
	await _snap_feet(Vector3(2.6, 0.1, 0.0))

## Open floor at a sprint: three frames a tick apart from one place, to see a
## planted foot stay put; the feet's world places printed tick by tick.
func _s_ik_sprint() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(170)
	var f = _player.figure
	var at: Vector3 = f.pelvis + Vector3(3.0, -0.4, -1.5)
	print("authored strides: ", f.ik.stride.authored)
	for i in 3:
		await _snap_from(at)
		await _ticks(1)
	for i in 16:
		await _ticks(1)
		var l: Vector3 = f.worn.pose.world_position(f.worn.skeleton.find_bone("LeftToes"))
		var r: Vector3 = f.worn.pose.world_position(f.worn.skeleton.find_bone("RightToes"))
		print("sprint toes L(%.3f %.3f %.3f) R(%.3f %.3f %.3f) stride x%.2f rate %.2f clip %s" % [l.x, l.y, l.z, r.x, r.y, r.z,
			f.ik.stride.ratio, f._playing.speed_ratio, f.clip])
	await _pitch_by(-50.0)
	await _ticks(4)
	await _eye_shot()
	await _pitch_by(50.0)

## basics: the free-standing 3 m block. Caught from a run up its face, hung,
## shimmied right to the corner and round it.
func _s_ik_hang() -> void:
	await _hang_block()
	_print_hands()
	await _snap(Vector3(1.2, 0.2, 2.4))
	await _snap(Vector3(2.4, 1.2, 0.2))
	await _pitch_by(30.0)
	await _ticks(10)
	await _eye_shot()
	await _pitch_by(-30.0)
	_input.set_move(1, 0)
	await _ticks(16)
	await _snap(Vector3(0.6, 0.3, 2.4))
	await _ticks(10)
	await _snap(Vector3(0.6, 0.3, 2.4))
	await _until(func() -> bool: return _player.character.moves.pose.variant == "corner", 400)
	await _ticks(8)
	await _snap(Vector3(1.6, 0.6, 2.2))
	await _ticks(10)
	await _snap(Vector3(1.6, 0.6, 2.2))
	await _until(func() -> bool: return _player.character.moves.pose.variant == "hang", 200)
	_input.set_move(0, 0)
	await _ticks(40)
	await _snap(Vector3(1.0, 0.3, 2.4))
	await _eye_shot()

## Hanging, the view turned far along the wall: the near hand lets go and the
## body swings open about the other.
func _s_ik_hangturn() -> void:
	await _hang_block()
	await _yaw_by(110.0)
	await _ticks(40)
	await _snap(Vector3(0.0, 0.4, 2.6))
	await _eye_shot()
	await _yaw_by(-110.0)
	await _ticks(40)
	await _snap(Vector3(0.0, 0.4, 2.6))

## combos station 3: the vault over the box, the right hand planted.
func _s_ik_vault() -> void:
	await _station(2)
	_input.set_move(0, 1)
	await _at(9.5 - 1.0)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"WallClimb")
	await _ticks(10)
	_input.press_turn()
	await _ticks(4)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"SpeedVault")
	for i in 4:
		await _ticks(4)
		await _snap(Vector3(2.2, 0.5, 0.4))
	_input.set_move(0, 0)

## The hang on the block, then the pull-up: the left hand carried from its grip
## onto the top, the right letting go.
func _s_ik_pullup() -> void:
	await _hang_block()
	_input.set_move(0, 1)
	for i in 5:
		await _ticks(6)
		await _snap(Vector3(1.8, 0.6, 1.6))
		if i == 2:
			await _eye_shot()
	_input.set_move(0, 0)

func _s_ik_ladder() -> void:
	await _lines(-39.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.current_move_name() == &"Ladder")
	await _ticks(50)
	await _snap(Vector3(2.0, 0.2, 1.6))
	await _ticks(9)
	await _snap(Vector3(2.0, 0.2, 1.6))
	await _eye_shot()
	_input.set_move(0, 0)
	await _ticks(40)
	await _snap(Vector3(-2.0, 0.2, 1.6))

func _s_ik_beam() -> void:
	await _lines(-26.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.current_move_name() == &"Balance")
	await _ticks(40)
	await _snap(Vector3(0.0, 0.4, 2.6))
	await _snap(Vector3(2.4, 0.2, 0.0))
	await _eye_shot()
	_input.set_move(0, 0)

func _s_ik_swing() -> void:
	await _lines(0.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _start.z - _player.character.footing.z <= -9.25 or _player.character.footing.z - _start.z <= -9.25)
	await _jump(1)
	await _until(func() -> bool: return _player.current_move_name() == &"Swing")
	await _ticks(10)
	# Out, back and out again: the legs pushed out at both ends and late to follow.
	for i in 18:
		await _snap(Vector3(3.2, 0.0, 0.0))
		await _eye_shot()
		var swung: DfMovePose = _player.character.moves.pose
		print("swing %d: body %.0f deg, legs %.0f deg on" % [i, rad_to_deg(swung.swing_angle), rad_to_deg(_player.figure.ik.swing_legs.bend)])
		await _ticks(5)
	await _snap(Vector3(0.0, 0.6, 3.0))
	_input.set_move(0, 0)

func _s_ik_zipline() -> void:
	await _lines(39.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _start.z - _player.character.footing.z >= 8.6)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"Zipline", 200)
	await _ticks(15)
	await _snap(Vector3(2.6, 0.2, 0.6))
	await _snap(Vector3(0.0, 0.6, 2.8))
	await _eye_shot()
	_input.set_move(0, 0)

func _s_ik_ledge() -> void:
	await _lines(-13.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.current_move_name() == &"LedgeWalk")
	await _ticks(30)
	await _snap(Vector3(0.0, 0.4, 2.4))
	await _snap(Vector3(2.4, 0.3, 0.0))
	await _eye_shot()
	_input.set_move(0, 0)

## A forward jump turned round lands on the back: the palms propped on the
## floor, then the get-up.
func _s_ik_lying() -> void:
	await _hub()
	_input.set_move(0, 1)
	await _ticks(60)
	await _jump(4)
	await _ticks(4)
	_input.press_turn()
	await _until(func() -> bool: return _player.current_move_name() == &"LayOnGround", 200)
	_input.set_move(0, 0)
	await _ticks(40)
	await _snap(Vector3(2.0, 0.8, 0.0))
	await _snap(Vector3(0.0, 1.0, -2.2))
	await _eye_shot()
	_input.set_move(0, 1)
	await _ticks(10)
	await _snap(Vector3(2.0, 0.6, 0.0))
	_input.set_move(0, 0)

## Hanging from the basics block's east face, caught from a run up it.
func _hang_block() -> void:
	_arena.travel_to("basics")
	await _ticks(3)
	await _place(Vector3(-22.0, 0.0, -17.0), PI / 2.0)
	_input.set_move(0, 1)
	await _until(func() -> bool: return _player.character.footing.x <= -25.6)
	await _jump()
	await _until(func() -> bool: return _player.current_move_name() == &"Grab")
	_input.set_move(0, 0)
	await _until(func() -> bool: return _player.character.moves.pose.variant == "hang", 120)
	await _ticks(30)

## Where the hands are against their targets and the ledge: the figure's and
## the worn body's wrists.
func _print_hands() -> void:
	var f = _player.figure
	var ik = f.ik
	var ledge = _player.character.moves.pose.ledge
	print("ledge ", ledge, " grip weight %.2f" % ik.hands.weight)
	for side in 2:
		var name := "LeftHand" if side == 0 else "RightHand"
		print("  hand %d target %s figure %s worn %s" % [side, ik.hands.targets[side],
			f.pose.world_position(f.bone(name)), f.worn.pose.world_position(f.worn.skeleton.find_bone(name))])

## Turns the view by `yaw_deg` (positive left) in one tick.
func _yaw_by(yaw_deg: float) -> void:
	var sensitivity: float = _player.config.view.mouse_sensitivity
	_input.look(-deg_to_rad(yaw_deg) / sensitivity, 0.0)
	await _ticks(1)
	_input.look(0.0, 0.0)

## A frame through the player's own eye.
func _eye_shot() -> void:
	_player.get_camera().make_current()
	var was := _view
	_view = "eye"
	await _frame_shot()
	_view = was
	_camera.make_current()

## A picture from the world point `at`, looking at the hips, or `low` metres under them.
func _snap_from(at: Vector3, low: float = 0.3) -> void:
	var f = _player.figure
	_camera.global_position = at
	_camera.look_at(f.pelvis + Vector3.DOWN * low, Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/%s_%d_%s_%s.png" % [_out, _scenario, _shot, _player.current_move_name(), f.clip]
	image.save_png(path)
	print("capture: %s" % path)
	_shot += 1

## A picture of the feet from `offset` off the hips in the body's frame, as _snap.
func _snap_feet(offset: Vector3) -> void:
	var f = _player.figure
	var yaw: float = f.body_yaw
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var behind := Vector3(sin(yaw), 0.0, cos(yaw))
	await _snap_from(f.pelvis + right * offset.x + Vector3.UP * offset.y + behind * offset.z, 0.55)

## The IK's cost over the frames since the last report.
var _cost_sum := 0
var _cost_max := 0
var _cost_frames := 0
func _sample_cost() -> void:
	if _player == null or _player.figure == null:
		return
	var usec: int = _player.figure.ik_usec
	_cost_sum += usec
	_cost_max = maxi(_cost_max, usec)
	_cost_frames += 1

func _report_cost() -> void:
	if _cost_frames > 0:
		print("ik cost %s: mean %.0f us, max %d us over %d frames" % [_scenario, float(_cost_sum) / _cost_frames, _cost_max, _cost_frames])
	_cost_sum = 0
	_cost_max = 0
	_cost_frames = 0

# --- driving -----------------------------------------------------------------

func _place(feet: Vector3, yaw: float) -> void:
	_arena.teleport_player(Transform3D(Basis(Vector3.UP, yaw), feet))
	_start = feet
	await _ticks(3)

## The hub, with no course in the world: open floor ahead of the start.
func _hub() -> void:
	_arena.select_courses(PackedStringArray())
	await _ticks(3)
	await _place(Vector3(0.0, 0.0, -8.0), 0.0)

func _station(index: int) -> void:
	# Only the selected course is in the world.
	_arena.travel_to("combos")
	await _ticks(3)
	await _place(_builder.combo_start(index), 0.0)
	await _ticks(30)

func _lines(x: float) -> void:
	var exits: Array = _arena.get_node("Courses/lines").get_meta(&"df_course")["exits"]
	for i in exits.size():
		if absf((exits[i] as Vector3).x - x) < 0.01 and absf((exits[i] as Vector3).z + 21.0) < 0.01:
			_arena.travel_to("lines", i)
			_start = exits[i]
			break
	await _ticks(5)

func _marks(index: int) -> Array:
	var out := []
	for b: Array in _builder.combo_stations()[index].boxes:
		if b[0] == "jump":
			out.append(b[2])
	return out

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame
		_sample_cost()
	await process_frame

func _until(condition: Callable, limit: int = 900) -> void:
	for i in limit:
		if condition.call():
			return
		await physics_frame
		_sample_cost()
	push_warning("capture_df_anim %s: cue not met" % _scenario)

func _at(distance: float) -> void:
	await _until(func() -> bool: return _start.z - _player.character.footing.z >= distance)

func _jump(frames: int = 8) -> void:
	_input.press_jump()
	await _ticks(frames)
	_input.release_jump()

func _frame_shot() -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path: String
	if _view == "eye":
		path = "%s/%s_%d_eye_%s_%s.png" % [_out, _scenario, _shot, _player.current_move_name(), _player.figure.clip]
	else:
		var tag := _scenario if _view == "" else "%s_%s" % [_scenario, _view]
		path = "%s/%s_%d_%s_%s.png" % [_out, tag, _shot, _player.current_move_name(), _player.figure.clip]
	image.save_png(path)
	print("capture: %s" % path)
	_shot += 1

## A picture from `offset` metres off the figure's hips, in the body's frame
## (x to its right, y up, z behind it), looking at the hips.
func _snap(offset: Vector3) -> void:
	var f = _player.figure
	var yaw: float = f.body_yaw
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var behind := Vector3(sin(yaw), 0.0, cos(yaw))
	var hips: Vector3 = f.pelvis
	_camera.global_position = hips + right * offset.x + Vector3.UP * offset.y + behind * offset.z
	_camera.look_at(hips + Vector3.UP * 0.1, Vector3.UP)
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/%s_%d_%s_%s.png" % [_out, _scenario, _shot, _player.current_move_name(), f.clip]
	image.save_png(path)
	print("capture: %s" % path)
	_shot += 1
