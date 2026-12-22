extends SceneTree

# Screenshots the df player's death ragdoll and the arena's ragdoll lab, in
# sequences, and prints what the ragdoll costs per frame: for checking by eye
# that a death hands over without an explosion, jitter or stretching.
#
# Run with (no --headless: a real rendering context is required; the df player
# is chosen by the environment):
#   PARKOUR_PLAYER_MODEL=df .engine\Godot_v4.7.1-stable_win64_console.exe --path . \
#       --resolution 960x540 --fixed-fps 60 --script res://tools/capture_df_ragdoll.gd -- \
#       <scenario|all> <output_dir>
#
# Scenarios: fall (a fatal fall), hazard (a blow on open ground: the death
# clip, then the doll), wall (a blow facing a wall), bullet and blast (the
# impact lab's lethal bullet and its blast), lab (the lab's four drops with
# the mannequin, then the worn body and its 85% head), eye (the ragdoll's
# first-person view through the player's camera). The lab ends with a shot
# of the F3 overlay's capsules and joint limits. Each shot is
# <output_dir>/<scenario>_<n>.png, from a camera of its own looking at the
# doll's pelvis; "_eye" shots are through the player's own camera. Needs a
# body profile on this machine (scenes/player/local/profiles/local.cfg).

const SCENARIOS := ["fall", "hazard", "wall", "bullet", "blast", "lab", "eye"]

var _arena: Node
var _player: Node
var _input: RefCounted
var _camera: Camera3D
var _out := ""
var _scenario := ""
var _shot := 0
## Per-tick ragdoll step cost while a doll exists: sum, max, ticks.
var _cost := [0, 0, 0]
var _physics := [0.0, 0]

func _initialize() -> void:
	_main()

func _main() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var which := args[0] if args.size() > 0 else "all"
	_out = args[1] if args.size() > 1 else "user://ragdoll-shots"
	DirAccess.make_dir_recursive_absolute(_out)
	_arena = (load("res://scenes/generated/df_arena.tscn") as PackedScene).instantiate()
	_arena.capture_mouse = false
	root.add_child(_arena)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _ticks(5)
	_player = _arena.player
	if _player == null or _player.get("figure") == null:
		push_error("capture_df_ragdoll: no df player with a figure (PARKOUR_PLAYER_MODEL=df, and a body profile?)")
		quit(1)
		return
	_input = (load("res://scripts/player_df/input/df_scripted_input_source.gd") as GDScript).new()
	_player.use_input_source(_input)
	_camera = Camera3D.new()
	root.add_child(_camera)
	_camera.fov = 55.0
	_camera.near = 0.05
	_camera.far = 400.0
	_camera.cull_mask = (_camera.cull_mask | _player.THIRD_PERSON_BODY_LAYERS) & ~_player.FIRST_PERSON_BODY_LAYERS
	_camera.make_current()
	for name: String in (SCENARIOS if which == "all" else [which]):
		_scenario = name
		_shot = 0
		_cost = [0, 0, 0]
		_physics = [0.0, 0]
		await call("_s_" + name)
		_report()
		# A death leaves the arena's curtain running: let it finish.
		await _ticks(330)
		_camera.make_current()
	root.remove_child(_arena)
	_arena.free()
	quit(0)

# --- scenarios -----------------------------------------------------------------

func _s_fall() -> void:
	await _hub()
	await _place(Vector3(0.0, 14.0, -8.0), 0.0)
	await _until(func() -> bool: return _player.rules.dead)
	for i in 6:
		await _snap(Vector3(2.4, 1.2, 2.4))
		await _ticks(10)
	await _ticks(60)
	await _snap(Vector3(2.0, 1.6, 2.0))

func _s_hazard() -> void:
	await _hub()
	await _ticks(20)
	_player.take_damage(1000.0, 2)
	for i in 8:
		await _ticks(6)
		await _snap(Vector3(2.6, 0.8, 1.2))
	await _ticks(80)
	await _snap(Vector3(2.0, 1.4, 2.0))

func _s_wall() -> void:
	_arena.travel_to("ragdoll")
	await _ticks(5)
	await _place(Vector3(0.0, 0.0, -16.0), 0.0)
	await _ticks(20)
	_player.take_damage(1000.0, 2)
	for i in 8:
		await _ticks(8)
		await _snap(Vector3(2.6, 0.8, 1.0))
	await _ticks(80)
	await _snap(Vector3(2.2, 1.4, 1.6))

func _s_bullet() -> void:
	_arena.travel_to("ragdoll")
	await _ticks(5)
	await _place(Vector3(-0.5, 0.0, -7.6), PI * 0.5)
	await _ticks(10)
	_arena.impact_lab.fire(_button("impact", 1))
	await _ticks(70)
	await _snap(Vector3(2.4, 0.9, 1.6))
	await _until(func() -> bool: return _player.rules.dead, 60)
	for i in 6:
		await _ticks(5)
		await _snap(Vector3(2.4, 0.9, 1.6))
	await _ticks(90)
	await _snap(Vector3(2.0, 1.4, 2.0))

