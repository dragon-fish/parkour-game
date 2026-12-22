class_name DfRagdollLab
extends Node3D

# dfgk apps/sandbox/src/levels/arena/ragdoll.ts loadLab(): the ragdoll lab's
# drop, while the arena's "ragdoll" group is shown. A doll of its own -- the
# figure's UAL mannequin, or the player's worn body at its own head size or at
# 85% -- dropped by the lab's buttons: the test (stairs, a drop, into the
# wall, the slope), the height, the model. Nothing here touches the player:
# not its controller, its death, its clips or its IK. The doll is dropped
# once as the lab opens.
#
# The models are copies made from the player's body profile (DfArena hands
# it the player): the UAL pack the figure is made from, and the profile's
# scene, its own springs, splays and correctives switched off as the worn
# body switches them off, its eyes held closed. A drop clears the last doll
# first; leaving the lab frees everything.
#
# F3 (the player's collision overlay) draws the doll's capsules and joints.

## dfgk's tests: where the doll is dropped, how fast it moves along Z, how far
## it leans forward, degrees.
const TESTS := [
	{title = "楼梯", x = -4.0, y = 4.3, z = -15.5, speed = 3.0, tilt = 45.0},
	{title = "落体", x = 0.0, y = 4.0, z = -12.0, speed = 0.0, tilt = 20.0},
	{title = "撞墙", x = 0.0, y = 2.6, z = -11.0, speed = -14.0, tilt = -24.0},
	{title = "斜坡", x = 4.0, y = 4.3, z = -15.5, speed = 3.0, tilt = 45.0},
]

var player: Node
var test := 1
var height := 1.8
## 0 the mannequin; else the worn body at this head scale.
var head_scale := 0.0
var doll: DfRagdoll = null
var springs: DfRagdollSprings = null

var _mannequin: Node3D = null
var _mannequin_skeleton: Skeleton3D = null
var _body: Node3D = null
var _body_skeleton: Skeleton3D = null
var _head := -1
var _head_rest := Transform3D.IDENTITY
var _groups: Array = []
var _sweeper: DfShapeSweeper
var _draw := DfDebugDraw.new()

## A lab for `p_player`'s body, or null when it has no figure to copy.
static func open(p_player: Node, parent: Node) -> DfRagdollLab:
	if p_player == null or not ("figure" in p_player) or p_player.figure == null:
		return null
	var lab := DfRagdollLab.new()
	lab.name = "RagdollLab"
	lab.player = p_player
	parent.add_child(lab)
	if not lab._build():
		lab.queue_free()
		return null
	lab.drop()
	return lab

func _build() -> bool:
	top_level = true
	add_child(_draw)
	_sweeper = DfShapeSweeper.new(get_world_3d())
	_sweeper.exclude = [player.get_rid()]
	_sweeper.collision_mask = player.collision_mask
	var profile: Resource = player.body_profile
	var figure: DfFigure = player.figure
	# The figure's own pack, shown.
	var pack: PackedScene = load(figure.pack_path)
	_mannequin = _holder("Mannequin", pack.instantiate())
	_mannequin_skeleton = DfFigure._find_skeleton(_mannequin)
	for mesh: MeshInstance3D in _mannequin.find_children("*", "MeshInstance3D", true, false):
		mesh.visible = true
	# The worn body, turned to face +Z as DfWornBody turns it.
	var scene: PackedScene = profile.get("scene")
	var model := scene.instantiate() as Node3D
	var tuned: Dictionary = BodyTuning.load_for(scene.resource_path)
	var turn: Vector3 = profile.get("mount_rotation_degrees")
	if tuned.get("mount_rotation_degrees") is Array:
		var r: Array = tuned["mount_rotation_degrees"]
		turn = Vector3(float(r[0]), float(r[1]), float(r[2]))
	turn -= Vector3(0.0, 180.0, 0.0)
	model.transform = Transform3D(Basis.from_euler(turn * PI / 180.0), Vector3.ZERO)
	_body = _holder("Body", model)
	_body_skeleton = DfFigure._find_skeleton(model)
	if _mannequin_skeleton == null or _body_skeleton == null:
		return false
	var chains: Array = []
	for node in _body_skeleton.get_children():
		if node is SpringChains:
			chains.append(node)
		elif node is ClipScopedModifier:
			(node as ClipScopedModifier).active = false
	var reader := DfSprings.new()
	reader.build(_body_skeleton, chains)
	_groups = reader.groups
	reader.free()
	_head = _body_skeleton.find_bone("Head")
	_head_rest = _body_skeleton.get_bone_rest(_head)
	var blink := model.find_child("Blink", true, false)
	if blink != null and blink.has_method("set_held_closed"):
		blink.set_held_closed(true)
	_mannequin.visible = false
	_body.visible = false
	return true

func _holder(holder_name: String, model: Node3D) -> Node3D:
	var holder := Node3D.new()
	holder.name = holder_name
	holder.top_level = true
	holder.add_child(model)
	add_child(holder)
	return holder

## dfgk drop(): the last doll cleared, the chosen model dropped by the chosen
## test at the chosen height.
func drop() -> void:
	_clear()
	var t: Dictionary = TESTS[test]
	var origin := Vector3(t.x, t.y, t.z)
	var velocity := Vector3(0.0, 0.0, t.speed)
	var model: DfRagdollModel
	var pose: DfRagdollPose
	if head_scale > 0.0:
		# The head's size is the rest's, so the springs and the fit see it as drawn.
		_body_skeleton.set_bone_rest(_head, Transform3D(_head_rest.basis.scaled_local(Vector3.ONE * head_scale), _head_rest.origin))
		_body_skeleton.reset_bone_poses()
		model = DfRagdollModel.make(_body, _body_skeleton, "beriul", head_scale)
		pose = DfRagdollPose.new(model, height, origin, t.tilt, _mount(height))
	else:
		_mannequin_skeleton.reset_bone_poses()
		model = DfRagdollModel.make(_mannequin, _mannequin_skeleton, "mannequin")
		pose = DfRagdollPose.new(model, height, origin, t.tilt, 0.0)
	if model == null:
		return
	_body.visible = head_scale > 0.0
	_mannequin.visible = head_scale <= 0.0
	doll = DfRagdoll.spawn(pose, velocity, self, [player.get_rid()])
	if head_scale > 0.0:
		springs = DfRagdollSprings.make(doll, _groups, _sweeper, _mount(1.8))

## dfgk thirdPersonMount(): the worn body's chase-view size for a body
## `stature` tall.
func _mount(stature: float) -> float:
	var worn: DfWornBody = player.figure.worn
	return worn.mount_scale / (player.figure.body_height / DfWornBody.MOUNT_HEIGHT) * (stature / DfWornBody.MOUNT_HEIGHT) * DfWornBody.THIRD_PERSON_SCALE

func _clear() -> void:
	if springs != null:
		springs.dispose()
		springs = null
	if doll != null:
		doll.dispose()
		doll = null
	if _body != null:
		_body.visible = false
	if _mannequin != null:
		_mannequin.visible = false

func _physics_process(delta: float) -> void:
	if doll != null:
		doll.step(delta, springs)

func _process(_delta: float) -> void:
	var tools: Variant = player.get("debug_tools") if is_instance_valid(player) else null
	var shown: bool = tools != null and doll != null and tools.overlay_shown("collision")
	if shown:
		DfRagdollDebug.draw_doll(_draw, doll)
	_draw.flush(shown)

func _exit_tree() -> void:
	_clear()
	if _sweeper != null:
		_sweeper.exclude = []
