class_name DfArenaBuilder
extends RefCounted

# Builds dfgk's sandbox arena (apps/sandbox/src/arena.ts and
# apps/sandbox/src/levels/arena/) in memory: the hub, and the basics,
# obstacles, combos, lines, special and ragdoll course groups. This is the ONE
# place the layout is defined. tools/build_df_arena.gd saves it to
# scenes/generated/df_arena.tscn; tests/test_df_arena_scene.gd rebuilds it in
# memory and compares it against the committed file.
#
# EDIT THIS FILE, THEN RE-RUN tools/build_df_arena.gd.
#
# EVERY NUMBER IS dfgk's. Positions, sizes, tilts, turns and colours are
# copied from the TypeScript, and the helpers below (_box, _ramp, _stairs,
# Part) reproduce dfgk's LevelKit and Part maths, including the ramp's
# half-thickness offset along the face normal with no Z part. DO NOT round,
# tidy or re-derive a value here: the scene exists to be played side by side
# with the sandbox.
#
# Babylon's mesh.rotation (tilt, turn, 0) and Godot's Euler YXZ are the same
# rotation in dfgk's right-handed scene: Ry(turn) * Rx(tilt). A positive tilt
# raises the -Z end. A part placed with a yaw turns its children about Y, as
# dfgk's Part.direction() does.
#
# Everything is built in WORLD coordinates directly under its course node
# (all of which sit at the origin), so the data records (DfLevelData) read
# the same in the scene as in dfgk.
#
# Not ported: dfgk's streaming and its scan transition (all groups are static
# here, see DfArena), the moving zipline handle (it follows the df Zipline
# move's pose), and the shadow tuning of arena-effects. The ragdoll lab's drop
# and the impact lab's shots run in DfArena (DfRagdollLab, DfImpactLab), not
# in the scene.

const OUTPUT := "res://scenes/generated/df_arena.tscn"

const GREEN := "#7fb08a"
const RED := "#b98a7f"
const BLUE := "#8aa0b8"
const SAND := "#b0a37f"
const VIOLET := "#a08ab8"
const DEFAULT_HEX := "#9aa3ad"

## courseKit's colours.
const COLOURS := {
	"runway": BLUE, "wall": SAND, "target": "#48c596", "ceiling": RED,
	"jump": "#ffdb4f", "turn": "#ad72ff", "kick": "#ff782b", "finish": "#48c596",
}

## A body centre sits this far over its feet. Both players stand 1.8 m.
const HALF_HEIGHT := 0.9

# --- dfgk's data tables -------------------------------------------------------

# apps/sandbox/src/levels/combos.ts. [part, right, distance, width, length,
# bottom, top]: metres from the starting mark; X right, distance forward, Y
# relative to the runway.
const SOLID_PARTS := ["runway", "wall", "target", "ceiling"]
const DUCT := 3.8
const SILL := DUCT + 1.2

static func _runway(jump: float, width: float = 4.0) -> Array:
	return [
		["runway", 0.0, 5.0, width, 14.0, -6.0, 0.0],
		["jump", 0.0, jump, width, 0.5, 0.005, 0.015],
	]

static func _along_wall(end: float, kick: float, height: float = 8.0, turn: bool = false) -> Array:
	var boxes: Array = [
		["runway", 0.25, 5.0, 1.5, 14.0, -6.0, 0.0],
		["jump", 0.25, 11.0, 1.5, 0.5, 0.005, 0.015],
		# The side probe reaches 0.5 m. Centring on the stripe leaves 0.4 m.
		["wall", -2.4, (8.0 + end) / 2.0, 4.0, end - 8.0, -6.0, height],
		["kick", -0.39, kick, 0.02, 1.2, 0.0, 4.0],
	]
	if turn:
		boxes.append(["turn", -0.39, kick - 1.1, 0.02, 0.75, 0.0, 4.0])
	return boxes

static func combo_stations() -> Array:
	return [
		{name = "顺墙蹬跳", input = "贴左墙起跳，橙带再跳，视线向前",
			dimensions = "断口 9.5 m   /   落点 +2.8 m",
			boxes = _along_wall(17.0, 15.5) + [["target", 3.25, 24.5, 5.0, 6.0, -6.0, 2.8]]},
		{name = "转身横跳", input = "贴左墙起跳，紫带 Q，转向右侧再跳",
			dimensions = "目标在右侧 6.1 m   /   高差 +3.5 m",
			boxes = _along_wall(22.0, 16.5, 8.0, true) + [["target", 9.1, 19.0, 6.0, 7.0, -6.0, 3.5]]},
		{name = "爬墙回跳", input = "迎墙起跳，爬升中 Q，立即跳回头顶",
			dimensions = "墙距 3.5 m   /   背后平台 +6.2 m",
			boxes = _runway(9.5) + [
				["wall", 0.0, 13.0, 6.0, 2.0, -6.0, 9.0],
				["turn", 0.0, 11.99, 5.0, 0.02, 3.1, 3.65],
				["target", 0.0, 5.5, 6.0, 6.0, 5.85, 6.2],
			]},
		{name = "蹬墙接攀爬", input = "贴左墙起跳，橙带蹬跳，正对高墙",
			dimensions = "断口 5.5 m   /   高墙 +6 m",
			boxes = _along_wall(22.0, 14.6) + [["target", 1.8, 20.5, 5.0, 6.0, -6.0, 6.0]]},
		{name = "广告牌二连折返", input = "跑墙 Q 跳 → 对面爬升中 Q 跳回左墙",
			dimensions = "墙距 2.8 m   /   左墙顶 +7.6 m",
			boxes = _along_wall(22.0, 15.2, 7.6, true) + [
				["wall", 2.9, 16.0, 1.0, 10.0, -6.0, 12.0],
				["turn", 2.39, 16.0, 0.02, 9.0, 5.3, 5.9],
				["finish", -2.4, 15.0, 4.0, 14.0, 7.603, 7.613],
			]},
		{name = "风管接蜷腿穿窗", input = "跳起抓边进管，出管站起，跳后按左 Shift",
			dimensions = "管口 +%s / 净高 1.2   ·   窗台 +1.2 / 净高 1.5 m" % _js(DUCT),
			boxes = _runway(9.0, 5.0) + [
				["runway", 0.0, 20.0, 5.0, 16.0, -6.0, DUCT],
				["ceiling", 0.0, 15.0, 5.0, 6.0, DUCT + 1.2, DUCT + 4.8],
				["wall", -2.35, 15.0, 0.3, 6.0, DUCT, DUCT + 1.2],
				["wall", 2.35, 15.0, 0.3, 6.0, DUCT, DUCT + 1.2],
				["finish", 0.0, 11.99, 5.0, 0.02, DUCT - 0.24, DUCT],
				["jump", 0.0, 25.6, 5.0, 0.5, DUCT + 0.005, DUCT + 0.015],
				["target", 0.0, 33.0, 5.0, 10.0, -6.0, SILL],
				["ceiling", 0.0, 31.0, 5.0, 6.0, SILL + 1.5, SILL + 4.6],
			]},
	]

# apps/sandbox/src/levels/obstacles.ts. Default runner, level approach.
# Heights to the contact surface, depths along the run, gaps edge to edge.
const OBSTACLES := [
	{id = "A1", name = "胸高护栏", kind = "rail", height = 1.2, depth = 0.15, approach = 1.2, action = "单手翻过，落在栏后"},
	{id = "A2", name = "薄隔墙", kind = "block", height = 1.7, depth = 0.2, approach = 1.2, action = "翻过高墙，落在墙后"},
	{id = "A3", name = "铁栅栏", kind = "rail", height = 2.2, depth = 0.15, approach = 2.0, action = "提前起跳翻过，贴近再跳会抓边"},
	{id = "B1", name = "矮箱", kind = "block", height = 0.65, depth = 2.0, approach = 1.0, action = "踏上箱顶，继续跑"},
	{id = "B2", name = "胸高柜台", kind = "block", height = 1.2, depth = 2.0, approach = 1.2, action = "单手撑上，落在台面"},
	{id = "B3", name = "货台", kind = "block", height = 1.7, depth = 2.4, approach = 1.2, action = "翻上高台，落在台面"},
	{id = "C1", name = "阳台", kind = "block", height = 2.8, depth = 3.0, approach = 1.5, action = "抓边，按住前进拉上"},
	{id = "C2", name = "外墙", kind = "block", height = 4.5, depth = 3.0, approach = 2.5, action = "爬墙接抓边，拉上墙顶"},
	{id = "C3", name = "卷帘门", kind = "under", clearance = 1.2, depth = 4.0, approach = 1.5, action = "滑铲穿过，出门后松开"},
	{id = "D1", name = "楼间短跳", kind = "gap", gap = 3.0, approach = 1.0, action = "直接落地，保留跑速"},
	{id = "D2", name = "楼间长跳", kind = "gap", gap = 4.5, approach = 1.0, action = "直接落地，过早起跳会抓边"},
	{id = "D3", name = "楼间抓边跳", kind = "gap", gap = 6.5, approach = 1.0, action = "抓住对侧，按住前进拉上"},
]

# apps/sandbox/src/levels/line-course.ts
const LINE_STATIONS := [
	["梯子", 0.0], ["平衡木", 4.0], ["檐走", 4.0], ["横杆摇荡", 4.0], ["滑索", 8.0], ["三连杆", 4.0], ["横杆接梯", 4.0],
]

# apps/sandbox/src/levels/arena-travel.ts, in panel order.
const TRAVEL := [
	{name = "basics", label = "基础训练"}, {name = "obstacles", label = "常用障碍"},
	{name = "combos", label = "高级动作"}, {name = "lines", label = "兴趣线"},
	{name = "special", label = "专项训练"}, {name = "ragdoll", label = "布娃娃"},
	{name = "", label = "清空场地"},
]

