extends SceneTree

# Records assets/ui/run_loop.png, the running figure shown while a chapter loads
# (scripts/ui/run_loop.gd), from the main menu's own loading run:
#
#   <engine> --path . --resolution 1280x720 --fixed-fps 60 --script res://tools/capture_run_loop.gd
#
# One stride of the menu's clip, stretched to a whole number of frames so that the
# last leads into the first.

const OUT := "res://assets/ui/run_loop.png"
const FRAMES := 20
const COLUMNS := 5
const CELL := 320
const TICKS_PER_FRAME := 2
## Strides run before the first picture: the wind-up over, the hair in its rhythm.
const WARM_UP_TICKS := 480


func _initialize() -> void:
	_record()


func _record() -> void:
	await process_frame
	change_scene_to_file("res://scenes/ui/main_menu.tscn")
	for i in 30:
		await process_frame
	var menu := current_scene
	menu._skip_entrance()
	menu.play_run_look()
	for i in 100:
		await process_frame
	var clip: Animation = menu._anim_player.get_animation(menu._anim_player.current_animation)
	# Back a little: the menu frames her to the edge of the screen.
	menu._silhouette_camera.fov *= 1.25
	menu._anim_player.speed_scale = clip.length / (FRAMES * TICKS_PER_FRAME / 60.0)
	print("[run loop] %s, %.3f s, played at %.2fx" % [menu._anim_player.current_animation, clip.length, menu._anim_player.speed_scale])
	for i in WARM_UP_TICKS:
		await process_frame
	var pictures: Array[Image] = []
	var used := Rect2i()
	for frame in FRAMES:
		var picture: Image = menu._viewport.get_texture().get_image()
		pictures.append(picture)
		used = picture.get_used_rect() if frame == 0 else used.merge(picture.get_used_rect())
		for i in TICKS_PER_FRAME:
			await process_frame
	# One square for all of them: cropped each to its own, the figure would jitter.
	var side := maxi(used.size.x, used.size.y)
	var square := Rect2i(used.get_center() - Vector2i.ONE * (side / 2), Vector2i.ONE * side)
	var sheet := Image.create(CELL * COLUMNS, CELL * ceili(float(FRAMES) / COLUMNS), false, Image.FORMAT_RGBA8)
	for frame in FRAMES:
		var cell := Image.create(side, side, false, Image.FORMAT_RGBA8)
		pictures[frame].convert(Image.FORMAT_RGBA8)
		cell.blit_rect(pictures[frame], square, Vector2i.ZERO)
		cell.resize(CELL, CELL, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(cell, Rect2i(0, 0, CELL, CELL), Vector2i(frame % COLUMNS, frame / COLUMNS) * CELL)
	sheet.save_png(OUT)
	print("[run loop] %s from %s of %s" % [OUT, used, pictures[0].get_size()])
	quit()
