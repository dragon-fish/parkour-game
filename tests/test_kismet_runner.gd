extends ParkourTest

# What the original's nodes MEAN, on graphs written by hand in the shape the
# extractor's kismet.py produces. Structural: which output fires, in what
# order, after what state -- the things that were wrong when the graph was
# read as though it held none.

const META := PackagePresence.PACKAGE_META


## Something a volume takes for a player.
class _Toucher extends Node3D:
	func touch_checkpoint(_c) -> void:
		pass


## A node of the graph. `outs` is [[name, [[target, input], ...]], ...].
func _n(cls: String, outs: Array = [], extra: Dictionary = {}) -> Dictionary:
	var built: Array = []
	for out: Array in outs:
		built.append({name = out[0], to = out[1]})
	var node := {cls = cls, package = "p", name = cls, ins = [], outs = built}
	node.merge(extra, true)
	return node


## A probe: an unknown class, so reaching it is counted in `unknown`.
func _probe(name: String) -> Dictionary:
	return _n("Probe_" + name)


func _reached(runner: KismetRunner, name: String) -> int:
	return runner.unknown.get("Probe_" + name, 0)


func _runner(nodes: Dictionary, variables: Dictionary = {}, with_presence: bool = false) -> Dictionary:
	var graph := KismetGraph.new()
	graph.nodes = nodes
	graph.variables = variables
	var root := Node3D.new()
	var runner := KismetRunner.new()
	runner.graph = graph
	var presence: PackagePresence = null
	if with_presence:
		presence = PackagePresence.new()
		presence.snapshots = {"Start": PackedStringArray(["a"]), "Later": PackedStringArray(["b"])}
		presence.start = "Start"
		presence.managed = PackedStringArray(["a", "b"])
		runner.streamed = PackedStringArray(["a", "b"])
		presence.add_child(runner)
		root.add_child(presence)
	else:
		root.add_child(runner)
	add_child_autofree(root)
	await step(2)
	if not with_presence:
		runner._start_level("")
	return {runner = runner, presence = presence, root = root}


func _event(runner: KismetRunner, id: String) -> void:
	runner._fire_event(id, [])
	runner._drain()


func test_a_gate_that_starts_shut_passes_nothing_until_opened() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["gate", 0]]]], {props = {MaxTriggerCount = 0}}),
		"open": _n("SeqEvent_RemoteEvent", [["Out", [["gate", 1]]]]),
		"gate": _n("SeqAct_Gate", [["Out", [["through", 0]]]], {props = {bOpen = false}}),
		"through": _probe("through"),
	})
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "through"), 0, "a shut gate is not a way through")
	_event(rig.runner, "open")
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "through"), 1, "opened, it is")


func test_a_gate_closes_itself_after_its_count() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["gate", 0]]]], {props = {MaxTriggerCount = 0}}),
		"gate": _n("SeqAct_Gate", [["Out", [["through", 0]]]], {props = {AutoCloseCount = 1}}),
		"through": _probe("through"),
	})
	_event(rig.runner, "go")
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "through"), 1, "open by default, shut after one")


func test_an_event_fires_once_unless_it_says_otherwise() -> void:
	var rig := await _runner({
		"once": _n("SeqEvent_RemoteEvent", [["Out", [["a", 0]]]]),
		"always": _n("SeqEvent_RemoteEvent", [["Out", [["b", 0]]]], {props = {MaxTriggerCount = 0}}),
		"a": _probe("a"), "b": _probe("b"),
	})
	for i in 3:
		_event(rig.runner, "once")
		_event(rig.runner, "always")
	assert_eq(_reached(rig.runner, "a"), 1, "UE3's MaxTriggerCount defaults to 1, not to unlimited")
	assert_eq(_reached(rig.runner, "b"), 3)


func test_a_switch_alternates_and_a_linked_int_routes_it() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["lever", 0]]]], {props = {MaxTriggerCount = 0}}),
		"lever": _n("SeqAct_Switch", [["Link 1", [["up", 0]]], ["Link 2", [["down", 0]]]],
				{props = {LinkCount = 2, bLooping = true}}),
		"up": _probe("up"), "down": _probe("down"),
		"route": _n("SeqEvent_RemoteEvent", [["Out", [["router", 0]]]], {props = {MaxTriggerCount = 0}}),
		"router": _n("SeqAct_Switch", [["Link 1", [["one", 0]]], ["Link 2", [["two", 0]]]],
				{props = {LinkCount = 2, IncrementAmount = 0}, vars = {Index = ["which"]}}),
		"set": _n("SeqEvent_RemoteEvent", [["Out", [["setter", 0]]]]),
		"setter": _n("SeqAct_SetInt", [["Out", []]], {vars = {Target = ["which"], Value = ["two_value"]}}),
		"one": _probe("one"), "two": _probe("two"),
	}, {"which": {cls = "SeqVar_Int", value = {IntValue = 1}}, "two_value": {cls = "SeqVar_Int", value = {IntValue = 2}}})
	for i in 3:
		_event(rig.runner, "go")
	assert_eq([_reached(rig.runner, "up"), _reached(rig.runner, "down")], [2, 1], "up, down, up")
	_event(rig.runner, "route")
	_event(rig.runner, "set")
	_event(rig.runner, "route")
	_event(rig.runner, "route")
	assert_eq([_reached(rig.runner, "one"), _reached(rig.runner, "two")], [1, 2],
			"with no increment the outlet is whatever the Int says")


func test_a_delay_waits_and_a_stopped_one_never_finishes() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["wait", 0], ["doomed", 0]]]]),
		"stop": _n("SeqEvent_RemoteEvent", [["Out", [["doomed", 1]]]]),
		"wait": _n("SeqAct_Delay", [["Finished", [["done", 0]]], ["Aborted", []]], {props = {Duration = 0.1}}),
		"doomed": _n("SeqAct_Delay", [["Finished", [["never", 0]]], ["Aborted", [["aborted", 0]]]], {props = {Duration = 0.1}}),
		"done": _probe("done"), "never": _probe("never"), "aborted": _probe("aborted"),
	})
	_event(rig.runner, "go")
	_event(rig.runner, "stop")
	assert_eq(_reached(rig.runner, "done"), 0, "not yet")
	await step(12)
	assert_eq(_reached(rig.runner, "done"), 1)
	assert_eq(_reached(rig.runner, "never"), 0, "a stopped Delay ignores its own timer coming home")
	assert_eq(_reached(rig.runner, "aborted"), 1)


