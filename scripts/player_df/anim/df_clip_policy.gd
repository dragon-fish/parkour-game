class_name DfClipPolicy
extends RefCounted

# dfgk body/clip-select.ts: which clip a body shows for what the character is
# doing, and how fast it plays. dfgk took it from PKG's character_animator.gd
# _target_animation(), for the moves dfgk has; the clip names are the UAL
# library's, which PKG's import keeps under the same names.
#
# Every answer is a PRIORITY LIST: the first clip the loaded library has is
# played, so a library missing a clip degrades to the next best pose instead of
# failing. Nothing here is written back to the character.
#
# A policy is swappable (dfgk ClipPolicy): another library or another actor's
# presentation rules subclass this and override what differs.

## What the choice is made from. All of it is read off the character.
class BodyState:
	extends RefCounted
	var move: StringName = &""
	var variant := ""
	var side := 0
	## Horizontal speed, m/s.
	var speed := 0.0
	## The way the body travels against the way it faces, radians: 0 ahead,
	## positive to the right. NAN when all but still.
	var travel_angle := NAN
	## [PKG] in_forward_arc of the travel: the arc that earns full ground speed,
	## its tolerance included.
	var forward_arc := true
	var walk_held := false
	## Whether a direction is being asked for.
	var pushing := false
	## [PKG] coil_capsule_held: still tucked from a coil, until the landing.
	var tucked := false
	## In the air out of a run: the foot it was left by, 0 the left (DfLeap); -1 else.
	var leap := -1

	func with_move(name: StringName) -> BodyState:
		var out := BodyState.new()
		out.move = name
		out.variant = variant
		out.side = side
		out.speed = speed
		out.travel_angle = travel_angle
		out.forward_arc = forward_arc
		out.walk_held = walk_held
		out.pushing = pushing
		out.tucked = tucked
		out.leap = leap
		return out

## [PKG] run_animation_speed_threshold: under this the body stands.
const MOVING_SPEED := 1.0
## [PKG] body_run_reference_speed: the speed the sprint clip is authored at.
const RUN_REFERENCE := 7.2
## [PKG] SPEED_SCALE_MIN / MAX: how far a locomotion clip is stretched to match
## the ground speed.
const SPEED_SCALE_MIN := 0.5
const SPEED_SCALE_MAX := 2.0
## [PKG] What a family's clip is authored at, as a share of RUN_REFERENCE. Walk's
## ceiling meets the jog's floor, and the jog's the sprint's. Order matters:
## family_of() takes the first name a clip starts with.
const FAMILY_REFERENCE := {"Sprint": 1.0, "Jog": 0.5, "Walk": 0.25, "Crouch": 0.4, "Swim": 0.25}

## [PKG] DIRECTION_SETS: the eight ways a family travels, clockwise from ahead.
## The two packs disagree on the side names (UAL1 Left/Right, UAL2 L/R).
const DIRECTIONS := {
	"Jog": ["_Fwd", "_Fwd_R", "_Right", "_Bwd_R", "_Bwd", "_Bwd_L", "_Left", "_Fwd_L"],
	"Walk": ["_Fwd", "_Fwd_R", "_R", "_Bwd_R", "_Bwd", "_Bwd_L", "_L", "_Fwd_L"],
	"Crouch": ["_Fwd", "_Fwd_R", "_Right", "_Bwd_R", "_Bwd", "_Bwd_L", "_Left", "_Fwd_L"],
}

const AIRBORNE: Array[String] = ["Jump", "NinjaJump_Idle", "Idle"]
## [PKG] The coil's tuck: the legs drawn up to the chest. The pack has no tuck;
## sitting on the ground is the nearest.
const COIL: Array[String] = ["GroundSit_Idle", "Crouch_Idle", "Jump", "NinjaJump_Idle", "Idle"]
const SWIM_IDLE := "Swim_Idle"
const SWIM_FORWARD := "Swim_Fwd"

static func _octant(angle: float) -> int:
	if is_nan(angle):
		return -1
	# floor(x + 0.5) is JavaScript's Math.round; roundi() rounds a half away
	# from zero instead, and an angle on an octant's edge would pick the other.
	return ((floori(angle / (PI / 4.0) + 0.5) % 8) + 8) % 8

