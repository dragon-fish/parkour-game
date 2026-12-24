extends SceneTree
# One program, one window: the menu and its figure stay over the level while it loads, and
# stall whenever it does. Args: [--auto] [--shots]
var CHAPTER: String = OS.get_environment("POC_CHAPTER") if OS.has_environment("POC_CHAPTER") else "res://scenes/local_debug_levels/mirrors_edge/sp08_convoy.tscn"
var ui
var menu
var layer: CanvasLayer
var note: Label
var chosen := false
var auto := false
var phase := ""
var last := 0
var began := 0
var stalls: Array[String] = []
var frames := 0
# Frames drawn from INSIDE the building of the level: entering the tree is one long call, but
# it announces every node, and a frame can be drawn between two of them.
var pumping := false
var drawing := false
var drawn := 0
var skeleton: Skeleton3D
var ring: Node2D
class Ring extends Node2D:
	var angle := 0.0
	func _draw() -> void: draw_arc(Vector2.ZERO, 22.0, 0.0, TAU * 0.75, 40, Color(0.91, 0.0, 0.0), 6.0, true)
	func _process(delta: float) -> void: turn(delta)
	func turn(delta: float) -> void:
		angle += delta * TAU
		# Straight to the renderer: a node's own transform waits for the end of the frame.
		RenderingServer.canvas_item_set_transform(get_canvas_item(), Transform2D(angle, position))
func pump() -> void:
	if not pumping or drawing: return
	var now := Time.get_ticks_msec()
	if now - last < 30: return
	drawing = true
	var delta := minf((now - last) / 1000.0, 0.1)
	menu._anim_player.advance(delta)
	# The pose reaches the renderer here, and otherwise only at the end of the frame.
	skeleton.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	menu._process(delta)
	ring.turn(delta)
	RenderingServer.force_draw(true, delta)
	drawn += 1
	measure()
	drawing = false
func _init() -> void:
	node_added.connect(func(n: Node) -> void:
		if not pumping: return
		n.ready.connect(pump, CONNECT_ONE_SHOT)
		pump())
	node_added.connect(func(n: Node) -> void:
		if n.name == "PauseUi" and "--auto" in OS.get_cmdline_user_args():
			DisplayServer.window_set_position(Vector2i(20000, 20000))
			root.unresizable = true
		# Its own world, or its camera draws the whole level a second time. DO NOT set it any
		# later: figures already in the tree lose their pose with the change.
		if n is SubViewport and layer != null and layer.is_ancestor_of(n): n.own_world_3d = true
		# DO NOT let the level take the mouse while the figure is still in front of it.
		if n.get(&"capture_mouse") == true: n.set(&"capture_mouse", false))
func _initialize() -> void: _main()
func measure() -> void:
	var now := Time.get_ticks_msec()
	if phase != "":
		frames += 1
		if now - last > 100: stalls.append("%s第 %.1f 秒起定住 %.1f 秒" % [phase, (last - began) / 1000.0, (now - last) / 1000.0])
	last = now
func resume() -> void:
	# The first ordinary frame after the build.
	if pumping and not drawing and current_scene != null:
		pumping = false; root.disable_3d = false
