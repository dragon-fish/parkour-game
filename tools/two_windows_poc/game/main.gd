extends Node2D
# The game: starts the curtain, then freezes itself in the ways a level does.
# Args (optional): --rect x y w h   --auto (quit at the end)
var udp := PacketPeerUDP.new()
var angle := 0.0
var line := "正在拉幕布……"
var font := SystemFont.new()
var curtain := -1
var report := OS.get_user_data_dir() + "/curtain.json"
var held := []

func _ready() -> void:
	font.font_names = ["Microsoft YaHei", "PingFang SC", "sans-serif"]
	var a := OS.get_cmdline_user_args()
	var screen := DisplayServer.window_get_current_screen()
	var r := Rect2i(DisplayServer.screen_get_position(screen), DisplayServer.screen_get_size(screen))
	var k := a.find("--rect")
	if k >= 0: r = Rect2i(int(a[k + 1]), int(a[k + 2]), int(a[k + 3]), int(a[k + 4]))
	# A window exactly the size of the screen is taken for exclusive fullscreen by some
	# drivers, and nothing can be laid over that: one pixel taller.
	else: r.size.y += 1
	get_window().position = r.position
	get_window().size = r.size
	if FileAccess.file_exists(report): DirAccess.remove_absolute(report)
	udp.bind(0, "127.0.0.1")
	curtain = OS.create_process(OS.get_executable_path(), ["--path", ProjectSettings.globalize_path("res://").path_join("../curtain").simplify_path(), "--",
		str(udp.get_local_port()), str(r.position.x), str(r.position.y), str(r.size.x), str(r.size.y), report])
	var began := Time.get_ticks_msec()
	await _hear("ready")
	print("curtain up after %d ms" % (Time.get_ticks_msec() - began))
	await get_tree().create_timer(1.0).timeout
	await _stage("死循环 4 秒", _spin)
	await _stage("一次挂上 6 万个节点", _nodes)
	await _stage("编译新着色器", _shaders)
	line = "加载完了。按 Esc 退出"
	for i in 5: await get_tree().process_frame
	_say("lift")
	await _hear("gone")
	for i in 60:
		if FileAccess.file_exists(report): break
		await get_tree().process_frame
	var stats: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report))
	for s: String in stats:
		var v: Array = stats[s]
		held.append("%s：幕布画了 %d 帧，最慢一帧 %.0f 毫秒，超过 50 毫秒的 %d 次" % [s, v[0], v[1], v[3]])
		print("RESULT ", held[-1], " (over 25 ms: %d)" % v[2])
	if "--auto" in a: get_tree().quit()

func _stage(what: String, work: Callable) -> void:
	_say(what)
	await get_tree().create_timer(0.3).timeout
	var t := Time.get_ticks_msec()
	work.call()
	await get_tree().process_frame
	await get_tree().process_frame
	print("game frozen %d ms: %s" % [Time.get_ticks_msec() - t, what])
	_say("喘口气")
	await get_tree().create_timer(0.5).timeout

func _spin(seconds := 4.0) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	var x := 0.0
	while Time.get_ticks_msec() < until: x += sqrt(x + 1.0)

func _nodes() -> void:
	var box := Node3D.new()
	var mesh := BoxMesh.new()
	for i in 60000:
		var m := MeshInstance3D.new(); m.mesh = mesh
		m.position = Vector3(i % 250, 0, i / 250) * 2.0
		box.add_child(m)
	add_child(box)

# New every run, so no cache has them.
func _shaders() -> void:
	var world := Node3D.new(); add_child(world)
	var camera := Camera3D.new(); camera.position = Vector3(0, 0, 30); world.add_child(camera)
	for i in 16:
		var shader := Shader.new()
		shader.code = "shader_type spatial;\nvoid fragment() { float a = UV.x * %f; for (int i = 0; i < 24; i++) { a = sin(a * %f + UV.y) + cos(a); } ALBEDO = vec3(a, fract(a * 3.0), 0.5); ROUGHNESS = fract(a); }" % [randf() * 9.0, randf() * 9.0]
		var material := ShaderMaterial.new(); material.shader = shader
		var m := MeshInstance3D.new(); m.mesh = BoxMesh.new(); m.material_override = material
		m.position = Vector3(i % 10 - 5, i / 10 - 4, 0) * 2.0
		world.add_child(m)

func _say(word: String) -> void:
	udp.put_packet(word.to_utf8_buffer())

func _hear(word: String) -> void:
	while true:
		while udp.get_available_packet_count() > 0:
			var got := udp.get_packet().get_string_from_utf8()
			udp.set_dest_address("127.0.0.1", udp.get_packet_port())
			if got == word: return
		await get_tree().process_frame

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_say("quit"); get_tree().quit()

func _process(delta: float) -> void:
	angle += delta * TAU * 0.5
	queue_redraw()

func _draw() -> void:
	var size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.08, 0.16, 0.3))
	draw_set_transform(size * 0.5 - Vector2(0, 90), angle)
	draw_rect(Rect2(-70, -70, 140, 140), Color(0.3, 0.8, 1.0))
	draw_set_transform(Vector2.ZERO)
	draw_string(font, Vector2(0, size.y * 0.5 + 70), line, HORIZONTAL_ALIGNMENT_CENTER, size.x, 30)
	for i in held.size():
		draw_string(font, Vector2(0, size.y * 0.5 + 120 + i * 34), held[i], HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, Color(0.8, 0.9, 1.0))
