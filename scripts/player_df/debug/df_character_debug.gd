class_name DfCharacterDebug
extends DfDebugDraw

# dfgk browser/debug-tools.ts CharacterDebug: the character's own overlay --
# its shape, velocity, floor (F6 body), the path behind and ahead (F4 paths),
# and what its moves probed (F7 probes). Read from the character and its
# telemetry, drawn between ticks where the body is drawn.

const WHITE := Color(1, 1, 1, 1)
const GREEN := Color(0.3, 1, 0.4, 1)
const AMBER := Color(1, 0.8, 0.2, 1)
const BLUE := Color(0.35, 0.7, 1, 1)
const ORANGE := Color(1, 0.5, 0.1, 1)
const RED := Color(1, 0.25, 0.25, 1)
const GREY := Color(1, 1, 1, 0.45)
const VIOLET := Color(0.8, 0.5, 1, 1)

var player: PlayerDf
## The feet's last positions, oldest first (DfDebugTools records them).
var trail: Array[Vector3] = []

## Once a rendered frame. `show` is the tools' state: {body, paths, probes}.
func render(alpha: float, show: Dictionary) -> void:
	var lines: bool = show.body or show.probes or show.paths
	if lines and player != null and player.character != null:
		_lines(alpha, show)
	flush(lines)

func _lines(alpha: float, show: Dictionary) -> void:
	var character := player.character
	var chase: bool = player.view.chase
	var feet := character.render_feet(alpha)
	var body := character.body
	var t := character.telemetry
	var lift := Vector3(0, 0.03, 0)

	if show.body:
		# The collision shape. From the first-person eye it is all around the
		# camera and only gets in the way.
		if chase:
			var centre := feet + Vector3(0, body.floor_gap + body.shape_height / 2.0, 0)
			if body.shape_kind == &"box":
				box(centre, Vector3(body.shape_half_width, body.shape_height / 2.0, body.shape_half_width), WHITE)
			else:
				cylinder(centre, body.shape_half_width, body.shape_height, WHITE)
			arrow(feet + Vector3(0, 1.0, 0), character.forward * 0.6, GREY)
		# Velocity (green), acceleration (amber, a twentieth scale), floor
		# normal (blue), the wall last touched (red).
		var waist := feet + Vector3(0, 0.9 if chase else 0.05, 0)
		arrow(waist, character.velocity * 0.25, GREEN)
		arrow(waist, t.acceleration * 0.05, AMBER)
		if t.on_floor:
			arrow(feet + lift, t.floor_normal * 0.6, BLUE)
		if t.wall != null:
			arrow(feet + Vector3(0, 0.6, 0), (t.wall as Vector3) * 0.5, RED)
	if show.paths:
		# Where the feet have been, and where the logic expects them next.
		var behind: Array = []
		for p in trail:
			behind.append(p + lift)
		polyline(behind, GREY)
		var ahead: Array = [feet + lift]
		for p: Vector3 in character.output().trajectory:
			ahead.append(p + lift)
		polyline(ahead, GREEN)
		if t.path != null:
			polyline(t.path, AMBER)
	if not show.probes:
		return
	# What each detection query cast, as it cast it: a ray to where it stopped,
	# a cross where it hit. Only what ran on the latest tick.
	for trace: Dictionary in t.probes.values():
		if trace.tick != t.tick:
			continue
		for cast: Dictionary in trace.casts:
			var hit: Variant = cast.hit
			line(cast.from, hit if hit != null else cast.to, VIOLET if hit != null else GREY)
			if hit != null:
				cross(hit, maxf(cast.radius, 0.03), VIOLET)
	# The silhouette ahead: each forward ray drawn to where it stopped.
	var terrain := t.terrain
	if terrain == null:
		return
	for i in terrain.heights.size():
		var distance := terrain.distances[i]
		if not is_finite(distance):
			continue
		cross(terrain.origin + terrain.direction * distance + Vector3(0, terrain.heights[i], 0), 0.025, ORANGE)
	var obstacle := terrain.obstacle
	if obstacle != null:
		var colour := GREEN if obstacle.standable else RED
		var side := Vector3(-terrain.direction.z, 0, terrain.direction.x) * 0.4
		line(obstacle.edge - side, obstacle.edge + side, colour)
		arrow(obstacle.edge, terrain.direction * obstacle.depth, colour)
		line(Vector3(obstacle.edge.x, terrain.origin.y, obstacle.edge.z), obstacle.edge, colour)
