extends Node2D
# The curtain: a program of its own, so nothing the game does can hold its frames.
# Args: <port> <x> <y> <w> <h> <report file>
var udp := PacketPeerUDP.new()
var last := 0
var angle := 0.0
var alpha := 1.0
var lifting := false
var stage := "启动"
var stats := {}        # stage -> [frames, worst ms, over 25 ms, over 50 ms]
var report := ""
var font := SystemFont.new()

func _ready() -> void:
	font.font_names = ["Microsoft YaHei", "PingFang SC", "sans-serif"]
	var a := OS.get_cmdline_user_args()
	get_window().position = Vector2i(int(a[1]), int(a[2]))
	get_window().size = Vector2i(int(a[3]), int(a[4]))
	report = a[5]
	udp.connect_to_host("127.0.0.1", int(a[0]))
	print("transparent window: ", DisplayServer.is_window_transparency_available())
	for i in 20: await get_tree().process_frame
	udp.put_packet("ready".to_utf8_buffer())

func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if last > 0:
		var ms := (now - last) / 1000.0
		var s: Array = stats.get_or_add(stage, [0, 0.0, 0, 0])
		s[0] += 1; s[1] = maxf(s[1], ms); s[2] += int(ms > 25.0); s[3] += int(ms > 50.0)
	last = now
	while udp.get_available_packet_count() > 0:
		var word := udp.get_packet().get_string_from_utf8()
		if word == "lift": lifting = true; stage = "淡出"
		elif word == "quit": get_tree().quit()
		else: stage = word
	angle += delta * TAU * 0.5
	if lifting:
		alpha -= delta / 0.6
		if alpha <= 0.0:
			var f := FileAccess.open(report, FileAccess.WRITE)
			f.store_string(JSON.stringify(stats, "  ", false)); f.close()
			udp.put_packet("gone".to_utf8_buffer())
			get_tree().quit()
	queue_redraw()

func _draw() -> void:
	var size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.94, 0.94, 0.92, maxf(alpha, 0.0)))
	var red := Color(0.91, 0.0, 0.0, maxf(alpha, 0.0))
	var points := PackedVector2Array()
	for i in 3: points.append(size * 0.5 + Vector2.UP.rotated(angle + TAU * i / 3.0) * 130.0)
	draw_colored_polygon(points, red)
	draw_circle(points[0], 16.0, Color(0.1, 0.2, 0.4, maxf(alpha, 0.0)))
	draw_string(font, Vector2(0, size.y - 90), "后面的游戏正在：" + stage, HORIZONTAL_ALIGNMENT_CENTER, size.x, 28, red)
