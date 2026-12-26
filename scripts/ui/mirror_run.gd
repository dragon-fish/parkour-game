class_name MirrorRun
extends Control

# Between two chapters: the runner in a cracked mirror, filmed from one odd angle after
# another. dash() goes round behind her and in, the mirror cracking all the way, and
# shatter() lets it fall off the level that was built behind it.
#
# prepare() BEFORE it is wanted, behind something that covers the screen: building the
# figure holds the main thread, and the end of a chapter is no place for that.

## `round` is degrees from in front of her, by her right hand; `rise` up. `at` is what is
## looked at, metres over the ground, and `frac` where on the screen that is: never the
## middle, and clear of the results on the right.
##   away, tilt, fov   metres, and degrees
##   slide   degrees the camera goes round while the shot lasts
##   look    which of LOOKS
##   lasts   seconds
const SHOTS: Array[Dictionary] = [
	{round = 58.0, rise = 6.0, away = 1.75, tilt = -17.0, fov = 48.0, at = 1.05, frac = Vector2(0.27, 0.74), slide = 9.0, look = 0, lasts = 3.0},
	{round = 118.0, rise = 3.0, away = 1.7, tilt = 15.0, fov = 72.0, at = 0.45, frac = Vector2(0.27, 0.56), slide = -12.0, look = 1, lasts = 2.4},
	{round = 140.0, rise = 52.0, away = 3.1, tilt = -28.0, fov = 50.0, at = 0.8, frac = Vector2(0.30, 0.55), slide = 14.0, look = 0, lasts = 2.6},
	{round = 78.0, rise = 4.0, away = 1.45, tilt = 12.0, fov = 42.0, at = 1.2, frac = Vector2(0.25, 0.50), slide = -6.0, look = 2, lasts = 2.2},
	{round = 24.0, rise = -9.0, away = 2.3, tilt = 21.0, fov = 58.0, at = 0.75, frac = Vector2(0.31, 0.52), slide = 10.0, look = 1, lasts = 2.4},
	{round = 152.0, rise = 9.0, away = 1.9, tilt = -13.0, fov = 60.0, at = 1.05, frac = Vector2(0.28, 0.58), slide = -10.0, look = 0, lasts = 2.6},
]
## sky, the ground's dots, the city's two sides and its few accents, and her two tones.
const LOOKS: Array[Dictionary] = [
	{sky = Color(0.96, 0.96, 0.94), dots = Color(0.66, 0.76, 0.88), shadow = Color(0.78, 0.80, 0.84), lit = Color(0.99, 0.99, 0.99), shaded = Color(0.76, 0.82, 0.89), accent = Color("#e90100"), figure = Color("#e90100"), figure_shaded = Color("#8e0008")},
	{sky = Color("#e90100"), dots = Color(1.0, 0.42, 0.36), shadow = Color("#a00006"), lit = Color("#c40004"), shaded = Color("#8e0008"), accent = Color.WHITE, figure = Color.WHITE, figure_shaded = Color("#1a0d12")},
	{sky = Color("#10151f"), dots = Color("#3a4a63"), shadow = Color("#05070b"), lit = Color("#2c3a50"), shaded = Color("#1a2331"), accent = Color("#e90100"), figure = Color.WHITE, figure_shaded = Color("#e90100")},
]
const RUN_CLIPS: Array[StringName] = [&"Sprint", &"Run", &"Jog_Fwd", &"run", &"Walk"]
const PACE := 7.0
const DASH_PACE := 17.0
const WIPE_TIME := 0.45
const DASH_TIME := 1.5
## How the dash goes: from behind her, and on into her back.
const DASH_FROM := {rise = 14.0, away = 3.6, tilt = 7.0, fov = 52.0, at = 0.95}
const DASH_TO := {rise = 4.0, away = 0.55, tilt = -3.0, fov = 86.0, at = 1.12}
## When in the dash it cracks again, 0 to 1, how small the pieces are left, and whether
## the cracks run out from the middle.
const CRACKS: Array[Dictionary] = [
	{when = 0.10, area = 0.20, radial = true},
	{when = 0.38, area = 0.10, radial = true},
	{when = 0.60, area = 0.045, radial = false},
	{when = 0.76, area = 0.022, radial = false},
	{when = 0.90, area = 0.010, radial = false},
]
const SHATTER_TIME := 1.1
## Seconds into it that the player has the level back.
const HANDS_BACK := 0.35
const CITY_SPAN := 120.0
## The longest step of the clock: a held main thread must not jump her ahead.
const LONGEST := 0.05

