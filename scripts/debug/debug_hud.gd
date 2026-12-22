class_name DebugHud
extends CanvasLayer

# Tab-toggled readout of everything needed to judge whether a tuning change
# did what was intended.

## Either player. The full readout below is the ME player's own state; the df
## player gets the rows the shared contract can answer (_contract_rows()).
@export var player: CharacterBody3D

var _label: Label

## Most recent transitions, newest last, as pre-formatted lines. Kept short
## because the point is "what just happened", not a session log -- if a move
## you are hunting has scrolled off, it happened long enough ago that the HUD
## is the wrong tool.
var _transitions: PackedStringArray = PackedStringArray()
var _watching: MoveManager = null
var _clock: float = 0.0

const TRANSITION_LINES := 6

## How much of the readout Tab is currently showing. THREE STATES, not two:
## twenty lines is more than can be read while playing, and the handful that
## are wanted all the time -- where the body is, how fast, what state, how
## much health -- were being scrolled past to reach the ones that answer a
## specific question.
enum Tier { OFF, COMPACT, FULL }

var _tier: int = Tier.OFF

## Whether the readout is up before anything is pressed.
##
## ON WHILE DEVELOPING, off in a shipped build. `-debug` on the command line
## brings it back there, which is the only way to get at it once the editor is
## no longer in the picture. Both argument lists are searched: Godot keeps its
## own flags in one and everything after `--` in the other, and an author
## typing `-debug` should not have to know which.
static func _starts_shown() -> bool:
	if OS.is_debug_build():
		return true
	for arg in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if arg == "-debug" or arg == "--debug":
			return true
	return false

func _ready() -> void:
	_tier = Tier.COMPACT if _starts_shown() else Tier.OFF
	visible = _tier != Tier.OFF
	_label = Label.new()
	_label.position = Vector2(16.0, 16.0)
	_label.add_theme_color_override("font_color", Color(0.9, 1.0, 0.9))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	# The ME overlays read the ME player's probes, clips and moves; the df
	# player has none of them.
	if player != null and not player is Player:
		player.move_changed.connect(_on_move_changed)
		return
	# THE CLIP TUNER IS BUILT HERE, rather than being wired into main.tscn
	# separately: this layer is already the debug surface and already holds a
	# reference to the player, so it costs no scene change and no second export
	# to keep in step.
	#
	# AS A SIBLING, NOT A CHILD. It is a CanvasLayer of its own, and nesting it
	# under this one would hand it this layer's visibility -- so Tab, which
	# hides the readout, would take the tuner's own display with it. Deferred
	# because a parent is not accepting children while its own _ready() runs.
	var tuner := ClipOffsetTuner.new()
	tuner.name = "ClipOffsetTuner"
	tuner.player = player
	get_parent().add_child.call_deferred(tuner)
	# And the capsule outline, on the same terms and for the same reason: a
	# question about the collision shape cannot be answered by looking at the
	# model, because the two deliberately do not move together.
	var capsule := CapsuleDebug.new()
	capsule.name = "CapsuleDebug"
	capsule.player = player
	get_parent().add_child.call_deferred(capsule)
	# And the path a scripted move is following, against the one the body took
	# -- see ScriptedPathDebug's own header for why a curve has to be drawn
	# rather than described.
	var path := ScriptedPathDebug.new()
	path.name = "ScriptedPathDebug"
	path.player = player
	get_parent().add_child.call_deferred(path)
	# And the level's triggers, air walls and interest lines (F3): none of them
	# has a picture of its own.
	var triggers := TriggerDebug.new()
	triggers.name = "TriggerDebug"
	get_parent().add_child.call_deferred(triggers)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_TAB:
			set_tier((_tier + 1) % Tier.size())

## Opens the HUD at a chosen tier, for a scene that wants it up before anyone
## has pressed anything -- and for one where nobody CAN: a scene whose own
## panel has focusable fields never sees Tab, because the GUI takes it for
## focus traversal long before _unhandled_input().
func set_tier(tier: int) -> void:
	_tier = clampi(tier, 0, Tier.size() - 1)
	visible = _tier != Tier.OFF

## The tier showing now (Tier).
func current_tier() -> int:
	return _tier

