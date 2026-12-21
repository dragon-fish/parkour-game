class_name DfInputSource
extends RefCounted

# dfgk input/input-source.ts: polled once per physics tick; edge-triggered
# fields are true for one poll.

func poll() -> DfMoveInput:
	push_error("DfInputSource.poll() is abstract")
	return DfMoveInput.new()

## Mouse travel the next poll() will hand over, pixels. For posing the view
## between ticks.
func pending_look() -> Vector2:
	return Vector2.ZERO
