extends ParkourTest

# A skip waits for the white, is taken by everything that asks in that one tick, and
# needs a press of its own for every scene.

var _veil: CutsceneVeil

func before_each() -> void:
	_veil = CutsceneVeil.new()
	add_child_autofree(_veil)
	await step(1)

func _ticks_until_taken(limit: int) -> int:
	for i in limit:
		await step(1)
		if _veil.offer(true):
			return i
	return -1

func test_the_scene_is_cut_only_under_the_full_white() -> void:
	assert_false(_veil.offer(true), "cut before the white was up")
	assert_gt(await _ticks_until_taken(60), 3)
	assert_eq(_veil._white.color.a, 1.0)
	assert_true(_veil.offer(true), "another sequence of the same scene, in the same tick")

func test_the_scene_after_it_is_not_cut_with_it() -> void:
	_veil.offer(true)
	await _ticks_until_taken(60)
	_veil._was_down = true
	_veil.set_physics_process(false)
	assert_eq(await _ticks_until_taken(120), -1, "the key held on skipped the next scene")

func test_a_key_held_from_before_the_scene_does_not_cut_it() -> void:
	_veil._was_down = true
	_veil.set_physics_process(false)
	assert_eq(await _ticks_until_taken(60), -1)
