class_name KickTarget
extends StaticBody3D
## What a kick has to land on to open one of the original's doors.
##
## [ME:CONFIRMED] a door opens on the TakeDamage of a hidden InterpActor standing
## in front of it, bInteractable with BlockNonZeroExtent off: a trace stops on it,
## a body walks through it. Which side a door can be kicked from is nothing but
## where that actor stands. DO NOT stand a touch zone in for it: a cylinder has no
## side, and doors opened from behind, or at a brush in passing and shut again
## before anyone was through, leaving the player locked out.

signal kicked

## Seen by rays, which look at every layer; no body moves against it.
const LAYER := 1 << 22


func _init() -> void:
	name = "KickTarget"
	collision_layer = LAYER
	collision_mask = 0
	add_to_group(BargeMove.INTERACTABLE_GROUP)
	set_meta(BargeMove.BARGE_DAMAGE_META, self)


## The shape of the actor's own mesh, where it is drawn.
func take_shape_of(picture: MeshInstance3D) -> void:
	var shapes: Array = picture.mesh.get_meta("simple_shapes", [])
	if shapes.is_empty():
		shapes = [picture.mesh.create_convex_shape()]
	for shape: Shape3D in shapes:
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.transform = picture.transform
		add_child(collision)


## A barge's damage: see BargeMove.hit_object().
func take_barge_damage(_velocity: Vector3) -> void:
	kicked.emit()
