class_name DfSlideMove
extends DfMove

# dfgk slide-move.ts (PKG): a committed slide on the floor at crouch height. It
# only preserves the speed it was entered with: there is no acceleration term,
# only cut friction, slope-scaled, and the along-slope share of gravity. It ends
# when it is slow, old, or released after its minimum time, into Crouch when the
# key is still held or there is no room to stand, else into Walking.
#
# Deliberately never hands to WallRun: reaching a wall from a slide goes through
# Walking or Jump first.

## The slide's horizontal line, unit length; latched on entry.
var _direction := Vector3.ZERO
## The view's yaw when the slide began: the centre of its reach.
var _entry_yaw := 0.0

func _init(p_character) -> void:
	super(p_character)
	name = MoveNames.SLIDE
	cue = DfCue.Kind.DOWN
	group = LEGS
	enters_grounded = true
	cfg = character.config.move(DfSlideMoveConfig)

func offer(_from: DfMove) -> bool:
	var c = character
	var slide_cfg: DfSlideMoveConfig = cfg
	if not c.grounded:
		return refuse("not on the ground")
	# PKG: judged on the wish when there is one, else on travel, so coasting
	# still slides.
	var wish: Vector3 = c.wish_direction()
	var heading: Vector3 = wish if wish.length_squared() > 0.0 else Vector3(c.velocity.x, 0.0, c.velocity.z)
	if not c.in_forward_arc(heading):
		return refuse("not heading forward")
	if c.horizontal_speed < maxf(slide_cfg.slide_entry_speed, slide_cfg.slide_abort_speed):
		return refuse("too slow, %.2f m/s" % c.horizontal_speed)
	if not c.consume_down():
		return refuse("no crouch pressed")
	return true

func enter(_from: StringName, _payload: Variant = null) -> void:
	var c = character
	var speed: float = c.horizontal_speed
	_direction = Vector3(c.velocity.x / speed, 0.0, c.velocity.z / speed) if speed > 0.01 else Vector3.ZERO
	c.velocity.y = 0.0
	c.posture.set_height(c.config.body.crouch_height)
	_entry_yaw = c.yaw

func exit(_to: StringName) -> void:
	var c = character
	var slide_cfg: DfSlideMoveConfig = cfg
	# A request, not a restore: the off-edge exit falls whether or not there is
	# room overhead, and must not stand the body up inside a roof.
	c.posture.stand()
	c.hold_speed_ceiling(c.horizontal_speed, slide_cfg.recovery_time)

## PKG: the legs lie along the slide: the view turns only so far off the heading
## it began at.
func look_limits() -> DfLookLimits:
	var slide_cfg: DfSlideMoveConfig = cfg
	var pitch_span := deg_to_rad(slide_cfg.look_pitch_half_span_deg)
	return DfLookLimits.yaw(_entry_yaw, deg_to_rad(slide_cfg.look_yaw_half_span_deg)).with_pitch(-pitch_span, pitch_span)

func tick(dt: float) -> StringName:
	var c = character
	var slide_cfg: DfSlideMoveConfig = cfg
	var elapsed: float = c.moves.time
	# Asked once before moving: a jump is refused under a roof, and checked
	# before the press is spent so the press fires once the roof is cleared.
	var blocked: bool = not c.posture.can_stand()
	if not blocked and can_enter(MoveNames.JUMP) and c.consume_jump():
		c.jump()
		return MoveNames.JUMP

	_steer(dt)
	var report := _slide(dt)
	if not report.on_floor:
		c.velocity.y = 0.0
		return MoveNames.FALLING

	# Read back after moving: a wall shaves speed below the friction decay, and
	# must end the slide promptly rather than at the time limit.
	var speed: float = c.horizontal_speed
	var spent: bool = speed <= slide_cfg.slide_abort_speed or elapsed >= slide_cfg.slide_abort_time
	var released: bool = not c.input.crouch_held and elapsed >= slide_cfg.min_duration
	if not spent and not released:
		return &""
	# Re-asked: this tick's move may have carried the body clear of the roof.
	if c.input.crouch_held or not c.posture.can_stand():
		return first_available([MoveNames.CROUCH, MoveNames.WALKING])
	return MoveNames.WALKING

## PKG: turns the line toward the wish by at most slide_steer_rate this tick.
func _steer(dt: float) -> void:
	var slide_cfg: DfSlideMoveConfig = cfg
	var max_turn := slide_cfg.slide_steer_rate * dt
	if max_turn <= 0.0 or _direction.length_squared() == 0.0:
		return
	var wish: Vector3 = character.wish_direction()
	if wish.length_squared() == 0.0:
		return
	var d := _direction
	var angle := clampf(atan2(d.z * wish.x - d.x * wish.z, d.x * wish.x + d.z * wish.z), -max_turn, max_turn)
	var co := cos(angle)
	var si := sin(angle)
	_direction = Vector3(d.x * co + d.z * si, 0.0, -d.x * si + d.z * co)

## PKG: one tick of slide: friction and gravity along the floor, then the body
## walked along the line.
func _slide(dt: float) -> DfKinematicBody.WalkReport:
	var c = character
	var slide_cfg: DfSlideMoveConfig = cfg
	var slope := _slope_direction()
	# +1 straight down the fall line, -1 straight up it.
	var grade := -slope.y
	var g := clampf(grade, -1.0, 1.0)
	var scale := 1.0 + (slide_cfg.downward_slide_friction_scale - 1.0) * g if g >= 0.0 \
		else 1.0 + (slide_cfg.upward_slide_friction_scale - 1.0) * -g
	var decel := maxf(slide_cfg.base_friction * scale * slide_cfg.friction_modifier * slide_cfg.braking_friction_strength, 0.0)
	var speed := maxf(c.horizontal_speed + (c.config.air.gravity * grade - decel) * dt, 0.0)

	var horizontal := sqrt(slope.x * slope.x + slope.z * slope.z)
	var wanted := Vector3((slope.x / horizontal) * speed, 0.0, (slope.z / horizontal) * speed) if horizontal > 0.001 else Vector3.ZERO
	var before: Vector3 = c.body.position
	var report: DfKinematicBody.WalkReport = c.body.walk(wanted * dt)
	var moved: Vector3 = c.body.position - before
	c.velocity = Vector3(moved.x / dt, 0.0, moved.z / dt)
	# sprint_energy is speed above base velocity; a slide that bleeds speed bleeds it too.
	c.sprint_energy = maxf(c.horizontal_speed - c.config.speed.max_base_velocity, 0.0)

	var t = c.telemetry
	t.friction_modifier = slide_cfg.friction_modifier * scale
	t.wanted_speed = speed
	t.stepped = report.stepped
	if report.stepped != 0.0:
		t.step_count += 1
	t.step_refusal = report.step_refusal
	t.wall = report.wall
	return report

## PKG: the line projected onto the floor plane, unit length; the horizontal line
## where there is no floor to project on.
func _slope_direction() -> Vector3:
	var d := _direction
	var c = character
	if d.length_squared() == 0.0 or not c.grounded:
		return d
	var n: Vector3 = c.body.floor_normal
	if n.length_squared() < 1e-4:
		return d
	var projected := d - n * d.dot(n)
	if projected.length_squared() < 1e-4:
		return d
	return projected.normalized()
