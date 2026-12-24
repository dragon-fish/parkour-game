class_name PlayerContract
extends RefCounted

# THE ONE SURFACE code outside the players may use. Levels, volumes, UI,
# cutscenes and debug overlays talk to whichever player the level holds --
# the ME player (scenes/player/player.tscn, scripts/player/player.gd) or the
# df player (scenes/player_df/player_df.tscn, scripts/player_df/player_df.gd)
# -- through the members listed below and nothing else.
#
# DUCK-TYPED, NOT A BASE CLASS. The ME player is frozen; it implements this
# through thin adapter methods in player.gd's "shared player contract"
# section, and its class hierarchy stays as it is. A base class would have had
# to take over declarations Player already makes (died, health, ...), which is
# a change to the ME player rather than an adapter on it.
#
# HOLD A PLAYER AS CharacterBody3D. Both roots are one, so a typed export of
# CharacterBody3D accepts either; an export typed Player is ME-ONLY by
# declaration, and PlayerSwap leaves it null when the df player is swapped in.
# That is how a system out of the df player's scope (the tutorial, the ME
# debug overlays) turns itself off: it already null-guards its player.
#
# tests/test_player_contract.gd checks that both players answer every name in
# METHODS, SIGNALS and PROPERTIES. Add a member here and to both players, or
# that test fails.
#
# ---------------------------------------------------------------------------
# Body (CharacterBody3D natives, used directly)
#   global_position, global_transform, rotation, velocity, collision_layer,
#   collision_mask, get_rid(), set_physics_process(), visible
#   THE ORIGIN IS THE BODY'S CENTRE standing (half the standing height above
#   the soles). Spawn points, checkpoints and teleports all hand over a body
#   centre; a player whose origin sat at its feet would spawn half in the floor.
#   grounded: bool                  on the ground this tick
#   standing_height() -> float      collider height standing, metres
#   current_capsule_height() -> float   collider height now (crouched, folded)
#   horizontal_speed() -> float     |velocity.xz|
#
# Moves
#   signal move_changed(from: StringName, to: StringName)
#   current_move_name() -> StringName   a MoveNames value, &"" before setup
#   reset_to_walking()              restart the move layer standing in Walking
#   current_move_holds_world_path() -> bool   the move follows a path fixed in
#                                   world space (a zipline, a vault arc); a
#                                   level must not shift the body under it
#
# Level lifecycle (Arena)
#   setup_for_level(me_config: MovementConfig)  once, from Arena._ready().
#                                   me_config is the level's ME preset; a
#                                   player that does not run ME rules ignores it
#   respawn_reset()                 after a respawn teleport: per-life state,
#                                   statuses, health, camera, then Walking
#   reset_fall_height(world_y)      forget the height a fall is measured from
#   stop_ragdoll()                  hand the body back from a ragdoll; no-op
#                                   when none simulates
#   body_world_position() -> Vector3    where the visible body is: a simulating
#                                   ragdoll's hips, otherwise global_position
#   set_third_person(on: bool)      the viewing preference, not a pin
#   set_dying(dying: bool)          a death presentation has the body
#   noclip: bool, toggle_noclip()
#
# Input
#   lock_input(), unlock_input(), is_input_locked() -> bool
#   is_acting() -> bool             a move key reached the body this tick: moving,
#                                   or a fresh jump, crouch or turn. Looking is not
#
# Health and death
#   signal died                     health reached zero
#   signal died_from_fall           a fall past the survivable height
#   current_hp() -> float, reset_health()
#   take_damage(amount: float, cause: int, impulse := Vector3.ZERO) -> bool
#                                   true on the killing blow. cause is one of
#                                   CAUSE_* below. impulse is the blow's
#                                   world-space push, for a player that shows it
#   die_in_volume()                 a lethal volume
#   touch_fall_height_volume(fall_height_y: float)
#
# Checkpoints
#   active_checkpoint: Checkpoint   last touched; survives deaths
#   touch_checkpoint(checkpoint)    ALSO THE DUCK TEST every volume uses to
#                                   tell the player from anything else
#
# Camera and screen
#   get_camera() -> Camera3D
#   eye_height() -> float           eye above the body origin, metres
#   base_fov() -> float             degrees
#   ambient_cold_strength() -> float    0..1, the level's cold ambient tint
#   first_person_body_layers() -> int   render layers the body is on only in
#   third_person_body_layers() -> int   one view or the other (mirrors, shadows)
#   add_camera_shake(amplitude: float, frequency: float, hold: float)
#   apply_settings(settings: Dictionary)   a SettingsStore blob: sensitivity, FOV
#   screen_effects: ScreenEffects, toast: Toast, subtitle: Subtitle (or null)
#
# Body presentation
#   body_profile: BodyProfile       the profile the scene named, or null
#   adopt_body_profile(profile: BodyProfile)
#   body_visual_root() -> Node3D    what a level may repaint (SilhouetteBody)
#   begin_direct_body_animation() -> AnimationPlayer   a cutscene takes the
#   end_direct_body_animation()     skeleton; null when there is no body
#
# OPTIONAL, duck-tested with has_method() by their callers, so a player
# without the system simply is not affected by it:
#   apply_status(), remove_status(), pain_pop()   ModifierVolume statuses
#   enter_interest_line(), exit_interest_line()   InterestLine
#   use_trigger(zone) -> bool                     UseZone
#   stand_as_walking()                            a lift ride's start
#   strike(amount, cause, forces, pose), pose()   the df arena's impact lab (df only)
# ---------------------------------------------------------------------------

