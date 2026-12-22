class_name DfIntentConfig
extends Resource

# dfgk config.ts IntentConfig: how long a press is remembered, and what counts
# as ahead. Provenance words as in DfBodyConfig.

## PKG roll_trigger_time: seconds a crouch PRESS is kept. One press becomes a
## roll, a slide, a crouch or a tuck, whichever move is offered it first and
## takes it.
@export var down_buffer_time := 1.0
## PKG: seconds a turn press is kept.
@export var turn_buffer_time := 0.12
## PKG forward_arc_deg: a direction within this of the facing is "ahead".
@export var forward_arc_deg := 45.0
