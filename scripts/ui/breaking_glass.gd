class_name BreakingGlass
extends Control

# A pane with a picture in it that cracks a step at a time and then falls to pieces.
#
# EVERY CRACK CUTS THE PIECES THAT ARE THERE, so what was broken stays broken where it
# was. Each piece shows its part of the picture a little shifted and turned, as the
# pieces of a mirror do, and has a ground edge that catches the light.
#
# Lengths are in heights of the pane.

const BEVEL := 0.0055
## How far a new piece looks aside, and how much it is turned, radians.
const SHIFT := 0.014
const TURN := 0.02
const LIT := Color(1.0, 1.0, 1.0, 0.85)
const SHADED := Color(0.10, 0.16, 0.26, 0.5)

## Where it is struck, in fractions of the pane.
var impact := Vector2(0.5, 0.5):
	set(value):
		impact = value
		_material.set_shader_parameter("impact", value)

class Piece:
	var shape: PackedVector2Array
	var shift := Vector2.ZERO
	var turn := 0.0
	var light := 0.0
	var own := 0.0

var _pieces: Array[Piece] = []
var _material := ShaderMaterial.new()
var _mesh: ArrayMesh
var _random := RandomNumberGenerator.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material.shader = preload("res://scripts/ui/breaking_glass.gdshader")
	material = _material
	resized.connect(_rebuild)


func set_picture(texture: Texture2D) -> void:
	_material.set_shader_parameter("picture", texture)


func set_wipe(amount: float) -> void:
	_material.set_shader_parameter("wipe", amount)


## Seconds since the pane gave way, or -1.
func set_broken(seconds: float) -> void:
	_material.set_shader_parameter("broken", seconds)


func pieces() -> int:
	return _pieces.size()


## Whole again.
func mend(random_seed: int) -> void:
	_random.seed = random_seed
	var whole := Piece.new()
	var wide := _aspect()
	whole.shape = PackedVector2Array([Vector2.ZERO, Vector2(wide, 0), Vector2(wide, 1), Vector2(0, 1)])
	_pieces = [whole]
	set_broken(-1.0)
	_rebuild()


## One crack from edge to edge, through two points in fractions of the pane.
func crack_across(from: Vector2, to: Vector2) -> void:
	var stretch := Vector2(_aspect(), 1.0)
	_cut_all(func(_piece: Piece) -> Array:
		return [from * stretch, (to - from) * stretch])


## Every piece larger than `area` breaks once more. `radial` runs the cracks out from
## the impact; otherwise they go across the longest side of what they break.
func crack_smaller(area: float, radial: bool) -> void:
	var struck := impact * Vector2(_aspect(), 1.0)
	_cut_all(func(piece: Piece) -> Array:
		var middle := _middle(piece.shape)
		# Finer where it was struck.
		if _area(piece.shape) < area * (0.5 + 1.6 * middle.distance_to(struck)):
			return []
		if radial:
			var aim := middle + Vector2(_random.randfn(0.0, 0.05), _random.randfn(0.0, 0.05))
			return [struck, aim - struck]
		var through := middle + Vector2(_random.randfn(0.0, 0.02), _random.randfn(0.0, 0.02))
		return [through, _longest(piece.shape).orthogonal().rotated(_random.randf_range(-0.5, 0.5))])


## `line_for` answers [a point, a direction] for a piece, or [] to leave it whole.
func _cut_all(line_for: Callable) -> void:
	var after: Array[Piece] = []
	for piece in _pieces:
		var line: Array = line_for.call(piece)
		var halves := _cut(piece.shape, line[0], line[1]) if not line.is_empty() else []
		if halves.size() < 2:
			after.append(piece)
			continue
		for half: PackedVector2Array in halves:
			var part := Piece.new()
			part.shape = half
			part.shift = piece.shift + Vector2(_random.randfn(0.0, SHIFT), _random.randfn(0.0, SHIFT))
			part.turn = piece.turn + _random.randfn(0.0, TURN)
			part.light = clampf(piece.light + _random.randfn(0.0, 0.05), -0.12, 0.16)
			part.own = _random.randf()
			after.append(part)
	_pieces = after
	_rebuild()