# apps/sandbox/src/levels/arena/impact-lab.ts and ragdoll.ts
const IMPACT_SHOTS := [
	{kind = "bullet", label = "轻弹", damage = 35.0, impulse = 35.0},
	{kind = "bullet", label = "致命弹", damage = 100.0, impulse = 105.0},
	{kind = "explosion", label = "爆炸", damage = 210.0, impulse = 740.0},
]
const IMPACT_MUZZLE := Vector3(1.45, 1.6, -10.0)
const IMPACT_BLAST := Vector3(0.0, 0.17, -7.38)
const IMPACT_RADIUS := 5.0
const IMPACT_WARNING := 1.25
const RAGDOLL_HEIGHTS := [1.45, 1.8, 2.1]
## The lab's models: the figure's UAL mannequin (head scale 0), the worn body,
## and the worn body with its head at dfgk's BERIUL_HEAD_SCALE.
const RAGDOLL_MODELS := [["标准人偶", 0.0], ["Beriul", 1.0], ["头部 85%", 0.85]]
const RAGDOLL_TESTS := [
	{title = "楼梯", x = -4.0, y = 4.3, z = -15.5, speed = 3.0, tilt = 45.0},
	{title = "落体", x = 0.0, y = 4.0, z = -12.0, speed = 0.0, tilt = 20.0},
	{title = "撞墙", x = 0.0, y = 2.6, z = -11.0, speed = -14.0, tilt = -24.0},
	{title = "斜坡", x = 4.0, y = 4.3, z = -15.5, speed = 3.0, tilt = 45.0},
]

## JavaScript's number-to-string for the few labels dfgk formats from numbers.
static func _js(value: float) -> String:
	return str(int(value)) if value == floorf(value) else str(value)

# --- dfgk's Part: an origin and a yaw ---------------------------------------

class Part:
	var origin: Vector3
	var yaw: float
	## Where this part's nodes go. Every node is in world coordinates.
	var node: Node3D

	func _init(at: Vector3, turn: float, parent: Node3D) -> void:
		origin = at
		yaw = turn
		node = parent

	func direction(v: Vector3) -> Vector3:
		var c := cos(yaw)
		var s := sin(yaw)
		return Vector3(c * v.x + s * v.z, v.y, c * v.z - s * v.x)

	func point(v: Vector3) -> Vector3:
		return direction(v) + origin

	func frame() -> Transform3D:
		return Transform3D(Basis(Vector3.UP, yaw), origin)

	## A child part, its nodes kept under `under` (a fresh group node when given).
	func place(at: Vector3, turn: float = 0.0, under: Node3D = null) -> Part:
		return Part.new(point(at), yaw + turn, under if under != null else node)

var _root: Node3D
var _grids: Dictionary = {}
var _paints: Dictionary = {}
var _count: int = 0
## The course being built: its return panels' feet.
var _exits: Array = []

func build() -> Node3D:
	_root = Node3D.new()
	_root.name = "DfArena"
	_root.set_script(load("res://scripts/level/df/df_arena.gd"))
	# The same feel preset templates/base_level.tscn hands its Arena.
	_root.set("config", load("res://presets/default.tres"))
	# dfgk's killBelow.
	_root.set("fall_out_height", -30.0)
	_root.set_meta(DfLevelData.META_TRAVEL, TRAVEL.duplicate(true))

	_build_lighting()

	var spawn := Marker3D.new()
	spawn.name = "SpawnPoint"
	spawn.set_script(load("res://scripts/level/spawn_point.gd"))
	# dfgk spawns at the origin facing -Z; the marker is the body centre.
	spawn.position = Vector3(0.0, HALF_HEIGHT, 0.0)
	_attach(_root, spawn)

	var hub := _group(_root, "Hub")
	var hub_part := Part.new(Vector3.ZERO, 0.0, hub)
	_floor(hub_part, 300.0, 300.0, 0.0).name = "ArenaFloor"
	_travel_panels(hub_part)

	var courses := _group(_root, "Courses")
	for course_name in ["basics", "combos", "lines", "obstacles", "special", "ragdoll"]:
		var course := _group(courses, course_name)
		_exits = []
		var part := Part.new(Vector3.ZERO, 0.0, course)
		call("_course_" + course_name, part)
		var label := ""
		for entry: Dictionary in TRAVEL:
			if entry["name"] == course_name:
				label = entry["label"]
		course.set_meta(DfLevelData.META_COURSE, {name = course_name, label = label, exits = _exits.duplicate()})

	var player: Node = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	player.name = "Player"
	_root.add_child(player)
	player.owner = _root
	_root.set("player", player)
	_root.set("spawn_point", spawn)

	var hud := CanvasLayer.new()
	hud.name = "DebugHud"
	hud.set_script(load("res://scripts/debug/debug_hud.gd"))
	_root.add_child(hud)
	hud.owner = _root
	hud.set("player", player)

	var panel := CanvasLayer.new()
	# Load-bearing name: Arena._ready() finds it to inject the config.
	panel.name = "TuningPanel"
	panel.set_script(load("res://scripts/debug/tuning_panel.gd"))
	_root.add_child(panel)
	panel.owner = _root
	return _root

## arena-effects.ts's sun, and the sky the rest of PKG's whiteboxes share.
## dfgk's hemispheric fill has no Godot light; the shared environment's
## ambient stands in for it, so the shading is PKG's, not the sandbox's.
func _build_lighting() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	var toward := Vector3(-0.82, -1.0, -0.48).normalized()
	sun.basis = Basis.looking_at(toward, Vector3.UP)
	sun.light_color = Color(1.0, 0.94, 0.83)
	sun.light_energy = 0.94
	sun.shadow_enabled = true
	_attach(_root, sun)

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = load("res://assets/sky/day_sky.tres")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# Arena drives this every frame from CameraConfig.ambient_cold_strength;
	# this is its strength-1 end, as in tools/arena_builder.gd.
	environment.ambient_light_color = Arena.COLD_AMBIENT_TINT
	world_env.environment = environment
	_attach(_root, world_env)

# --- nodes --------------------------------------------------------------------

func _attach(parent: Node, child: Node) -> void:
	parent.add_child(child)
	child.owner = _root
	for grandchild in child.get_children():
		_own(grandchild)

func _own(node: Node) -> void:
	node.owner = _root
	for child in node.get_children():
		_own(child)

