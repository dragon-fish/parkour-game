extends ParkourTest

# PlayerSwap: a level keeps instancing the ME player, and with df selected the
# df player is what the level actually runs -- under the same name and
# transform, and in every export that named the ME node.

const BASE_LEVEL := "res://templates/base_level.tscn"

## A script with one export the df player cannot fill and one it can.
const HOLDER_SOURCE := """extends Node
@export var me_only: Player
@export var either: CharacterBody3D
"""

func after_each() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)

func test_with_df_selected_a_level_runs_the_df_player() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	var level: Arena = (load(BASE_LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await step(2)
	var player := level.get_node("Player")
	assert_true(player is PlayerDf, "the level's Player is not the df player")
	assert_eq(player.owner, level, "the df player lost the level as its owner")
	assert_eq(level.player, player, "Arena.player still names the ME node")
	assert_eq((level.get_node("DebugHud") as DebugHud).player, player,
		"DebugHud.player still names the ME node")
	assert_eq(level.find_children("*", "Player", true, false).size(), 0,
		"an ME player is still in the level")
	assert_ne(player.current_move_name(), &"", "Arena's setup did not reach the df player")

func test_with_me_selected_the_level_player_is_untouched() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_ME)
	var level: Arena = (load(BASE_LEVEL) as PackedScene).instantiate()
	var placed: Node = level.get_node("Player")
	add_child_autofree(level)
	await step(1)
	assert_same(level.get_node("Player"), placed, "the ME player was replaced")
	assert_true(placed is Player)
	assert_same(level.player, placed)

func test_the_swap_keeps_name_transform_index_and_redirects_exports() -> void:
	PlayerSwap.force_model_for_test(PlayerContract.MODEL_DF)
	var root := Node3D.new()
	var before := Node3D.new()
	before.name = "Before"
	root.add_child(before)
	before.owner = root
	var me: Node3D = (load(PlayerSwap.ME_SCENE) as PackedScene).instantiate()
	me.name = "Runner"
	me.transform = Transform3D(Basis(Vector3.UP, 0.7), Vector3(3.0, 2.0, -5.0))
	root.add_child(me)
	me.owner = root
	var holder := Node.new()
	var script := GDScript.new()
	script.source_code = HOLDER_SOURCE
	script.reload()
	holder.set_script(script)
	holder.name = "Holder"
	root.add_child(holder)
	holder.owner = root
	holder.set("me_only", me)
	holder.set("either", me)

	add_child_autofree(root)
	var player := root.get_node("Runner")
	assert_true(player is PlayerDf, "not swapped")
	assert_eq(player.get_index(), 1, "the df player moved in the child order")
	assert_same(player.owner, root, "the df player lost its owner")
	assert_true((player as Node3D).transform.is_equal_approx(
		Transform3D(Basis(Vector3.UP, 0.7), Vector3(3.0, 2.0, -5.0))),
		"the df player did not take the ME player's transform")
	assert_same(holder.get("either"), player, "a CharacterBody3D export was not redirected")
	assert_null(holder.get("me_only"), "an export typed Player was given the df player")
