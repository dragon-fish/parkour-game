class_name DfEye
extends Node3D

# The first-person eye on screen, every rendered frame: dfgk's PlayerView.frame()
# (packages/engine/src/player/view.ts) for a body with no figure and no chase
# camera -- the eye at DfViewRig.eye(), looking along DfViewRig.direction(),
# turned over by the skill roll's spin, with the rig's field of view.
#
# FRAMES ARE DRAWN BETWEEN TICKS. The body moves at 60 Hz; the eye is placed at
# the fraction of the way between the last two ticks the frame sits
# (Engine.get_physics_interpolation_fraction()), and the mouse travel the next
# tick has not taken yet is added to the direction, as dfgk does. DO NOT parent
# the camera to the body and leave it there: it would step at 60 Hz on a faster
# display.
#
# The rest of dfgk's camera (nod and roll, third person, gait damping, collar
# and wall clearance, damage and death cameras) grows here.

## Set by PlayerDf.
var player: Node = null

@onready var camera: Camera3D = $Camera3D

func _ready() -> void:
	# Babylon's camera: near plane 0.05 m, far 800 m.
	camera.near = 0.05
	camera.far = 800.0
	# Placed in world space every frame, not carried by the body.
	top_level = true

func _process(_delta: float) -> void:
	place(Engine.get_physics_interpolation_fraction())

## Puts the eye where a frame `alpha` of the way between the last two ticks
## shows it.
func place(alpha: float) -> void:
	if player == null or player.character == null:
		return
	var c: DfCharacter = player.character
	var rig: DfViewRig = player.view_rig
	var dead: bool = player.rules.dead
	var look: PackedFloat64Array = player.frame_look(alpha)
	# PKG camera_spin: the roll turns the first-person view right over, eased at
	# both ends. Not seen from outside the body: from there the roll itself is
	# the whole show.
	var spin := 0.0
	var spinning: Variant = c.moves.pose.spin
	if spinning != null and not c.view_from_outside and not dead:
		var t := clampf((c.moves.time + alpha / 60.0) / float(spinning.over), 0.0, 1.0)
		spin = float(spinning.total) * t * t * (3.0 - 2.0 * t)
	var limit := deg_to_rad(c.config.view.pitch_limit_deg)
	var shown_pitch := clampf(look[1], -limit, limit)
	global_transform = Transform3D(Basis.from_euler(Vector3(shown_pitch - spin, look[0], 0.0)), rig.eye(alpha))
	camera.fov = rig.fov
	_apply_body_layers(c.view_from_outside)

## From the eye the body's headless copy is drawn and its whole self is not;
## from outside, the other way round (HeadlessVariant's split, the layers
## PlayerDf names). dfgk view.ts show(): the eye's own head is never in its view.
func _apply_body_layers(outside: bool) -> void:
	var first: int = PlayerDf.FIRST_PERSON_BODY_LAYERS
	var third: int = PlayerDf.THIRD_PERSON_BODY_LAYERS
	var show := third if outside else first
	var hide := first if outside else third
	var mask := (camera.cull_mask | show) & ~hide
	if camera.cull_mask != mask:
		camera.cull_mask = mask
