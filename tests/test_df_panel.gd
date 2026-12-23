extends ParkourTest

# The df F1 panel's kept controls (DfDials): restored and saved only when the
# player allows it, never in a headless run, where a value kept by play (the
# collider shape, the vault table) would change the simulation under test.

const ARENA := "res://scenes/generated/df_arena.tscn"

var _real_path := ""
var _path := ""

func before_each() -> void:
	_real_path = DfDials.prefs_path
	_path = "user://df_panel_prefs_test_%d.cfg" % OS.get_process_id()
	DfDials.prefs_path = _path
	_delete()

func after_each() -> void:
	_delete()
	DfDials.prefs_path = _real_path
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)

func _delete() -> void:
	if FileAccess.file_exists(_path):
		DirAccess.remove_absolute(_path)

func _save(values: Dictionary) -> void:
	var file := ConfigFile.new()
	for key: String in values:
		file.set_value(DfDials.SECTION, key, values[key])
	file.save(_path)

func test_a_kept_control_takes_its_saved_value_and_keeps_a_change() -> void:
	_save({flag = true, pick = "b"})
	var dials := DfDials.new()
	dials.keep = true
	var state := {flag = false, pick = "a"}
	dials.add_switch("flag", func() -> bool: return state.flag, func(on: bool) -> void: state.flag = on, "flag")
	dials.add_choice("pick", PackedStringArray(["a", "b"]), func() -> String: return state.pick,
		func(v: String) -> void: state.pick = v, "pick")
	assert_true(state.flag)
	assert_eq(state.pick, "b")
	dials.change(dials.switches[0], false)
	var file := ConfigFile.new()
	file.load(_path)
	assert_false(file.get_value(DfDials.SECTION, "flag"))

func test_a_value_brought_back_from_play_still_reads_as_off_its_default() -> void:
	_save({flag = true})
	var dials := DfDials.new()
	dials.keep = true
	var state := {flag = false}
	dials.add_switch("flag", func() -> bool: return state.flag, func(on: bool) -> void: state.flag = on, "flag")
	assert_true(DfDials.control_changed(dials.switches[0]))
	dials.change(dials.switches[0], false)
	assert_false(DfDials.control_changed(dials.switches[0]))

## A static dial outlives the player whose panel tuned it.
func test_a_static_dial_tuned_in_one_level_is_off_its_default_in_the_next() -> void:
	var was := DfStrideWarp.MAX
	DfDials.static_fields(DfStrideWarp, ["MAX"])
	DfStrideWarp.MAX = was + 1.0
	var field: Dictionary = DfDials.static_fields(DfStrideWarp, ["MAX"])[0]
	assert_true(DfDials.field_changed(field))
	DfStrideWarp.MAX = was
	assert_false(DfDials.field_changed(field))

func test_a_saved_choice_that_is_no_option_is_ignored() -> void:
	_save({pick = "gone"})
	var dials := DfDials.new()
	dials.keep = true
	var state := {pick = "a"}
	dials.add_choice("pick", PackedStringArray(["a", "b"]), func() -> String: return state.pick,
		func(v: String) -> void: state.pick = v, "pick")
	assert_eq(state.pick, "a")

func test_without_keep_nothing_is_read_or_written() -> void:
	_save({flag = true})
	var dials := DfDials.new()
	var state := {flag = false}
	dials.add_switch("flag", func() -> bool: return state.flag, func(on: bool) -> void: state.flag = on, "flag")
	assert_false(state.flag)
	DirAccess.remove_absolute(_path)
	dials.change(dials.switches[0], true)
	dials.sync()
	assert_false(FileAccess.file_exists(_path))

func test_a_headless_df_player_starts_from_dfgk_defaults_whatever_play_kept() -> void:
	_save({"body shape": "box", "vault table": "ME", "foot placement": false})
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	var arena: DfArena = load(ARENA).instantiate()
	arena.capture_mouse = false
	add_child_autofree(arena)
	await step(2)
	var p := arena.player as PlayerDf
	assert_not_null(p.debug_tools)
	assert_eq(p.config.body.shape, "cylinder")
	assert_eq(p.character.body.shape_kind, &"cylinder")
	assert_eq(p.config.move(DfSpeedVaultMoveConfig).table, "PKG")
	if p.figure != null:
		assert_true(p.figure.ik.foot_placement)