func test_a_delay_switch_starts_every_link_in_turn() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["trains", 0]]]]),
		"trains": _n("SeqAct_DelaySwitch", [["Link 1", [["first", 0]]], ["Link 2", [["second", 0]]], ["Aborted", [["aborted", 0]]]],
				{props = {LinkCount = 2}, vars = {Delay = ["wait"]}}),
		"first": _probe("first"), "second": _probe("second"), "aborted": _probe("aborted"),
	}, {"wait": {cls = "SeqVar_Float", value = {FloatValue = 0.2}}})
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "first"), 0, "it waits before the first link too")
	await step(16)
	assert_eq([_reached(rig.runner, "first"), _reached(rig.runner, "second")], [1, 0])
	await step(30)
	assert_eq([_reached(rig.runner, "first"), _reached(rig.runner, "second")], [1, 1], "the second train never left")
	assert_eq(_reached(rig.runner, "aborted"), 0)


func test_a_remote_event_crosses_packages_whatever_its_case() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["send", 0]]]]),
		"send": _n("SeqAct_ActivateRemoteEvent", [["Out", [["after", 0]]]], {props = {EventName = "BigDoorClosed"}}),
		"hear": _n("SeqEvent_RemoteEvent", [["Out", [["heard", 0]]]], {package = "other", props = {EventName = "bigdoorclosed"}}),
		"heard": _probe("heard"), "after": _probe("after"),
	})
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "heard"), 1)
	assert_eq(_reached(rig.runner, "after"), 1, "and the sender carries on")


func test_a_sub_sequence_is_entered_by_its_port_and_left_by_its_finish() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["sub", 1]]]]),
		"sub": {cls = "Sequence", package = "p", name = "Sub", ins = ["A", "B"], ports = ["in_a", "in_b"],
				outs = [{name = "Done", to = [["after", 0]], from = "finish"}]},
		"in_a": _n("SeqEvent_SequenceActivated", [["Out", [["wrong", 0]]]]),
		"in_b": _n("SeqEvent_SequenceActivated", [["Out", [["finish", 0]]]]),
		"finish": _n("SeqAct_FinishSequence", [], {sequence = "sub"}),
		"wrong": _probe("wrong"), "after": _probe("after"),
	})
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "wrong"), 0, "input B is not input A")
	assert_eq(_reached(rig.runner, "after"), 1)


func test_a_matinee_takes_its_time_and_fires_its_event_track_one_way() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["door", 0]]]]),
		"back": _n("SeqEvent_RemoteEvent", [["Out", [["door", 1]]]]),
		"door": _n("SeqAct_Interp", [["Completed", [["completed", 0]]], ["Aborted", [["reversed", 0]]],
				["Open", [["opened", 0]]], ["Close", [["closed", 0]]]],
				{length = 0.2, events_at = [
					{name = "Open", time = 0.0, forwards = true, backwards = false},
					{name = "close", time = 0.1, forwards = false, backwards = true}]}),
		"completed": _probe("completed"), "reversed": _probe("reversed"),
		"opened": _probe("opened"), "closed": _probe("closed"),
	})
	_event(rig.runner, "go")
	assert_eq(_reached(rig.runner, "opened"), 1, "a key at the start fires on the start")
	assert_eq(_reached(rig.runner, "completed"), 0, "and the sequence has not run yet")
	await step(15)
	assert_eq(_reached(rig.runner, "completed"), 1)
	assert_eq(_reached(rig.runner, "closed"), 0, "a backwards-only key stays quiet going forwards")
	_event(rig.runner, "back")
	await step(15)
	assert_eq(_reached(rig.runner, "closed"), 1, "and fires on the way back, whatever its case")
	assert_eq(_reached(rig.runner, "completed"), 1, "the way back does NOT complete: a door wired Completed -> Reverse would never rest")
	assert_eq(_reached(rig.runner, "reversed"), 1, "it ends on the second output, whatever this build labels it")


func test_a_class_nobody_has_taught_it_is_passed_through_and_counted() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["ai", 0]]]]),
		"ai": _n("SeqAct_AIMoveToActor", [["Out", [["out", 0]]], ["Failed", [["failed", 0]]], ["Finished", [["finished", 0]]]]),
		"out": _probe("out"), "failed": _probe("failed"), "finished": _probe("finished"),
	})
	_event(rig.runner, "go")
	assert_eq([_reached(rig.runner, "out"), _reached(rig.runner, "finished"), _reached(rig.runner, "failed")], [1, 1, 0])
	assert_eq(rig.runner.unknown.get("SeqAct_AIMoveToActor", 0), 1, "what is missing can be read off, not guessed at")


func test_streaming_finishes_when_the_level_has_settled_and_wakes_the_new_package() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["unload", 1]]]]),
		"unload": _n("SeqAct_MultiLevelStreaming", [["Finished", [["load", 0]]]], {levels = ["a"]}),
		"load": _n("SeqAct_MultiLevelStreaming", [["Finished", [["door", 0]]]], {levels = ["b"]}),
		"door": _probe("door"),
		"hello": _n("SeqEvent_LevelLoaded", [["Loaded and Visible", [["woke", 0]]]], {package = "b"}),
		"woke": _probe("woke"),
		"asleep": _n("SeqEvent_RemoteEvent", [["Out", [["dreamt", 0]]]], {package = "b", props = {EventName = "x"}}),
		"dreamt": _probe("dreamt"),
	}, {}, true)
	var presence: PackagePresence = rig.presence
	assert_true(presence.present.has("a") and not presence.present.has("b"), "the start snapshot")
	_event(rig.runner, "asleep")
	assert_eq(_reached(rig.runner, "dreamt"), 0, "a package that is not loaded has no Kismet")
	_event(rig.runner, "go")
	await step(3)
	assert_true(presence.present.has("b") and not presence.present.has("a"), "unloaded, then loaded")
	assert_eq(_reached(rig.runner, "door"), 1, "the door waited for the load's Finished")
	assert_eq(_reached(rig.runner, "woke"), 1, "and the package that arrived had its LevelLoaded")


