class_name DfArena
extends Arena

# dfgk's sandbox arena (apps/sandbox/src/arena.ts) as one static scene: the
# hub with its travel panels, and every course under "Courses", all built by
# tools/df_arena_builder.gd.
#
# THE COURSES OVERLAP. dfgk streams one course group at a time into the same
# ground in front of the hub, so every group was laid out over the same
# square metres. All of them are in the scene; the ones not selected are
# hidden AND taken out of physics (PROCESS_MODE_DISABLED removes a collision
# object from the space). DO NOT move a course aside to make them coexist:
# the positions are dfgk's, and side-by-side comparison with the sandbox is
# what this scene is for.
#
# Travel is dfgk's: picking a group from the panels shows only that group,
# forgets the checkpoint and leaves the body where it stands; a course's own
# return panel respawns at the hub with the group still shown.
#
# Buttons are pressed by aiming at one within its reach and pressing E, as in
# dfgk. The one aimed at is looked up every frame: its face lights and the df
# player's crosshair (DfCrosshair, through its group) opens into a ring with
# the key under it. E presses only that button. The number row 1-7 picks the travel entries in panel order without
# walking to the panels.
#
# The "ragdoll" group runs while it is shown: its lab's drop (DfRagdollLab,
# which drops a doll as the group opens) and its impact lab's shots
# (DfImpactLab), both for the df player only. Hiding the group frees them.

## Groups shown at load. Empty is dfgk's own start: the hub alone.
@export var initial_courses: PackedStringArray = []

## dfgk RouteCues: a cue is faint beyond FAR and fully lit within NEAR of the
## feet, along a smoothstep.
const CUE_NEAR := 4.0
const CUE_FAR := 12.0
const CUE_FAINT := Color("#8d98a6")
const CUE_FAINT_MIX := 0.24
const CUE_EMISSION := 0.25

const INTERACT_KEY := KEY_E

## dfgk InteractionButton.highlight: the face's emissive while aimed at.
const BUTTON_HIGHLIGHT := Color(0.0, 0.24, 0.27)

## A travel panel's light for a group not shown, as a fraction of its accent.
const TRAVEL_LIGHT_OFF := 0.08

var _courses: Node3D
var ragdoll_lab: DfRagdollLab = null
var impact_lab: DfImpactLab = null
var _focused: Node3D = null
## Face material -> its lit copy. Faces share one material, so lighting one
## button swaps its own override rather than editing the shared one.
var _lit_faces := {}

func _ready() -> void:
	_courses = get_node_or_null("Courses")
	add_to_group(DfCrosshair.GROUP)
	select_courses(initial_courses)
	super._ready()
	# The player is set up only now: a lab shown from the start opens here.
	_open_ragdoll_labs(active_courses().has("ragdoll"))

## Shows exactly `names` and takes every other course out of the world.
## Forgets the checkpoint, as dfgk's travel does; the body is not moved.
func select_courses(names: PackedStringArray) -> void:
	if _courses == null:
		return
	for course: Node in _courses.get_children():
		var on := names.has(String(course.name))
		(course as Node3D).visible = on
		course.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	_open_ragdoll_labs(names.has("ragdoll"))
	if player != null and "active_checkpoint" in player:
		player.active_checkpoint = null
	# The df player keeps the interest lines it last read; the set in the world
	# just changed.
	if player != null and player.has_method("refresh_level_lines"):
		player.refresh_level_lines()
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		if not node.has_meta(DfLevelData.META_TRAVEL_LIGHT):
			continue
		var light: Dictionary = node.get_meta(DfLevelData.META_TRAVEL_LIGHT)
		var lit: bool = names.is_empty() if light["name"] == "" else names.has(String(light["name"]))
		var material := (node as MeshInstance3D).material_override as StandardMaterial3D
		material.albedo_color = Color(String(light["accent"])) * (1.0 if lit else TRAVEL_LIGHT_OFF)