## Joined by the df player. The ME player is found through its level
## (Arena.player) instead, and joins nothing.
const GROUP := &"player"

const MODEL_ME := &"me"
const MODEL_DF := &"df"

## take_damage() causes. THE SAME VALUES AS Health.Cause (scripts/player/
## health.gd), which the ME player passes straight through; the contract test
## holds the two together.
const CAUSE_FALL := 0
const CAUSE_HARD_LANDING := 1
const CAUSE_HAZARD := 2
const CAUSE_VOLUME := 3

const METHODS: Array[StringName] = [
	&"standing_height", &"current_capsule_height", &"horizontal_speed",
	&"current_move_name", &"reset_to_walking", &"current_move_holds_world_path",
	&"setup_for_level", &"respawn_reset", &"reset_fall_height", &"stop_ragdoll",
	&"body_world_position", &"set_third_person", &"set_dying", &"toggle_noclip",
	&"lock_input", &"unlock_input", &"is_input_locked", &"is_acting",
	&"current_hp", &"reset_health", &"take_damage", &"die_in_volume",
	&"touch_fall_height_volume", &"touch_checkpoint",
	&"get_camera", &"eye_height", &"base_fov", &"ambient_cold_strength",
	&"first_person_body_layers", &"third_person_body_layers", &"add_camera_shake",
	&"apply_settings", &"adopt_body_profile", &"body_visual_root",
	&"begin_direct_body_animation", &"end_direct_body_animation",
]

const SIGNALS: Array[StringName] = [&"move_changed", &"died", &"died_from_fall"]

const PROPERTIES: Array[StringName] = [
	&"grounded", &"noclip", &"active_checkpoint", &"screen_effects", &"toast",
	&"subtitle", &"body_profile",
]

## Whether `node` is a player of either kind. The same test every volume
## makes, so this and the volumes can never disagree.
static func is_player(node: Object) -> bool:
	return node is CharacterBody3D and node.has_method(&"touch_checkpoint")

## Whether `node` is one of the two players, not merely something a volume
## would take for one. Tests stand in for the player with bare bodies that
## answer touch_checkpoint() alone; a search for THE player must skip those.
static func is_full_player(node: Object) -> bool:
	return is_player(node) and node.has_method(&"setup_for_level")

## The first player at or under `root`, or null.
static func find_in(root: Node) -> CharacterBody3D:
	if root == null:
		return null
	if is_full_player(root):
		return root as CharacterBody3D
	for node in root.find_children("*", "CharacterBody3D", true, false):
		if is_full_player(node):
			return node as CharacterBody3D
	return null