func test_a_respawn_forgets_what_the_last_life_did() -> void:
	var rig := await _runner({
		"once": _n("SeqEvent_RemoteEvent", [["Out", [["gate", 2], ["a", 0]]]]),
		"gate": _n("SeqAct_Gate", [["Out", []]]),
		"a": _probe("a"),
	}, {}, true)
	_event(rig.runner, "once")
	_event(rig.runner, "once")
	assert_eq(_reached(rig.runner, "a"), 1)
	assert_false(rig.runner._state["gate"]["open"], "the gate was shut")
	rig.presence.restore("Start")
	assert_false(rig.runner._state.has("gate"), "and is as the level was built again")
	_event(rig.runner, "once")
	assert_eq(_reached(rig.runner, "a"), 2, "as is the event's one firing")


func test_a_collision_type_means_what_ue3_means_by_it() -> void:
	# A wall is solid only when it BLOCKS; a volume that hurts listens when it
	# blocks or touches. Steam is both, switched by one action.
	var nodes := {}
	for type: String in ["COLLIDE_NoCollision", "COLLIDE_TouchAll", "COLLIDE_BlockAll", "COLLIDE_BlockWeapons", ""]:
		var props := {CollisionType = type, bCollideActors = true} if type != "" else {}
		nodes["ev_" + type] = _n("SeqEvent_RemoteEvent", [["Out", [["set_" + type, 0]]]])
		nodes["set_" + type] = _n("SeqAct_ChangeCollision", [["Out", []]], {props = props, vars = {Target = ["wall", "steam"]}})
	var rig := await _runner(nodes, {"wall": {cls = "SeqVar_Object", actor = "p.Wall"}, "steam": {cls = "SeqVar_Object", actor = "p.Steam"}})
	var wall := StaticBody3D.new()
	wall.set_meta(KismetRunner.ACTOR_META, "p.Wall")
	var steam := Area3D.new()
	steam.set_meta(KismetRunner.ACTOR_META, "p.Steam")
	rig.root.add_child(wall)
	rig.root.add_child(steam)
	rig.runner.bind(rig.root)
	var expected := {"COLLIDE_NoCollision": [false, false], "COLLIDE_TouchAll": [false, true],
		"COLLIDE_BlockAll": [true, true], "COLLIDE_BlockWeapons": [false, false], "": [true, true]}
	for type: String in expected:
		_event(rig.runner, "ev_" + type)
		assert_eq([wall.collision_layer != 0, steam.collision_layer != 0], expected[type],
				"%s: [wall solid, steam hurts]; the leftover bCollideActors beside it decides nothing" % (type if type != "" else "unwritten (CustomDefault)"))


func test_what_starts_off_is_off_until_kismet_says_and_again_after_a_respawn() -> void:
	var rig := await _runner({
		"on": _n("SeqEvent_RemoteEvent", [["Out", [["set", 0]]]]),
		"set": _n("SeqAct_ChangeCollision", [["Out", []]], {props = {CollisionType = "COLLIDE_TouchAll"}, vars = {Target = ["crush"]}}),
	}, {"crush": {cls = "SeqVar_Object", actor = "p.Crush"}}, true)
	rig.runner.graph.actors = {"p.Crush": {cls = "PhysicsVolume", package = "p", starts_off = true}}
	var crush := Area3D.new()
	crush.set_meta(KismetRunner.ACTOR_META, "p.Crush")
	rig.root.add_child(crush)
	rig.runner.bind(rig.root)
	assert_eq(crush.collision_layer, 0, "a door's crush volume does not hurt an open doorway")
	_event(rig.runner, "on")
	assert_ne(crush.collision_layer, 0, "it hurts while the door comes down")
	rig.presence.restore("Start")
	assert_eq(crush.collision_layer, 0, "and a respawn finds the doorway safe again")