func tween(from: float, to: float, seconds: float, step: Callable) -> void:
	var t := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	t.tween_method(step, from, to, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await t.finished
func wait(seconds: float) -> void: await create_timer(seconds, true).timeout
func white(a: float) -> void:
	ui.visible = true; ui._white.visible = true; ui._white.modulate.a = a
func show_menu(on: bool) -> void:
	layer.visible = on
	menu.process_mode = Node.PROCESS_MODE_ALWAYS if on else Node.PROCESS_MODE_DISABLED
	menu._viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
func shot(n: String) -> void:
	if "--shots" in OS.get_cmdline_user_args(): root.get_texture().get_image().save_png(OS.get_user_data_dir() + "/one_%s.png" % n)
func _main() -> void:
	await process_frame
	auto = "--auto" in OS.get_cmdline_user_args()
	load("res://scripts/ui/progress_store.gd").path = "user://stuck_probe.cfg"
	load("res://scripts/ui/record_store.gd").path = "user://stuck_probe_r.cfg"
	ui = root.get_node("PauseUi"); ui.set_process_unhandled_input(false)
	load("res://scripts/ui/main_menu.gd").entrance_seen = true
	layer = CanvasLayer.new(); layer.layer = 190; root.add_child(layer)
	menu = load("res://scenes/ui/main_menu.tscn").instantiate(); layer.add_child(menu)
	var actions: Array[Callable] = [func() -> void: chosen = true, func() -> void: quit()]
	menu._menu_actions = actions
	menu._menu_list.set_items(["加载第八章", "退出实验"] as Array[String])
	note = Label.new(); note.add_theme_font_size_override("font_size", 22); note.add_theme_color_override("font_color", Color(0.08, 0.12, 0.25))
	note.position = Vector2(60, 900); layer.add_child(note)
	skeleton = menu._viewport.find_children("*", "Skeleton3D", true, false)[0]
	ring = Ring.new(); ring.position = Vector2(80, 80); ring.visible = false; layer.add_child(ring)
	process_frame.connect(resume)
	show_menu(true)
	for i in 10: await process_frame
	process_frame.connect(measure)
	var list_x: float = menu._menu_list.position.x
	while true:
		chosen = auto
		while not chosen: await process_frame
		note.text = ""; stalls.clear(); frames = 0; began = Time.get_ticks_msec(); last = began; phase = "加载："
		menu.play_run_look(); ring.visible = true
		ResourceLoader.load_threaded_request(CHAPTER)
		while ResourceLoader.load_threaded_get_status(CHAPTER) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: await process_frame
		var packed: PackedScene = ResourceLoader.load_threaded_get(CHAPTER)
		shot("running"); print("== clip %s at %.2f, playing %s" % [menu._anim_player.current_animation, menu._anim_player.current_animation_position, menu._anim_player.is_playing()])
		# The half built level is not to be drawn under her.
		drawn = 0; pumping = OS.get_environment("POC_PUMP") != "0"; root.disable_3d = pumping
		await ui._swap_and_warm(packed)
		print("== %d frames drawn from inside the build" % drawn)
		packed = null
		var took := (Time.get_ticks_msec() - began) / 1000.0
		shot("ready")
		menu._music.fade_out(1.2); ring.visible = false
		tween(0.0, 1.0, 0.75, menu._fp_dive)
		await wait(0.4)
		await tween(0.0, 1.0, 0.4, white)
		phase = ""
		show_menu(false)
		await process_frame
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if auto else Input.MOUSE_MODE_CAPTURED
		await ui._lift()
		print("== playable after %.1f s, %d frames drawn" % [took, frames])
		if auto: await wait(1.0); shot("play")
		else:
			while not Input.is_physical_key_pressed(KEY_ESCAPE): await process_frame
		ui._player_in_the_new_scene().lock_input()
		await tween(0.0, 1.0, 0.3, white)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		menu._loading_orbit(1.0); show_menu(true); menu._music.to_chorus()
		began = Time.get_ticks_msec(); last = began; phase = "退出："
		unload_current_scene()
		for i in 3: await process_frame
		await tween(1.0, 0.0, 0.6, white)
		ui._white.visible = false; ui.visible = false
		await wait(0.6)
		var anim: AnimationPlayer = menu._anim_player
		tween(anim.speed_scale, 0.5, 0.8, func(v: float) -> void: anim.speed_scale = v)
		tween(menu._floor_pace, menu.FLOOR_SCROLL_SPEED, 1.1, func(v: float) -> void: menu._floor_pace = v)
		await wait(0.8)
		anim.speed_scale = 1.0; anim.play(&"Walk", 0.5)
		await tween(1.0, 0.0, 1.2, menu._loading_orbit)
		menu._menu_list.modulate.a = 1.0
		menu._menu_list.position.x = list_x + 480.0
		tween(list_x + 480.0, list_x, 0.45, func(v: float) -> void: menu._menu_list.position.x = v)
		menu._menu_list.play_entrance()
		await wait(0.9)
		phase = ""
		note.text = "加载到能玩：%.1f 秒\n" % took + "\n".join(stalls); print(note.text)
		for i in 5: await process_frame
		shot("menu")
		if auto: quit(); return
