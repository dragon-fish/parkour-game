extends SceneTree
# The front program: the menu and the running figure. Never loads a chapter, so never stalls.
# Args: [--rect x y w h] [--auto]
## POC_FPS=30 for the first budget it was tried at.
var fps := int(OS.get_environment("POC_FPS")) if OS.has_environment("POC_FPS") else 60
var udp := PacketPeerUDP.new()
var inbox: Array[String] = []
var menu
var sheet: ColorRect
var note: Label
var chosen := false
var auto := false
var rect: Rect2i
var game := -1
var phase := ""
var spans := {}
var last := 0
var list_x := 0.0
var helper := {}
var game_window := 0
var tail := ""
const AWAY := Vector2i(20000, 20000)
func _init() -> void:
	node_added.connect(func(n: Node) -> void:
		if n.name == "PauseUi":
			# Away first: the next line shows the window. Then the settings leave it alone.
			DisplayServer.window_set_position(AWAY)
			root.unresizable = true)
func here() -> String:
	var p := DisplayServer.window_get_position(); var s := DisplayServer.window_get_size()
	return " %d %d %d %d" % [p.x, p.y, s.x, s.y]
func place(at: String) -> void:
	var v := at.strip_edges().split_floats(" ")
	DisplayServer.window_set_size(Vector2i(int(v[2]), int(v[3])))
	DisplayServer.window_set_position(Vector2i(int(v[0]), int(v[1])))
func _initialize() -> void: _main()
func say(word: String) -> void: udp.put_packet(word.to_utf8_buffer())
func heard(word: String) -> bool:
	while udp.get_available_packet_count() > 0:
		var w := udp.get_packet().get_string_from_utf8()
		if w.begins_with("hwnd "): udp.set_dest_address("127.0.0.1", udp.get_packet_port()); game_window = int(w.substr(5)); windows_do("hide", game_window)
		inbox.append(w)
	for w in inbox:
		if w.get_slice(" ", 0) == word: inbox.erase(w); tail = w.trim_prefix(word); return true
	return false
func hear(word: String) -> void:
	while not heard(word):
		await process_frame
		if lost(): print("== the game is gone"); quit(); return
func stamp() -> String: return "%.2f" % fmod(Time.get_unix_time_from_system(), 1000.0)
func measure() -> void:
	var now := Time.get_ticks_usec()
	if last > 0 and phase != "": spans.get_or_add(phase, []).append((now - last) / 1000.0)
	if last > 0 and phase != "" and (now - last) / 1000.0 > 1500.0 / fps: print("== late: %.0f ms, ending at %s, frame %d of %s; script %.0f ms" % [(now - last) / 1000.0, stamp(), spans[phase].size(), phase, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0])
	last = now
func report() -> String:
	var lines: Array[String] = []
	for p: String in spans:
		var s: Array = spans[p]; var worst: float = s.max(); var late := s.filter(func(x: float) -> bool: return x > 1500.0 / fps).size()
		var mean: float = s.reduce(func(x: float, y: float) -> float: return x + y) / s.size()
		lines.append("%s：%d 帧，平均 %.1f 毫秒，最慢 %.1f 毫秒，掉帧 %d 次" % [p, s.size(), mean, worst, late])
	return "\n".join(lines)
func text(size: int, y: float) -> Label:
	var l := Label.new(); l.add_theme_font_size_override("font_size", size); l.add_theme_color_override("font_color", Color(0.08, 0.12, 0.25))
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE); l.position.y = y; l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l
func tween(from: float, to: float, seconds: float, step: Callable) -> void:
	var t := create_tween(); t.tween_method(step, from, to, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await t.finished
func leave() -> void:
	say("quit"); quit()
func own() -> int: return DisplayServer.window_get_native_handle(DisplayServer.WINDOW_HANDLE)
func windows_do(what: String, window: int) -> void:
	if helper.is_empty(): return
	helper.stdio.store_string("%s %d\n" % [what, window]); helper.stdio.flush()
func give_keys(window: int) -> void:
	if auto: return
	if helper.is_empty(): DisplayServer.window_move_to_foreground(); return
	windows_do("give", window)
## The two live and die together.
func lost() -> bool:
	return heard("gone") if not helper.is_empty() else game > 0 and not OS.is_process_running(game)
func watch() -> void:
	while true:
		await create_timer(0.5).timeout
		if game_window != 0: say("alive")
		if lost(): print("== the game is gone"); quit(); return
## DO NOT change windows while a mouse button is down: the player may be dragging this one
## by its title bar, and the pointer is torn between the two.
func let_go() -> void:
	if helper.is_empty(): return
	windows_do("free", 0)
	await hear("free")
func to_front() -> void:
	# Topmost for an instant only: on top of the game, and still under whatever the
	# player switches to.
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false)
	give_keys(own())