func _group(parent: Node, group_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = group_name
	_attach(parent, node)
	return node

func _next(prefix: String) -> String:
	_count += 1
	return "%s%d" % [prefix, _count]

## courseKit's grid material: the hex over PKG's metre grid.
func _grid(hex: String) -> Material:
	if not _grids.has(hex):
		var material := ShaderMaterial.new()
		material.shader = load("res://shaders/prototype_grid.gdshader")
		material.set_shader_parameter("base_color", Color(hex))
		_grids[hex] = material
	return _grids[hex]

## A plain StandardMaterial: dfgk's pillar, deck, steel and paint materials.
func _paint(hex: String, alpha: float = 1.0) -> StandardMaterial3D:
	var key := "%s/%s" % [hex, alpha]
	if not _paints.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(Color(hex), alpha)
		material.roughness = 1.0
		if alpha < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_paints[key] = material
	return _paints[key]

## An unlit flat colour: labels, button faces, selector lights.
func _unlit(hex: String) -> StandardMaterial3D:
	var key := "unlit/%s" % hex
	if not _paints.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(hex)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_paints[key] = material
	return _paints[key]

## dfgk RouteCues.mark: one material per marked segment, shared by its trims.
## Starts at the faint end; DfArena lights it as the feet approach.
func _cue(hex: String, from: Vector3, to: Vector3 = Vector3.INF) -> Dictionary:
	var material := StandardMaterial3D.new()
	var bright := Color(hex)
	material.albedo_color = DfArena.CUE_FAINT.lerp(bright, DfArena.CUE_FAINT_MIX)
	material.emission_enabled = true
	material.emission = Color.BLACK
	material.roughness = 1.0
	return {material = material, data = {hex = hex, from = from, to = from if to == Vector3.INF else to}}

## LevelKit.box. `material` is a hex (grid), a Material, or a cue from _cue().
## Roles as dfgk's: solid is drawn and collided, visual only drawn, collider
## only collided.
func _box(p: Part, centre: Vector3, size: Vector3, material: Variant = DEFAULT_HEX,
		role: String = "solid", tilt: float = 0.0, turn: float = 0.0,
		tags: Array = [], node_name: String = "") -> Node3D:
	assert(not (role == "visual" and not tags.is_empty()), "Surface tags require collision")
	var xform := Transform3D(Basis.from_euler(Vector3(tilt, turn + p.yaw, 0.0)), p.point(centre))
	var mesh: MeshInstance3D = null
	if role != "collider":
		mesh = MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		mesh.mesh = box_mesh
		_apply_material(mesh, material, p)
	var out: Node3D
	if role == "visual":
		out = mesh
	else:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.name = "Collision"
		var box_shape := BoxShape3D.new()
		box_shape.size = size
		# Havok rounds every box by about 0.015 m at its outer size; dfgk's feel
		# (edge catches, landings on thin tops) depends on it. DO NOT leave Godot's
		# default 0.04, which makes df diverge from dfgk on edges.
		box_shape.margin = 0.015
		shape.shape = box_shape
		body.add_child(shape)
		if mesh != null:
			mesh.name = "Mesh"
			body.add_child(mesh)
		for tag: String in tags:
			body.add_to_group(StringName(tag), true)
		if not tags.is_empty():
			body.set_meta(DfLevelData.META_TAGS, tags.duplicate())
		out = body
	out.name = node_name if node_name != "" else _next("Box" if role != "collider" else "Collider")
	out.transform = xform
	_attach(p.node, out)
	return out

func _apply_material(mesh: MeshInstance3D, material: Variant, p: Part) -> void:
	if material is String:
		mesh.material_override = _grid(material)
	elif material is Dictionary:
		mesh.material_override = material["material"]
		mesh.set_meta(DfLevelData.META_CUE, material["data"])
		mesh.add_to_group(DfLevelData.GROUP_CUES, true)
	else:
		mesh.material_override = material

## courseKit's block: standing on the floor with its top at `top`.
func _block(p: Part, x: float, z: float, width: float, depth: float, top: float, hex: String = DEFAULT_HEX) -> Node3D:
	return _box(p, Vector3(x, top / 2.0, z), Vector3(width, top, depth), hex)

## LevelKit.ramp: a slab whose TOP face starts at `from` and rises at
## `degrees` toward -Z, turned by `turn`. The centre sits half the 0.5 m
## thickness under the face along its normal. DO NOT add the Z part of that
## offset: it slides the face toward +Z and lifts it onto a stair's nosings.
func _ramp(p: Part, from: Vector3, degrees: float, length: float, width: float,
		material: Variant = DEFAULT_HEX, role: String = "solid", turn: float = 0.0,
		tags: Array = []) -> Node3D:
	var a := deg_to_rad(degrees)
	var up := sin(a) * length / 2.0 - cos(a) * 0.25
	var back := -cos(a) * length / 2.0 - sin(a) * 0.25
	var centre := Vector3(from.x + sin(turn) * back, from.y + up, from.z + cos(turn) * back)
	return _box(p, centre, Vector3(width, 0.5, length), material, role, a, turn, tags)

## LevelKit.stairs: drawn treads over a ramp collider through their inner corners.
func _stairs(p: Part, from: Vector3, steps: int, rise: float, run: float, width: float,
		turn: float, material: Variant) -> void:
	var along := Vector3(-sin(turn), 0.0, -cos(turn))
	for i in steps:
		var c := along * ((i + 0.5) * run)
		_box(p, Vector3(from.x + c.x, from.y + rise * (i + 1) / 2.0, from.z + c.z),
			Vector3(width, rise * (i + 1), run), material, "visual", 0.0, turn)
	_ramp(p, from, rad_to_deg(atan2(rise, run)), Vector3(rise * steps, run * steps, 0.0).length(),
		width, DEFAULT_HEX, "collider", turn)

## LevelKit.cylinder: drawn with 48 sides as dfgk tessellates it, collided as
## Havok's cylinder (DfHavokCylinder). Pillars are always solid.
func _cylinder(p: Part, centre: Vector3, radius: float, height: float, hex: String) -> Node3D:
	var body := StaticBody3D.new()
	body.name = _next("Pillar")
	body.transform = Transform3D(Basis(Vector3.UP, p.yaw), p.point(centre))
	var shape := CollisionShape3D.new()
	shape.name = "Collision"
	# Havok's 16-sided cylinder, its facets turning with the pillar as dfgk's do.
	shape.shape = DfHavokCylinder.collider(radius, height)
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.name = "Mesh"
	var cylinder_mesh := CylinderMesh.new()
	cylinder_mesh.top_radius = radius
	cylinder_mesh.bottom_radius = radius
	cylinder_mesh.height = height
	cylinder_mesh.radial_segments = 48
	mesh.mesh = cylinder_mesh
	mesh.material_override = _paint(hex)
	body.add_child(mesh)
	_attach(p.node, body)
	return body

func _floor(p: Part, width: float, depth: float, z: float) -> Node3D:
	return _box(p, Vector3(0.0, -0.5, z), Vector3(width, 1.0, depth), "#6f7882")

# --- courseKit's labels and boards ------------------------------------------

## A flat label on the floor, read from the spawn side. Twice the texture's
## metre scale, as dfgk draws it: floor text is read at a grazing angle.
func _sign(p: Part, x: float, z: float, text: String, y: float = 0.0) -> void:
	var label := Label3D.new()
	label.name = _next("Sign")
	label.text = text
	label.font_size = 40
	# 64 texels across the sign's 1 m depth.
	label.pixel_size = 1.0 / 64.0
	label.modulate = Color.WHITE
	label.outline_size = 0
	label.double_sided = true
	# Lying on the floor, its top toward -Z.
	label.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), p.point(Vector3(x, y + 0.012, z)))
	_attach(p.node, label)

## courseKit's practice board: a 5.2 x 2.6 m panel, five lines of text, turned
## toward the lane it stands beside. Its yaw is absolute in dfgk, not the part's.
func _board(p: Part, x: float, y: float, z: float, title: String, dimensions: String,
		action: String, mark: String, footer: String) -> void:
	var board := Node3D.new()
	board.name = _next("Board")
	# dfgk's plane faces -Z turned by PI - 0.48; this one faces +Z, so -0.48.
	board.transform = Transform3D(Basis(Vector3.UP, -0.48), p.point(Vector3(x + 3.85, y + 2.1, z - 6.0)))
	var panel := MeshInstance3D.new()
	panel.name = "Panel"
	var quad := QuadMesh.new()
	quad.size = Vector2(5.2, 2.6)
	panel.mesh = quad
	# A back as well: without one the text hangs in the air, mirrored, from behind.
	var paint := _unlit("#152438")
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	panel.material_override = paint
	board.add_child(panel)
	# The 1024 x 512 canvas over 5.2 x 2.6 m: baseline, size, colour per line.
	var texel := 5.2 / 1024.0
	var lines := [
		[title, 105, 68, "#ffffff"], [dimensions, 178, 40, "#81f0ca"], [action, 267, 48, "#ffffff"],
		[mark, 362, 43, "#ffdb70"], [footer, 457, 38, "#bdcfe2"],
	]
	for i in lines.size():
		var line: Array = lines[i]
		var label := Label3D.new()
		label.name = "Line%d" % i
		label.text = line[0]
		label.font_size = line[2]
		label.pixel_size = texel
		label.modulate = Color(line[3])
		label.outline_size = 0
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		label.width = 930.0
		label.double_sided = false
		label.position = Vector3(-2.6 + 48.0 * texel, 1.3 - float(line[1]) * texel, 0.01)
		board.add_child(label)
	_attach(p.node, board)

## InteractionButton: a cap, a dark face with an accent bar and a label,
## facing (sin yaw, 0, cos yaw). Its host supplies the solid mounting.
func _button(p: Part, at: Vector3, yaw: float, label_text: String, action: Dictionary,
		width: float = 1.0, height: float = 0.36, padding: float = 0.055, accent: String = "#6ff2cf") -> void:
	var world_yaw := yaw + p.yaw
	var center := p.point(at)
	var button := Node3D.new()
	button.name = _next("Button")
	button.transform = Transform3D(Basis(Vector3.UP, world_yaw), center)
	var data := {center = center, yaw = world_yaw, label = label_text, accent = accent,
		width = width, height = height, padding = padding, reach = 3.0}
	data.merge(action)
	button.set_meta(DfLevelData.META_BUTTON, data)
	button.add_to_group(DfLevelData.GROUP_BUTTONS, true)
	var cap := MeshInstance3D.new()
	cap.name = "Cap"
	var cap_mesh := BoxMesh.new()
	cap_mesh.size = Vector3(width, height, 0.07)
	cap.mesh = cap_mesh
	cap.position = Vector3(0.0, 0.0, -0.04)
	cap.material_override = _paint("#627891")
	button.add_child(cap)
	var face := MeshInstance3D.new()
	face.name = "Face"
	var face_mesh := QuadMesh.new()
	face_mesh.size = Vector2(width, height)
	face.mesh = face_mesh
	face.position = Vector3(0.0, 0.0, 0.001)
	face.material_override = _unlit("#20334b")
	button.add_child(face)
	# The 384 x 144 canvas: a 12-texel accent bar at the reader's left.
	var bar := MeshInstance3D.new()
	bar.name = "Accent"
	var bar_mesh := QuadMesh.new()
	bar_mesh.size = Vector2(width * 12.0 / 384.0, height)
	bar.mesh = bar_mesh
	bar.position = Vector3(-width / 2.0 + width * 6.0 / 384.0, 0.0, 0.002)
	bar.material_override = _unlit(accent)
	button.add_child(bar)
	var label := Label3D.new()
	label.name = "Label"
	label.text = label_text
	label.font_size = 49
	label.pixel_size = width / 384.0
	label.modulate = Color.WHITE
	label.outline_size = 0
	label.position = Vector3(width * (200.0 - 192.0) / 384.0, 0.0, 0.003)
	button.add_child(label)
	_attach(p.node, button)

# --- level data ---------------------------------------------------------------

