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

const SCENARIOS := ["idle", "run", "sprint", "slide", "vault", "wallrun", "hang", "ladder", "swing", "duct", "eye"]
const CAMERA_SCENARIOS := ["cam_lookdown", "cam_slide", "cam_wallrun", "cam_vault", "cam_hang", "cam_hardland", "cam_death"]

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
	var list: Array = SCENARIOS if which == "all" else (CAMERA_SCENARIOS if which == "camera" else [which])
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
func _s_cam_hardland() -> void:
	await _hub()
	await _place(Vector3(0.0, 6.5, -8.0), 0.0)
	await _until(func() -> bool: return _player.current_move_name() == &"Landing")
	await _ticks(2)
	await _frame_shot()
	await _ticks(40)
	await _frame_shot()
	await _ticks(70)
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
	await process_frame

func _until(condition: Callable, limit: int = 900) -> void:
	for i in limit:
		if condition.call():
			return
		await physics_frame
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
	var tag := _scenario if _view == "" else "%s_%s" % [_scenario, _view]
	var path := "%s/%s_%d_%s_%s.png" % [_out, tag, _shot, _player.current_move_name(), _player.figure.clip]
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
