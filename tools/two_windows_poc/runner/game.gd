extends SceneTree
# The back program: the real game, frozen as often as it likes. It answers four words.
# Args: <port of the stage> <x> <y> <w> <h> [--auto]
var CHAPTER: String = OS.get_environment("POC_CHAPTER") if OS.has_environment("POC_CHAPTER") else "res://scenes/local_debug_levels/mirrors_edge/sp08_convoy.tscn"
var udp := PacketPeerUDP.new()
var inbox: Array[String] = []
var ui
var auto := false
const AWAY := Vector2i(20000, 20000)
func _init() -> void:
	node_added.connect(func(n: Node) -> void:
		if n.name == "PauseUi":
			# Away first: the next line shows the window. Then the settings leave it alone.
			DisplayServer.window_set_position(AWAY)
			root.unresizable = true
		# DO NOT let a level take the mouse as it is built: this window is off screen, and
		# taking it throws the pointer at the nearest corner of the player's.
		if n.get(&"capture_mouse") == true:
			print("== %s wanted the mouse while waiting" % n.name)
			n.set(&"capture_mouse", false))
func here() -> String:
	var p := DisplayServer.window_get_position(); var s := DisplayServer.window_get_size()
	return " %d %d %d %d" % [p.x, p.y, s.x, s.y]
func place(at: String) -> void:
	var v := at.strip_edges().split_floats(" ")
	DisplayServer.window_set_size(Vector2i(int(v[2]), int(v[3])))
	DisplayServer.window_set_position(Vector2i(int(v[0]), int(v[1])))
func _initialize() -> void: _main()
func say(word: String) -> void: udp.put_packet(word.to_utf8_buffer())
## Counted in frames of a tenth of a second at most, so that its own long stalls are not
## taken for the stage's silence. A minute, because a title bar button held down silences it too.
func listen() -> void:
	silence += minf(root.get_process_delta_time(), 0.1)
	while udp.get_available_packet_count() > 0:
		var w := udp.get_packet().get_string_from_utf8()
		silence = 0.0
		if w == "quit": quit()
		elif w != "alive": inbox.append(w)
	if silence > 60.0: print("== the stage is gone"); quit()
var silence := 0.0
func hear(word: String) -> String:
	while true:
		for w in inbox:
			if w.get_slice(" ", 0) == word: inbox.erase(w); return w.trim_prefix(word)
		await process_frame
	return ""
func _main() -> void:
	await process_frame
	root.unresizable = false
	var a := OS.get_cmdline_user_args(); auto = "--auto" in a
	load("res://scripts/ui/progress_store.gd").path = "user://stuck_probe.cfg"
	load("res://scripts/ui/record_store.gd").path = "user://stuck_probe_r.cfg"
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	DisplayServer.window_set_position(AWAY)
	DisplayServer.window_set_size(Vector2i(int(a[3]), int(a[4])))
	udp.connect_to_host("127.0.0.1", int(a[0]))
	process_frame.connect(listen)
	ui = root.get_node("PauseUi")
	root.focus_entered.connect(func() -> void: print("== GAME focus gained at %d ms" % Time.get_ticks_msec()))
	root.focus_exited.connect(func() -> void: print("== GAME focus lost at %d ms" % Time.get_ticks_msec()))
	ui.set_process_unhandled_input(false)
	ui._cover_in_white(0.01)
	for i in 5: await process_frame
	say("hwnd %d" % DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE))
	say("hello")
	while true:
		Engine.max_fps = 10
		await hear("load")
		Engine.max_fps = 60
		var t := Time.get_ticks_msec()
		ResourceLoader.load_threaded_request(CHAPTER)
		while ResourceLoader.load_threaded_get_status(CHAPTER) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: await process_frame
		var packed: PackedScene = ResourceLoader.load_threaded_get(CHAPTER)
		print("== read at %.2f" % fmod(Time.get_unix_time_from_system(), 1000.0))
		print("== read %d ms" % (Time.get_ticks_msec() - t))
		var free_mouse := func() -> void:
			if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE: print("== MOUSE TAKEN while waiting"); Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		process_frame.connect(free_mouse)
		await ui._swap_and_warm(packed)
		packed = null
		print("== playable at %.2f" % fmod(Time.get_unix_time_from_system(), 1000.0))
		print("== playable %d ms" % (Time.get_ticks_msec() - t))
		say("ready")
		place(await hear("go"))
		for i in 3: await process_frame
		say("placed")
		await hear("yours")
		process_frame.disconnect(free_mouse)
		Engine.max_fps = 0
		if OS.get_name() != "Windows": DisplayServer.window_move_to_foreground()
		for i in 6: await process_frame
		print("== game asked for the front: focused %s" % DisplayServer.window_is_focused())
		say("front")
		if not auto: Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		await ui._lift()
		await play()
		say("leaving")
		ui._player_in_the_new_scene().lock_input()
		await ui._cover_in_white(0.3)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		for i in 2: await process_frame
		say("back" + here())
		await hear("covered")
		DisplayServer.window_set_position(AWAY)
		t = Time.get_ticks_msec()
		unload_current_scene()
		for i in 3: await process_frame
		print("== unloaded %d ms" % (Time.get_ticks_msec() - t))
		say("empty")
func play() -> void:
	var from := Time.get_ticks_msec(); var held := false
	while Input.is_physical_key_pressed(KEY_ESCAPE): await process_frame
	while not Input.is_physical_key_pressed(KEY_ESCAPE):
		await process_frame
		if auto and Time.get_ticks_msec() - from > 1500:
			if not held and "--shots" in OS.get_cmdline_user_args(): root.get_texture().get_image().save_png(OS.get_user_data_dir() + "/poc_play.png")
			held = true; print("== game at" + here()); DisplayServer.window_set_position(DisplayServer.window_get_position() - Vector2i(300, 90)); return