## Part.zone, and the PKG volume that gives the ME player the same rule.
func _zone(p: Part, min_corner: Vector3, max_corner: Vector3, rule: Dictionary) -> void:
	var data := {frame = p.frame(), min = min_corner, max = max_corner}
	data.merge(rule)
	var area: Area3D
	var area_xform := p.frame()
	if rule.has("checkpoint"):
		var cp: Dictionary = rule["checkpoint"]
		cp["feet"] = p.point(cp["feet"])
		cp["yaw"] = float(cp["yaw"]) + p.yaw
		area = Checkpoint.new()
		area.set("display_name", cp.get("displayName", ""))
		area.set("index", cp.get("index", 0))
		# Checkpoint's origin is the body centre the respawn lands on, facing -Z.
		area_xform = Transform3D(Basis(Vector3.UP, cp["yaw"]), (cp["feet"] as Vector3) + Vector3.UP * HALF_HEIGHT)
		area.name = _next("Checkpoint")
	elif rule.get("lethal", false):
		area = DeathVolume.new()
		area.name = _next("Lethal")
	elif rule.has("disables"):
		var volume := ModifierVolume.new()
		var applied: Array[StatusSpec] = []
		for move: String in rule["disables"]:
			assert(move == "Jump", "only Jump has a PKG status to stand in for it")
			var spec := StatusSpec.new()
			spec.effect = Status.Effect.BLOCK_JUMP
			# Renewed every refresh; lapses on its own after leaving. At least
			# twice the interval -- see ModifierVolume.refresh_interval.
			spec.seconds = 0.2
			applied.append(spec)
		volume.apply = applied
		volume.refresh_interval = 0.1
		area = volume
		area.name = _next("NoJump")
	elif rule.has("damage"):
		var hurt := DfDamageZone.new()
		hurt.damage = rule["damage"]
		hurt.interval = rule.get("interval", 0.0)
		area = hurt
		area.name = _next("Damage")
	else:
		assert(false, "zone with no rule")
	area.transform = area_xform
	var shape := CollisionShape3D.new()
	shape.name = "Shape"
	var box := BoxShape3D.new()
	box.size = max_corner - min_corner
	shape.shape = box
	# The box is in the part's frame; the area may sit elsewhere (a checkpoint).
	shape.transform = area_xform.affine_inverse() * p.frame() * Transform3D(Basis.IDENTITY, (min_corner + max_corner) / 2.0)
	area.add_child(shape)
	area.set_meta(DfLevelData.META_ZONE, data)
	area.add_to_group(DfLevelData.GROUP_ZONES, true)
	_attach(p.node, area)

## Part.line: the dfgk record, and an InterestLine child for the ME player.
func _line(p: Part, record: Dictionary) -> void:
	var world := {kind = record["kind"]}
	var points: Array = []
	for point: Vector3 in record["points"]:
		points.append(p.point(point))
	world["points"] = points
	world["front"] = p.direction(record.get("front", Vector3(0.0, 0.0, 1.0)))
	for key in ["reach", "spacing", "wallDistance", "narrowSpace"]:
		if record.has(key):
			world[key] = record[key]
	var node := Node3D.new()
	node.name = _next("Line")
	node.set_meta(DfLevelData.META_LINE, world)
	node.add_to_group(DfLevelData.GROUP_LINES, true)

	var me := InterestLine.new()
	me.name = "InterestLine"
	var kinds := {
		"ladder": InterestLine.Kind.LADDER, "balance": InterestLine.Kind.BALANCE,
		"swing": InterestLine.Kind.SWING, "ledge": InterestLine.Kind.LEDGE_WALK,
		"zipline": InterestLine.Kind.ZIPLINE,
	}
	me.kind = kinds[world["kind"]]
	me.narrow_space = world.get("narrowSpace", false)
	# PKG reads a line's front off the node's -Z: on a ladder it is the side
	# the body climbs from (dfgk's front), on a ledge it points AT the wall
	# (dfgk's front reversed).
	var front: Vector3 = world["front"]
	if world["kind"] == "ladder":
		me.basis = Basis.looking_at(front, Vector3.UP)
	elif world["kind"] == "ledge":
		me.basis = Basis.looking_at(-front, Vector3.UP)
	var curve := Curve3D.new()
	var to_local: Transform3D = me.transform.affine_inverse()
	for point: Vector3 in _me_points(world):
		curve.add_point(to_local * point)
	me.curve = curve
	node.add_child(me)
	_attach(p.node, node)

## A zipline's grips are where the hands hang; PKG's cable is the cable, which
## dfgk draws 0.32 m above them. Every other kind uses dfgk's points as they are.
func _me_points(world: Dictionary) -> Array:
	if world["kind"] != "zipline":
		return world["points"]
	var out: Array = []
	for point: Vector3 in world["points"]:
		out.append(point + Vector3(0.0, ZIPLINE_RISE, 0.0))
	return out

const ZIPLINE_RISE := 0.32

## Part.water, as the rectangle every arena pool is, plus its sheet.
func _water(p: Part, min_x: float, max_x: float, min_z: float, max_z: float, surface: float,
		material: Material) -> void:
	var node := MeshInstance3D.new()
	node.name = _next("Water")
	var plane := PlaneMesh.new()
	plane.size = Vector2(max_x - min_x, max_z - min_z)
	node.mesh = plane
	node.material_override = material
	node.transform = Transform3D(Basis(Vector3.UP, p.yaw),
		p.point(Vector3((min_x + max_x) / 2.0, surface, (min_z + max_z) / 2.0)))
	node.set_meta(DfLevelData.META_WATER,
		{frame = p.frame(), minX = min_x, maxX = max_x, minZ = min_z, maxZ = max_z, surface = surface})
	node.add_to_group(DfLevelData.GROUP_WATER, true)
	_attach(p.node, node)

## courseKit.retry: a pad that saves the spot, and the return panel beside it.
func _retry(p: Part, feet: Vector3) -> void:
	_zone(p, feet - Vector3(0.8, 0.12, 0.65), feet + Vector3(0.8, 0.18, 0.65),
		{checkpoint = {feet = feet, yaw = 0.0}})
	_return_panel(p, feet)

## courseKit.approach: a ramp and a shared landing up to an elevated lane.
func _approach(p: Part, x: float, width: float, h: float, end: float) -> void:
	var run := -end - 5.0
	_ramp(p, Vector3(x, 0.0, -5.0), rad_to_deg(atan2(h, run)), Vector2(h, run).length(), minf(8.0, width), GREEN)
	_box(p, Vector3(x, h / 2.0, (end - 18.0) / 2.0), Vector3(width, h, 18.0 + end), BLUE)

# --- arena-travel.ts ------------------------------------------------------------

func _travel_panels(p: Part) -> void:
	var frame := _paint("#162336")
	_travel_panel(p, -1.0, [["basics", "基础训练"], ["obstacles", "常用障碍"], ["combos", "高级动作"]], "#55e3ed", frame)
	_travel_panel(p, 1.0, [["lines", "兴趣线"], ["special", "专项训练"], ["ragdoll", "布娃娃"], ["", "清空场地"]], "#ffbc5c", frame)

func _travel_panel(p: Part, side: float, entries: Array, accent: String, frame: Material) -> void:
	var yaw := -side * 0.73
	var at := func(right: float, y: float, out: float) -> Vector3:
		return Vector3(side * 1.86 + right * cos(yaw) + out * sin(yaw), y,
			-2.05 - right * sin(yaw) + out * cos(yaw))
	_box(p, at.call(0.0, 0.36, 0.0), Vector3(0.2, 0.72, 0.18), frame, "solid", 0.0, yaw)
	var height := entries.size() * 0.36 + 0.06
	_box(p, at.call(0.0, 1.27, 0.0), Vector3(1.14, height, 0.18), frame, "solid", 0.0, yaw)
	for i in entries.size():
		var entry: Array = entries[i]
		var y := 1.27 + 0.18 * (entries.size() - 1) - 0.36 * i
		# The selected-light strip, its own material: DfArena lights it while
		# its group is shown (the "clear" entry while none is).
		var light_material := StandardMaterial3D.new()
		light_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		light_material.albedo_color = Color(accent) * DfArena.TRAVEL_LIGHT_OFF
		var light := _box(p, at.call(-0.495, y, 0.11), Vector3(0.045, 0.28, 0.04), light_material, "visual", 0.0, yaw)
		light.set_meta(DfLevelData.META_TRAVEL_LIGHT, {name = entry[0], accent = accent})
		light.add_to_group(DfLevelData.GROUP_TRAVEL_LIGHTS, true)
		var groups: Array = [entry[0]] if entry[0] != "" else []
		_button(p, at.call(0.05, y, 0.17), yaw, entry[1], {action = "travel", groups = groups},
			0.9, 0.29, 0.03, accent)

func _return_panel(p: Part, feet: Vector3) -> void:
	var yaw := 2.4
	var x := feet.x - 1.5
	var y := feet.y
	var z := feet.z + 1.55
	_box(p, Vector3(x, y + 0.92, z), Vector3(1.12, 1.84, 0.16), DEFAULT_HEX, "solid", 0.0, yaw)
	_button(p, Vector3(x + 0.16 * sin(yaw), y + 1.46, z + 0.16 * cos(yaw)), yaw, "返回选区", {action = "return"})
	_exits.append(p.point(feet))

# --- basics.ts ------------------------------------------------------------------

func _course_basics(root: Part) -> void:
	_basics_floors(root.place(Vector3(4.0, 0.0, -27.0), 0.0, _group(root.node, "Basics")))
	_basics_moves(root.place(Vector3(68.0, 0.0, -29.0), 0.0, _group(root.node, "Moves")))
	_return_panel(root, Vector3(0.0, 0.0, -8.0))

