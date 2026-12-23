extends RefCounted

## Whether a node of an extracted level is drawn, decided from what each of
## three parties last said: its package is in the level (PackagePresence), the
## level's Kismet shows it (KismetRunner), a cutscene is looking out of it
## (Puppet).
##
## DO NOT write `visible` on such a node directly. The original starts a third
## of its cutscene cast hidden, and a package arriving with a plain
## `visible = true` stood them all in the level before their scene: officers,
## and the headless body the first-person scenes are seen from.
##
## Not a class_name: a level is built headless before the editor has scanned
## for global classes, and Puppet is loaded in that build.

## What the scene file has, kept the first time anyone votes.
const BUILT := &"built_visible"
const PRESENT := &"votes_present"
const SHOWN := &"votes_shown"
const HELD := &"votes_held"


static func set_present(node: Node3D, on: bool) -> void:
	_vote(node, PRESENT, on)


static func set_shown(node: Node3D, on: bool) -> void:
	_vote(node, SHOWN, on)


## Back to how the level starts it.
static func reset_shown(node: Node3D) -> void:
	_vote(node, SHOWN, node.get_meta(BUILT, node.visible))


static func set_held(node: Node3D, on: bool) -> void:
	_vote(node, HELD, on)


static func _vote(node: Node3D, party: StringName, on: bool) -> void:
	if not node.has_meta(BUILT):
		node.set_meta(BUILT, node.visible)
	node.set_meta(party, on)
	node.visible = node.get_meta(HELD, false) \
			or (node.get_meta(PRESENT, true) and node.get_meta(SHOWN, node.get_meta(BUILT)))