func _cut(shape: PackedVector2Array, at: Vector2, along: Vector2) -> Array:
	var normal := along.orthogonal().normalized()
	var one := PackedVector2Array()
	var other := PackedVector2Array()
	for i in shape.size():
		var a := shape[i]
		var b := shape[(i + 1) % shape.size()]
		var da := (a - at).dot(normal)
		var db := (b - at).dot(normal)
		if da >= 0.0:
			one.append(a)
		if da <= 0.0:
			other.append(a)
		if da * db < 0.0:
			var on := a.lerp(b, da / (da - db))
			one.append(on)
			other.append(on)
	# A sliver is not a piece of glass.
	if one.size() < 3 or other.size() < 3 or minf(_area(one), _area(other)) < 0.0004:
		return []
	return [one, other]


func _rebuild() -> void:
	if _pieces.is_empty() or size.y < 1.0:
		return
	var vertices := PackedVector2Array()
	var uvs := PackedVector2Array()
	var colours := PackedColorArray()
	var customs := PackedFloat32Array()
	var wide := _aspect()
	var struck := impact * Vector2(wide, 1.0)
	for piece in _pieces:
		var middle := _middle(piece.shape)
		var inner := _inset(piece.shape, wide)
		var custom := [middle.x * size.y, middle.y * size.y,
			middle.distance_to(struck) * 0.16 + piece.own * 0.05, piece.own]
		var face := Color(1.0, 1.0, 1.0, piece.light) if piece.light > 0.0 else Color(0.1, 0.16, 0.26, -piece.light)
		var add := func(at: Vector2, aside: Vector2, colour: Color) -> void:
			vertices.append(at * size.y)
			uvs.append((middle + (at - middle).rotated(piece.turn) + piece.shift + aside) / Vector2(wide, 1.0))
			colours.append(colour)
			customs.append_array(custom)
		var count := piece.shape.size()
		for i in range(1, count - 1):
			for k: int in [0, i, i + 1]:
				add.call(inner[k], Vector2.ZERO, face)
		for i in count:
			var next := (i + 1) % count
			var normal := (piece.shape[next] - piece.shape[i]).orthogonal().normalized()
			var edge := LIT if normal.dot(Vector2(-0.6, -0.8)) > 0.0 else SHADED
			for corner: Vector2 in [piece.shape[i], piece.shape[next], inner[next], piece.shape[i], inner[next], inner[i]]:
				add.call(corner, normal * 0.05, edge)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_CUSTOM0] = customs
	_mesh = ArrayMesh.new()
	_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		(Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | Mesh.ARRAY_FLAG_USE_2D_VERTICES)
	_material.set_shader_parameter("pane", size)
	queue_redraw()


func _draw() -> void:
	if _mesh != null:
		draw_mesh(_mesh, null)


## The face inside the ground edge. The pane's own border has none.
func _inset(shape: PackedVector2Array, wide: float) -> PackedVector2Array:
	var count := shape.size()
	var bevel := minf(BEVEL, sqrt(_area(shape)) * 0.05)
	var middle := _middle(shape)
	var normals: Array[Vector2] = []
	var depths: Array[float] = []
	for i in count:
		var a := shape[i]
		var b := shape[(i + 1) % count]
		var normal := (b - a).orthogonal().normalized()
		normals.append(normal if normal.dot(middle - a) > 0.0 else -normal)
		var on_border := (a.x < 0.0001 and b.x < 0.0001) or (a.y < 0.0001 and b.y < 0.0001) \
			or (a.x > wide - 0.0001 and b.x > wide - 0.0001) or (a.y > 0.9999 and b.y > 0.9999)
		depths.append(0.0 if on_border else bevel)
	var inner := PackedVector2Array()
	for i in count:
		var before := (i + count - 1) % count
		var n1 := normals[before]
		var n2 := normals[i]
		var across := n1.cross(n2)
		var move := n2 * depths[i]
		if absf(across) > 0.05:
			move = Vector2(depths[before] * n2.y - depths[i] * n1.y, depths[i] * n1.x - depths[before] * n2.x) / across
		inner.append(shape[i] + move.limit_length(shape[i].distance_to(middle) * 0.4))
	return inner


func _aspect() -> float:
	return size.x / maxf(size.y, 1.0)


static func _middle(shape: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for point in shape:
		sum += point
	return sum / shape.size()


static func _area(shape: PackedVector2Array) -> float:
	var twice := 0.0
	for i in shape.size():
		twice += shape[i].cross(shape[(i + 1) % shape.size()])
	return absf(twice) * 0.5


static func _longest(shape: PackedVector2Array) -> Vector2:
	var best := Vector2.RIGHT * 0.0001
	for i in shape.size():
		for k in range(i + 1, shape.size()):
			if shape[i].distance_squared_to(shape[k]) > best.length_squared():
				best = shape[k] - shape[i]
	return best