## The family's clip for the way the body travels, else its forward one, else
## the bare name.
static func _directional(family: String, state: BodyState) -> Array:
	if not DIRECTIONS.has(family):
		return [family]
	var set: Array = DIRECTIONS[family]
	var o := _octant(state.travel_angle)
	if o >= 0:
		return [family + set[o], family + set[0]]
	return [family + set[0]]

static func _side(state: BodyState, left: String, right: String) -> Array:
	return [right, left] if state.side > 0 else [left, right]

static func _join(a: Array, b: Array) -> Array:
	var out := a.duplicate()
	out.append_array(b)
	return out

## The candidates for this state, best first.
func candidates(state: BodyState) -> Array:
	match String(state.move):
		"Death":
			if state.variant == "fall":
				return ["LiftAir_Fall", "Death02", "Death01", "Crouch_Idle", "Idle"]
			if state.variant == "wall":
				return ["Death01", "Death02", "LiftAir_Fall", "Crouch_Idle", "Idle"]
			return ["Death02", "Death01", "LiftAir_Fall", "Crouch_Idle", "Idle"]
		"Walking":
			if state.variant == "low":
				return candidates(state.with_move(&"Crouch"))
			var walk := _join(_directional("Walk", state), ["Walk", "Idle"])
			if state.walk_held and state.pushing:
				return walk
			if state.speed > RUN_REFERENCE * SPEED_SCALE_MIN:
				# [PKG] Sprint across the forward arc, the jog's eight outside it.
				# THE SAME ARC THE SPEED USES, not an octant: the diagonal sits
				# exactly on an octant's edge, and a diagonal at full speed on the
				# jog doubles its cadence.
				if state.forward_arc:
					return _join(["Sprint", "Jog_Fwd"], walk)
				return _join(_directional("Jog", state), walk)
			return walk if state.speed > MOVING_SPEED else ["Idle", "Walk"]
		"Crouch":
			if state.speed > MOVING_SPEED:
				return _join(_directional("Crouch", state), ["Crouch_Idle", "Idle"])
			return ["Crouch_Idle", "Idle"]
		"Jump":
			# [PKG] A kick off a wall has its own take-off. side > 0 is a wall on
			# the right; taken as the clip's side like WallRun_L/R. If a kick
			# reads mirrored, flip both together.
			if state.variant == "kick":
				return _join(_join(_side(state, "WallRun_Jump_L", "WallRun_Jump_R"), ["Jump_Start"]), AIRBORNE)
			var jump := _join(["Jump_Start", "NinjaJump_Start"], AIRBORNE)
			return _join([DfLeap.NAMES[state.leap]], jump) if state.leap >= 0 else jump
		"Falling":
			# [PKG] STILL TUCKED while the coil's body is: the legs stay up to the
			# landing. Faded to the airborne loop in the air, the thighs swing open
			# the moment the body starts down.
			if state.tucked:
				return COIL.duplicate()
			return _join([DfLeap.NAMES[state.leap]], AIRBORNE) if state.leap >= 0 else AIRBORNE.duplicate()
		"SoftLanding", "FallUncontrolled":
			return _join(["LiftAir_Fall_Air"], AIRBORNE)
		"Landing":
			# DO NOT lead with Crouch_Enter: it takes half a second to go down, and
			# the impact reads as sitting. Blended to at once, the body drops.
			return ["Crouch_Exit", "Idle"] if state.variant == "rising" else ["Crouch_Idle", "Jump_Land", "Idle"]
		"Stumble":
			# DO NOT play Hit_Knockback for it: that one lands flat on the back, and
			# the eye goes through the collar on the way.
			return ["Hit_Chest", "Idle"] if state.variant != "air" else _join(["LiftAir_Hit_L"], AIRBORNE)
		"SkillRoll":
			return ["Roll", "Jump_Start", "Idle"]
		"RampSlide", "Slide":
			return ["Slide", "Sprint", "Idle"]
		"Coil":
			return COIL.duplicate()
		"DodgeJump":
			var dodge := _join(_side(state, "Dodge_Left", "Dodge_Right"), ["Jump_Start", "Idle"])
			return _join([DfLeap.NAMES[state.leap]], dodge) if state.leap >= 0 else dodge
		"SpringBoard":
			if state.variant == "rise":
				return _join([DfLeap.NAMES[state.leap]], AIRBORNE) if state.leap >= 0 else AIRBORNE.duplicate()
			# Run up onto it, a foot on each plant (DfLeap.step_on). DO NOT play StepUp for
			# it: one step up drawn over two, the feet slide off both.
			return ["Sprint", "StepUp", "Jump_Start", "Idle"]
		"SpeedVault":
			if state.variant == "step":
				return ["StepUp", "ClimbUp_1m", "Jump_Start", "Idle"]
			# SafetyVault is one hand planted and the legs swung PAST: only for a
			# body that clears the obstacle. Ending on top of it, that clip leaves
			# hands and feet on nothing; a pull up onto the top is played instead.
			# Not PKG's: it plays SafetyVault for both.
			if state.variant == "onto":
				return ["ClimbUp_1m", "StepUp", "Jump_Start", "Idle"]
			return ["SafetyVault", "Jump_Start", "Idle"]
		"IntoGrab":
			return ["Climb_Enter", "Jump_Start", "Idle"]
		"GrabTransfer":
			# DO NOT play Climb_Enter or Climb_Up: the head swings, or settles after, and
			# the eye with it.
			if state.variant == "up":
				return ["Climb_Idle", "Idle"]
			if state.variant == "over":
				return ["ClimbUp_1m", "StepUp", "Jump_Start", "Idle"]
			if state.variant == "thrown":
				return AIRBORNE
			return _join(_side(state, "Climb_Left", "Climb_Right"), ["Climb_Enter", "Idle"])
		"Grab":
			# [PKG] A climb into a duct is not animated in this library, so it is
			# not animated as a climb: every frame of ClimbUp is a body hauling
			# itself upright, and in a space too low to stand that pose is inside
			# the ceiling -- the eye with it. The pose folds for the whole crossing
			# while the path does the travelling. Crouch_Enter leads: a one-shot
			# stretched across the climb, ending in the pose the body hands over to.
			if state.variant == "mantle-low":
				return ["Crouch_Enter", "Crouch_Fwd", "Crouch_Idle", "Idle"]
			if state.variant == "mantle":
				return ["ClimbUp_1m", "ClimbUp_2m", "ClimbLedge", "Jump_Start", "Idle"]
			if state.side != 0:
				return _join(_side(state, "Climb_Left", "Climb_Right"), ["Climb_Idle", "Idle"])
			return ["Climb_Idle", "NinjaJump_Idle", "Jump", "Idle"]
		"Ladder":
			if state.variant == "exit":
				return ["ClimbUp_1m", "ClimbUp_2m", "ClimbLedge", "Idle"]
			if state.variant == "up":
				return ["Climb_Up", "Climb_Idle", "Idle"]
			# Nothing moves on the body: "slide" is held, like a still hang.
			if state.variant == "down":
				return ["Climb_Down", "Climb_Idle", "Idle"]
			return ["Climb_Idle", "Idle"]
		"LedgeWalk":
			if state.variant == "turn":
				return _join(_side(state, "Turn180_L", "Turn180_R"), ["Idle"])
			if state.side != 0:
				return _join(_side(state, "Walk_L", "Walk_R"), ["Walk", "Idle"])
			return ["Idle"]
		"Balance":
			if state.speed < 0.1:
				return ["Idle"]
			return ["Walk_Bwd" if state.variant == "back" else "Walk_Fwd", "Walk", "Idle"]
		"Swing", "Zipline":
			# The airborne loop leaves the legs free. Arm IK holds the bar.
			return AIRBORNE.duplicate()
		"WallClimb":
			return ["ClimbUp_2m", "ClimbUp_1m", "Jump_Start", "Idle"]
		"WallRun":
			return _join(_side(state, "WallRun_L", "WallRun_R"), ["Sprint", "Idle"])
		"Turn180":
			# Off a wall: the kick's take-off from the key, carried on by the Jump
			# the kick hands to (kick side -1, the same clip, so it plays on rather
			# than starting over). The turn is clockwise, so part-way round the wall
			# is on the left. DO NOT play LiftAir_Fall_Air for it: a turn off a wall
			# is a kick, not a fall.
			if state.variant == "wall":
				return _join(["WallRun_Jump_L"], AIRBORNE)
			# [PKG] In the air the turn is a passenger's descent, LiftAir_Fall_Air,
			# finished by the landing on the back (LayOnGround). A standing jump
			# turned round lands on its feet out of it.
			if state.variant == "ground":
				return ["Turn180_R", "Turn180_L", "Idle"]
			return _join(["LiftAir_Fall_Air"], AIRBORNE)
		"LayOnGround":
			# [PKG] Neither loops: each holds its last frame, on the back and then
			# on the feet. LiftAir_Fall is propped up by the lying pose
			# (DfBonePoses).
			if state.variant == "rising":
				return ["KipUp", "Idle"]
			return ["LiftAir_Fall", "LiftAir_Fall_Air", "Idle"]
		"Swim":
			return [SWIM_FORWARD, SWIM_IDLE, "Idle"] if state.speed > 0.3 else [SWIM_IDLE, "Idle"]
	return ["Idle"]