func _basics_floors(p: Part) -> void:
	# Ahead and to the right: floors that rise.
	_sign(p, 0.0, -6.5, "steps 0.1-0.7 m")
	var steps := [0.1, 0.2, 0.3, 0.4, 0.5, 0.7]
	for i in steps.size():
		_block(p, 0.0, -8.0 - i * 6.0, 4.0, 2.0, steps[i], GREEN if steps[i] <= 0.4 else RED)

	_sign(p, 8.0, -6.5, "stairs: real steps")
	for i in 15:
		_block(p, 8.0, -8.0 - i * 0.3 - 0.15, 4.0, 0.3, 0.2 * (i + 1), BLUE)
	_block(p, 8.0, -8.0 - 4.5 - 4.0, 4.0, 8.0, 3.0, BLUE)

	_sign(p, 14.0, -6.5, "stairs: ramp collider")
	for i in 15:
		_box(p, Vector3(14.0, 0.1 * (i + 1), -8.0 - i * 0.3 - 0.15), Vector3(4.0, 0.2 * (i + 1), 0.3), VIOLET, "visual")
	_ramp(p, Vector3(14.0, 0.0, -8.0), rad_to_deg(atan2(0.2, 0.3)), Vector2(4.5, 3.0).length(), 4.0, DEFAULT_HEX, "collider")
	_block(p, 14.0, -8.0 - 4.5 - 4.0, 4.0, 8.0, 3.0, VIOLET)

	var ramps := [15.0, 30.0, 45.0, 60.0]
	for i in ramps.size():
		_sign(p, 20.0 + i * 6.0, -6.5, "ramp %d deg" % int(ramps[i]))
		_ramp(p, Vector3(20.0 + i * 6.0, 0.0, -8.0), ramps[i], 10.0, 4.0, GREEN if ramps[i] < 45.0 else RED)

	# A 30-degree slope whose fall line runs 45 degrees off the world's axes.
	_sign(p, 48.0, -6.5, "ramp 30 deg, turned 45")
	var a := PI / 6.0
	var length := 14.0
	_box(p, Vector3(52.0, sin(a) * length / 2.0 - cos(a) * 0.25, -16.0), Vector3(8.0, 0.5, length), GREEN, "solid", a, PI / 4.0)

	# To the left: things that stand in the way.
	_sign(p, -8.0, -6.5, "walls: square, 45, 20 deg")
	_box(p, Vector3(-8.0, 2.0, -12.0), Vector3(6.0, 4.0, 0.5), SAND)
	_box(p, Vector3(-8.0, 2.0, -22.0), Vector3(8.0, 4.0, 0.5), SAND, "solid", 0.0, PI / 4.0)
	_box(p, Vector3(-8.0, 2.0, -34.0), Vector3(10.0, 4.0, 0.5), SAND, "solid", 0.0, deg_to_rad(70.0))

	# The same three gaps twice: square to the world, and 45 degrees off it.
	var gaps := [0.85, 1.0, 1.2]
	for i in gaps.size():
		_sign(p, -18.0 - i * 5.0, -6.5, "gap %s m" % _js(gaps[i]))
		_corridor(p, -18.0 - i * 5.0, -11.0, gaps[i], 0.0)
		_sign(p, -18.0 - i * 5.0, -17.0, "gap %s m, 45 deg" % _js(gaps[i]))
		_corridor(p, -18.0 - i * 5.0, -22.0, gaps[i], PI / 4.0)

	_sign(p, -36.0, -6.5, "pillars r 0.3 / 1 / 2")
	_cylinder(p, Vector3(-36.0, 2.0, -10.0), 0.3, 4.0, SAND)
	_cylinder(p, Vector3(-36.0, 2.0, -17.0), 1.0, 4.0, SAND)
	_cylinder(p, Vector3(-36.0, 2.0, -27.0), 2.0, 4.0, SAND)

	# Obstacles to read ahead: rising tops, then thin, deep and roofed ones.
	_sign(p, -46.0, -6.5, "tops 0.6-2.6 m")
	var tops := [0.6, 1.0, 1.4, 1.8, 2.2, 2.6]
	for i in tops.size():
		_block(p, -46.0, -9.0 - i * 5.0, 4.0, 1.0, tops[i], VIOLET)
	_sign(p, -54.0, -6.5, "rail / deep / roofed")
	_box(p, Vector3(-54.0, 0.5, -9.0), Vector3(4.0, 1.0, 0.1), RED)
	_block(p, -54.0, -16.0, 4.0, 4.0, 1.2, VIOLET)
	_block(p, -54.0, -25.0, 4.0, 3.0, 1.0, VIOLET)
	_box(p, Vector3(-54.0, 2.1, -25.0), Vector3(4.0, 0.2, 3.0), RED)

	_sign(p, -62.0, -6.5, "gaps 2-5 m")
	var z := -8.0
	for gap in [0.0, 2.0, 3.0, 4.0, 5.0]:
		z -= gap
		_block(p, -62.0, z - 2.0, 4.0, 4.0, 1.0, VIOLET)
		z -= 4.0
	_block(p, -62.0, -7.5, 4.0, 1.0, 0.3, VIOLET)
	_block(p, -62.0, -6.9, 4.0, 0.4, 0.6, VIOLET)

## Two parallel walls `gap` apart, 4 m long, centred on (x, z) and turned about Y.
func _corridor(p: Part, x: float, z: float, gap: float, turn: float) -> void:
	var along := Vector3(sin(turn), 0.0, cos(turn))
	var across := Vector3(along.z, 0.0, -along.x)
	for side in [-1.0, 1.0]:
		var c: Vector3 = across * (side * (gap / 2.0 + 0.15))
		_box(p, Vector3(x + c.x, 1.25, z + c.z), Vector3(0.3, 2.5, 4.0), SAND, "solid", 0.0, turn)

func _basics_moves(p: Part) -> void:
	# A long wall to run along, with a gap to carry across.
	_sign(p, -12.0, 6.5, "wall run: 14 m, gap 4 m")
	_box(p, Vector3(-14.0, 2.5, 15.0), Vector3(0.5, 5.0, 14.0), SAND)
	_block(p, -12.0, 10.0, 4.0, 4.0, 0.01, BLUE)
	# A roof too low to stand under: slide in, crouch through.
	_sign(p, -24.0, 6.5, "slide under: 1.2 m, 6 m long")
	_box(p, Vector3(-24.0, 1.45, 15.0), Vector3(4.0, 0.5, 6.0), RED)
	# Walls of rising height: jump, run up, catch the top.
	_sign(p, -36.0, 6.5, "walls 3 / 3.5 / 4 / 4.5 m")
	var tops := [3.0, 3.5, 4.0, 4.5]
	for i in tops.size():
		_block(p, -33.0 - i * 5.0, 12.0, 4.0, 2.0, tops[i], VIOLET)

	# Two ducts, each a slot through a wall too tall to go over. Climbed into:
	# the mouth's floor is 2.2 m up and it is 1.2 m high, so the pull-up arrives
	# folded and the way through is crouched.
	_sign(p, -60.0, 6.5, "duct: climb in, 2.2 m up")
	_block(p, -60.0, 14.0, 4.0, 8.0, 2.2, BLUE)
	_box(p, Vector3(-60.0, 4.7, 14.0), Vector3(4.0, 2.6, 8.0), SAND)
	# Jumped into: the mouth runs from 1.2 to 2.7 m. A standing body does not
	# fit through it at any height of a jump; one tucked in the air does.
	_sign(p, -70.0, 6.5, "duct: tuck in, 1.2-2.7 m")
	_block(p, -70.0, 14.0, 4.0, 8.0, 1.2, BLUE)
	_box(p, Vector3(-70.0, 4.35, 14.0), Vector3(4.0, 3.3, 8.0), SAND)

	# Two tiers to run up and be thrown from, and a deck a plain jump cannot
	# reach to be thrown onto.
	_sign(p, -80.0, 6.5, "spring board: 0.64 / 1.24 m, deck 3 m")
	_block(p, -80.0, 10.5, 4.0, 1.0, 0.64, VIOLET)
	_block(p, -80.0, 12.0, 4.0, 2.0, 1.24, VIOLET)
	_block(p, -80.0, 17.0, 4.0, 6.0, 3.0, BLUE)
	_sign(p, -88.0, 6.5, "spring board: two poles")
	_cylinder(p, Vector3(-88.0, 0.32, 10.2), 0.15, 0.64, SAND)
	_cylinder(p, Vector3(-88.0, 0.62, 11.3), 0.15, 1.24, SAND)

	# A free-standing block to hang from and travel round: four outside
	# corners, and a buttress against one face for an inside one.
	_sign(p, -98.0, 6.5, "hang: shimmy and corners, 3 m")
	_block(p, -98.0, 12.0, 5.0, 5.0, 3.0, BLUE)
	_block(p, -98.0, 8.5, 1.5, 2.0, 3.0, BLUE)

	# A patch of floor that takes the jump away while stood in.
	_sign(p, -124.0, 6.5, "zone: no jump inside")
	_box(p, Vector3(-124.0, 0.01, 12.0), Vector3(6.0, 0.02, 8.0), RED, "visual")
	_zone(p, Vector3(-127.0, -0.1, 8.0), Vector3(-121.0, 2.0, 16.0), {disables = ["Jump"]})

# --- combos.ts ------------------------------------------------------------------

static func combo_start(index: int) -> Vector3:
	return Vector3((index - 2) * 19.0, 6.0, -21.0)

func _course_combos(root: Part) -> void:
	_approach(root, 0.0, 92.0, 6.0, -16.0)
	# Rear walkway extends to both outer runways.
	_box(root, Vector3(53.0, 3.0, -17.0), Vector3(14.0, 6.0, 2.0), BLUE)
	var stations := combo_stations()
	for index in stations.size():
		var station: Dictionary = stations[index]
		var position := combo_start(index)
		_retry(root, position)
		var part := root.place(position, 0.0, _group(root.node, "Station%d" % (index + 1)))
		_box(part, Vector3(0.0, -0.25, 2.5), Vector3(5.0, 0.5, 1.0), BLUE)
		for entry: Array in station["boxes"]:
			var kind: String = entry[0]
			var bottom: float = entry[5]
			var top: float = entry[6]
			var at := Vector3(entry[1], (top + bottom) / 2.0, -float(entry[2]))
			var size := Vector3(entry[3], top - bottom, entry[4])
			if kind == "jump" or kind == "kick" or kind == "turn":
				_box(part, at, size, _cue(COLOURS[kind], part.point(at)), "visual")
			else:
				_box(part, at, size, COLOURS[kind], "solid" if SOLID_PARTS.has(kind) else "visual")
		_box(part, Vector3(0.0, 0.006, -4.5), Vector3(0.08, 0.01, 8.5), "#f3f8ff", "visual")
		_board(part, 0.0, 0.0, 0.0, "0%d   /   %s" % [index + 1, station["name"]], station["dimensions"],
			station["input"], "黄线起跳    ·    紫带转身    ·    橙带蹬跳", _retry_hint())