func active_courses() -> PackedStringArray:
	var out := PackedStringArray()
	if _courses == null:
		return out
	for course: Node in _courses.get_children():
		if (course as Node3D).visible:
			out.append(String(course.name))
	return out

## The return panel: respawn at the hub, the shown courses unchanged.
func return_to_hub() -> void:
	restart_from_spawn()

## Smoke-test entry: show `course_name` alone and put the body on its
## `exit`-th start point, facing -Z as every dfgk start does.
func travel_to(course_name: String, exit: int = 0) -> void:
	select_courses(PackedStringArray([course_name]))
	var course := _courses.get_node_or_null(course_name)
	if course == null:
		push_error("DfArena: no course '%s'" % course_name)
		return
	var exits: Array = course.get_meta(DfLevelData.META_COURSE)["exits"]
	var feet: Vector3 = exits[clampi(exit, 0, exits.size() - 1)]
	var half: float = player.standing_height() * 0.5 if player.has_method("standing_height") else 0.9
	teleport_player(Transform3D(Basis.IDENTITY, feet + Vector3.UP * half))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).physical_keycode
		if key == INTERACT_KEY:
			var button := _target()
			if button != null and button == _focused:
				_focus(null)
				_activate(button.get_meta(DfLevelData.META_BUTTON))
			return
		if key >= KEY_1 and key <= KEY_9:
			var travel: Array = get_meta(DfLevelData.META_TRAVEL, [])
			var i := key - KEY_1
			if i < travel.size():
				var target: String = travel[i]["name"]
				select_courses(PackedStringArray([target]) if target != "" else PackedStringArray())
			return
	super._unhandled_input(event)

func _activate(button: Dictionary) -> void:
	match String(button["action"]):
		"travel":
			select_courses(PackedStringArray(button["groups"]))
		"return":
			return_to_hub()
		"ragdoll_test":
			if ragdoll_lab != null:
				ragdoll_lab.test = int(button["test"])
				ragdoll_lab.drop()
		"ragdoll_height":
			if ragdoll_lab != null:
				ragdoll_lab.height = float(button["height"])
				ragdoll_lab.drop()
		"ragdoll_model":
			if ragdoll_lab != null:
				ragdoll_lab.head_scale = float(button["scale"])
				ragdoll_lab.drop()
		"impact":
			if impact_lab != null:
				impact_lab.fire(button)
		_:
			push_warning("DfArena: button action '%s' is not ported yet" % button["action"])

## The ragdoll group's labs, made as it is shown and freed as it is hidden.
## Only for a player with a figure to copy and a body to shoot (the df one).
func _open_ragdoll_labs(on: bool) -> void:
	var can := on and player != null and player.has_method("strike") and player.get("figure") != null
	if can and ragdoll_lab == null:
		ragdoll_lab = DfRagdollLab.open(player, self)
		impact_lab = DfImpactLab.open(player, self)
	elif not can and ragdoll_lab != null:
		ragdoll_lab.queue_free()
		ragdoll_lab = null
	if not can and impact_lab != null:
		impact_lab.queue_free()
		impact_lab = null

