class_name DfAirConfig
extends Resource

# dfgk config.ts AirConfig. Provenance words as in DfBodyConfig.

## ME: m/s^2.
@export var gravity := 16.0
## ME: m/s.
@export var terminal_velocity := 35.0
## ME: the share of accel_rate available in the air.
@export var air_control := 0.025