## The rows the compact tier keeps: what the body is doing, where it is, and
## what is about to kill it. Everything else answers a SPECIFIC question --
## why will this shimmy not go, where is the model root -- and is worth
## scrolling to rather than worth reading past.
##
## Matched on the row's own label rather than by index, so reordering the list
## above cannot silently change which rows survive. The two key-legend lines
## are kept in both tiers: a readout that hides how to use the keys is not a
## smaller readout, it is a worse one.
const COMPACT_ROWS := ["build ", "scene ", "move ", "at ", "speed ", "grounded ", "health ",
	"energy ", "fps ", "packages ", "kismet ", "Tab HUD", "Esc release"]

func _worth_reading_while_playing(row: String) -> bool:
	for prefix in COMPACT_ROWS:
		if row.begins_with(prefix):
			return true
	return false

## Subscribed lazily rather than in _ready(): move_manager does not exist
## until Player.setup() runs, and the arena builds the HUD alongside the
## player rather than after it.
func _watch(manager: MoveManager) -> void:
	if _watching == manager:
		return
	if _watching != null and _watching.move_changed.is_connected(_on_move_changed):
		_watching.move_changed.disconnect(_on_move_changed)
	_watching = manager
	manager.move_changed.connect(_on_move_changed)

func _on_move_changed(from: StringName, to: StringName) -> void:
	# A restart reports an empty `from` (MoveManager.start()), which would
	# print as a bare arrow.
	var origin: String = String(from) if from != &"" else "(start)"
	_transitions.append("%6.2f  %s -> %s" % [_clock, origin, String(to)])
	while _transitions.size() > TRANSITION_LINES:
		_transitions.remove_at(0)