func test_the_actions_on_an_actor_run_and_do_what_they_say() -> void:
	var nodes := {
		"hide": _n("SeqEvent_RemoteEvent", [["Out", [["hidden", 0]]]]),
		"hidden": _n("SeqAct_ToggleHidden", [["Out", []]], {vars = {Target = ["thing"]}}),
		"show": _n("SeqEvent_RemoteEvent", [["Out", [["hidden", 1]]]]),
		"off": _n("SeqEvent_RemoteEvent", [["Out", [["toggle", 1]]]]),
		"flip": _n("SeqEvent_RemoteEvent", [["Out", [["toggle", 2]]]]),
		"toggle": _n("SeqAct_Toggle", [["Out", []]], {vars = {Target = ["thing"], Bool = ["flag"]}, events = ["deaf"]}),
		"deaf": _n("SeqEvent_RemoteEvent", [["Out", [["heard", 0]]]], {props = {MaxTriggerCount = 0}}),
		"heard": _probe("heard"),
		"kill": _n("SeqEvent_RemoteEvent", [["Out", [["destroy", 0]]]]),
		"destroy": _n("SeqAct_Destroy", [["Out", []]], {vars = {Target = ["thing"]}}),
		"lift": _n("SeqEvent_RemoteEvent", [["Out", [["in_lift", 0]]]]),
		"in_lift": _n("SeqAct_TdInElevator", [["Out", [["rode", 0]]]]),
		"rode": _probe("rode"),
		"dice": _n("SeqEvent_RemoteEvent", [["Out", [["random", 0]]]], {props = {MaxTriggerCount = 0}}),
		"random": _n("SeqAct_RandomSwitch", [["Link 1", [["r", 0]]], ["Link 2", [["r", 0]]]], {props = {LinkCount = 2, bAutoDisableLinks = true}}),
		"r": _probe("r"),
		"ask": _n("SeqEvent_RemoteEvent", [["Out", [["compare", 0]]]]),
		"compare": _n("SeqCond_CompareInt", [["A <= B", [["le", 0]]], ["A > B", [["gt", 0]]], ["A == B", [["eq", 0]]]],
				{vars = {A = ["three"]}, props = {ValueB = 3}}),
		"le": _probe("le"), "gt": _probe("gt"), "eq": _probe("eq"),
	}
	var rig := await _runner(nodes, {"thing": {cls = "SeqVar_Object", actor = "p.Thing"},
		"flag": {cls = "SeqVar_Bool", value = {bValue = true}}, "three": {cls = "SeqVar_Int", value = {IntValue = 3}}})
	var thing := StaticBody3D.new()
	thing.set_meta(KismetRunner.ACTOR_META, "p.Thing")
	var picture := MeshInstance3D.new()
	picture.name = "Mesh"
	picture.visible = false
	thing.add_child(picture)
	rig.root.add_child(thing)
	rig.runner.bind(rig.root)
	var runner: KismetRunner = rig.runner

	_event(runner, "show")
	assert_true(picture.visible, "a placement the original starts hidden has its MESH hidden: that is what is shown")
	_event(runner, "hide")
	assert_false(picture.visible)

	_event(runner, "off")
	assert_eq(thing.collision_layer, 0, "turned off")
	assert_false(runner._value("flag", true), "and the linked Bool with it")
	_event(runner, "deaf")
	assert_eq(_reached(runner, "heard"), 0, "and the linked event no longer listens")
	_event(runner, "flip")
	assert_ne(thing.collision_layer, 0, "toggled back on")
	_event(runner, "deaf")
	assert_eq(_reached(runner, "heard"), 1)

	_event(runner, "kill")
	assert_eq(thing.collision_layer, 0, "destroyed: gone from the level, the node kept for the respawn")
	_event(runner, "lift")
	assert_eq(_reached(runner, "rode"), 1, "with no player to restrict it still passes on")
	for i in 3:
		_event(runner, "dice")
	assert_eq(_reached(runner, "r"), 2, "each link once, then nothing: auto-disabled and not looping")
	_event(runner, "ask")
	assert_eq([_reached(runner, "le"), _reached(runner, "gt"), _reached(runner, "eq")], [1, 0, 1], "3 against 3")


func test_a_press_fires_every_stage_the_original_gives_it() -> void:
	# A valve's stages. One level hangs its effect on Finished, the next on
	# Start; a press that named the stages it knew lost the water valve.
	var rig := await _runner({
		"valve": _n("SeqEvent_TdUsed", [["Start", [["started", 0]]], ["Looping", []], ["Last turn", []],
				["Finished", [["finished", 0]]], ["Aborted", [["aborted", 0]]]], {originator = "p.Valve"}),
		"started": _probe("started"), "finished": _probe("finished"), "aborted": _probe("aborted"),
	})
	rig.runner._on_used("p.Valve")
	assert_eq([_reached(rig.runner, "started"), _reached(rig.runner, "finished"), _reached(rig.runner, "aborted")], [1, 1, 0])
	rig.runner._on_used("p.Valve")
	assert_eq(_reached(rig.runner, "started"), 1, "and a press is ONE firing of the event, whatever its stages")


func test_a_sub_sequence_can_be_entered_as_often_as_it_is_called() -> void:
	# A lift's "open the car doors": once at the bottom, once at the top.
	var rig := await _runner({
		"call": _n("SeqEvent_RemoteEvent", [["Out", [["doors", 0]]]], {props = {MaxTriggerCount = 0}}),
		"doors": {cls = "Sequence", package = "p", name = "Doors", ins = ["open"], ports = ["enter"], outs = []},
		"enter": _n("SeqEvent_SequenceActivated", [["Out", [["opened", 0]]]]),
		"opened": _probe("opened"),
	})
	_event(rig.runner, "call")
	_event(rig.runner, "call")
	assert_eq(_reached(rig.runner, "opened"), 2, "a sub-sequence is a subroutine, not a one-shot")


func test_a_package_arriving_does_not_undo_what_its_own_kismet_switched_off() -> void:
	# A lift's doorway wall: its package's LevelLoaded switches it off, and the
	# package's nodes are brought in over the frames AFTER that.
	var rig := await _runner({
		"loaded": _n("SeqEvent_LevelLoaded", [["Loaded and Visible", [["open_up", 0]]]], {package = "b"}),
		"open_up": _n("SeqAct_ChangeCollision", [["Out", []]], {package = "b",
				props = {CollisionType = "COLLIDE_NoCollision"}, vars = {Target = ["wall"]}}),
		"board": _n("SeqEvent_RemoteEvent", [["Out", [["shut_in", 0]]]], {package = "b"}),
		"shut_in": _n("SeqAct_ChangeCollision", [["Out", []]], {package = "b",
				props = {CollisionType = "COLLIDE_BlockAll"}, vars = {Target = ["wall"]}}),
	}, {"wall": {cls = "SeqVar_Object", actor = "b.Wall"}}, true)
	# Built before the level opens, as a level's walls are.
	var graph: KismetGraph = rig.runner.graph
	rig.root.queue_free()
	await step(1)
	var root := Node3D.new()
	var wall := StaticBody3D.new()
	wall.set_meta(KismetRunner.ACTOR_META, "b.Wall")
	wall.set_meta(PackagePresence.PACKAGE_META, "b")
	root.add_child(wall)
	var presence := PackagePresence.new()
	presence.snapshots = {"Start": PackedStringArray(["a"])}
	presence.start = "Start"
	presence.managed = PackedStringArray(["a", "b"])
	var runner := KismetRunner.new()
	runner.graph = graph
	runner.streamed = PackedStringArray(["a", "b"])
	presence.add_child(runner)
	root.add_child(presence)
	add_child_autofree(root)
	await step(3)
	assert_eq(wall.collision_layer, 0, "its package is not in the level")
	presence.load_packages(PackedStringArray(["b"]), "test")
	await step(3)
	assert_eq(wall.collision_layer, 0, "in the level now, and switched off by its own LevelLoaded: NOT back on")
	_event(runner, "board")
	assert_ne(wall.collision_layer, 0, "solid once the button shuts the rider in")
	presence.unload_packages(PackedStringArray(["b"]), "test")
	await step(3)
	assert_eq(wall.collision_layer, 0, "and gone with its package")


