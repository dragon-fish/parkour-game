class_name DfCue
extends RefCounted

# What the player is told about the body's state, as a meaning and never as a
# picture. A move names its own (DfMove.cue); DfCrosshair adds what is not a
# move's to know, picks one and decides how it looks.
#
# IN ORDER OF PRIORITY: of several at once the last named here wins.

enum Kind {
	## Nothing to say.
	NONE,
	## On a beam, with a lean to correct (DfMovePose.lean).
	BALANCING,
	## Kept low, for as long as it lasts.
	DOWN,
	## Going up, or a jump from here goes straight ahead.
	UP,
	## A jump pressed now pushes off a wall (DfMovePose.kick).
	PUSH_OFF,
	## Asked to climb where there is no room to.
	NO_ROOM_ABOVE,
	## Going right over, the view with it (DfMovePose.spin).
	ROLLING,
	## Something to use is aimed at.
	AIMING,
	## A scene or an interaction has the player.
	HELD,
	## Hurt, and reading no input. DO NOT name it for a move that still answers to
	## a key, such as lying on the back, which waits for one to get up.
	HELPLESS,
}