func _process(delta: float) -> void:
	_clock += delta
	if not visible or player == null:
		return
	if not player is Player:
		_label.text = "\n".join(_contract_rows())
		return
	if player.move_manager == null:
		return
	_watch(player.move_manager)
	var pos := player.global_position
	var rows: Array = [
		# Which scene this is: a debug level and a chapter section look alike
		# from inside, and the answer is the file.
		"build      %s" % BuildStamp.text(),
		"scene      %s" % _scene_name(),
		# "move", not "state": this has shown the active MOVE's name since the
		# Move/MoveManager rework -- MoveManager.current_name IS a move name
		# (Walking / Falling / WallRun / Grab / SpeedVault / Slide), and there
		# is no separate state machine left for it to be reporting.
		"move       %s" % player.move_manager.current_name,
		"scripted   %s" % _scripted_line(),
		"zip        %s" % _zip_line(),
		"swing      %s" % _swing_line(),
		"balance    %s" % _balance_line(),
		"speed      h %.2f  v %.2f m/s"
			% [player.horizontal_speed(), player.velocity.y],
		# ABSOLUTE, world-space: the body's own facing and the eye's own pitch,
		# with no constraint arithmetic in between. The `look` line below is
		# all relative to whatever centre a clamp declared, so when the two
		# disagree it is the clamp's own reference that is wrong.
		"at         (%.1f, %.1f, %.1f)  yaw %+.0f  pitch %+.0f" % [pos.x, pos.y, pos.z,
			rad_to_deg(player.rotation.y),
			rad_to_deg(player.camera_rig.rotation.x) if player.camera_rig != null else 0.0],
		"grounded   %s" % ("yes" if player.grounded else "no"),
		# HOW MUCH HIGHER THAN THE CAPSULE THE EYE SITS is answered here as
		# numbers rather than by measuring a screenshot, and both are quoted
		# above the SOLES -- which stay put whatever the capsule does, since a
		# fold only moves the collision shape's top, never its bottom. A span
		# of 0.00-0.90 is a body folded to half height, whether that is a
		# crouch or a mid-vault tuck; 0.00-1.80 is standing.
		"eye        %.2f m above soles   (capsule spans %.2f - %.2f)"
			% [_eye_above_soles(), _capsule_span().x, _capsule_span().y],
		# THREE PATHS OUT OF A FOLD, and only one drops the model: a vault that
		# drives through to Walking drops the model, while one that exits into
		# Falling -- and a grab-up -- do not, with the capsule looking right in
		# all three. The drop is DERIVED from the capsule, so it can read zero
		# while the fold is declared, and no amount of looking at the body says
		# which. This line is the difference between the two.
		"fold       %s  drop %.2f m" % ["declared" if player.body_folded() else "off",
			player.body_fold_drop()],
		# WHERE THE MODEL'S ROOT IS, against where the mount alone would put it.
		# The eye line above reports the HEAD BONE, which is this plus the pose
		# -- and a vault's pose can raise the head half a metre by itself. When
		# the two disagree it is the pose, and no amount of moving the root
		# fixes a pose.
		# `lift` is what the root is pushed DOWN by to cancel the clip raising
		# the hips, and `cancel` is the FRACTION of that rise currently being
		# taken off. Only the pair says whether the cancellation is keeping up:
		# a cancel below 1 leaves the difference in the root, which is the
		# body riding above its own path, and lift alone cannot show it.
		"model      y %+.2f  (mount %+.2f  fold %.2f  lift %.2f  cancel %.2f  clip %+.2f)"
			% [player.body_root_debug()["y"], player.body_root_debug()["mount_y"],
			player.body_root_debug()["drop"], player.body_root_debug()["lift"],
			player.body_root_debug()["lift_cancel"],
			player.body_root_debug()["clip_y"]],
		"capsule    %.2f / %.2f m%s" % [player.current_capsule_height(),
			player.standing_height(),
			"  FOLDED" if player.current_capsule_height() < player.standing_height() - 0.01 else ""],
		"last land  %.2f m/s" % player.last_landing_speed,
		"health     %s" % _health_line(),
		# The ported acceleration's own state: SpeedSprintEnergy (speed above
		# the base velocity, rewritten every sprint tick) and what the AccelCurve
		# pushes with at the current speed. A speed far below what the curve
		# allows means a turn penalty or the physics, not the curve, is holding
		# the body back.
		"energy     %.2f  -> accel %.2f m/s^2" % [player.sprint_energy,
			PawnAcceleration.eval_linear(player._acceleration_params().accel_curve,
				player.horizontal_speed())],
		"wall side  %s" % _wall_side_text(),
		"wall ahead %s" % _wall_ahead_text(),
		"look       %s" % _look_text(),
		"step grace %s" % ("open" if player.in_step_grace() else "-"),
		# Only while hanging, where it is the only thing that can explain a
		# shimmy that will not go: four different refusals, one identical
		# nothing happening.
		"shimmy     %s" % _shimmy_text(),
		"fps        %d" % Engine.get_frames_per_second(),
		# COMMENTED OUT, not deleted, because step decisions are stable enough
		# right now that the readout is not needed. It is the readout that
		# settled how a body climbs a plank, and the day it is wrong again it
		# is two lines away rather than a rewrite.
		#"step decisions",
		#"\n".join(player.step_decisions) if not player.step_decisions.is_empty()
		#	else "  (none yet)",
		"transitions",
		"
".join(_transitions) if not _transitions.is_empty() else "  (none yet)",
		"",
		# F9 (clip offset tuner) and F11 (shimmy probes) dropped as keys once the
		# F1 panel's Debug page grew checkboxes for every overlay -- F11 in
		# particular collided with player.gd's own use of it for mouse
		# recapture, which is the fix, not a coincidence.
		"Tab HUD  F3 triggers  F10 capsule  F12 path  R reset  K die  T noclip  F2/PgUp/PgDn checkpoint%s" 			% ("  [ON]" if player.noclip else ""),
		"Esc release mouse  click to return" 			+ ("   noclip: WASD fly  Space up  Shift down" if player.noclip else ""),
	]
	# Only in a level that streams: which of the original's packages are in it,
	# and what last changed that. A stretch that is missing or in the way is
	# answered here before anywhere else.
	var presence := get_tree().get_first_node_in_group(PackagePresence.GROUP) as PackagePresence
	if presence != null:
		rows.insert(rows.find("transitions"), "packages   %d / %d  last %s" % [
			presence.present_count(), presence.managed.size(),
			presence.last_source if presence.last_source != "" else "-"])
	# ...and the original's script running it: how much of it is waiting on
	# something, and how many kinds of node it has had to wave through.
	var kismet := get_tree().get_first_node_in_group(KismetRunner.GROUP) as KismetRunner
	if kismet != null:
		rows.insert(rows.find("transitions"), "kismet     %s" % kismet.status_line())
	if _tier == Tier.COMPACT:
		rows = rows.filter(_worth_reading_while_playing)
	_label.text = "
".join(rows)