func _retry_hint() -> String:
	return "R 重试    ·    身后按钮返回选区"

# --- obstacles.ts ---------------------------------------------------------------

func _course_obstacles(root: Part) -> void:
	var groups := [["A", "薄障碍", "#e58b58"], ["B", "厚障碍", "#5298cd"], ["C", "攀爬与低通道", "#a086d2"], ["D", "等高楼间跳", "#50b398"]]
	for i in groups.size():
		var id: String = groups[i][0]
		var group: String = groups[i][1]
		var hex: String = groups[i][2]
		var y := 6.0 if id == "D" else 0.0
		var center := (i - 1.5) * 33.0
		if y != 0.0:
			_approach(root, center, 26.0, y, -16.0)
		var part := root.place(Vector3(center, 0.0, -21.0), 0.0, _group(root.node, "Group" + id))
		var start_z := 0.0
		var front := -12.0
		var index := 0
		for item: Dictionary in OBSTACLES:
			if not String(item["id"]).begins_with(id):
				continue
			var x := (index - 1) * 10.0
			index += 1
			_retry(part, Vector3(x, y, 0.0))
			_sign(part, x, start_z + 1.0, item["id"], y)
			var dimensions: String
			var kind: String = item["kind"]
			if kind == "gap":
				dimensions = "净距 %s m   /   落台深 8 m" % _js(item["gap"])
				_block(part, x, start_z - 4.5, 5.0, 15.0, y, BLUE)
				_block(part, x, front - float(item["gap"]) - 4.0, 5.0, 8.0, y, hex)
				_box(part, Vector3(x, y + 0.01, front + 0.08), Vector3(5.0, 0.02, 0.16), "#ffffff", "visual")
			else:
				var depth: float = item["depth"]
				var z := front - depth / 2.0
				if kind == "under":
					var clearance: float = item["clearance"]
					dimensions = "净高 %s m   /   长 %s m" % [_js(clearance), _js(depth)]
					_box(part, Vector3(x, clearance + 0.3, z), Vector3(4.0, 0.6, depth), hex)
					for side in [-1.0, 1.0]:
						_block(part, x + side * 2.1, z, 0.2, depth, clearance + 0.6, hex)
				else:
					var height: float = item["height"]
					dimensions = "高 %s m   /   厚 %s m" % [_js(height), _js(depth)]
					if kind == "rail":
						# A continuous face keeps the probes from missing between bars.
						_box(part, Vector3(x, height / 2.0, z), Vector3(4.0, height, depth), DEFAULT_HEX, "collider")
						for bar in range(-6, 7):
							_box(part, Vector3(x + bar * 0.325, height / 2.0, z), Vector3(0.08, height, depth * 0.7), hex, "visual")
						for h in [0.18, height - 0.06]:
							_box(part, Vector3(x, h, z), Vector3(4.0, 0.12, depth), hex, "visual")
					else:
						_block(part, x, z, 4.0, depth, height, hex)
			for side in [-1.0, 1.0]:
				_box(part, Vector3(x + side * 1.95, y + 0.006, start_z - 6.0), Vector3(0.09, 0.012, 12.0), hex, "visual")
			_box(part, Vector3(x, y + 0.01, start_z), Vector3(4.0, 0.02, 0.2), hex, "visual")
			_box(part, Vector3(x, y + 0.015, front + float(item["approach"])), Vector3(4.0, 0.03, 0.24), COLOURS["jump"], "visual")
			_board(part, x, y, start_z, "%s   /   %s" % [item["id"], item["name"]], dimensions, item["action"],
				"距边 %s m   ·   黄线按 %s" % [_js(item["approach"]), "左 Shift" if kind == "under" else "空格"],
				"%s    /    默认跑者    ·    助跑 12 m" % group)

# --- lines.ts and line-course.ts ------------------------------------------------

func _course_lines(root: Part) -> void:
	_approach(root, 0.0, 62.0, 4.0, -13.0)
	_approach(root, 39.0, 10.0, 8.0, -16.0)
	var lanes := [-39.0, -26.0, -13.0, 0.0, 39.0, 13.0, 26.0]
	for i in LINE_STATIONS.size():
		var x: float = lanes[i]
		var station: Array = LINE_STATIONS[i]
		_retry(root, Vector3(x, station[1], -21.0))
		_line_course(root.place(Vector3(x, 0.0, -21.0), 0.0, _group(root.node, "Station%d" % (i + 1))), station)

