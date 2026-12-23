class_name DfFigureGround
extends RefCounted

# What the figure's feet stand on and its hands grip: dfgk's groundTheFigure()
# (engine actor.ts). dfgk rays the level's DRAWN meshes, not its colliders, so
# its "stairs: ramp collider" station is climbed on the treads while the body
# walks up the ramp under them. Godot rays only physics, so this is:
# - the physics world, with the body's own mask and exclusions, less every
#   COLLIDER-ONLY body (a StaticBody3D with nothing drawn on it or round it):
#   dfgk's collider role, never drawn and never stood on;
# - and the drawn-only boxes (a BoxMesh MeshInstance3D with no collision object
#   above it: dfgk's visual role, the arena's treads), rayed here analytically,
#   bucketed on a grid in plan.
# Both are read from the scene tree when something is added or removed, never
# per ray. Presentation only: the simulation never reads this.

## Plan cell size of the drawn-box grid, metres.
const CELL := 4.0

var _space: PhysicsDirectSpaceState3D
var _params := PhysicsRayQueryParameters3D.new()
var _own_exclude: Array[RID] = []
var _tree: SceneTree
var _dirty := true
## Cell key -> Array of [Transform3D (box to world), Transform3D (world to box), half extents].
var _cells := {}

func _init(world: World3D, tree: SceneTree, mask: int, exclude: Array[RID]) -> void:
	_space = world.direct_space_state
	_tree = tree
	_params.collision_mask = mask
	_own_exclude = exclude.duplicate()
	tree.node_added.connect(_on_tree_changed)
	tree.node_removed.connect(_on_tree_changed)

## What is drawn or collided changed without a node coming or going (a course
## shown or hidden): read again before the next ray.
func mark_dirty() -> void:
	_dirty = true

func _on_tree_changed(node: Node) -> void:
	if node is MeshInstance3D or node is CollisionObject3D:
		_dirty = true

## The first point the world has on the segment `from` to `to`, or null.
func ray(from: Vector3, to: Vector3) -> Variant:
	var hit := surface(from, to)
	return hit[0] if not hit.is_empty() else null

## The surface under (x, z), looking down from `top` to `bottom`: {y, normal},
## or null. A ray straight down the seam between two touching steps passes
## between them: tried again a hair aside.
func ground(x: float, z: float, top: float, bottom: float) -> Variant:
	var hit := surface(Vector3(x, top, z), Vector3(x, bottom, z))
	if hit.is_empty():
		hit = surface(Vector3(x + 0.003, top, z + 0.003), Vector3(x + 0.003, bottom, z + 0.003))
	if hit.is_empty():
		return null
	return {y = (hit[0] as Vector3).y, normal = hit[1]}

## [point, normal] of the nearest hit, or empty.
func surface(from: Vector3, to: Vector3) -> Array:
	if _dirty:
		_rebuild()
	var best := []
	var best_t := INF
	_params.from = from
	_params.to = to
	var found := _space.intersect_ray(_params)
	if not found.is_empty():
		best = [found["position"], found["normal"]]
		best_t = from.distance_squared_to(found["position"])
	var a := _cell_of(Vector3(minf(from.x, to.x), 0, minf(from.z, to.z)))
	var b := _cell_of(Vector3(maxf(from.x, to.x), 0, maxf(from.z, to.z)))
	for cx in range(a.x, b.x + 1):
		for cz in range(a.y, b.y + 1):
			for box: Array in _cells.get(Vector2i(cx, cz), []):
				var hit := _ray_box(from, to, box)
				if not hit.is_empty() and from.distance_squared_to(hit[0]) < best_t:
					best = hit
					best_t = from.distance_squared_to(hit[0])
	return best

static func _cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.z / CELL))

## The segment against one box (slabs, in the box's own frame): [point, normal]
## or empty.
static func _ray_box(from: Vector3, to: Vector3, box: Array) -> Array:
	var inv: Transform3D = box[1]
	var half: Vector3 = box[2]
	var o := inv * from
	var d := inv * to - o
	var t0 := 0.0
	var t1 := 1.0
	var axis := -1
	var sign := 0.0
	for i in 3:
		if absf(d[i]) < 1e-9:
			if absf(o[i]) > half[i]:
				return []
			continue
		var near := (-half[i] - o[i]) / d[i]
		var far := (half[i] - o[i]) / d[i]
		var s := -1.0
		if near > far:
			var swap := near
			near = far
			far = swap
			s = 1.0
		if near > t0:
			t0 = near
			axis = i
			sign = s
		t1 = minf(t1, far)
		if t0 > t1:
			return []
	if axis < 0:
		# Starting inside the box: no face is crossed on the way in.
		return []
	var local_normal := Vector3.ZERO
	local_normal[axis] = sign
	var xform: Transform3D = box[0]
	var normal := (xform.basis.inverse().transposed() * local_normal).normalized()
	return [from.lerp(to, t0), normal]

func _rebuild() -> void:
	_dirty = false
	_cells.clear()
	var exclude := _own_exclude.duplicate()
	_scan(_tree.root, exclude)
	_params.exclude = exclude

func _scan(node: Node, exclude: Array[RID]) -> void:
	if node is StaticBody3D and not _drawn(node):
		exclude.append((node as StaticBody3D).get_rid())
	elif node is MeshInstance3D and (node as MeshInstance3D).mesh is BoxMesh and (node as MeshInstance3D).is_visible_in_tree() \
			and not _under_collision(node):
		_add_box(node as MeshInstance3D)
	for child in node.get_children():
		_scan(child, exclude)

## Whether anything is drawn on or round a body: a visual below it, or the
## body itself below a drawn mesh (Godot's generated static bodies).
static func _drawn(body: Node) -> bool:
	if body.get_parent() is VisualInstance3D:
		return true
	return not body.find_children("*", "VisualInstance3D", true, false).is_empty()

static func _under_collision(node: Node) -> bool:
	var p := node.get_parent()
	while p != null:
		if p is CollisionObject3D:
			return true
		p = p.get_parent()
	return false

func _add_box(mesh: MeshInstance3D) -> void:
	var xform := mesh.global_transform
	var half := (mesh.mesh as BoxMesh).size / 2.0
	var box := [xform, xform.affine_inverse(), half]
	var bounds := xform * AABB(-half, half * 2.0)
	var a := _cell_of(bounds.position)
	var b := _cell_of(bounds.end)
	for cx in range(a.x, b.x + 1):
		for cz in range(a.y, b.y + 1):
			var key := Vector2i(cx, cz)
			if not _cells.has(key):
				_cells[key] = []
			_cells[key].append(box)
