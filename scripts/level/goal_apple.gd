class_name GoalApple
extends LevelEnd

## The Thunder Apple: a LevelEnd to be picked up, for a chapter whose own end is
## a fight this project has not got (the Boat's, with Celeste).

const TURN_S := 4.0
const BOB_M := 0.12

@onready var _visual: Node3D = $Visual
@onready var _rest: float = _visual.position.y
var _clock := 0.0


func _process(delta: float) -> void:
	_clock += delta
	_visual.rotation.y = TAU * _clock / TURN_S
	_visual.position.y = _rest + BOB_M * sin(TAU * _clock / TURN_S * 2.0)
