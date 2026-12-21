class_name DfMoveRegistry
extends RefCounted

# dfgk moves/registry.ts: one actor's capabilities and the order of offers
# within each simulation phase. A movement set is
#   {moves: Array[GDScript], transitions: {ground: Array, tuck: Array, airborne: Array}}
# where each move script takes the character in its constructor.
#
# Adding a move is its file and its line in parkour(). The order tables live in
# DfAffordances and already name every move dfgk has; an unregistered one is
# not asked.

## dfgk PARKOUR: the package as it comes.
static func parkour() -> Dictionary:
	return {
		moves = [
			DfWalkingMove, DfFallingMove, DfJumpMove, DfCrouchMove, DfCoilMove,
			DfSlideMove, DfLandingMove, DfSoftLandingMove, DfFallUncontrolledMove,
			DfLayOnGroundMove, DfSkillRollMove, DfRampSlideMove,
			# Ported in later tasks, in dfgk's order:
			# DfWallClimbMove, DfWallRunMove, DfSpeedVaultMove, DfIntoGrabMove,
			# DfGrabMove, DfDodgeJumpMove, DfSpringBoardMove, DfTurn180Move,
		],
		transitions = transitions(),
	}

static func transitions() -> Dictionary:
	return {
		ground = DfAffordances.ground_order(),
		tuck = DfAffordances.coil_order(),
		airborne = DfAffordances.airborne_order(),
	}

## A set with `moves` and nothing else, in the package's order of offers.
static func only(moves: Array) -> Dictionary:
	return {moves = moves, transitions = transitions()}