func test_a_sequence_runs_at_the_rate_its_variable_holds_and_enters_where_it_is_told() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["roll", 0]]]]),
		"roll": _n("SeqAct_Interp", [["Completed", [["done", 0]]], ["Aborted", []]],
				{length = 4.0, vars = {PlayRate = ["speed"]}, props = {bForceStartPos = true, ForceStartPosition = 3.0}}),
		"done": _probe("done"),
		"faster": _n("SeqEvent_RemoteEvent", [["Out", [["set", 0]]]]),
		"set": _n("SeqAct_SetFloat", [["Out", []]], {vars = {Target = ["speed"], Value = ["half"]}}),
	}, {"speed": {cls = "SeqVar_Float"}, "half": {cls = "SeqVar_Float", value = {FloatValue = 0.5}}})
	_event(rig.runner, "go")
	assert_almost_eq(float(rig.runner._state["roll"]["at"]), 3.0, 0.001, "entered where ForceStartPosition says")
	await step(30)
	assert_almost_eq(float(rig.runner._state["roll"]["at"]), 3.0, 0.001, "a rate of 0 -- the variable's start -- is standing still")
	_event(rig.runner, "faster")
	await step(60)
	assert_almost_eq(float(rig.runner._state["roll"]["at"]), 3.5, 0.02, "half speed for a second")


func test_a_looping_sequence_fires_its_key_at_zero_on_every_lap() -> void:
	var rig := await _runner({
		"go": _n("SeqEvent_RemoteEvent", [["Out", [["piece", 0]]]]),
		"piece": _n("SeqAct_Interp", [["Completed", [["done", 0]]], ["Aborted", []], ["Swap", [["swapped", 0]]]],
				{length = 0.2, props = {bLooping = true},
				events_at = [{name = "swap", time = 0.0, forwards = true, backwards = true}]}),
		"swapped": _probe("swapped"), "done": _probe("done"),
	})
	_event(rig.runner, "go")
	await step(40)
	assert_gt(_reached(rig.runner, "swapped"), 2, "once on the play and once for every lap after it")
	assert_eq(_reached(rig.runner, "done"), 0, "a loop never completes")


func test_a_swapped_mesh_changes_what_is_touched_and_is_not_made_solid() -> void:
	# The subway's tunnel piece: it never blocks, it TOUCHES, and what it
	# touches with is whatever mesh the last lap gave it.
	var clear := ArrayMesh.new()
	var beam := ArrayMesh.new()
	beam.set_meta("simple_shapes", [BoxShape3D.new(), BoxShape3D.new()])
	var beam_path := "user://test_kismet_beam.res"
	ResourceSaver.save(beam, beam_path)
	var rig := await _runner({
		"hit": _n("SeqEvent_Touch", [["Touched", []], ["UnTouched", []]], {originator = "p.Piece"}),
		"lap": _n("SeqEvent_RemoteEvent", [["Out", [["swap", 0]]]]),
		"swap": _n("SeqAct_SetStaticMesh", [["Out", []]], {mesh_path = beam_path, vars = {Target = ["piece"]}}),
	}, {"piece": {cls = "SeqVar_Object", actor = "p.Piece"}})
	var piece := AnimatableBody3D.new()
	piece.set_meta(KismetRunner.ACTOR_META, "p.Piece")
	piece.set_meta("me_collision", "none")
	var picture := MeshInstance3D.new()
	picture.name = "Mesh"
	picture.mesh = clear
	piece.add_child(picture)
	rig.root.add_child(piece)
	rig.runner.bind(rig.root)
	var touch := piece.get_node_or_null("KismetTouch") as Area3D
	assert_not_null(touch, "a mesh that originates a Touch gets an area to be touched by")
	assert_eq(touch.get_child_count(), 0, "a clear piece touches nothing")
	_event(rig.runner, "lap")
	assert_eq(picture.mesh.get_meta("simple_shapes", []).size(), 2, "the beam is in")
	assert_eq(touch.get_child_count(), 2, "and is what touches now")
	assert_eq(piece.find_children("*", "CollisionShape3D", false, false).size(), 0,
			"built with no collision, it is not made a wall by being swapped")
	rig.presence_free = true
	rig.runner._forget_everything()
	assert_eq(picture.mesh, clear, "a respawn gives the piece its own mesh back")
	await step(1)
	assert_eq(touch.get_child_count(), 0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(beam_path))


func test_a_factory_of_scenery_puts_it_in_and_a_respawn_takes_it_out() -> void:
	# The subway's ride ends by spawning four still tunnel pieces and only
	# THEN hiding the four that rolled: with the factory waved through, the
	# hide ran alone and the player arrived in a tunnel with no tunnel.
	var mesh_path := "user://test_kismet_piece.res"
	ResourceSaver.save(ArrayMesh.new(), mesh_path)
	var identity := [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]]
	var rig := await _runner({
		"end": _n("SeqEvent_RemoteEvent", [["Out", [["factory", 0]]]]),
		"factory": _n("SeqAct_ActorFactory", [["Finished", [["then", 0]]], ["Aborted", []]], {mesh_path = mesh_path,
				props = {SpawnCount = 2},
				spawn_points = [{position = [0.0, 0.0, 10.0], basis = identity}, {position = [0.0, 0.0, 20.0], basis = identity}]}),
		"then": _probe("then"),
		"other": _n("SeqEvent_RemoteEvent", [["Out", [["rigid", 0]]]]),
		"rigid": _n("SeqAct_ActorFactory", [["Finished", [["then", 0]]], ["Aborted", []]]),
	})
	rig.runner.bind(rig.root)
	_event(rig.runner, "end")
	var made: Array = rig.runner.find_children("*", "MeshInstance3D", false, false)
	assert_eq(made.size(), 2, "one at each spawn point")
	assert_eq(made.map(func(n: Node3D) -> float: return n.global_position.z), [10.0, 20.0])
	assert_eq(_reached(rig.runner, "then"), 1, "and only then whatever waited on it")
	_event(rig.runner, "other")
	assert_eq(_reached(rig.runner, "then"), 2, "a factory of anything else makes nothing and passes the signal on")
	rig.runner._forget_everything()
	await step(1)
	assert_eq(rig.runner.find_children("*", "MeshInstance3D", false, false).size(), 0, "what a life spawned goes with it")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(mesh_path))


