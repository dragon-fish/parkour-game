class_name DfEye
extends Node3D

# dfgk engine/player/view.ts PlayerView: the player's camera, every rendered
# frame. The look aimed, nods and banks (DfViewNod), the roll's turn over,
# damage kicks (DfDamageCamera), the first-person eye in the figure's head
# (DfFirstPersonEye, with the sandbox's DfFirstPersonMotion), the chase view
# over the shoulder with its probe (DfChaseFraming), the death camera
# (DfDeathCamera), the doll in the corner of the eye view (DfDoll), and the
# level's shake (DfLevelShake). This node also drives the figure's frame: the
# figure is told where it is and where it looks, posed, and the eye placed
# from its head once its bones are final (DfFigure.posed).
#
# FRAMES ARE DRAWN BETWEEN TICKS. The body moves at 60 Hz; the eye is placed at
# the fraction of the way between the last two ticks the frame sits
# (Engine.get_physics_interpolation_fraction()), and the mouse travel the next
# tick has not taken yet is added to the direction, as dfgk does. DO NOT parent
# the camera to the body and leave it there: it would step at 60 Hz on a faster
# display.
#
# THE DIRECTION IS BUILT FROM YAW AND PITCH, with an explicit up vector. Every
# nod, kick and bank is laid over the drawn view only: the roll turns the up
# vector and nothing else, so it never changes where the view aims.
#
# A DEATH WITH A RAGDOLL (`ragdoll`, the player's DfDeathRagdoll) keeps the
# death camera's rules. Once the doll has the body the chase view follows its
# pelvis (DfDeathRagdoll.orbit(): the place eased, the direction the mouse's,
# turned toward where it flies), and the eye view rides its head, from the first
# dying frame on the clip's head, with the head hidden and the look locked.
# Which of the two is a setting for each view the player was alive in
# (`ragdoll_eye`, `ragdoll_eye_from_chase`), for every cause of death. DO NOT make
# them one: a player mostly in the eye, out in the chase view for once, is then
# thrown into the head by dying. V changes the view of this death at any time until
# the respawn, and the setting it was taken from with it.

## [PKG CameraRig third person] The chase camera hangs off the same rig as the
## eye -- the steps eased out, the head's movement ridden -- pulled back over
## the shoulder in the view's own frame, so it orbits that point as the view
## pitches. DO NOT hang it off the body's feet: every stair then shakes the
## whole shot by the step. The shoulder, the up and the distance are
## DfChaseFraming's.
## [PKG] A sphere of this radius, not a ray: a ray threads seams and railings
## and leaves half the near plane inside the wall it slipped past.
const PROBE_RADIUS := 0.2
## Seconds a death takes to bring the view from where the player was looking to
## where the death looks. [ours] Without it the pitch cuts on the first frame.
const DEATH_TURN_TIME := 0.3
## Seconds from a death to the respawn's curtain (dfgk DEATH_SECONDS); the
## death grade ramps over it.
const DEATH_SECONDS := 4.0

## Set by PlayerDf.
var player: Node = null

var nod: DfViewNod = null
var damage := DfDamageCamera.new()
var death := DfDeathCamera.new()
var framing := DfChaseFraming.new()
var first_person_eye := DfFirstPersonEye.new()
var motion := DfFirstPersonMotion.new()
var shake := DfLevelShake.new()
## Hits kick the view.
var damage_shake := true
## The doll in the corner of the eye view (F9).
var show_doll := false
## The death ragdoll (DfDeathRagdoll) of this death, from the death to the
## respawn; its camera takes over once its doll has the body.
var ragdoll: DfDeathRagdoll = null
## The settings page's two: whether a death met in the eye view, and one met in the
## chase view, is seen from the head.
var ragdoll_eye := false
var ragdoll_eye_from_chase := false
## Whether this death is seen from the head; null until one has a ragdoll.
var _death_inside: Variant = null
## This death was seen from the head at some time: the way out starts at it.
var _through_head := false
## Seen from outside on the last frame, and dying in the figure's clips.
var outside := false
var dying := false
## Where the view looked on the last frame, radians: the aim, before nods.
var look_yaw := 0.0
var look_pitch := 0.0

@onready var camera: Camera3D = $Camera3D

