extends ParkourTest

# The original's WallNormal points out of the wall on every interaction volume,
# but InterestLine.front() means opposite things on a ladder and a ledge walk.
# Extracted ledge walks came out turned round because the shell builder handed
# WallNormal to both as-is.

const ShellBuilder := preload("res://tools/me_level/shell_builder.gd")

func _front(kind: String, wall: Array) -> Vector3:
	return -ShellBuilder._front_basis({"kind": kind, "wall": wall}).z

func test_a_ledge_walk_faces_the_wall_its_normal_points_out_of() -> void:
	assert_almost_eq(_front("ledgewalk", [1.0, 0.0, 0.0]).x, -1.0, 0.001,
		"a ledge walk's front must point at the wall, against WallNormal")

func test_a_ladder_is_climbed_from_the_side_its_normal_points_to() -> void:
	assert_almost_eq(_front("ladder", [1.0, 0.0, 0.0]).x, 1.0, 0.001,
		"a ladder's front is the side it is climbed from, along WallNormal")

func test_a_checkpoint_has_its_triggers_shape_where_the_trigger_stands() -> void:
	var checkpoint: Checkpoint = autofree(Checkpoint.new())
	checkpoint.transform = Transform3D(Basis(Vector3.UP, 1.0), Vector3(5, 1, 0))
	var corners := []
	for x in [-1.0, 1.0]:
		for y in [-1.0, 1.0]:
			for z in [-2.0, 2.0]:
				corners.append([x, y, z])
	assert_true(ShellBuilder.new()._shape_as_triggers(checkpoint, [
		{name = "Round", position = [10.0, 2.0, 3.0], radius = 1.5, height = 1.0},
		{name = "Hull", position = [-4.0, 2.0, 0.0], basis = [[1, 0, 0], [0, 1, 0], [0, 0, 1]], hull = [{vertices = corners}]}]))
	var stands: Array[Vector3] = []
	for shape: CollisionShape3D in checkpoint.get_children():
		stands.append(checkpoint.transform * shape.position)
	assert_eq(stands.size(), 2)
	assert_almost_eq(stands[0], Vector3(10, 2, 3), Vector3.ONE * 0.05)
	assert_almost_eq(stands[1], Vector3(-4, 2, 0), Vector3.ONE * 0.05)
	assert_false(ShellBuilder.new()._shape_as_triggers(autofree(Checkpoint.new()), []), "no trigger, and no stand-in box either")