func test_a_fall_on_back_is_known_and_passes_its_signal_on() -> void:
	var made := await _runner({
		"e": _n("SeqEvent_LevelBeginning", [["Out", [["fall", 0]]]]),
		"fall": _n("SeqAct_TdFallOnBack", [["Out", [["after", 0]]]]),
		"after": _probe("after"),
	})
	var runner: KismetRunner = made["runner"]
	_event(runner, "e")
	assert_eq(_reached(runner, "after"), 1, "what follows the knock-down still runs")
	assert_false(runner.unknown.has("SeqAct_TdFallOnBack"), "and the knock-down itself is not an unknown any more")


func test_a_fight_nobody_turns_up_to_is_over_as_it_begins() -> void:
	var made := await _runner({
		"e": _n("SeqEvent_LevelBeginning", [["Out", [["spawn", 0], ["spawn", 2]]]]),
		"spawn": _n("SeqAct_TdActorFactory", [["Finished", [["done", 0]]], ["Aborted", [["aborted", 0]]],
			["All Dead", [["dead", 0]]], ["Spawned 1", [["spawned", 0]]]]),
		"done": _probe("done"), "aborted": _probe("aborted"), "dead": _probe("dead"), "spawned": _probe("spawned"),
	})
	var runner: KismetRunner = made["runner"]
	_event(runner, "e")
	assert_eq(_reached(runner, "dead"), 1, "what waits for the fight to end does not wait for ever; and Disable is no fight")
	assert_eq(_reached(runner, "spawned"), 1, "what the spawning sets going still goes")
	assert_eq(_reached(runner, "done"), 1)
	assert_eq(_reached(runner, "aborted"), 0)


func test_a_way_that_opens_on_gunfire_is_open_from_the_start() -> void:
	var made := await _runner({
		"shot": _n("SeqEvent_RemoteEvent", [["Out", [["open", 0]]]], {props = {EventName = "servers_destroyed"}}),
		"open": _probe("open"),
		"other": _n("SeqEvent_RemoteEvent", [["Out", [["not_yet", 0]]]], {props = {EventName = "something_else"}}),
		"not_yet": _probe("not_yet"),
	})
	assert_eq(_reached(made["runner"], "open"), 1)
	assert_eq(_reached(made["runner"], "not_yet"), 0)


func test_an_emitter_is_switched_on_by_the_graph_and_off_again_by_a_respawn() -> void:
	var made := await _runner({})
	var runner: KismetRunner = made["runner"]
	var holder := Node3D.new()
	var steam := GPUParticles3D.new()
	steam.emitting = false
	holder.add_child(steam)
	add_child_autofree(holder)
	runner._actors["p.Emitter_0"] = [holder]
	runner._set_actor("p.Emitter_0", "on", 1)
	assert_true(steam.emitting)
	runner._restore_actor("p.Emitter_0")
	assert_false(steam.emitting)


func test_an_emitter_that_plays_once_plays_again_each_time_it_is_turned_on() -> void:
	var made := await _runner({})
	var runner: KismetRunner = made["runner"]
	var holder := Node3D.new()
	var blast := GPUParticles3D.new()
	blast.one_shot = true
	blast.emitting = false
	holder.add_child(blast)
	add_child_autofree(holder)
	runner._actors["p.Emitter_1"] = [holder]
	runner._set_actor("p.Emitter_1", "on", 1)
	assert_true(blast.emitting)
	# Gone out by itself, as the node does at the end of its one cycle.
	blast.emitting = false
	runner._set_actor("p.Emitter_1", "on", 1)
	assert_true(blast.emitting, "a second blast never came")


func test_a_toggle_track_switches_its_groups_actors_at_its_keys() -> void:
	var made := await _runner({
		"start": _n("SeqEvent_LevelLoaded", [["Out", [["blast", 0]]]]),
		"blast": _n("SeqAct_Interp", [["Completed", []]], {length = 1.0, vars = {"Explo": ["flames"]}, toggles_at = [
			{group = "explo", time = 0.0, action = "on", forwards = true, backwards = true},
			{group = "explo", time = 0.5, action = "off", forwards = true, backwards = true}]}),
	}, {"flames": {cls = "SeqVar_Object", actor = "p.Emitter_1"}})
	var runner: KismetRunner = made["runner"]
	var holder := Node3D.new()
	var flames := GPUParticles3D.new()
	flames.emitting = false
	holder.add_child(flames)
	add_child_autofree(holder)
	runner._actors["p.Emitter_1"] = [holder]
	await wait_physics_frames(10)
	assert_true(runner._actor_on("p.Emitter_1"), "the key at 0 fires with the start")
	await wait_physics_frames(50)
	assert_false(runner._actor_on("p.Emitter_1"), "the key half way through never came")
	assert_false(flames.emitting)


func test_a_fight_there_is_nobody_to_have_is_won() -> void:
	var made := await _runner({
		"start": _n("SeqEvent_LevelLoaded", [["Out", [["begins", 0]]]]),
		"begins": _n("SeqAct_ActivateRemoteEvent", [["Out", []]], {props = {EventName = "First_Celeste_Fight"}}),
		"fight": _n("SeqEvt_TdCelesteBossFight", [["Lost", [["lost", 0]]], ["Disarmed", [["won", 0]]]]),
		"lost": _probe("lost"),
		"won": _probe("won"),
	})
	await wait_physics_frames(200)
	assert_eq(_reached(made["runner"], "won"), 1)
	assert_eq(_reached(made["runner"], "lost"), 0)