## How far right of the view the chase camera is, eased toward the shoulder
## wanted. [PKG] A WALL RUN BORROWS THE OTHER SHOULDER: on a wall to the right
## the camera goes over the left, and back once the body leaves it. DO NOT leave
## it to the probe: pulled in, the shot is pressed flat against the wall for the
## whole run. EASED, not snapped: a shot that jumps across the body reads as a
## cut.
var _shoulder := DfChaseFraming.RIGHT
## Where the view is between the eye and the chase camera (0 to 1).
var _view := DfViewBlend.new()
## Whether the last frame blurred the picture for a change of view.
var _blurred := false
## The pitch a death began away from the death camera's, and the seconds since.
var _death_lead := 0.0
var _death_turn := INF
## Where the eye was when a doll took the body from a view still in it.
var _left := Vector3.ZERO
## The share of the framing's sideways and upward offset in use: eased away over
## a death, which needs no view of the way ahead and is framed in the middle.
var _offset := 1.0
var _probe := SphereShape3D.new()
var _step_roll := 0.0
var _doll: DfDoll = null
## This frame's numbers, for the figure's posed handler.
var _frame := {}

func _ready() -> void:
	# Babylon's camera: near plane 0.05 m.
	camera.near = 0.05
	# The far plane stays Godot's: an extracted level's sky is a dome of geometry
	# more than a kilometre out. DO NOT pull it in; a level that must caps it itself
	# (Arena.view_distance).
	# Placed in world space every frame, not carried by the body.
	top_level = true
	_probe.radius = PROBE_RADIUS
	motion.install(first_person_eye)
	_doll = DfDoll.new(PlayerDf.FIRST_PERSON_BODY_LAYERS, PlayerDf.THIRD_PERSON_BODY_LAYERS)
	add_child(_doll)

## Once the character exists.
func attach(p_player: Node) -> void:
	player = p_player
	nod = DfViewNod.new(player.character)

## The chase framing the player kept, and the chase view if it was chosen.
func restore_framing() -> void:
	framing.restore()
	_shoulder = framing.side * DfChaseFraming.RIGHT
	chase = framing.on

## The chase view; off is the eye. The character is told, for the moves that
## turn the view with it.
var chase: bool:
	get:
		return player != null and player.character != null and player.character.view_from_outside
	set(on):
		if player != null and player.character != null:
			player.character.view_from_outside = on

## V: the view the player chose, kept. While dead it is the ragdoll's view that is
## chosen, and kept as the setting for the living view, which stays.
func toggle_chase() -> void:
	if player == null:
		return
	if player.rules.dead:
		if _death_inside != null:
			_death_inside = not _death_inside
			var settings := SettingsStore.load_settings()
			if chase:
				ragdoll_eye_from_chase = _death_inside
				settings.ragdoll_first_person_from_chase = ragdoll_eye_from_chase
			else:
				ragdoll_eye = _death_inside
				settings.ragdoll_first_person = ragdoll_eye
			SettingsStore.save_settings(settings)
		return
	chase = not chase
	framing.on = chase
	framing.save()

## Forgets the kicks, the death camera, the nod and the shake: a new life.
func reset() -> void:
	_step_roll = 0.0
	_offset = 1.0
	_view.at = -1.0
	_death_turn = INF
	_death_inside = null
	_through_head = false
	damage.reset()
	death.reset()
	shake.clear()
	if nod != null:
		nod.reset()

func _process(delta: float) -> void:
	frame(Engine.get_physics_interpolation_fraction(), delta)

func _input(event: InputEvent) -> void:
	if player == null or player.character == null:
		return
	# Dead and seen from outside, the distance is still the player's to set. Not
	# the shoulder or the offset: a death is framed in the middle.
	if player.rules.dead:
		if outside and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			framing.zoom(event)
		framing.end(false)
		return
	var enabled: bool = chase and not player.is_input_locked() \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	# A framing drag shifts the chase view; its motion must not turn it as well.
	if framing.handle(event, enabled):
		get_viewport().set_input_as_handled()