func shot(n: String) -> void:
	if "--shots" in OS.get_cmdline_user_args(): root.get_texture().get_image().save_png(OS.get_user_data_dir() + "/poc_%s.png" % n)
func _main() -> void:
	await process_frame
	root.unresizable = false
	var a := OS.get_cmdline_user_args(); auto = "--auto" in a
	# Mid-load, or still starting, the game cannot listen, and has nothing to save.
	root.close_requested.connect(func() -> void:
		if game_window != 0: say("quit")
		if game > 0 and (game_window == 0 or phase.begins_with("加载")): OS.kill(game))
	load("res://scripts/ui/progress_store.gd").path = "user://stuck_probe.cfg"
	load("res://scripts/ui/record_store.gd").path = "user://stuck_probe_r.cfg"
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
	var s := DisplayServer.SCREEN_PRIMARY
	rect = Rect2i(DisplayServer.screen_get_position(s) + (DisplayServer.screen_get_size(s) - Vector2i(1440, 810)) / 2, Vector2i(1440, 810))
	var k := a.find("--rect")
	if k >= 0: rect = Rect2i(int(a[k + 1]), int(a[k + 2]), int(a[k + 3]), int(a[k + 4]))
	DisplayServer.window_set_size(rect.size)
	load("res://scripts/ui/main_menu.gd").entrance_seen = true
	menu = load("res://scenes/ui/main_menu.tscn").instantiate(); root.add_child(menu); current_scene = menu
	var actions: Array[Callable] = [func() -> void: chosen = true, leave]
	menu._menu_actions = actions
	menu._menu_list.set_items(["加载第八章", "退出实验"] as Array[String])
	# On stage only once there is something to see.
	for i in 6: await process_frame
	DisplayServer.window_set_position(rect.position)
	var layer := CanvasLayer.new(); layer.layer = 150; root.add_child(layer)
	sheet = ColorRect.new(); sheet.color = Color.WHITE; sheet.modulate.a = 0.0; sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT); layer.add_child(sheet)
	note = text(22, 950); layer.add_child(note)
	process_frame.connect(measure)
	root.focus_exited.connect(func() -> void: print("== focus lost at %d ms, phase %s" % [Time.get_ticks_msec(), phase]))
	root.focus_entered.connect(func() -> void: print("== focus gained at %d ms, phase %s" % [Time.get_ticks_msec(), phase]))
	udp.bind(0, "127.0.0.1")
	if OS.get_name() == "Windows":
		helper = OS.execute_with_pipe("powershell.exe", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ProjectSettings.globalize_path(get_script().resource_path.get_base_dir() + "/focus.ps1"), OS.get_user_data_dir() + "/poc_focus.log", str(udp.get_local_port())])
	var log := OS.get_user_data_dir() + "/poc_game.log"
	var args := ["--path", ProjectSettings.globalize_path("res://"), "--position", "20000,20000", "--log-file", log, "--script", get_script().resource_path.get_base_dir() + "/game.gd"]
	if auto: args.append_array(["--audio-driver", "Dummy"])
	args.append_array(["--", str(udp.get_local_port()), str(rect.position.x), str(rect.position.y), str(rect.size.x), str(rect.size.y)])
	if auto: args.append("--auto")
	if helper.is_empty(): game = OS.create_process(OS.get_executable_path(), args)
	else:
		helper.stdio.store_string("start %s|%s\n" % [OS.get_executable_path(), " ".join(args.map(func(x: String) -> String: return '"%s"' % x))])
		helper.stdio.flush()
		await hear("pid")
		game = int(tail)
	watch()
	await hear("hello")
	# Four threads kept back for the system and for this program.
	if OS.get_name() == "Windows" and OS.get_processor_count() > 6:
		OS.create_process("powershell.exe", ["-NoProfile", "-Command", "(Get-Process -Id %d).ProcessorAffinity=%d" % [game, (1 << (OS.get_processor_count() - 4)) - 1]])
	to_front()
	for i in 10: await process_frame
	print("== menu up, stage focused %s" % DisplayServer.window_is_focused())
	list_x = menu._menu_list.position.x
	while true:
		await round_trip()
		note.text = report(); print(note.text)
		for i in 5: await process_frame
		shot("5_menu_again")
		if auto: await create_timer(0.5).timeout; say("quit"); quit(); return