## [PKG] The clip played once over a change of move, ahead of the new move's
## own; "" for none.
func oneshot(from: StringName, to: StringName, state: BodyState) -> String:
	if to == &"Death":
		return ""
	if to == &"Slide" or to == &"RampSlide":
		return "Slide_Start"
	if from == &"Slide" or from == &"RampSlide":
		return "" if to == &"Crouch" else "Slide_Exit"
	# Not in PKG: without them a body that ends a slide crouched and then stands
	# snaps from one loop to the other.
	if from == &"Crouch" and to == &"Walking":
		return "Crouch_Exit"
	if from == &"Walking" and to == &"Crouch":
		return "Crouch_Enter"
	# A landing with a direction held runs straight on; the land clip would
	# plant the feet.
	if from in [&"Falling", &"Jump", &"FallUncontrolled", &"Coil", &"DodgeJump"] \
			and to == &"Walking" and not state.pushing:
		return "Jump_Land"
	return ""

## The locomotion family a clip belongs to, whose play rate follows the ground
## speed; "" for any other clip.
func family_of(clip: String) -> String:
	for family: String in FAMILY_REFERENCE:
		if clip == family or clip.begins_with(family + "_"):
			return family
	return ""

## How fast the clip plays. An action carried along a PATH is fitted to the
## move's own clock: the MOVE decides how long a vault takes, never the clip. A
## locomotion loop follows the ground speed so the feet do not slide.
## Everything else plays as authored.
func play_rate(clip: String, clip_seconds: float, looping: bool, state: BodyState, duration: float) -> float:
	if not looping and duration > 0.0 and clip_seconds > 0.0:
		# [PKG] SCRIPTED_FIT_MIN / MAX.
		return clampf(clip_seconds / duration, 0.25, 4.0)
	if clip in DfLeap.NAMES:
		return 0.0
	var family := family_of(clip)
	if family == "" or not looping or clip.ends_with("_Idle"):
		return 1.0
	var reference: float = RUN_REFERENCE * float(FAMILY_REFERENCE[family])
	var floor_rate := 0.25 if family == "Walk" else SPEED_SCALE_MIN
	return clampf(state.speed / reference, floor_rate, SPEED_SCALE_MAX)

## The step round on the spot toward a view that leads on `side` (>0 left).
func turn(side: float) -> String:
	return "Turn90_L" if side > 0.0 else "Turn90_R"

func is_turn(clip: String) -> bool:
	return clip.begins_with("Turn90")

## One-shots a body that starts moving drops at once.
func standing_only(clip: String) -> bool:
	for name in ["Jump_Land", "Turn90", "Crouch_Exit", "Crouch_Enter"]:
		if clip.begins_with(name):
			return true
	return false