## Places the camera, the figure and the doll for a frame `alpha` of the way
## between the last two ticks, `seconds` of game time after the last frame.
func frame(alpha: float, seconds: float) -> void:
	if player == null or player.character == null:
		return
	var c: DfCharacter = player.character
	var rig: DfViewRig = player.view_rig
	var rules: DfLevelRules = player.rules
	var figure: DfFigure = player.figure
	var dead := rules.dead
	player.begin_death()
	var physical: DfDeathRagdoll = ragdoll if ragdoll != null and ragdoll.corpse != null else null
	var chase_on := chase
	if dead and ragdoll != null and _death_inside == null:
		_death_inside = ragdoll_eye_from_chase if chase_on else ragdoll_eye
	var to_head: bool = dead and ragdoll != null and _death_inside
	_through_head = _through_head or to_head
	# On the way back in the death camera goes on aiming until the head has the view.
	var head_view := to_head and _view.at <= 0.0
	dying = dead and figure != null and physical == null
	var free_orbit := dead and ((not head_view) if physical != null else (figure == null and chase_on))
	if dead:
		var mouse: Vector2 = player.dead_look()
		if dying:
			if death.pose == "":
				rig.reset()
				nod.reset()
			death.update(c, rules.last_cause, figure.body_yaw, chase_on, seconds, mouse, head_view)
		elif free_orbit:
			death.orbit(c, mouse, seconds, physical.velocity if physical != null else null)
	var from_eye := _view.at < 1.0
	if _through_head:
		_view.advance(0.0 if to_head else 1.0, seconds)
	elif dying:
		_view.snap(death.blend)
	else:
		_view.advance(1.0 if chase_on or physical != null else 0.0, seconds)
	var blend := _view.at
	outside = blend >= DfViewBlend.SWAP
	var look: PackedFloat64Array = player.frame_look(alpha)
	var yaw: float = death.yaw if dying or free_orbit else look[0]
	var kick := damage.update(seconds, outside)
	var nodded := nod.update(seconds, yaw, outside, figure.vault_bank if figure != null else null)
	var pitch_limit := deg_to_rad(c.config.view.pitch_limit_deg)
	var fallback: Dictionary = {}
	if dead and figure == null and not chase_on:
		fallback = DfDeathCamera.unmounted_fall(player.death_time, c.config.view.eye_height, look[1])
	var shown_pitch: float
	var turned := 1.0
	if (dying or free_orbit) and not head_view:
		if _death_turn == INF:
			_death_turn = 0.0
			_death_lead = (float(_frame.shown_pitch) if not _frame.is_empty() else look[1]) - death.pitch
			_left = global_position
		_death_turn += seconds
		turned = smoothstep(0.0, 1.0, _death_turn / DEATH_TURN_TIME)
		shown_pitch = death.pitch + _death_lead * (1.0 - turned)
	elif dying or free_orbit:
		shown_pitch = death.pitch
	elif not fallback.is_empty():
		shown_pitch = fallback.pitch
	else:
		shown_pitch = clampf(look[1] + nodded.x, -pitch_limit, pitch_limit)
	var shown := Vector3(-sin(yaw) * cos(shown_pitch), sin(shown_pitch), -cos(yaw) * cos(shown_pitch))
	# [PKG] The roll turns the first-person view right over, eased at both ends.
	# Not in the chase view: from outside the body doing the roll is the whole
	# show, and the camera tumbling as well is the same event twice.
	var spin := 0.0
	var spinning: Variant = c.moves.pose.spin
	if spinning != null and blend < 1.0 and not dead:
		var t := clampf((c.moves.time + alpha / 60.0) / float(spinning.over), 0.0, 1.0)
		spin = float(spinning.total) * t * t * (3.0 - 2.0 * t) * (1.0 - blend)
	var eye := rig.eye(alpha)
	if not fallback.is_empty():
		eye.y = c.footing.y + float(fallback.y)
		eye += c.right * float(fallback.x)
	if dying and not head_view:
		eye.y += death.lift * turned
	if blend > 0.0:
		_ease_shoulder(seconds)
	_frame = {alpha = alpha, seconds = seconds, yaw = yaw, shown = shown, shown_pitch = shown_pitch,
		pitch_limit = pitch_limit, spin = spin, kick = kick, roll = nodded.y, blend = blend, eye = eye,
		shake = shake.offset(seconds)}
	if physical == null:
		_aim(_orbit(eye), 0.0)
	camera.fov = rig.fov
	look_yaw = yaw
	look_pitch = look[1]
	_apply_body_layers(outside)
	if dead:
		_death_grade(DfViewBlend.blur(blend))
	else:
		_view_blur(DfViewBlend.blur(blend))

	if physical != null:
		_doll.show_at(false, Vector3.ZERO, 0.0)
		if blend <= 0.0 and _through_head:
			global_transform = physical.head_eye()
		else:
			var placed := physical.orbit(null if from_eye else global_position, c.body.sweeper, _probe, shown, framing.back, seconds)
			if blend < 1.0:
				if _through_head:
					placed = physical.head_eye().interpolate_with(placed, blend)
				else:
					placed.origin = _left.lerp(placed.origin, blend)
			global_transform = placed
			if blend <= 0.0:
				physical.leave_orbit()
	elif figure != null:
		var feet_at := c.render_feet(alpha)
		# With the feet placed on the steps, the figure's height is eased over a
		# step the way the eye's is, instead of moved the whole step in one tick.
		if figure.ik.foot_placement and DfFootPlacement.SMOOTH_STEPS:
			feet_at.y = rig.feet_height(alpha)
		figure.update(feet_at, death.body_yaw if dying else yaw, 0.0 if dying else look[1], seconds,
			death.pose if dying else "")
		motion.apply(seconds, look_pitch, yaw, c.moves.current_name, figure.clip, c.posture.tucked, dead, outside, first_person_eye, figure)
		if not figure.posed.is_connected(_on_posed):
			figure.posed.connect(_on_posed)
		# The head's place is known only once the clips and the head's turn
		# have posed the bones: the eye is placed from posed, below.
		figure.pose_frame(seconds, dead, outside)
		# The doll is for the eye view only; the chase view already shows the figure.
		_doll.adopt(figure.worn.model)
		_doll.show_at(not chase_on and show_doll and not dead, figure.pelvis, figure.body_yaw)
		# dfgk Player.rendered(): the pose just drawn is what a death clip hands
		# the doll over from.
		if dying and ragdoll != null and seconds > 0.0:
			ragdoll.sample(c, player.death_time)
	else:
		_doll.show_at(false, Vector3.ZERO, 0.0)