func round_trip() -> void:
	chosen = auto
	while not chosen: await process_frame
	shot("1_menu"); note.text = ""; spans.clear()
	Engine.max_fps = fps
	for i in 3: await process_frame
	phase = "加载（她在跑）"
	menu.play_run_look()
	say("load"); print("== load asked at " + stamp())
	if auto and "--move" in OS.get_cmdline_user_args(): DisplayServer.window_set_position(DisplayServer.window_get_position() + Vector2i(240, 130))
	await hear("ready")
	print("== ready; stage focused %s" % DisplayServer.window_is_focused())
	shot("2_running")
	await let_go()
	phase = "冲进眼睛，转白"
	menu._music.fade_out(1.2)
	tween(0.0, 1.0, 0.75, menu._fp_dive)
	await create_timer(0.4).timeout; shot("3_dive")
	await tween(0.0, 1.0, 0.4, func(v: float) -> void: sheet.modulate.a = v)
	for i in 2: await process_frame
	phase = ""
	await let_go()
	say("go" + here())
	await hear("placed")
	windows_do("show", game_window)
	give_keys(game_window)
	say("yours")
	await hear("front")
	print("== handed over; stage focused %s" % DisplayServer.window_is_focused())
	# Asleep, and out of sight: a window left underneath would show when the game is dragged.
	print("== stage at" + here())
	windows_do("hide", own())
	DisplayServer.window_set_position(AWAY)
	menu.process_mode = Node.PROCESS_MODE_DISABLED
	RenderingServer.render_loop_enabled = false; Engine.max_fps = 20
	await hear("leaving")
	menu.process_mode = Node.PROCESS_MODE_INHERIT
	RenderingServer.render_loop_enabled = true; Engine.max_fps = fps
	menu._loading_orbit(1.0)
	await hear("back")
	var at := tail
	await let_go()
	for i in 2: await process_frame
	place(at)
	windows_do("show", own())
	to_front()
	for i in 3: await process_frame
	print("== back at" + here())
	print("== back; stage focused %s" % DisplayServer.window_is_focused())
	windows_do("hide", game_window)
	say("covered")
	phase = "退出（她在跑）"
	menu._music.to_chorus()
	tween(1.0, 0.0, 0.6, func(v: float) -> void: sheet.modulate.a = v)
	await create_timer(1.2).timeout
	await hear("empty")
	shot("4_leaving")
	phase = "慢下来，回菜单"
	var anim: AnimationPlayer = menu._anim_player
	tween(anim.speed_scale, 0.5, 0.8, func(v: float) -> void: anim.speed_scale = v)
	tween(menu._floor_pace, menu.FLOOR_SCROLL_SPEED, 1.1, func(v: float) -> void: menu._floor_pace = v)
	await create_timer(0.6).timeout
	var walk := create_tween(); walk.tween_interval(0.2); walk.tween_callback(func() -> void: anim.speed_scale = 1.0; anim.play(&"Walk", 0.5))
	await tween(1.0, 0.0, 1.2, menu._loading_orbit)
	menu._menu_list.position.x = list_x + 480.0
	menu._menu_list.modulate.a = 1.0
	tween(list_x + 480.0, list_x, 0.45, func(v: float) -> void: menu._menu_list.position.x = v)
	menu._menu_list.play_entrance()
	await create_timer(0.9).timeout
	phase = ""
	Engine.max_fps = 0