## The df player's readout: the rows the shared contract can answer.
func _contract_rows() -> Array:
	var pos := player.global_position
	var rows: Array = [
		"build      %s" % BuildStamp.text(),
		"scene      %s" % _scene_name(),
		"model      df",
		"move       %s" % player.current_move_name(),
		"speed      h %.2f  v %.2f m/s" % [player.horizontal_speed(), player.velocity.y],
		"at         (%.1f, %.1f, %.1f)  yaw %+.0f" % [pos.x, pos.y, pos.z,
			rad_to_deg(player.rotation.y)],
		"grounded   %s" % ("yes" if player.grounded else "no"),
		"health     %.0f" % player.current_hp(),
		"fps        %d" % Engine.get_frames_per_second(),
		"transitions",
		"\n".join(_transitions) if not _transitions.is_empty() else "  (none yet)",
		"",
		"Tab HUD  R reset  K die  T noclip  F2/PgUp/PgDn checkpoint%s" \
			% ("  [ON]" if player.noclip else ""),
		"Esc release mouse  click to return",
	]
	if _tier == Tier.COMPACT:
		rows = rows.filter(_worth_reading_while_playing)
	return rows

func _scene_name() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return "-"
	return scene.scene_file_path.get_file() if scene.scene_file_path != "" else String(scene.name)

## What the forward wall probe sees, in the same words the markers use colour
## for: whether there is a wall, whether it is tall enough to kick up, how
## square the approach is against the 33 degree threshold, and what the current
## run-up would buy in height. The markers answer "where"; this answers "by how
## much", which is the half you cannot read off a coloured ball.
func _wall_ahead_text() -> String:
	if player.probes == null:
		return "-"
	var heading: Vector3 = player.approach_direction()
	if heading == Vector3.ZERO:
		return "-"
	var hit: Dictionary = player.probes.wall_ahead_query(heading)
	if not hit.get("valid", false):
		return "-"
	var cfg: WallClimbConfig = player.config.wall_climb
	var verdict := "climb"
	if not bool(hit["tall_enough"]):
		verdict = "too short"
	elif float(hit["incidence"]) > cfg.wall_climbing_vertical_start_angle:
		verdict = "too oblique"
	var angle: float = rad_to_deg(float(hit["incidence"]))
	var allowed: float = rad_to_deg(cfg.wall_climbing_vertical_start_angle)
	# What the climb would rise if the wall were touched now: the run-up and
	# the vertical speed buy it (AddOnHeight).
	var rise: float = WallClimbMove.add_on_height(player.horizontal_speed() - player.config.pawn.jump_add_xy,
		player.velocity.y, cfg, player.config.pawn)
	return "%-11s %4.1f deg of %.0f   +%.2f m" % [verdict, angle, allowed, rise]

## Yaw relative to the constraint's own centre, and the pitch floor in force --
## the two numbers that say whether a clamp is doing what it was asked to.
func _look_text() -> String:
	if player.camera_rig == null:
		return "-"
	var d: Dictionary = player.camera_rig.look_debug()
	if not d["constrained"]:
		return "free  pitch %+.0f" % rad_to_deg(d["pitch"])
	return "yaw %+.0f  floor %+.0f  pitch %+.0f" % [rad_to_deg(d["relative_yaw"]), 		rad_to_deg(d["pitch_floor"]), rad_to_deg(d["pitch"])]

## The first-person eye, measured from the soles. The rig's own origin IS that
## eye -- the Camera3D child is what pulls back for third person -- so this
## reads the same in both views.
func _eye_above_soles() -> float:
	var soles: float = player.global_position.y - player.standing_height() * 0.5
	if player.camera_rig != null:
		return player.camera_rig.global_position.y - soles
	return player.config.camera.eye_height + player.standing_height() * 0.5

## Where the collision capsule starts and ends, from the soles. The BOTTOM is
## always pinned to the soles -- set_capsule_height() (player.gd) resizes from
## the top only, never the bottom -- so a span whose low end is not ~0.00 is a
## bug in itself. 0.00 to 0.90 is a body folded to half height, whether that is
## a crouch or a mid-vault tuck; 0.00 to 1.80 is standing.
func _capsule_span() -> Vector2:
	var shape_node := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		return Vector2.ZERO
	var capsule := shape_node.shape as BoxShape3D
	if capsule == null:
		return Vector2.ZERO
	var soles: float = player.global_position.y - player.standing_height() * 0.5
	var centre: float = shape_node.global_position.y - soles
	return Vector2(centre - capsule.size.y * 0.5, centre + capsule.size.y * 0.5)

func _wall_side_text() -> String:
	match player.wall_side:
		-1: return "left"
		1: return "right"
		_: return "none"

## What the shimmy last decided, or "-" when nothing is hanging.
func _shimmy_text() -> String:
	if player == null or player.move_manager == null:
		return "-"
	if player.move_manager.current_name != Move.GRAB:
		return "-"
	var grab = player.move_manager.move_for(Move.GRAB)
	if grab == null or not grab.has_method("shimmy_report"):
		return "-"
	return grab.shimmy_report()

