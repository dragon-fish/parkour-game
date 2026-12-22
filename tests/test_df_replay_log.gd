extends ParkourTest

const DIR := "user://df_replay_test"

func after_each() -> void:
	for name in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(name))
	DirAccess.remove_absolute(DIR)

func test_the_file_holds_the_last_ten_seconds_in_order_with_what_was_pressed() -> void:
	var w := DfWorld.make(self, "cylinder")
	var log := DfReplayLog.new()
	w.input.set_move(0, 1)
	for i in DfReplayLog.TICKS + 50:
		if i == DfReplayLog.TICKS + 20:
			w.input.press_jump()
		w.step(1)
		log.record(w.character, null)
	var lines := FileAccess.get_file_as_string(log.save("res://some/level.tscn", DIR)).strip_edges().split("\n")
	assert_eq(lines.size(), DfReplayLog.TICKS + 2)
	var columns: Array = JSON.parse_string(lines[0]).columns
	var pressed: Array = []
	var before := -1.0
	for i in range(1, lines.size() - 1):
		var row: Array = JSON.parse_string(lines[i])
		assert_eq(row.size(), columns.size())
		if before >= 0.0:
			assert_eq(row[0], before + 1.0)
		before = row[0]
		if int(row[columns.find("buttons")]) & 1:
			pressed.append(i)
	assert_eq(before, float(w.character.telemetry.tick))
	assert_eq(pressed, [DfReplayLog.TICKS - 29])
	DfWorld.drop(w)