func _line_course(p: Part, station: Array) -> void:
	var station_name: String = station[0]
	var height: float = station[1]
	var deck := _paint("#7593ad")
	var metal := _paint("#384c65")
	var red := "#d1232a"
	var platform := func(x: float, h: float, z: float, length: float, width: float = 6.0) -> void:
		_box(p, Vector3(x, h / 2.0, z - length / 2.0), Vector3(width, h, length), deck)
	var trim := func(at: Vector3, size: Vector3, material: Variant, tilt: float = 0.0) -> Node3D:
		return _box(p, at, size, material, "visual", tilt)
	var jump_mark := func(x: float, y: float, z: float) -> void:
		trim.call(Vector3(x, y + 0.015, z), Vector3(4.0, 0.025, 0.35), _cue("#ffdb4f", p.point(Vector3(x, y, z))))
	var station_board := func(size: String, action: String, hint: String, jump: float = 0.0, width: float = 6.0) -> void:
		_board(p, 0.0, height, 0.0, station_name, size, action, hint, _retry_hint())
		trim.call(Vector3(0.0, height + 0.012, -4.0), Vector3(0.09, 0.02, 7.8), metal)
		if height > 0.0:
			platform.call(0.0, height, 3.0, 13.0 if jump != 0.0 else 11.0, width)
		if jump != 0.0:
			jump_mark.call(0.0, height, -10.0 + jump)
	var rung_spacing := 0.45
	var ladder := func(x: float, z: float, bottom: float, top: float) -> void:
		var points := [Vector3(x, bottom, z), Vector3(x, top, z)]
		_line(p, {kind = "ladder", points = points, front = Vector3(0.0, 0.0, 1.0), spacing = rung_spacing})
		var rails := _cue(red, p.point(points[0]), p.point(points[1]))
		for side in [-1.0, 1.0]:
			trim.call(Vector3(x + side * 0.22, (bottom + top) / 2.0, z + 0.02), Vector3(0.04, top - bottom, 0.04), rails)
		for i in range(1, int(floor((top - bottom) / rung_spacing + 1e-6)) + 1):
			trim.call(Vector3(x, bottom + i * rung_spacing, z + 0.02), Vector3(0.44, 0.03, 0.03), metal)

	if station_name == "梯子":
		station_board.call("高 6 m   /   踏棍间距 %.2f m" % rung_spacing, "正面靠近，W 上爬，S 下爬", "松开 W，转头超过 45° 再跳，左 Shift 松手")
		platform.call(0.0, 6.0, -10.0, 7.0)
		ladder.call(0.0, -10.0, 0.0, 6.0)
		return
	if station_name == "平衡木" or station_name == "檐走":
		var points := [Vector3(0.0, 4.0, -8.0), Vector3(0.0, 4.0, -18.0)]
		var accent := _cue(red, p.point(points[0]), p.point(points[1]))
		platform.call(0.0, 4.0, -18.0, 7.0)
		if station_name == "平衡木":
			station_board.call("长 10 m   /   宽 0.35 m", "松开跳键，沿白线向前走", "看手臂，向低侧的反方向轻点 A / D")
			_line(p, {kind = "balance", points = points})
			_box(p, Vector3(0.0, 3.8, -13.0), Vector3(0.35, 0.4, 10.0), accent)
			return
		station_board.call("长 10 m   /   外沿宽 0.32 m", "沿墙靠近，A / D 侧移，V 切视角", "挡板外按空格或左 Shift 向外推离")
		_line(p, {kind = "ledge", points = points, front = Vector3(1.0, 0.0, 0.0), wallDistance = 0.22})
		_box(p, Vector3(-0.06, 3.9, -13.0), Vector3(0.32, 0.2, 10.0), deck)
		_box(p, Vector3(-0.8, 4.0, -13.0), Vector3(0.5, 8.0, 10.0), metal)
		trim.call(Vector3(-0.385, 4.0, -13.0), Vector3(0.33, 8.0, 10.0), metal)
		trim.call(Vector3(0.075, 4.01, -13.0), Vector3(0.05, 0.02, 10.0), accent)
		# A guard outside part of the shelf blocks the release, not the shuffle.
		_box(p, Vector3(0.85, 4.7, -11.0), Vector3(0.16, 1.4, 2.6), metal)
		trim.call(Vector3(0.85, 5.42, -11.0), Vector3(0.18, 0.04, 2.6), deck)
		# The marked path extends beyond both mouths so the full body fits on exit.
		platform.call(0.0, 4.0, -25.0, 11.0)
		var slot := [Vector3(0.0, 4.0, -21.0), Vector3(0.0, 4.0, -30.0)]
		_line(p, {kind = "ledge", narrowSpace = true, points = slot, front = Vector3(1.0, 0.0, 0.0), wallDistance = 0.3})
		var trim_slot := _cue(red, p.point(slot[0]), p.point(slot[1]))
		for sign in [-1.0, 1.0]:
			_box(p, Vector3(sign * 1.3, 5.6, -25.5), Vector3(2.0, 3.2, 7.0), metal)
			trim.call(Vector3(sign * 0.36, 5.6, -21.98), Vector3(0.12, 3.2, 0.04), trim_slot)
		_board(p, 0.0, 4.0, -15.0, "侧身穿缝", "净宽 0.60 m   /   长 7 m", "对准缝口，按住 W 进入", "沿缝侧移，只能从两端离开", "空格与左 Shift 不会脱离")
		trim.call(Vector3(0.0, 4.01, -20.0), Vector3(0.06, 0.02, 4.0), trim_slot)
		return

	var bar := func(x: float, z: float) -> void:
		var points := [Vector3(x - 1.5, 7.0, z), Vector3(x + 1.5, 7.0, z)]
		_line(p, {kind = "swing", points = points, reach = 1.2})
		# The line follows the grip midpoint. Clear the hands and the swing arc.
		for side in [-1.0, 1.0]:
			_box(p, Vector3(x + side * 3.4, 3.9, z), Vector3(0.2, 7.8, 0.2), metal)
			trim.call(Vector3(x + side * 1.8, 7.35, z), Vector3(0.09, 0.7, 0.09), metal)
		trim.call(Vector3(x, 7.75, z), Vector3(6.8, 0.12, 0.12), metal)
		trim.call(Vector3(x, 7.0, z), Vector3(3.6, 0.09, 0.09), _cue(red, p.point(points[0]), p.point(points[1])))
	if station_name == "横杆摇荡":
		station_board.call("断口 8.5 m   /   杆高 +3 m", "中间走横杆，两侧可跳抓边", "向前摆时按空格，Q 预约转身", 0.75, 10.0)
		bar.call(0.0, -14.25)
		platform.call(0.0, 4.0, -18.5, 13.0, 10.0)
		jump_mark.call(0.0, 4.0, -19.25)
		for side in [-1.0, 1.0]:
			trim.call(Vector3(0.0, 4.02, -14.25 + side * 7.25), Vector3(10.0, 0.02, 0.12), metal)
			trim.call(Vector3(side * 4.3, 4.01, -5.0), Vector3(0.08, 0.02, 10.0), metal)
		return
	if station_name == "三连杆":
		station_board.call("杆距 5 m   /   总跨度 19 m", "黄线起跳，每次前摆按一次空格", "先接两根杆，最后跳到对面", 0.75)
		for z in [-14.5, -19.5, -24.5]:
			bar.call(0.0, z)
		platform.call(0.0, 4.0, -29.0, 13.0)
		jump_mark.call(0.0, 4.0, -29.75)
		return
	if station_name == "横杆接梯":
		station_board.call("杆到梯 5 m   /   梯底离地 5.2 m", "前摆按空格，面向梯子按住 W", "抓梯后继续上爬，翻上高台", 0.75)
		bar.call(0.0, -14.5)
		ladder.call(0.0, -19.5, 5.2, 10.0)
		_box(p, Vector3(0.0, 9.75, -24.5), Vector3(6.0, 0.5, 10.0), deck)
		for x in [-2.5, 2.5]:
			_box(p, Vector3(x, 4.75, -26.0), Vector3(0.4, 9.5, 0.4), metal)
		return

	# 滑索
	station_board.call("两段斜索   /   落台低 7 m", "黄线起跳挂索，顺坡加速", "左 Shift 松手，到头自动脱离，空格无效", 1.0)
	var grips := [Vector3(0.0, 10.8, -11.5), Vector3(0.0, 6.0, -21.0), Vector3(0.0, 3.4, -31.0)]
	_line(p, {kind = "zipline", points = grips})
	# The line follows the hands. The cable is drawn above them so the art does
	# not change the reach test or the landing clearance.
	var cable: Array = []
	for g: Vector3 in grips:
		cable.append(g + Vector3(0.0, ZIPLINE_RISE, 0.0))
	for i in range(1, cable.size()):
		var a: Vector3 = cable[i - 1]
		var b: Vector3 = cable[i]
		var dy := a.y - b.y
		var dz := b.z - a.z
		trim.call(Vector3(0.0, (a.y + b.y) / 2.0, (a.z + b.z) / 2.0), Vector3(0.07, 0.07, Vector2(dy, dz).length()),
			_cue(red, p.point(a), p.point(b)), atan2(dy, dz))
	for end: Vector3 in [cable[0], cable[2]]:
		for x in [-2.0, 2.0]:
			_box(p, Vector3(x, end.y / 2.0, end.z), Vector3(0.18, end.y, 0.18), metal)
		trim.call(Vector3(0.0, end.y + 0.07, end.z), Vector3(4.2, 0.14, 0.16), metal)
	# Jump straight up facing downhill, or jump across onto the middle of the line.
	platform.call(0.0, 3.35, -18.0, 4.0)
	_board(p, 0.0, 3.35, -15.0, "中段挂索", "面向低处，在索下起跳", "可原地跳或侧向跳入", "背向低处时不会挂索", "左 Shift 松手")
	platform.call(0.0, 1.0, -29.0, 14.0)
	# The handle at rest on the first grip. dfgk moves it with the rider's
	# hands; that needs the df Zipline move's pose and is not ported.
	var handle: Node3D = trim.call(grips[0], Vector3(0.86, 0.075, 0.085), metal)
	handle.name = "ZipHandle"
	var carriage := MeshInstance3D.new()
	carriage.name = "Carriage"
	var carriage_mesh := BoxMesh.new()
	carriage_mesh.size = Vector3(0.17, 0.15, 0.26)
	carriage.mesh = carriage_mesh
	carriage.material_override = metal
	carriage.position = Vector3(0.0, ZIPLINE_RISE, 0.0)
	handle.add_child(carriage)
	carriage.owner = _root
	for sign in [-1.0, 1.0]:
		var brace := MeshInstance3D.new()
		brace.name = "Brace%d" % (0 if sign < 0.0 else 1)
		var brace_mesh := BoxMesh.new()
		brace_mesh.size = Vector3(0.045, Vector2(0.34, ZIPLINE_RISE).length(), 0.045)
		brace.mesh = brace_mesh
		brace.material_override = metal
		brace.transform = Transform3D(Basis(Vector3.BACK, sign * atan2(0.34, ZIPLINE_RISE)),
			Vector3(sign * 0.17, ZIPLINE_RISE / 2.0, 0.0))
		handle.add_child(brace)
		brace.owner = _root

# --- special.ts and survival.ts -------------------------------------------------

func _course_special(root: Part) -> void:
	_special_pool(root.place(Vector3(-132.0, 0.0, -8.0), PI, _group(root.node, "Pool")))
	_special_tower(root.place(Vector3(32.0, 0.0, -5.0), PI, _group(root.node, "Tower")))
	_survival(root.place(Vector3(90.0, 0.0, 42.0), 0.0, _group(root.node, "Survival")))
	_sign(root, -20.0, -10.0, "pool")
	_sign(root, 32.0, -10.0, "drop tower: 6 / 4 / 1 m")
	for x in [-20.0, 0.0, 32.0]:
		_retry(root, Vector3(x, 0.0, -10.0))
	_return_panel(root, Vector3(0.0, 12.0, -56.0))

	# Twin walls, a split landing and two identical inclines share one deck.
	var surfaces := root.place(Vector3.ZERO, 0.0, _group(root.node, "Surfaces"))
	for x in [40.0, 46.0]:
		var inert: bool = x == 46.0
		_box(surfaces, Vector3(x, 1.2, -38.0), Vector3(4.0, 2.4, 1.0), "#df8041" if inert else BLUE,
			"solid", 0.0, 0.0, ["no_interaction"] if inert else [])
		_sign(surfaces, x, -34.0, "no interaction" if inert else "vault")
	_board(surfaces, 43.0, 0.0, -27.0, "表面编组", "两面墙高 2.4 m", "蓝墙可翻上，橙墙只阻挡", "F3 查看隐藏碰撞与标签", "前方坡道上高台")
	_stairs(surfaces, Vector3(53.0, 0.0, -33.0), 60, 0.2, 0.31, 5.0, 0.0, BLUE)
	_box(surfaces, Vector3(52.0, 6.0, -55.6), Vector3(27.0, 12.0, 8.0), BLUE)
	_retry(surfaces, Vector3(53.0, 12.0, -54.0))
	for x in [42.0, 48.0]:
		var pad: bool = x == 42.0
		_box(surfaces, Vector3(x, 0.2, -65.0), Vector3(5.8, 0.4, 10.0), GREEN if pad else RED,
			"solid", 0.0, 0.0, ["soft_landing"] if pad else [])
		_sign(surfaces, x, -58.0, "soft landing" if pad else "hard floor", 12.0)
	for x in [55.0, 62.0]:
		var chute: bool = x == 55.0
		_ramp(surfaces, Vector3(x, 12.0, -59.6), -30.0, 24.0, 5.0, "#38b9c7" if chute else SAND,
			"solid", 0.0, ["uncontrolled_slide"] if chute else [])
		_sign(surfaces, x, -58.0, "forced slide" if chute else "normal ramp", 12.0)
	_board(surfaces, 46.0, 12.0, -54.0, "落差与滑坡", "落差 11.6 m   /   坡度 30°", "直走落到绿色软垫，红色硬地致死", "青坡自动下滑，A / D 微调，空格跳离", "R 返回高台")

