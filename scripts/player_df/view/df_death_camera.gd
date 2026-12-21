class_name DfDeathCamera
extends RefCounted

# dfgk engine/player/death-camera.ts: the view while the figure plays its
# death. Which death clip family plays (fall, wall, forward), the move from the
# eye to the over-the-shoulder view, and the orbit the mouse turns once there.
#
# The clip family is CHOSEN ONCE, at the first dying frame, and kept: the eye
# and the head move through the collapse, so testing again would flip it.
# A fatal fall stays in the eye (blend 0, the head's own view of the ground);
# every other death, and any death in the chase view, swings out over the
# shoulder in 0.12 s on a fifth-power curve and is then orbited by the mouse.
#
# The ragdoll's follow orbit (flight guidance from the corpse's velocity) is
# orbit()'s `velocity`; the ragdoll's head view is update()'s `head_view`. The
# df player has no ragdoll yet, so neither is used.

## Metres ahead of the body a wall makes the death a "wall" one.
const WALL_AHEAD := 1.5
## Seconds the eye takes to swing out to the shoulder.
const BLEND_TIME := 0.12

## The clip family: "fall", "wall", "forward"; "" before the first dying frame.
var pose := ""
## 0 in the eye, 1 over the shoulder.
var blend := 0.0
var yaw := 0.0
var pitch := 0.0
## Where the body faced as it died: the figure keeps facing there.
var body_yaw := 0.0

var _from := 0.0
var _to := 0.0
var _elapsed := 0.0
var _orbiting := false
var _manual_time := 0.0

## Which death clip family a death from `cause` plays, for a body facing
## `p_body_yaw`. Tests the model's heading once, from the body's centre.
static func death_pose(c: DfCharacter, cause: int, p_body_yaw: float) -> String:
	if cause == PlayerContract.CAUSE_FALL:
		return "fall"
	var from := c.body.position
	var to := from + Vector3(-sin(p_body_yaw), 0.0, -cos(p_body_yaw)) * WALL_AHEAD
	return "wall" if c.body.sweeper.raycast(from, to).hit else "forward"

static func _quad(x: float) -> float:
	return 1.0 - (1.0 - x) * (1.0 - x)

static func _bounce(t: float) -> float:
	var x := t * 2.75
	var b: float
	if x < 1.0:
		b = x * x
	elif x < 2.0:
		b = (x - 1.5) * (x - 1.5) + 0.75
	elif x < 2.5:
		b = (x - 2.25) * (x - 2.25) + 0.9375
	else:
		b = (x - 2.625) * (x - 2.625) + 0.984375
	return lerpf(_quad(t), b, 0.45)

## The eye's fall with no figure to follow: down to half height on a light
## spring, then toppled a quarter turn onto its side. {y, x, roll, pitch}: y
## above the feet, x along the body's right, the roll, and the pitch eased from
## `p_pitch` to level. ONLY without a skeleton: DO NOT add it to a head the eye
## already follows, the fall would happen twice.
static func unmounted_fall(time: float, eye_height: float, p_pitch: float) -> Dictionary:
	var t := minf(time / 0.5, 1.0)
	var elastic := 1.0 if t == 1.0 else pow(2.0, -10.0 * t) * sin((10.0 * t - 0.75) * PI * 2.0 / 3.0) + 1.0
	var roll := _bounce(clampf((time - 1.5) / 1.5, 0.0, 1.0)) * PI / 2.0
	var radius := maxf(0.01, eye_height / 2.0 - 0.15)
	var y := eye_height * (1.0 - lerpf(_quad(t), elastic, 0.35) / 2.0) if time < 0.5 else 0.15 + radius * cos(roll)
	return {y = y, x = radius * sin(roll), roll = roll, pitch = p_pitch * (1.0 - _quad(t))}

func reset() -> void:
	pose = ""
	_manual_time = 0.0
	_orbiting = false
	blend = 0.0
	_elapsed = 0.0

## The orbit round a dead body: the mouse turns it (`mouse`, pixels), pitched
## between level and 85 degrees down. With a `velocity` (a thrown ragdoll) the
## orbit turns toward where it flies once it is fast, but never against the
## mouse: not while it moves and for 0.6 s after.
func orbit(c: DfCharacter, mouse: Vector2, dt: float, velocity: Variant = null) -> void:
	if not _orbiting:
		_orbiting = true
		yaw = c.yaw
		pitch = deg_to_rad(-25.0)
	if mouse.x != 0.0 or mouse.y != 0.0:
		_manual_time = 0.6
	else:
		_manual_time = maxf(0.0, _manual_time - dt)
	if velocity != null and _manual_time == 0.0:
		var v: Vector3 = velocity
		var speed := v.length()
		var strength := clampf((speed - 4.0) / 7.0, 0.0, 1.0)
		if strength > 0.0:
			var flat := Vector2(v.x, v.z).length()
			var yaw_step := deg_to_rad(12.0) * dt * strength * flat / speed
			var pitch_step := deg_to_rad(6.0) * dt * strength
			var turn := DfCharacter.wrap_angle(atan2(-v.x, -v.z) - yaw)
			yaw += clampf(turn, -yaw_step, yaw_step)
			pitch += clampf(atan2(v.y, flat) - pitch, -pitch_step, pitch_step)
	var sensitivity := c.config.view.mouse_sensitivity
	yaw -= mouse.x * sensitivity
	pitch = clampf(pitch - mouse.y * sensitivity, deg_to_rad(-85.0), 0.0)

## Once a dying frame. `cause` is the killing blow's, `p_body_yaw` where the
## figure faced, `chase` whether the chase view is chosen, `mouse` the turn
## input taken while dead.
func update(c: DfCharacter, cause: int, p_body_yaw: float, chase: bool, dt: float, mouse: Vector2, head_view: bool = false) -> void:
	if pose == "":
		body_yaw = p_body_yaw if is_finite(p_body_yaw) else c.yaw
		pose = death_pose(c, cause, body_yaw)
		_from = 1.0 if chase else 0.0
		blend = _from
		_to = _from
		yaw = c.yaw
		_elapsed = 0.0
	if head_view:
		_from = 0.0
		blend = 0.0
		_to = 0.0
		_elapsed = 0.0
		_orbiting = false
		yaw = body_yaw
		pitch = 0.0
		return
	var target := 1.0 if chase or pose != "fall" else 0.0
	if target != _to:
		_from = blend
		_to = target
		_elapsed = 0.0
	_elapsed += dt
	blend = lerpf(_from, _to, pow(minf(_elapsed / BLEND_TIME, 1.0), 5.0))
	if blend == 1.0:
		orbit(c, mouse, dt)
	else:
		_orbiting = false
		pitch = deg_to_rad(lerpf(25.0, -25.0, blend))

## Metres the eye is raised while still in it.
var lift: float:
	get:
		return 0.4 * (1.0 - blend)

## The world's blur through the swing out, rising to its most a third of the way.
var blur: float:
	get:
		var rise := blend / 0.35 if blend < 0.35 else (1.0 - blend) / 0.65
		return 0.4 * sin(PI * 0.5 * rise)
