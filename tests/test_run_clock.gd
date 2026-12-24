extends ParkourTest

# What a chapter costs: when the clock runs, what a death is, and which results may
# become records.

const TICK := 0.1
const CHAPTER := "res://somewhere/first.tscn"

var _real_path: String


func before_all() -> void:
	_real_path = RecordStore.path
	RecordStore.path = "user://records_test_%d.cfg" % OS.get_process_id()


func after_each() -> void:
	if FileAccess.file_exists(RecordStore.path):
		DirAccess.remove_absolute(RecordStore.path)


func after_all() -> void:
	RecordStore.path = _real_path


func _run(clock: RunClock, ticks: int, falling := false, locked := false, acting := true) -> void:
	for i in ticks:
		clock.tick(TICK, acting, locked, falling, true)


func test_the_clock_waits_for_the_first_step_and_not_for_the_second() -> void:
	var clock := RunClock.visit(CHAPTER)
	_run(clock, 5, false, false, false)
	_run(clock, 5, false, true, true)
	assert_eq(clock.time, 0.0, "it ran before the player could or did move")
	_run(clock, RunClock.STALE_TICKS)
	_run(clock, 5, false, false, false)
	assert_eq(clock.time, 0.0, "a key pressed during the scene started it afterwards")
	_run(clock, 1)
	_run(clock, 4, false, false, false)
	assert_almost_eq(clock.time, 0.5, 0.001, "standing still after the first step stopped it")
	clock.die()
	clock.respawned()
	_run(clock, 5, false, false, false)
	assert_almost_eq(clock.time, 1.0, 0.001, "a respawn waited for a step")


func test_a_fall_out_of_control_costs_its_time_only_if_it_is_survived() -> void:
	var clock := RunClock.visit(CHAPTER)
	_run(clock, 10)
	_run(clock, 10, true)
	assert_almost_eq(clock.time, 1.0, 0.001, "it ran through the fall")
	_run(clock, 1)
	assert_almost_eq(clock.time, 2.1, 0.001, "a fall survived was free")
	_run(clock, 10, true)
	clock.tick(TICK, true, false, false, false)
	clock.die()
	clock.respawned()
	_run(clock, 1)
	assert_almost_eq(clock.time, 2.2, 0.001, "a fall that killed was charged")


func test_a_life_is_lost_once() -> void:
	var clock := RunClock.new_game(CHAPTER)
	assert_false(clock.die(), "a death before the first step")
	_run(clock, 1)
	assert_true(clock.die())
	assert_false(clock.die(), "R during a death counted a second one")
	clock.respawned()
	assert_true(clock.die())
	assert_eq([clock.deaths, clock.run_deaths], [2, 2])


func test_a_restart_clears_the_chapter_and_not_the_playthrough() -> void:
	var clock := RunClock.new_game(CHAPTER)
	_run(clock, 10)
	clock.reach("a", "A")
	clock.assist()
	clock.restart()
	assert_eq([clock.time, clock.deaths, clock.arrivals, clock.assisted, clock.waiting], [0.0, 0, {}, false, true])
	assert_almost_eq(clock.run_time, 1.0, 0.001)
	assert_eq([clock.run_deaths, clock.run_assisted], [1, true])


func test_a_stretch_is_from_the_last_new_checkpoint_whatever_was_skipped() -> void:
	var clock := RunClock.visit(CHAPTER)
	assert_eq(clock.reach("spawn", "S"), {}, "a checkpoint stood in at the start made a stretch")
	_run(clock, 10)
	var first := clock.reach("a", "A")
	assert_eq([first.from, first.to], [RunClock.START, "a"])
	_run(clock, 10)
	assert_eq(clock.reach("spawn", "S"), {}, "going back made a stretch")
	_run(clock, 10)
	var second := clock.reach("c", "C")
	assert_eq([second.from, second.to], ["a", "c"])
	assert_almost_eq(second.time, 2.0, 0.001)
	assert_eq(clock.finish().stretch.from, "c")


func test_a_save_carries_the_clock_and_a_save_without_one_times_no_playthrough() -> void:
	var clock := RunClock.new_game(CHAPTER)
	_run(clock, 10)
	clock.reach("a", "A")
	_run(clock, 5)
	var again := RunClock.resume(CHAPTER, clock.to_dict(), false)
	assert_eq(again.to_dict(), clock.to_dict())
	assert_true(again.waiting)
	for state: Dictionary in [{}, RunClock.new_game("res://other.tscn").to_dict()]:
		var untimed := RunClock.resume(CHAPTER, state, false)
		assert_eq([untimed.run_whole, untimed.whole], [false, false])
	assert_true(RunClock.resume(CHAPTER, {}, true).whole)


func test_only_a_whole_unassisted_run_that_is_faster_is_a_record() -> void:
	var clock := RunClock.visit(CHAPTER)
	_run(clock, 100)
	var result := clock.finish()
	var first := RecordStore.add_chapter(result)
	assert_eq([first.counted, first.best, first.before], [true, true, -1.0])
	result.time = 20.0
	assert_false(RecordStore.add_chapter(result).best, "a slower run replaced the record")
	result.time = 1.0
	for flaw: String in ["assisted", "whole"]:
		var flawed := result.duplicate()
		flawed[flaw] = flaw == "assisted"
		assert_false(RecordStore.add_chapter(flawed).counted)
	assert_almost_eq(RecordStore.best_chapter(CHAPTER).time, 10.0, 0.001)


func test_each_way_between_checkpoints_keeps_its_own_best() -> void:
	var stretch := {from = "a", from_name = "A", to = "c", to_name = "C", time = 5.0, assisted = false}
	RecordStore.add_stretch(CHAPTER, stretch)
	RecordStore.add_stretch(CHAPTER, stretch.merged({time = 4.0}, true))
	RecordStore.add_stretch(CHAPTER, stretch.merged({time = 6.0}, true))
	RecordStore.add_stretch(CHAPTER, stretch.merged({time = 1.0, assisted = true}, true))
	RecordStore.add_stretch(CHAPTER, stretch.merged({from = "b"}, true))
	assert_eq(RecordStore.stretches(CHAPTER).map(func(s): return [s.from, s.time]), [["a", 4.0], ["b", 5.0]])


func test_times_are_cut_and_carry_into_minutes_and_hours() -> void:
	assert_eq(RunClock.format(59.999), "0:59.99")
	assert_eq(RunClock.format(125.5), "2:05.50")
	assert_eq(RunClock.format(3723.45), "1:02:03.45")
	assert_eq(RunClock.format_difference(-0.4), "-0.40")


func test_a_save_without_a_clock_times_its_first_stretch_from_where_it_was_picked_up() -> void:
	var clock := RunClock.resume(CHAPTER, {}, false)
	assert_eq(clock.reach("B", "B"), {}, "standing at the save's checkpoint was a stretch")
	_run(clock, 10)
	var stretch := clock.reach("C", "C")
	assert_eq([stretch.from, stretch.to], ["B", "C"])
	assert_almost_eq(float(stretch.time), 1.0, 0.001)


func test_a_level_left_for_the_menu_costs_nothing_more() -> void:
	var clock := RunClock.new_game(CHAPTER)
	_run(clock, 5)
	clock.stopped = true
	_run(clock, 5)
	assert_false(clock.die(), "a death under the curtain counted")
	assert_almost_eq(clock.run_time, 0.5, 0.001)
