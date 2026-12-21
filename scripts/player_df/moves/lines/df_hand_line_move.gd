class_name DfHandLineMove
extends DfAlongLineMove

# dfgk mods/lines/index.ts HandLine: a line hung from by the hands, caught at
# grip_height above the feet: a swing bar or a cable.

func _init(p_character, p_paths: Array) -> void:
	super(p_character, p_paths)
	group = HANDS

func _contact() -> Vector3:
	var hand: Vector3 = character.footing
	hand.y += line_cfg.grip_height
	return hand