func test_what_has_to_be_shot_on_its_way_past_is_hit_once_it_has_come() -> void:
	var made := await _runner({
		"start": _n("SeqEvent_LevelLoaded", [["Out", [["comes", 0]]]]),
		"comes": _n("SeqAct_ActivateRemoteEvent", [["Out", []]], {props = {EventName = "truckapp"}}),
		"hit": _n("SeqEvent_TakeDamage", [["Out", [["stopped", 0]]]],
			{originator = "convoy_chase_spt.DynamicBlockingVolume_0", props = {MaxTriggerCount = 2}}),
		"stopped": _probe("stopped"),
	})
	await wait_physics_frames(30)
	assert_eq(_reached(made["runner"], "stopped"), 0, "not before it is on screen")
	await wait_physics_frames(200)
	assert_eq(_reached(made["runner"], "stopped"), 1)


func test_a_cutscene_is_played_through_in_a_frame_and_its_keys_fire_in_order() -> void:
	var made := await _runner({
		"e": _n("SeqEvent_LevelBeginning", [["Out", [["cs", 0]]]]),
		"cs": _n("SeqAct_Interp", [["Completed", [["end", 0]]], ["Aborted", []], ["late", [["gate", 0]]], ["early", [["gate", 1]]]],
			{length = 18.0, cutscene = true, events_at = [
				{name = "late", time = 12.0, forwards = true, backwards = true},
				{name = "early", time = 3.0, forwards = true, backwards = true}]}),
		# Shut until `early` opens it; `late` is what asks to go through.
		"gate": _n("SeqAct_Gate", [["Out", [["through", 0]]]], {props = {bOpen = false}}),
		"end": _probe("end"), "through": _probe("through"),
	})
	var runner: KismetRunner = made["runner"]
	_event(runner, "e")
	await step(3)
	assert_eq(_reached(runner, "end"), 1, "eighteen seconds of nothing are not sat through")
	assert_eq(_reached(runner, "through"), 1, "and the key at 3 s came before the key at 12 s, whatever order they are listed in")


func test_a_touch_volume_barely_proud_of_its_floor_is_felt_by_a_body_hovering_on_it() -> void:
	var rig := await _runner({"hit": _n("SeqEvent_Touch", [["Touched", []]], {originator = "p.Plate"})})
	var plate := Area3D.new()
	plate.set_meta(KismetRunner.ACTOR_META, "p.Plate")
	plate.collision_mask = 1
	var felt := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(4.0, 0.2, 4.0)
	felt.shape = slab
	plate.add_child(felt)
	rig.root.add_child(plate)
	# Its top 13 mm over a floor at 0, and a body 20 mm over it.
	plate.position.y = 0.013 - 0.1
	var body := CharacterBody3D.new()
	var stood := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, 1.8, 0.6)
	stood.shape = box
	body.add_child(stood)
	rig.root.add_child(body)
	body.position.y = 0.02 + 0.9
	await step(3)
	assert_false(plate.overlaps_body(body), "the rig does not leave the gap it is about")
	rig.runner.bind(rig.root)
	await step(3)
	assert_true(plate.overlaps_body(body), "standing on the plate does not touch it")


func test_a_door_opens_to_a_kick_on_its_target_and_not_to_a_touch() -> void:
	var rig := await _runner({
		"kick": _n("SeqEvent_TakeDamage", [["Out", [["door", 0]]]], {originator = "p.Target", props = {MaxTriggerCount = 0}}),
		"door": _probe("door"),
	})
	var placed := Node3D.new()
	placed.set_meta(KismetRunner.ACTOR_META, "p.Target")
	var picture := MeshInstance3D.new()
	picture.name = "Mesh"
	var plate := BoxMesh.new()
	plate.size = Vector3(1.0, 2.0, 0.1)
	picture.mesh = plate
	picture.visible = false
	placed.add_child(picture)
	rig.root.add_child(placed)
	rig.runner.graph.actors = {"p.Target": {interactable = true}}
	rig.runner.bind(rig.root)
	await step(2)
	var toucher := _Toucher.new()
	var kicker := CharacterBody3D.new()
	rig.root.add_child(toucher)
	rig.root.add_child(kicker)
	rig.runner._on_touch(toucher, "p.Target", true)
	assert_eq(_reached(rig.runner, "door"), 0, "brushing past it opened the door")
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0))
	var hit: Dictionary = placed.get_world_3d().direct_space_state.intersect_ray(ray)
	assert_true(not hit.is_empty() and BargeMove.is_interactable(hit.collider), "a kick finds nothing to land on")
	ray.collision_mask = 1
	assert_true(placed.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), "it stands in the way of a body")
	BargeMove.hit_object(kicker, hit.collider, hit.position, hit.normal)
	assert_eq(_reached(rig.runner, "door"), 1, "the kick did not open it")


func test_only_an_untouched_stand_in_box_gives_way_to_the_trigger() -> void:
	for moved: bool in [false, true]:
		var checkpoint: Checkpoint = autofree(Checkpoint.new())
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3.ONE * Checkpoint.STAND_IN_M
		collision.shape = box
		if moved:
			collision.position.y = 1.0
		checkpoint.add_child(collision)
		KismetRunner.retire_stand_in(checkpoint)
		assert_eq(collision.disabled, not moved, "placed by hand: %s" % moved)


func test_a_gate_onto_the_next_stretch_lets_a_touch_through_that_came_early() -> void:
	for leads_on: bool in [true, false]:
		var rig := await _runner({
			"touch": _n("SeqEvent_Touch", [["Touched", [["gate", 0]]]]),
			"shut": _n("SeqEvent_RemoteEvent", [["Out", [["gate", 1]]]]),
			"gate": _n("SeqAct_Gate", [["Out", [["save", 0]]]], {props = {bOpen = false, AutoCloseCount = 1}}),
			"save": _n("SeqAct_DisableLoadFromLastCheckpoint" if leads_on else "SeqAct_Nothing", [["Out", [["load", 0]]]]),
			"load": _n("SeqAct_MultiLevelStreaming", [["Finished", [["through", 0]]]], {levels = []}),
			"through": _probe("through"),
		})
		_event(rig.runner, "touch")
		assert_eq(_reached(rig.runner, "through"), 0)
		_event(rig.runner, "shut")
		assert_eq(_reached(rig.runner, "through"), int(leads_on))


