class_name MoveNames
extends RefCounted

# The move names a player REPORTS through PlayerContract.current_move_name()
# and the move_changed signal. Code outside the players compares against
# these, never against either player's own move constants.
#
# THE VALUES ARE BOTH PLAYERS' OWN NAMES, so neither has to translate. The ME
# player reports Move.* (scripts/player/moves/move.gd); the df player reports
# dfgk's names (packages/parkour/src/moves/move.ts and mods/lines). Where the
# two have the same move they already use the same string, and
# tests/test_player_contract.gd holds the ME half of that to Move.*. DO NOT
# rename a value here to tidy it: a mismatch makes every external comparison
# silently false for one of the two players.
#
# A name only one player has is listed anyway. Comparing against it is
# harmless for the other: that player simply never reports it.

const WALKING: StringName = &"Walking"
const JUMP: StringName = &"Jump"
const FALLING: StringName = &"Falling"
const COIL: StringName = &"Coil"
const LANDING: StringName = &"Landing"
const SOFT_LANDING: StringName = &"SoftLanding"
const FALL_UNCONTROLLED: StringName = &"FallUncontrolled"
const LAY_ON_GROUND: StringName = &"LayOnGround"
const SKILL_ROLL: StringName = &"SkillRoll"
const CROUCH: StringName = &"Crouch"
const SLIDE: StringName = &"Slide"
const RAMP_SLIDE: StringName = &"RampSlide"
const WALL_CLIMB: StringName = &"WallClimb"
const WALL_RUN: StringName = &"WallRun"
const SPEED_VAULT: StringName = &"SpeedVault"
const INTO_GRAB: StringName = &"IntoGrab"
const GRAB: StringName = &"Grab"
const DODGE_JUMP: StringName = &"DodgeJump"
const SPRING_BOARD: StringName = &"SpringBoard"
const TURN_180: StringName = &"Turn180"
const BALANCE: StringName = &"Balance"
const LEDGE_WALK: StringName = &"LedgeWalk"
const SWING: StringName = &"Swing"
const ZIPLINE: StringName = &"Zipline"
const STUMBLE: StringName = &"Stumble"
const GRAB_TRANSFER: StringName = &"GrabTransfer"

## df only: dfgk's lines mod has one ladder move. The ME player's ladder is
## Move.INTO_CLIMB then Move.CLIMB.
const LADDER: StringName = &"Ladder"

## Every name above that the ME player also has, for the contract test.
const SHARED_WITH_ME: Array[StringName] = [
	WALKING, JUMP, FALLING, COIL, LANDING, SOFT_LANDING, FALL_UNCONTROLLED,
	LAY_ON_GROUND, SKILL_ROLL, CROUCH, SLIDE, RAMP_SLIDE, WALL_CLIMB, WALL_RUN,
	SPEED_VAULT, INTO_GRAB, GRAB, DODGE_JUMP, SPRING_BOARD, TURN_180, BALANCE,
	LEDGE_WALK, SWING, ZIPLINE, STUMBLE, GRAB_TRANSFER,
]
