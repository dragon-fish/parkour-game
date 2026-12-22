class_name DfWorld
extends Node3D

# dfgk packages/parkour/test/world-fixture.ts: a flat floor with its top at
# y = 0, a df character on it, and scripted input. Add it to the tree (the test's
# add_child_autofree) before stepping: the queries need its World3D.
#
# The character is ticked directly, step() calls DfCharacter.tick() in a loop:
# no physics frames are awaited, as dfgk's tests tick the character by hand.
# Static bodies are queryable the moment they are in the tree.
#
# The body shape defaults to the box, as dfgk's fixture does.

const TICK := 1.0 / 60.0
## Jolt rounds a box's edges by its margin, as Havok rounds its own by a convex
## radius; this is the radius measured for Havok's boxes in dfgk (see
## tools/df_parity/README.md), so an edge here reads as one there.
const BOX_MARGIN := DfShapeSweeper.HAVOK_CONVEX_RADIUS
## What a speed read back from the body's displacement may be off by, m/s: the
## position is a single-precision Vector3, and dfgk's is double. For tests that
## hold a speed to a ceiling dfgk checks to 1e-6.
const SPEED_ROUNDING := 1e-4

var character: DfCharacter
var input := DfScriptedInputSource.new()
var config := DfTraversalConfig.new()
var sweeper: DfShapeSweeper

var _count := 0

## A ceiling that is one skin, 6 m square round the origin, met only from below.
func ceiling(y: float) -> void:
	_skin(PackedVector3Array([
		Vector3(-3, y, -3), Vector3(-3, y, 3), Vector3(3, y, 3),
		Vector3(-3, y, -3), Vector3(3, y, 3), Vector3(3, y, -3)]))

## A wall that is one skin, 6 m wide and high, met only from +Z, as the walls of
## ME's levels are.
func skin(z: float) -> void:
	_skin(PackedVector3Array([
		Vector3(-3, 0, z), Vector3(-3, 6, z), Vector3(3, 6, z),
		Vector3(-3, 0, z), Vector3(3, 6, z), Vector3(3, 0, z)]))

func _skin(faces: PackedVector3Array) -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var mesh := ConcavePolygonShape3D.new()
	mesh.set_faces(faces)
	shape.shape = mesh
	body.add_child(shape)
	add_child(body)

## `shape` is "box" or "cylinder". `options`:
##   moves: Array of move scripts registered on top of the package's own; one of
##          the same name replaces it.
##   only: Array of move scripts: register these and nothing else.
##   configure: Callable(DfTraversalConfig) run before the character is made.
func build(shape: String = "box", options: Dictionary = {}) -> DfWorld:
	box(Vector3(0.0, -0.5, 0.0), Vector3(400.0, 1.0, 400.0))
	config.body.shape = shape
	if options.has("configure"):
		(options.configure as Callable).call(config)
	sweeper = DfShapeSweeper.new(get_world_3d())
	var moves: Array = options.get("only", [])
	if moves.is_empty():
		moves = DfMoveRegistry.parkour().moves.duplicate()
		moves.append_array(options.get("moves", []))
	character = DfCharacter.new(sweeper, config, input, DfMoveRegistry.only(moves))
	character.teleport(Vector3.ZERO, 0.0)
	return self

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and character != null:
		character.dispose()

## A world `shape` in the tree under `test`, freed with it.
static func make(test: GutTest, shape: String = "box", options: Dictionary = {}) -> DfWorld:
	var world := DfWorld.new()
	test.add_child_autofree(world)
	return world.build(shape, options)

## Takes `world` out of the physics space now, so a test can build the next one
## in the same space; null is fine.
static func drop(world: Variant) -> void:
	if world == null or not is_instance_valid(world):
		return
	if world.get_parent() != null:
		world.get_parent().remove_child(world)
	world.free()

func step(frames: int) -> void:
	for i in frames:
		character.tick(TICK)

## A static box by its centre and full size, optionally tilted about X and
## turned about Y, radians. Returns the body, for tags.
func box(centre: Vector3, size: Vector3, tilt_x: float = 0.0, turn_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Box%d" % _count
	_count += 1
	var shape := BoxShape3D.new()
	shape.size = size
	shape.margin = BOX_MARGIN
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.transform = Transform3D(Basis.from_euler(Vector3(tilt_x, turn_y, 0.0)), centre)
	add_child(body)
	return body

## A static upright cylinder standing on the floor.
func pillar(x: float, z: float, radius: float, height: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = "Pillar%d" % _count
	_count += 1
	var shape := DfHavokCylinder.collider(radius, height)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	body.position = Vector3(x, height / 2.0, z)
	add_child(body)
	return body

## Puts the character at rest with its feet at `feet`, facing `yaw`.
func place(feet: Vector3 = Vector3.ZERO, yaw: float = 0.0) -> void:
	character.teleport(feet, yaw)

## A ramp `width` wide rising toward -Z from the floor at z = `foot`, `length`
## long, at `degrees`.
func ramp(foot: float, degrees: float, length: float = 12.0, width: float = 40.0, x: float = 0.0) -> StaticBody3D:
	var a := deg_to_rad(degrees)
	return box(Vector3(x, (sin(a) * length) / 2.0 - cos(a) * 0.25, foot - (cos(a) * length) / 2.0 - sin(a) * 0.25),
		Vector3(width, 0.5, length), a)

## A move script under `name` that takes the body and keeps it: the stand-in
## dfgk's tests write as an anonymous class.
static func terminal(move_name: StringName, grounded: bool) -> GDScript:
	var script := GDScript.new()
	script.source_code = """extends DfMove
func _init(c) -> void:
	super(c)
	name = &"%s"
	enters_grounded = %s
func tick(_dt: float) -> StringName:
	return &""
""" % [move_name, "true" if grounded else "false"]
	script.reload()
	return script
