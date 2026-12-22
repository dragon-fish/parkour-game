class_name DfTelemetry
extends RefCounted

# dfgk character.ts Telemetry: everything the logic worked out this tick that a
# person tuning it would want to see. Written by the character and its moves,
# read by debug views and tests. DO NOT read it back in a move to decide
# something: a move decides from the character and from its own perception
# query. The one thing here that is read back is `terrain`, by dfgk's stand-in
# Mantle and WallClimb.

var tick := 0
var move: StringName = &""
var move_time := 0.0
## The limbs the current move occupies.
var group: StringName = &""
## What the current move declares: on the ground or not.
var grounded := false
## Horizontal speed, m/s.
var speed := 0.0
## Speed along the path actually travelled, slope included, m/s.
var path_speed := 0.0
var vertical_speed := 0.0
## The horizontal speed the speed model asked for before the body moved.
var wanted_speed := 0.0
var acceleration := Vector3.ZERO
var sprinting := false
var sprint_energy := 0.0
## The slope's factor on ground friction: above 1 is a drag, below 1 a push.
var friction_modifier := 1.0
## This tick's view turn, in the turn penalty's units.
var turn := 0.0
var on_floor := false
var floor_distance := 0.0
var floor_normal := Vector3.UP
## The floor's tilt from level, degrees.
var slope_deg := 0.0
## Height gained by a step-up this tick, metres.
var stepped := 0.0
var step_count := 0
## Why the last attempted step-up was refused; empty when none was.
var step_refusal := ""
var wall: Variant = null
## How far below its launch point the body is while airborne, metres.
var fall_height := 0.0
## Which landing band that height is in (DfAirborneMove.TIER_*).
var fall_tier: StringName = &"free"
var last_landing_height := 0.0
## The body's height now, metres: under the standing height while a move has it shrunk.
var body_height := 0.0
var terrain: DfTerrainProbe.Profile = null
## The path a scripted move is carrying the feet along, sampled; null when none is.
var path: Variant = null
## The moves offered the body this tick, in the order asked, and why each said
## no; "" for the one that took it: [{move, refusal}]. A move not asked this tick
## is not listed.
var offers: Array = []
## Moves that cannot be re-entered yet, with the seconds left: [{move, left}].
var cooldowns: Array = []
## What each detection query cast the last time it ran, by the query's name.
var probes := {}
## The most recent happenings, newest last: [{tick, text}].
var events: Array = []

func log_event(text: String) -> void:
	events.append({tick = tick, text = text})
	if events.size() > 8:
		events.pop_front()

## Records `move`'s answer to this tick's offer, replacing an earlier one.
func note_offer(move_name: StringName, refusal: String) -> void:
	for entry: Dictionary in offers:
		if entry.move == move_name:
			entry.refusal = refusal
			return
	offers.append({move = move_name, refusal = refusal})
