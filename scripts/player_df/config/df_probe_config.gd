class_name DfProbeConfig
extends Resource

# dfgk config.ts ProbeConfig: the terrain silhouette (DfTerrainProbe).

## How far ahead the terrain is sampled, metres.
@export var reach := 3.0
## Distance between the samples that follow an obstacle's top, metres.
@export var spacing := 0.1
## Tops higher than this above the feet are out of reach, metres.
@export var max_height := 2.8