signal hands_back

var _viewport: SubViewport
var _camera: Camera3D
var _environment: Environment
var _figure: SilhouetteBody
var _skeleton: Skeleton3D
var _glass: BreakingGlass
var _ground: ShaderMaterial
var _city: ShaderMaterial
var _skin: ShaderMaterial
var _shot := 0
var _shot_clock := 0.0
var _travelled := 0.0
var _pace := PACE
var _dashing := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


## Safe to call again.
func prepare() -> void:
	if _viewport != null:
		return
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.handle_input_locally = false
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = _environment
	_viewport.add_child(world)
	_camera = Camera3D.new()
	_camera.near = 0.02
	_camera.far = 150.0
	_viewport.add_child(_camera)
	_ground = _paint("res://scripts/ui/mirror_ground.gdshader")
	_city = _paint("res://scripts/ui/mirror_city.gdshader")
	_skin = _paint("res://scripts/ui/mirror_figure.gdshader")
	_city.set_shader_parameter("span", CITY_SPAN)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(160.0, 160.0)
	ground.mesh = plane
	ground.material_override = _ground
	_viewport.add_child(ground)
	_viewport.add_child(_build_city())
	_figure = SilhouetteBody.build(RUN_CLIPS)
	if _figure != null:
		for mesh: MeshInstance3D in _figure.find_children("*", "MeshInstance3D", true, false):
			mesh.material_override = _skin
		_viewport.add_child(_figure)
		_skeleton = OpeningFraming.find_skeleton(_figure)
	_glass = BreakingGlass.new()
	add_child(_glass)
	_glass.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_glass.set_picture(_viewport.get_texture())
	resized.connect(_fit)
	_fit()


func _paint(shader: String) -> ShaderMaterial:
	var material_made := ShaderMaterial.new()
	material_made.shader = load(shader)
	return material_made


## Blocks down both sides of her way, close ones low.
func _build_city() -> MultiMeshInstance3D:
	var random := RandomNumberGenerator.new()
	random.seed = 7
	var blocks := MultiMesh.new()
	blocks.transform_format = MultiMesh.TRANSFORM_3D
	blocks.use_custom_data = true
	blocks.mesh = BoxMesh.new()
	blocks.instance_count = 150
	for i in blocks.instance_count:
		var away := 4.5 + 34.0 * pow(random.randf(), 1.4)
		var tall := random.randf_range(0.3, 1.0) * (0.6 + away * 0.75)
		var wide := random.randf_range(1.0, 2.0 + away * 0.18)
		var at := Vector3(away * (1.0 if i % 2 == 0 else -1.0), tall * 0.5, random.randf_range(-0.5, 0.5) * CITY_SPAN)
		blocks.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(wide, tall, random.randf_range(1.5, 6.0))), at))
		blocks.set_instance_custom_data(i, Color(1.0 if random.randf() < 0.1 else 0.0, 0.0, 0.0))
	var city := MultiMeshInstance3D.new()
	city.multimesh = blocks
	city.material_override = _city
	# They are moved by the shader.
	city.custom_aabb = AABB(Vector3(-80.0, 0.0, -80.0), Vector3(160.0, 60.0, 160.0))
	return city


func _fit() -> void:
	# In real pixels: the menus' own are fewer than the screen's.
	var scale_up := get_viewport().get_screen_transform().get_scale().x if is_inside_tree() else 1.0
	_viewport.size = Vector2i((size * scale_up).max(Vector2(16.0, 16.0)))


## On screen from the right, over whatever is there.
func enter() -> void:
	prepare()
	visible = true
	modulate.a = 1.0
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_dashing = false
	_pace = PACE
	_shot = 0
	_shot_clock = 0.0
	_glass.impact = Vector2(0.5, 0.5)
	_glass.mend(randi())
	_glass.crack_across(Vector2(0.06, 1.0), Vector2(0.50, 0.0))
	_glass.crack_across(Vector2(0.0, 0.30), Vector2(1.0, 0.74))
	if _figure != null and _figure.anim_player != null:
		var player := _figure.anim_player
		player.speed_scale = 1.0
		for clip in RUN_CLIPS:
			if player.has_animation(clip):
				player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
				player.play(clip)
				break
	_glass.set_wipe(0.0)
	_film(0.0)
	var wipe := create_tween()
	wipe.tween_method(_glass.set_wipe, 0.0, 1.0, WIPE_TIME) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await wipe.finished


