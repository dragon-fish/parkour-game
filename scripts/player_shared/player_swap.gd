extends Node

# Autoload PlayerSwap. Puts the df player where a level placed the ME one,
# when the settings choose df.
#
# LEVELS KEEP INSTANCING scenes/player/player.tscn. Nothing about a level's
# file says which player runs in it; this decides at load, from
# SettingsStore's player_model.
#
# ZERO COST WITH ME SELECTED: the tree's node_added signal is connected only
# while df is the model, so the ME loading path runs exactly as it did before
# this existed.
#
# THE SWAP HAPPENS AS THE PLAYER'S PARENT ENTERS THE TREE. node_added fires
# for that parent before its children enter, and before the parent starts
# walking them -- so the ME node is taken out before its own _enter_tree or
# _ready runs, and the df node is the one every _ready() below the level root
# sees. DO NOT move it to the player's own node_added: by then its parent is
# busy adding children and refuses remove_child().
#
# REFERENCES ARE MOVED OVER BY HAND. A scene resolves its exported node
# references when it is instantiated, before anything enters the tree, so
# Arena.player and every other export naming the ME node already hold it. The
# swap rewrites each such export in the scene to the df node -- or to null
# where the export is typed for the ME player only (an export of type Player),
# which is how ME-only systems switch themselves off.

const ME_SCENE := "res://scenes/player/player.tscn"
const DF_SCENE := "res://scenes/player_df/player_df.tscn"

## Scenes whose player is never swapped: ME tools that stage the ME player's
## own clips and moves, and have nothing to show for any other body.
const ME_ONLY_SCENES: Array[String] = [
	"res://scenes/debug_levels/animation_lab.tscn",
]

## The environment override, me or df. WINS OVER THE SETTINGS FILE:
## tools/run_tests.ts sets it to me, so a machine whose owner plays df still
## runs the suite against the player the suite was written for.
const OVERRIDE_ENV := "PARKOUR_PLAYER_MODEL"

var model: StringName = PlayerContract.MODEL_ME
var _forced: StringName = &""
var _df_scene: PackedScene = null

func _ready() -> void:
	_forced = StringName(OS.get_environment(OVERRIDE_ENV))
	use_model(StringName(SettingsStore.load_settings().get("player_model", "me")))

## Which player levels get from now on. A level already loaded keeps the one it
## has: the model is chosen in the main menu, never mid-level.
func use_model(wanted: StringName) -> void:
	model = _forced if _forced != &"" else wanted
	if model != PlayerContract.MODEL_DF:
		model = PlayerContract.MODEL_ME
	var listening := get_tree().node_added.is_connected(_on_node_added)
	if model == PlayerContract.MODEL_DF and not listening:
		get_tree().node_added.connect(_on_node_added)
	elif model != PlayerContract.MODEL_DF and listening:
		get_tree().node_added.disconnect(_on_node_added)

## Sets the model for a test, ignoring the environment override. Pair with
## use_model(PlayerContract.MODEL_ME) in teardown.
func force_model_for_test(wanted: StringName) -> void:
	var kept := _forced
	_forced = &""
	use_model(wanted)
	_forced = kept

func _on_node_added(node: Node) -> void:
	for i in node.get_child_count():
		var child := node.get_child(i)
		if child.scene_file_path == ME_SCENE and not child.is_inside_tree() \
				and not (child.owner != null and child.owner.scene_file_path in ME_ONLY_SCENES):
			swap(child)

## Replaces `me` (an ME player not yet in the tree) with a df player under the
## same parent, name, index, transform and owner. Returns the df player.
func swap(me: Node3D) -> CharacterBody3D:
	if _df_scene == null:
		_df_scene = load(DF_SCENE)
	var df: CharacterBody3D = _df_scene.instantiate()
	var parent := me.get_parent()
	var index := me.get_index()
	# Read before remove_child(), which clears an owner that is no longer an
	# ancestor.
	var owner := me.owner
	var scope: Node = owner if owner != null else parent
	df.transform = me.transform
	df.set("body_profile", me.get("body_profile"))
	parent.remove_child(me)
	df.name = me.name
	parent.add_child(df)
	parent.move_child(df, index)
	df.owner = owner
	_redirect_references(scope, me, df)
	me.free()
	return df

## Every script property under `scope` holding `me` or one of its nodes, moved
## to the df player: `me` itself to `df`, a node inside it to the df node of
## the same name, if any.
func _redirect_references(scope: Node, me: Node, df: Node) -> void:
	var stack: Array[Node] = [scope]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			if child != df:
				stack.append(child)
		if node.get_script() == null:
			continue
		for property in node.get_property_list():
			if property.type != TYPE_OBJECT \
					or not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
				continue
			var held: Variant = node.get(property.name)
			if not (held is Node) or not is_instance_valid(held):
				continue
			if held != me and not me.is_ancestor_of(held):
				continue
			var replacement: Node = df if held == me \
				else df.find_child(String((held as Node).name), true, false)
			if replacement != null and not _accepts(property, replacement):
				replacement = null
			node.set(property.name, replacement)

## Whether a property of the declared type can hold `value`.
static func _accepts(property: Dictionary, value: Object) -> bool:
	var type_name: String = property.get("class_name", "")
	if type_name == "":
		return true
	if ClassDB.class_exists(type_name):
		return value.is_class(type_name)
	var script: Script = value.get_script()
	while script != null:
		if script.get_global_name() == type_name:
			return true
		script = script.get_base_script()
	return false