## The figure's bones are final: the eye rides its head, and the figure is
## moved back with an eye held off a wall.
func _on_posed(figure: DfFigure) -> void:
	if _frame.is_empty():
		return
	# A ragdoll's head view before the doll exists: the eye on the clip's head.
	var head: Variant = null
	if _through_head and ragdoll != null and _frame.blend < 1.0:
		head = ragdoll.follow_animated_head()
		if _frame.blend <= 0.0:
			global_transform = head
			return
	var c: DfCharacter = player.character
	var seconds: float = _frame.seconds
	var placed := first_person_eye.place(c, player.view_rig, figure, _frame.eye, _frame.yaw, _frame.alpha, seconds,
		_frame.blend, dying)
	figure.shift(first_person_eye.held_back_by)
	# The final feet, after IK. The higher foot is the swing leg, so the view
	# leans toward the other side with no clock of its own.
	if outside or player.rules.dead:
		_step_roll = 0.0
	else:
		var target := 0.0
		var on_beam := c.moves.current_name == MoveNames.BALANCE
		if on_beam or (c.grounded and c.moves.current_name == MoveNames.WALKING):
			var left := figure.bone_world_position(figure.bone("LeftFoot")).y
			var right := figure.bone_world_position(figure.bone("RightFoot")).y
			var most := DfBeamView.STEP_DEG if on_beam else motion.run_roll_deg * clampf((c.horizontal_speed - 3.0) / 3.0, 0.0, 1.0)
			target = deg_to_rad(most) * clampf((right - left) / (0.2 * figure.body_height), -1.0, 1.0)
		_step_roll += (target - _step_roll) * (1.0 - exp(-seconds / 0.06))
	if head == null:
		_aim(_orbit(placed), _step_roll)
		return
	var share: float = _frame.blend
	_frame.blend = 1.0
	_aim(_orbit(placed), _step_roll)
	_frame.blend = share
	global_transform = (head as Transform3D).interpolate_with(global_transform, share)

## The chase camera for a view from `at`, `blend` of the way out to it.
func _orbit(at: Vector3) -> Vector3:
	var blend: float = _frame.blend
	return at.lerp(_chase_from(at, _frame.shown), blend) if blend > 0.0 else at

## Puts the eye at `at`, looking where the view does, turned over by the spin
## and leaned by the bank and `gait_roll`.
func _aim(at: Vector3, gait_roll: float) -> void:
	var kick: Vector3 = _frame.kick
	var limit: float = _frame.pitch_limit
	var shown_pitch: float = _frame.shown_pitch
	var yaw: float = _frame.yaw
	# Applied to the final sight line only, after the body's pose and the orbit
	# arm are worked out.
	var angle: float = (clampf(shown_pitch + kick.y, -limit, limit) if kick.y != 0.0 else shown_pitch) - float(_frame.spin)
	var flat := Vector3(-sin(yaw + kick.x), 0.0, -cos(yaw + kick.x))
	var forward := flat * cos(angle) + Vector3(0.0, sin(angle), 0.0)
	# Past vertical the view is upside down, which a direction alone cannot say:
	# the up vector is built with it.
	var up := flat * -sin(angle) + Vector3(0.0, cos(angle), 0.0)
	# [PKG] Positive bank leans the top of the view left: the camera's right comes up.
	var right := forward.cross(up)
	var roll: float = float(_frame.roll) + kick.z + gait_roll
	up = up * cos(roll) - right * sin(roll)
	var basis := Basis(forward.cross(up), up, -forward)
	var shaking: Vector3 = _frame.shake
	global_transform = Transform3D(basis, at + basis.x * shaking.x + basis.y * shaking.y)