## The next chapter is ready, and the mirror says so too.
func crack() -> void:
	_glass.crack_across(Vector2(0.0, 0.58), Vector2(0.46, 1.0))


func dash() -> void:
	_dashing = true
	_wear(LOOKS[0])
	_glass.impact = Vector2(0.5, 0.46)
	var player := _figure.anim_player if _figure != null else null
	var next := 0
	var clock := 0.0
	while clock < DASH_TIME:
		var t := clock / DASH_TIME
		if next < CRACKS.size() and t >= CRACKS[next].when:
			_glass.crack_smaller(CRACKS[next].area, CRACKS[next].radial)
			next += 1
		_pace = lerpf(PACE, DASH_PACE, t)
		if player != null:
			player.speed_scale = lerpf(1.0, 1.6, t)
		var near := pow(t, 2.3)
		var shot := {round = 180.0, frac = Vector2(0.5, 0.5)}
		for field: String in DASH_FROM:
			shot[field] = lerpf(DASH_FROM[field], DASH_TO[field], near)
		_aim(shot, 0.0)
		await get_tree().process_frame
		clock += minf(get_process_delta_time(), LONGEST)


## What is behind shows through at once.
func shatter() -> void:
	var clock := 0.0
	var given := false
	while clock < SHATTER_TIME:
		_glass.set_broken(clock)
		if not given and clock >= HANDS_BACK:
			given = true
			hands_back.emit()
		await get_tree().process_frame
		clock += minf(get_process_delta_time(), LONGEST)
	leave()


func leave() -> void:
	visible = false
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	if visible and _viewport != null:
		_film(minf(delta, LONGEST))


## One frame of it from inside a held main thread, for BuildFrames.
func advance(delta: float) -> void:
	if _figure != null and _figure.anim_player != null:
		_figure.anim_player.advance(delta)
	if _skeleton != null:
		# The pose reaches the renderer here, and otherwise only at the end of the frame.
		_skeleton.notification(Skeleton3D.NOTIFICATION_UPDATE_SKELETON)
	_film(delta)


func _film(delta: float) -> void:
	_travelled = fmod(_travelled + _pace * delta, CITY_SPAN * 9.0)
	_ground.set_shader_parameter("travelled", _travelled)
	_city.set_shader_parameter("travelled", _travelled)
	if _dashing:
		return
	_shot_clock += delta
	if _shot_clock >= SHOTS[_shot].lasts:
		_shot_clock = 0.0
		_shot = (_shot + 1) % SHOTS.size()
	var shot := SHOTS[_shot]
	if _shot_clock <= delta:
		_wear(LOOKS[shot.look])
	_aim(shot, shot.slide * (_shot_clock / shot.lasts - 0.5))


func _wear(look: Dictionary) -> void:
	_environment.background_color = look.sky
	for part: ShaderMaterial in [_ground, _city]:
		for field in ["sky", "dots", "shadow", "lit", "shaded", "accent"]:
			part.set_shader_parameter(field, look[field])
	_skin.set_shader_parameter("lit", look.figure)
	_skin.set_shader_parameter("shaded", look.figure_shaded)


## She runs towards -Z, so from her right hand she runs to the right of the screen.
func _aim(shot: Dictionary, slid: float) -> void:
	var round_her := deg_to_rad(shot.round + slid)
	var rise := deg_to_rad(shot.rise)
	var back := Vector3(sin(round_her) * cos(rise), sin(rise), -cos(round_her) * cos(rise))
	var turned := Basis.looking_at(-back, Vector3.UP) * Basis(Vector3.BACK, deg_to_rad(shot.tilt))
	var tan_v := tan(deg_to_rad(shot.fov) * 0.5)
	var tan_h := tan_v * size.x / maxf(size.y, 1.0)
	var off := Vector2((shot.frac.x - 0.5) * 2.0 * tan_h, (0.5 - shot.frac.y) * 2.0 * tan_v) * float(shot.away)
	var eye: Vector3 = Vector3.UP * shot.at + back * shot.away - turned.x * off.x - turned.y * off.y
	eye.y = maxf(eye.y, 0.06)
	_camera.fov = shot.fov
	_camera.transform = Transform3D(turned, eye)
	_camera.force_update_transform()
