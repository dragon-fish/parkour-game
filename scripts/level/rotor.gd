class_name Rotor
extends MeshInstance3D

# The blurred disc a helicopter's rotor is drawn as, turning about its hub.
#
# A child of the helicopter's picture: it is flown, shown and hidden with it.
# The original turns the disc's texture by the clock instead (its material's
# Rotator). DO NOT go back to that with a shader: TIME runs on while the level
# is paused.

## The axis through the hub, in the helicopter's space, unit length.
@export var axis: Vector3 = Vector3.UP
## Radians a second, right-handed about `axis`. The original's disc carries
## four blade smears and turns slowly, 2 or 3 radians a second: turned as fast
## as a real rotor they alias into a flicker.
@export var speed: float = 2.0

var _angle := 0.0


func _ready() -> void:
	set_process(is_visible_in_tree())


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		set_process(is_visible_in_tree())


func _process(delta: float) -> void:
	_angle = fposmod(_angle + speed * delta, TAU)
	basis = Basis(axis, _angle)