func test_a_zone_hung_from_a_train_goes_with_it() -> void:
	var runner := KismetRunner.new()
	var graph := KismetGraph.new()
	graph.nodes = {"touch": _n("SeqEvent_Touch", [["Touched", []]], {originator = "p.Zone"})}
	graph.actors = {"p.Zone": {base = "p.Train"}}
	runner.graph = graph
	var level := Node3D.new()
	var train := Node3D.new()
	train.set_meta(KismetRunner.ACTOR_META, "p.Train")
	var zone := Area3D.new()
	zone.set_meta(KismetRunner.ACTOR_META, "p.Zone")
	zone.position = Vector3(0, 4, 0)
	level.add_child(train)
	level.add_child(runner)
	runner.add_child(zone)
	add_child_autofree(level)
	await step(2)
	runner.bind(level)
	train.position.z = -300.0
	assert_eq(zone.global_position, Vector3(0, 4, -300))


## What starts without a body is switched off alone: a volume hung on it that ends
## the chapter is still felt.
func test_switching_a_train_off_leaves_the_zone_on_its_roof_on() -> void:
	var runner := KismetRunner.new()
	var graph := KismetGraph.new()
	graph.nodes = {"touch": _n("SeqEvent_Touch", [["Touched", []]], {originator = "p.Zone"})}
	graph.actors = {"p.Zone": {base = "p.Train"}, "p.Train": {starts_off = true}}
	runner.graph = graph
	var level := Node3D.new()
	var train := AnimatableBody3D.new()
	train.set_meta(KismetRunner.ACTOR_META, "p.Train")
	train.collision_layer = 1
	var zone := Area3D.new()
	zone.set_meta(KismetRunner.ACTOR_META, "p.Zone")
	zone.collision_mask = 1
	level.add_child(train)
	level.add_child(runner)
	runner.add_child(zone)
	add_child_autofree(level)
	await step(2)
	runner.bind(level)
	assert_eq(train.collision_layer, 0, "the train starts solid")
	assert_eq(zone.collision_mask, 1, "the zone on it was switched off with it")


## A box that kills is felt where it is: raised as far as the one that ends the
## chapter just over it, it takes whoever lands there first.
func test_a_riding_zone_that_kills_is_not_felt_higher_than_it_is() -> void:
	var runner := KismetRunner.new()
	var graph := KismetGraph.new()
	graph.nodes = {
		"hit": _n("SeqEvent_Touch", [["Touched", [["gate", 0]]]], {originator = "p.Front"}),
		"gate": _n("SeqAct_Gate", [["Out", [["fail", 0]]]]),
		"fail": _n("SeqAct_TdPlayerFail"),
		"won": _n("SeqEvent_Touch", [["Touched", [["end", 0]]]], {originator = "p.Roof"}),
		"end": _probe("end"),
	}
	runner.graph = graph
	autofree(runner)
	runner._nodes = graph.nodes
	runner._events_of = {"p.Front": ["hit"], "p.Roof": ["won"]}
	assert_true(runner._kills("p.Front"))
	assert_false(runner._kills("p.Roof"))


## A cutscene that leads on only when it is skipped leads on when it is over too.
func test_a_cutscene_with_nothing_after_it_but_the_skip_goes_on_from_that() -> void:
	for plain: bool in [false, true]:
		var made := await _runner({
			"e": _n("SeqEvent_LevelBeginning", [["Out", [["cs", 0]]]]),
			"cs": _n("SeqAct_Interp", [["Completed", [["after", 0]] if plain else []], ["Aborted", [["skipped", 0]]]],
				{length = 0.05, cutscene = true}),
			"after": _probe("after"), "skipped": _probe("skipped"),
		})
		_event(made["runner"], "e")
		await step(10)
		assert_eq(_reached(made["runner"], "skipped"), 0 if plain else 1)
		assert_eq(_reached(made["runner"], "after"), 1 if plain else 0)


func test_a_checkpoint_loaded_is_also_activated() -> void:
	var made := await _runner({
		"l": _n("SeqEvt_TdCheckpointLoaded", [["Out", [["loaded", 0]]]], {originator = "p.Start"}),
		"a": _n("SeqEvt_TdCheckpointActivated", [["Out", [["activated", 0]]]], {originator = "p.Start"}),
		"loaded": _probe("loaded"), "activated": _probe("activated"),
	})
	var runner: KismetRunner = made["runner"]
	runner.checkpoint_actors = {"Start": "p.Start"}
	runner._start_level("Start")
	assert_eq(_reached(runner, "loaded"), 1)
	assert_eq(_reached(runner, "activated"), 1)

func test_damage_wired_back_into_itself_lasts_until_its_gate_closes() -> void:
	var made := await _runner({
		"on": _n("SeqEvent_LevelBeginning", [["Out", [["gate", 0], ["after", 0]]]]),
		"gate": _n("SeqAct_Gate", [["Out", [["steam", 0], ["count", 0]]]]),
		"steam": _n("SeqAct_CauseDamageRadial", [["Out", [["gate", 0]]]]),
		"off": _n("SeqEvent_Console", [["Out", [["gate", 2]]]]),
		"count": _probe("count"), "after": _probe("after"),
	})
	var runner: KismetRunner = made["runner"]
	_event(runner, "on")
	assert_eq(_reached(runner, "after"), 1, "the endless damage starves nothing beside it")
	for i in 5:
		runner._physics_process(1.0 / 60.0)
	var hurt := _reached(runner, "count")
	assert_between(hurt, 4, 8, "once a tick")
	_event(runner, "off")
	for i in 5:
		runner._physics_process(1.0 / 60.0)
	assert_lte(_reached(runner, "count"), hurt + 1)