## dfgk InteractionButton.pick: the nearest button whose padded face the
## view ray crosses from the front, within its reach of the body's head, with
## nothing solid between the head and it. The camera only aims: from outside it
## stands metres behind the body, and reach measured from it asks the body to
## touch the button.
func _aimed_button() -> Node3D:
	var camera := get_viewport().get_camera_3d()
	if camera == null or player == null:
		return null
	var eye := camera.global_position
	var direction := -camera.global_basis.z
	var head := player.global_position + Vector3.UP * float(player.eye_height())
	var space := get_world_3d().direct_space_state
	var best: Node3D = null
	var nearest := INF
	for node: Node in get_tree().get_nodes_in_group(DfLevelData.GROUP_BUTTONS):
		var button := node as Node3D
		if not button.is_visible_in_tree():
			continue
		var data: Dictionary = button.get_meta(DfLevelData.META_BUTTON)
		var center: Vector3 = data["center"]
		var reach: float = data["reach"]
		if head.distance_squared_to(center) > reach * reach:
			continue
		var yaw: float = data["yaw"]
		var normal := Vector3(sin(yaw), 0.0, cos(yaw))
		var facing := normal.dot(direction)
		if facing >= -1e-6 or normal.dot(eye - center) <= 0.0 or normal.dot(head - center) <= 0.0:
			continue
		var t := -normal.dot(eye - center) / facing
		if t <= 0.0 or t >= nearest:
			continue
		var offset := eye + direction * t - center
		var across := offset.x * normal.z - offset.z * normal.x
		var half_width: float = float(data["width"]) * 0.5 + float(data["padding"])
		var half_height: float = float(data["height"]) * 0.5 + float(data["padding"])
		if absf(across) > half_width or absf(offset.y) > half_height:
			continue
		var query := PhysicsRayQueryParameters3D.create(head, center)
		query.exclude = [player.get_rid()]
		if not space.intersect_ray(query).is_empty():
			continue
		best = button
		nearest = t
	return best

func _process(delta: float) -> void:
	super._process(delta)
	_update_cues()
	_focus(_target())

## For DfCrosshair: the button aimed at this frame, or null.
func focused_button() -> Node3D:
	return _focused

func interact_label() -> String:
	return OS.get_keycode_string(INTERACT_KEY)

## dfgk interaction target(): nothing while the player is dead or has no
## control, otherwise the aimed button.
func _target() -> Node3D:
	if player == null or player.is_input_locked() or player.current_hp() <= 0.0:
		return null
	return _aimed_button()

func _focus(button: Node3D) -> void:
	if button == _focused:
		return
	if is_instance_valid(_focused):
		_highlight(_focused, false)
	_focused = button
	if _focused != null:
		_highlight(_focused, true)

func _highlight(button: Node3D, on: bool) -> void:
	var face := button.get_node_or_null("Face") as MeshInstance3D
	if face == null:
		return
	if on:
		var base := face.material_override as StandardMaterial3D
		if not _lit_faces.has(base):
			var lit := base.duplicate() as StandardMaterial3D
			lit.albedo_color = base.albedo_color + BUTTON_HIGHLIGHT
			_lit_faces[base] = lit
		face.set_meta(&"df_unlit_face", base)
		face.material_override = _lit_faces[base]
	elif face.has_meta(&"df_unlit_face"):
		face.material_override = face.get_meta(&"df_unlit_face")
		face.remove_meta(&"df_unlit_face")

## dfgk RouteCues.update: distance from the feet to the closest point of the
## marked segment. One material per mark, so each is computed once.
func _update_cues() -> void:
	if player == null:
		return
	var half: float = player.standing_height() * 0.5 if player.has_method("standing_height") else 0.9
	var feet: Vector3 = player.global_position - Vector3.UP * half
	var done := {}
	for node: Node in get_tree().get_nodes_in_group(DfLevelData.GROUP_CUES):
		var mesh := node as MeshInstance3D
		var material := mesh.material_override as StandardMaterial3D
		if material == null or done.has(material) or not mesh.is_visible_in_tree():
			continue
		done[material] = true
		var cue: Dictionary = mesh.get_meta(DfLevelData.META_CUE)
		var a: Vector3 = cue["from"]
		var segment: Vector3 = (cue["to"] as Vector3) - a
		var offset := feet - a
		var length2 := segment.length_squared()
		var along := clampf(offset.dot(segment) / length2, 0.0, 1.0) if length2 > 0.0 else 0.0
		offset -= segment * along
		var t := clampf((CUE_FAR - offset.length()) / (CUE_FAR - CUE_NEAR), 0.0, 1.0)
		var strength := t * t * (3.0 - 2.0 * t)
		var bright := Color(String(cue["hex"]))
		material.albedo_color = CUE_FAINT.lerp(bright, CUE_FAINT_MIX).lerp(bright, strength)
		material.emission = bright * (CUE_EMISSION * strength)