func _ease_shoulder(seconds: float) -> void:
	var c: DfCharacter = player.character
	var wall := c.moves.pose.side if c.moves.current_name == MoveNames.WALL_RUN else 0
	var side := -signi(wall) if wall != 0 else framing.side
	var wanted := 0.0 if c.moves.current_name == MoveNames.LEDGE_WALK else side * absf(DfChaseFraming.RIGHT)
	var rate := (absf(DfChaseFraming.RIGHT) * 2.0) / maxf(DfChaseFraming.SHOULDER_TIME, 1e-3)
	_shoulder += clampf(wanted - _shoulder, -rate * seconds, rate * seconds)
	_offset = move_toward(_offset, 0.0 if player.rules.dead else 1.0, seconds / maxf(DfChaseFraming.SHOULDER_TIME, 1e-3))

## Where the chase camera sits for a view from `pivot` along `forward`, pulled
## in short of anything behind.
func _chase_from(pivot: Vector3, forward: Vector3) -> Vector3:
	var c: DfCharacter = player.character
	var corridor := NAN if player.rules.dead else c.moves.pose.corridor_yaw
	var along := forward
	if not is_nan(corridor):
		# The orbit arm stays inside the slot while the view pans on its own.
		var horizontal := Vector2(forward.x, forward.z).length()
		along = Vector3(-sin(corridor) * horizontal, forward.y, -cos(corridor) * horizontal)
	var right := along.cross(Vector3.UP).normalized()
	var up := right.cross(along).normalized()
	var across := 0.0 if not is_nan(corridor) else (_shoulder + framing.x) * _offset
	var wanted := right * across + up * (DfChaseFraming.UP + framing.y) * _offset + along * -framing.back
	var hit := c.body.sweeper.sweep(_probe, pivot, wanted)
	var fraction := clampf(hit.time, DfChaseFraming.MIN_FRACTION, 1.0) if hit.hit else 1.0
	return pivot + wanted * fraction

## From the eye the body's headless copy is drawn and its whole self is not;
## from outside, the other way round (HeadlessVariant's split, the layers
## PlayerDf names). dfgk view.ts show(): the eye's own head is never in its view.
func _apply_body_layers(from_outside: bool) -> void:
	var first: int = PlayerDf.FIRST_PERSON_BODY_LAYERS
	var third: int = PlayerDf.THIRD_PERSON_BODY_LAYERS
	var show := third if from_outside else first
	var hide := first if from_outside else third
	var mask := (camera.cull_mask | show) & ~hide
	if camera.cull_mask != mask:
		camera.cull_mask = mask

## A change of view's blur, while alive. A hard landing's own blur has the
## channel first.
func _view_blur(amount: float) -> void:
	var effects: ScreenEffects = player.screen_effects
	if effects == null or player.fall_blur() > 0.0 or (amount <= 0.0 and not _blurred):
		return
	_blurred = amount > 0.0
	effects.set_blur(amount)

## dfgk browser/screen-feedback.ts deathGrade(): while dead the world dims, its
## contrast steepens and it goes soft as the seconds run out, on a square; the
## death camera's swing out blurs it on top. The grey and the curtain are
## DeathSequence's, which also puts the grade back when the death is over.
func _death_grade(transition: float) -> void:
	var effects: ScreenEffects = player.screen_effects
	if effects == null:
		return
	var k := pow(clampf(float(player.death_time) / DEATH_SECONDS, 0.0, 1.0), 2.0)
	# A fall's own goes from where it was as the body struck.
	effects.set_blur(maxf(maxf(transition, k * 0.45), player.fall_blur()))
	# From where the wounds left it: a picture that was failing does not brighten
	# as the body dies.
	effects.set_grade(minf(effects.brightness, 1.0 - k * 0.28), maxf(effects.contrast, 1.0 + k * 0.4))