func _s_blast() -> void:
	_arena.travel_to("ragdoll")
	await _ticks(5)
	await _place(Vector3(0.9, 0.0, -6.9), 0.0)
	await _ticks(10)
	_arena.impact_lab.fire(_button("impact", 2))
	await _ticks(60)
	await _snap(Vector3(3.0, 1.2, 2.6))
	await _until(func() -> bool: return _player.rules.dead, 60)
	for i in 6:
		await _ticks(5)
		await _snap(Vector3(3.4, 1.4, 3.0))
	await _ticks(90)
	await _snap(Vector3(2.6, 1.6, 2.6))

func _s_lab() -> void:
	_arena.travel_to("ragdoll")
	await _ticks(5)
	await _place(Vector3(0.0, 0.0, -6.0), 0.0)
	var lab = _arena.ragdoll_lab
	for model: float in [0.0, 1.0, 0.85]:
		lab.head_scale = model
		for test in 4:
			lab.test = test
			lab.drop()
			await _ticks(2)
			await _snap_doll(lab.doll, Vector3(3.4, 1.6, 3.4))
			await _ticks(40)
			await _snap_doll(lab.doll, Vector3(3.4, 1.6, 3.4))
			await _ticks(140)
			await _snap_doll(lab.doll, Vector3(2.6, 1.8, 2.6))
			print("lab %s %s: frozen %s, step %d us" % [model, test, lab.doll.frozen, lab.doll.step_usec])
	lab.head_scale = 1.0
	for size: float in [1.45, 2.1]:
		lab.height = size
		lab.test = 1
		lab.drop()
		await _ticks(150)
		await _snap_doll(lab.doll, Vector3(2.6, 1.8, 2.6))
	# F3: the doll's capsules and joint limits.
	_player.debug_tools.show_overlay(true, "collision")
	lab.height = 1.8
	lab.test = 0
	lab.drop()
	await _ticks(20)
	await _snap_doll(lab.doll, Vector3(2.4, 1.2, 2.4))
	_player.debug_tools.show_overlay(false, "collision")

func _s_eye() -> void:
	_player.view.ragdoll_eye = true
	await _hub()
	await _ticks(20)
	_player.get_camera().make_current()
	_player.take_damage(1000.0, 2)
	for i in 8:
		await _ticks(8)
		await _frame_shot()
	_player.view.ragdoll_eye = false

# --- driving -------------------------------------------------------------------

func _button(action: String, shot: int) -> Dictionary:
	for node: Node in _arena.get_tree().get_nodes_in_group(&"df_buttons"):
		var data: Dictionary = node.get_meta(&"df_button")
		if data["action"] == action and int(data.get("shot", -1)) == shot:
			return data
	return {}

func _place(feet: Vector3, yaw: float) -> void:
	_arena.teleport_player(Transform3D(Basis(Vector3.UP, yaw), feet))
	await _ticks(3)

func _hub() -> void:
	_arena.select_courses(PackedStringArray())
	await _ticks(3)
	await _place(Vector3(0.0, 0.0, -8.0), 0.0)

func _ticks(n: int) -> void:
	for i in n:
		await physics_frame
		_sample()
	await process_frame

func _until(condition: Callable, limit: int = 900) -> void:
	for i in limit:
		if condition.call():
			return
		await physics_frame
		_sample()
	push_warning("capture_df_ragdoll %s: cue not met" % _scenario)

func _sample() -> void:
	if _player == null:
		return
	var death = _player.death_ragdoll
	var usec := -1
	if death != null and death.corpse != null:
		usec = death.step_usec
	elif _arena.ragdoll_lab != null and _arena.ragdoll_lab.doll != null:
		usec = _arena.ragdoll_lab.doll.step_usec
	if usec < 0:
		return
	_cost[0] += usec
	_cost[1] = maxi(_cost[1], usec)
	_cost[2] += 1
	_physics[0] += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
	_physics[1] += 1

func _report() -> void:
	if _cost[2] > 0:
		print("ragdoll cost %s: step mean %.0f us, max %d us over %d ticks; physics frame mean %.2f ms" % [
			_scenario, float(_cost[0]) / _cost[2], _cost[1], _cost[2], _physics[0] * 1000.0 / maxi(1, _physics[1])])

## The doll's pelvis, or the figure's while there is none.
func _focus() -> Vector3:
	var death = _player.death_ragdoll
	if death != null and death.corpse != null:
		return death.corpse.bodies[0].global_position
	return _player.figure.pelvis

func _snap(offset: Vector3) -> void:
	await _shoot(_focus(), offset)

func _snap_doll(doll, offset: Vector3) -> void:
	await _shoot(doll.bodies[0].global_position if doll != null else _focus(), offset)

func _shoot(focus: Vector3, offset: Vector3) -> void:
	_camera.make_current()
	_camera.global_position = focus + offset
	_camera.look_at(focus, Vector3.UP)
	await _save()

func _frame_shot() -> void:
	var was := _scenario
	_scenario = was + "_eye"
	await _save()
	_scenario = was

func _save() -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/%s_%02d.png" % [_out, _scenario, _shot]
	image.save_png(path)
	print("capture: %s" % path)
	_shot += 1
