class_name DfDamageZone
extends Area3D

# dfgk's damage zone (TriggerZone.damage / interval): `damage` on entry, and
# again every `interval` seconds while the body stays inside. Zero interval
# hurts once per entry. The clock is the body's own, counted from its entry.
#
# Duck-typed on take_damage(amount, cause), the same stance as DeathVolume.

@export var damage: float = 0.0
@export var interval: float = 0.0

var _inside: Dictionary = {}

func _ready() -> void:
	# Only the body, never the level it stands in -- see Arena.PLAYER_LAYER.
	collision_mask = Arena.PLAYER_LAYER
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

func _on_body_entered(body: Node3D) -> void:
	if not body.has_method("take_damage"):
		return
	body.take_damage(damage, Health.Cause.VOLUME)
	if interval > 0.0:
		_inside[body] = interval

func _on_body_exited(body: Node3D) -> void:
	_inside.erase(body)

func _physics_process(delta: float) -> void:
	for body: Node3D in _inside.keys():
		if not is_instance_valid(body):
			_inside.erase(body)
			continue
		var left: float = float(_inside[body]) - delta
		while left <= 0.0:
			body.take_damage(damage, Health.Cause.VOLUME)
			left += interval
		_inside[body] = left