## What the running scripted path is, or "-" when none is.
##
## A WALL PRODUCING A STRAIGHT SCRIPTED PATH HAD NO ANSWER FOR WHICH MOVE WAS
## DOING IT. The move name was there, but a move can drive the body several
## ways -- and the shape is decided by two numbers that were only visible in
## the source. Reproducing a suspect wall in the lab measures a curve for
## THAT wall, which is a different path than the one seen in the level, so no
## amount of guessing from the lab alone would have found it.
##
## The lead is what says whether it can be a straight line at all: 0 is a
## symmetric bump, above 0 is the bezier. An arc of 0 with a lead of 0 IS the
## straight line, and now it says so.
## Everything the health layer does that is otherwise invisible: the bar, the
## wait standing in front of regeneration, and what took the last bite.
##
## THE WAIT IS THE PART WORTH SHOWING. Five seconds of nothing happening looks
## exactly like a system that is not running, and the climb after it is only
## two seconds wide -- so without a countdown here the only way to tell the
## difference is to die.
func _health_line() -> String:
	var h: Health = player.health
	if h == null:
		return "-"
	var pawn: PawnConfig = player.config.pawn
	var phase: String
	if h.is_dead():
		phase = "DEAD"
	elif h.hp >= pawn.max_health:
		phase = "full"
	elif h.seconds_until_regen() > 0.0:
		phase = "regen in %.1fs" % h.seconds_until_regen()
	else:
		phase = "regen +%.0f/s" % pawn.health_regen_rate
	return "%.1f / %.0f  %s  last %s" % [h.hp, pawn.max_health, phase,
		Health.Cause.keys()[h.last_cause]]

func _scripted_line() -> String:
	if player == null or player.move_manager == null:
		return "-"
	var move = player.move_manager.move_for(player.move_manager.current_name)
	if move == null or not move.has_method("path_debug"):
		return "-"
	var path: Dictionary = move.path_debug()
	if path.is_empty():
		return "-"
	var arc: float = float(path.get("arc", 0.0))
	var lead: float = float(path.get("lead", 0.0))
	var shape := "STRAIGHT"
	if lead > 0.0:
		shape = "bezier"
	elif arc > 0.001:
		shape = "arc"
	return "%s  %s  arc %.2f  lead %.2f  %.0f%%" % [
		player.move_manager.current_name, shape, arc, lead,
		float(path.get("progress", 0.0)) * 100.0]

## The ride, or "-" when not on a cable: where along the cable's points, how
## fast (the owner reads km/h off the original's HUD), and the acceleration.
func _zip_line() -> String:
	if player == null or player.move_manager == null \
			or player.move_manager.current_name != Move.ZIPLINE:
		return "-"
	var zip: ZiplineMove = player.move_manager.move_for(Move.ZIPLINE)
	if zip == null or zip.line() == null:
		return "-"
	return "point %.1f   %.2f m/s (%.0f km/h)   a %.1f" % [
		zip.current_param_on_curve, zip.ride_speed(), zip.ride_speed() * 3.6,
		player.acceleration.length()]

## The pendulum, or "-" when not hanging: angle, angular velocity, and whether
## a jump now would leave (JumpAngle above -pi/4).
func _swing_line() -> String:
	if player == null or player.move_manager == null \
			or player.move_manager.current_name != Move.SWING:
		return "-"
	var move: SwingMove = player.move_manager.move_for(Move.SWING)
	if move == null:
		return "-"
	var jump_angle: float = minf(PI / 2.0, move.swing_angle - move.cfg.swing_angle_timing_offset)
	return "a %+.0f deg  w %+.2f rad/s  %s" % [
		rad_to_deg(move.swing_angle), move.swing_velocity,
		"JUMP OPEN" if jump_angle > -PI / 4.0 else "closed"]

## The balance factor and the time spent at the stop, or "-" when not on the
## beam: the numbers the camera roll only hints at.
func _balance_line() -> String:
	if player == null or player.move_manager == null \
			or player.move_manager.current_name != Move.BALANCE:
		return "-"
	var move: BalanceMove = player.move_manager.move_for(Move.BALANCE)
	if move == null:
		return "-"
	return "factor %+.3f  danger %s  counter %.2f" % [
		move.balance_factor, "yes" if move.is_in_danger_mode else "no", move.counter_timer]
