class_name DfAffordances
extends RefCounted

# dfgk moves/affordances.ts: the order in which moves are offered the body.
# This file is the ONE place that order is written; a move never asks about
# another move by naming its class, it asks through these lists and each move
# listed answers for itself in its own offer().
#
# The order is load-bearing and is PKG's. DO NOT reorder to suit one move: where
# two affordances fit the same geometry (a top between 1.8 and 1.92 m is both a
# vault and a grab) the order is what decides.
#
# EVERY ENTRY STAYS, registered or not. A move that is not in the character's
# movement set is simply not asked (DfMoveMachine.offer), exactly as in dfgk
# when a set leaves it out, so a move ported later starts being offered the
# moment its line goes into DfMoveRegistry, at the place this table gives it.

## PKG: what an airborne move looks for, first to last, each behind the flag of
## the move that is asking (airborne_move.gd probe_transition): {flag, move},
## the flag a DfMoveConfig field.
##
## PKG gates the catch on Grab's cooldown, not IntoGrab's; IntoGrab's offer()
## asks can_enter(GRAB) itself.
static func airborne_order() -> Array:
	return [
		{flag = &"check_for_wall_climb", move = MoveNames.WALL_CLIMB},
		{flag = &"check_for_wall_run", move = MoveNames.WALL_RUN},
		{flag = &"check_for_vault_over", move = MoveNames.SPEED_VAULT},
		{flag = &"check_for_grab", move = MoveNames.INTO_GRAB},
	]

## PKG: asked before airborne_order() by a move with check_for_coil: a tuck
## suppresses vaults and grabs.
static func coil_order() -> Array:
	return [MoveNames.COIL]

## PKG: what Walking offers the body to, first to last (walking_move.gd). The
## jump press goes to the dodge, then the springboard, then the plain jump; the
## crouch press to the slide, then the crouch. Each spends the press itself, as
## the LAST thing it checks, so a press a move refuses is still there for the
## next. The dodge before the springboard is ME's order, not dfgk's: a strafe
## key held says which way, and the board is only what happens to be ahead.
static func ground_order() -> Array:
	return [MoveNames.DODGE_JUMP, MoveNames.SPRING_BOARD, MoveNames.JUMP, MoveNames.SLIDE, MoveNames.CROUCH]