## A raised basin: a ramp up to the deck, steps down into the shallow end, and
## three rims over the water: 0.2 m (the deck), 0.6 m and 1.4 m.
func _special_pool(p: Part) -> void:
	var a := deg_to_rad(20.0)
	var length := 2.2 / sin(a)
	_box(p, Vector3(-112.0, sin(a) * length / 2.0 - cos(a) * 0.25, 8.0 + cos(a) * length / 2.0 - sin(a) * 0.25),
		Vector3(4.0, 0.5, length), GREEN, "solid", -a)
	_block(p, -112.0, 15.0, 8.0, 2.0, 2.2, BLUE) # the deck
	_block(p, -112.0, 16.75, 6.0, 1.5, 1.6, SAND) # shallow end: wading, 0.4 m of water
	_block(p, -112.0, 18.25, 6.0, 1.5, 0.9, SAND) # chest deep for an adult, a swim for a child
	_block(p, -116.0, 22.0, 2.0, 12.0, 2.6, VIOLET) # rim 0.6 m
	_block(p, -108.0, 22.0, 2.0, 12.0, 3.4, RED) # rim 1.4 m: out of reach from the water
	_block(p, -112.0, 29.0, 10.0, 2.0, 2.2, BLUE)
	_water(p, -115.0, -109.0, 16.0, 28.0, 2.0, _paint("#3f8fd0", 0.45))

## A 30-degree ramp climbs to a deck at 6 m; terraces step down from it.
func _special_tower(p: Part) -> void:
	var a := PI / 6.0
	var length := 12.0
	_box(p, Vector3(0.0, sin(a) * length / 2.0 - cos(a) * 0.25, 8.0 + cos(a) * length / 2.0 - sin(a) * 0.25),
		Vector3(4.0, 0.5, length), GREEN, "solid", -a)
	var deck_z := 8.0 + cos(a) * length + 4.0
	_block(p, 0.0, deck_z, 12.0, 8.0, 6.0, BLUE)
	_block(p, 9.0, deck_z, 6.0, 8.0, 4.0, VIOLET)
	_block(p, 15.0, deck_z, 6.0, 8.0, 1.0, SAND)

## A dry and a wet 12 m drop leave the same deck. The left terrace cuts the fall in half.
func _survival(p: Part) -> void:
	var deck := _paint("#506683")
	var mint := _paint("#53deb2")
	var amber := _paint("#ffc066")
	var danger := _paint("#ff6159")
	var stripe := func(x: float, y: float, z: float, width: float, length: float, material: Material) -> void:
		_box(p, Vector3(x, y + 0.012, z), Vector3(width, 0.024, length), material, "visual")
	_board(p, -89.0, 0.0, -52.0, "生存训练", "绿门存点    /    受伤 5 秒后恢复",
		"橙区扣 15，粉区每秒扣 10", "红黑条纹秒杀，从两侧绕行", "上坡后测试落差与深水")
	for entry in [[-61.0, amber, 15.0, 0.0], [-67.0, danger, 10.0, 1.0]]:
		var z: float = entry[0]
		stripe.call(-90.0, 0.0, z, 5.0, 3.0, entry[1])
		var rule := {damage = entry[2]}
		if entry[3] > 0.0:
			rule["interval"] = entry[3]
		_zone(p, Vector3(-92.5, -0.1, z - 1.5), Vector3(-87.5, 0.7, z + 1.5), rule)
	for i in 10:
		stripe.call(-92.25 + i * 0.5, 0.0, -73.0, 0.5, 2.0, danger if i % 2 else deck)
	_zone(p, Vector3(-92.5, -0.1, -74.0), Vector3(-87.5, 2.5, -72.0), {lethal = true})
	_ramp(p, Vector3(-90.0, 0.0, -78.0), rad_to_deg(atan2(12.0, 18.0)), Vector2(12.0, 18.0).length(), 10.0, deck)
	_box(p, Vector3(-90.0, 6.0, -102.0), Vector3(20.0, 12.0, 12.0), deck)
	for entry in [[0.0, -56.0, "危险区入口", 1], [12.0, -98.0, "高台", 2]]:
		var y: float = entry[0]
		var z: float = entry[1]
		_checkpoint_gate(p, Vector3(-90.0, y, z), entry[2], entry[3], 1.95)
		stripe.call(-90.0, y, z, 4.0, 0.4, mint)
		for x in [-92.2, -87.8]:
			_box(p, Vector3(x, y + 1.4, z), Vector3(0.14, 2.8, 0.14), mint)
	_board(p, -90.0, 12.0, -98.0, "落地测试", "左 6 m    /    中 12 m    /    右深水",
		"左侧落地前按左 Shift 翻滚", "中间直落致死，右侧水池接住", "R 返回高台")
	_box(p, Vector3(-96.5, 3.0, -116.0), Vector3(6.0, 6.0, 16.0), deck)
	var pool_hex := "#34bfe6"
	for entry in [[-96.5, amber], [-90.0, danger], [-83.5, _paint(pool_hex, 0.78)]]:
		stripe.call(entry[0], 12.0, -107.6, 6.0, 0.6, entry[1])
		stripe.call(entry[0], 12.0, -104.0, 0.18, 6.0, entry[1])
	_water(p, -86.5, -80.5, -124.0, -108.0, 2.0, _paint(pool_hex, 0.78))
	for x in [-86.65, -80.35]:
		_box(p, Vector3(x, 1.0, -116.0), Vector3(0.3, 2.0, 16.0), deck)
	_box(p, Vector3(-83.5, 1.0, -124.15), Vector3(6.6, 2.0, 0.3), deck)

## survival.ts checkpoint(): a gate that saves a named, ranked point.
func _checkpoint_gate(p: Part, feet: Vector3, display_name: String, index: int, radius: float) -> void:
	_zone(p, feet + Vector3(-radius, -0.2, -radius), feet + Vector3(radius, 1.5, radius),
		{checkpoint = {feet = feet, yaw = 0.0, displayName = display_name, index = index}})

# --- ragdoll.ts (static parts) and impact-lab.ts --------------------------------

## The ragdoll lab's geometry and the impact lab inside it; the buttons carry
## their dfgk data, and DfArena runs the drop (DfRagdollLab) and the shots
## (DfImpactLab). The model buttons are dfgk's with a worn body to drop, which
## the df player always has.
func _course_ragdoll(root: Part) -> void:
	# Individual solid treads so each edge can catch a limb.
	for i in 10:
		_block(root, -4.0, -12.2 - i * 0.4, 3.6, 0.4, (i + 1) * 0.3, BLUE)
	_ramp(root, Vector3(4.0, 0.0, -12.0), rad_to_deg(atan2(3.0, 4.0)), 5.0, 3.6, GREEN)
	_block(root, 0.0, -17.0, 3.8, 0.5, 4.0, RED)
	_sign(root, 0.0, -9.7, "RAGDOLL  /  F3")
	_board(root, 2.1, 0.0, -4.7, "布娃娃实验", "16 刚体    /    15 关节", "左选模型 · 前投放 · 右侧自伤",
		"F3 青色碰撞体 · RGB 关节限位", "P 暂停    /    N 单步")
	_retry(root, Vector3(0.0, 0.0, -6.5))
	_block(root, 0.0, -8.0, 4.3, 0.24, 0.86, "#253950")
	for i in RAGDOLL_TESTS.size():
		var test: Dictionary = RAGDOLL_TESTS[i]
		var action := {action = "ragdoll_test", test = i}
		action.merge(test)
		_button(root, Vector3((i - 1.5) * 1.04, 0.64, -7.8), 0.0, test["title"], action, 0.94, 0.32, 0.035)
	for i in RAGDOLL_HEIGHTS.size():
		var size: float = RAGDOLL_HEIGHTS[i]
		_button(root, Vector3((i - 1) * 1.3, 0.23, -7.8), 0.0, "%.2f m" % size,
			{action = "ragdoll_height", height = size}, 1.18, 0.32, 0.035, "#ffbc5c")
	var model_yaw := 1.12
	_box(root, Vector3(-2.45, 0.73, -7.0), Vector3(1.42, 1.46, 0.2), "#253950", "solid", 0.0, model_yaw)
	for i in RAGDOLL_MODELS.size():
		var mode: Array = RAGDOLL_MODELS[i]
		_button(root, Vector3(-2.45 + 0.18 * sin(model_yaw), 1.2 - 0.43 * i, -7.0 + 0.18 * cos(model_yaw)), model_yaw,
			mode[0], {action = "ragdoll_model", scale = mode[1]}, 1.26, 0.34, 0.035, "#c4acff")

	var lab := root.place(Vector3.ZERO, 0.0, _group(root.node, "ImpactLab"))
	var yaw := -1.12
	_box(lab, Vector3(2.45, 0.73, -7.0), Vector3(1.42, 1.46, 0.2), "#422632", "solid", 0.0, yaw)
	for i in IMPACT_SHOTS.size():
		var shot: Dictionary = IMPACT_SHOTS[i]
		var action := {action = "impact", shot = i, muzzle = IMPACT_MUZZLE, blast = IMPACT_BLAST,
			radius = IMPACT_RADIUS, warning = IMPACT_WARNING}
		action.merge(shot)
		_button(lab, Vector3(2.45 + 0.18 * sin(yaw), 1.2 - 0.43 * i, -7.0 + 0.18 * cos(yaw)), yaw, shot["label"],
			action, 1.26, 0.34, 0.035, "#ff6254")
	_block(lab, IMPACT_MUZZLE.x, IMPACT_MUZZLE.z - 0.24, 0.14, 0.14, IMPACT_MUZZLE.y, "#394050")
	_box(lab, Vector3(IMPACT_MUZZLE.x, IMPACT_MUZZLE.y, IMPACT_MUZZLE.z - 0.25), Vector3(0.28, 0.24, 0.36), "#e24435")
	_box(lab, Vector3(IMPACT_BLAST.x, 0.025, IMPACT_BLAST.z), Vector3(0.42, 0.05, 0.42), "#e24435", "visual")
