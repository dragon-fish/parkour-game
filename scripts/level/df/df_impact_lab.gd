class_name DfImpactLab
extends Node3D

# dfgk apps/sandbox/src/levels/arena/impact-lab.ts: the ragdoll lab's shots at
# the player, a light bullet, a lethal one and a blast, each after a warning
# the player can run, jump or duck out of. While the arena's "ragdoll" group
# is shown; a new life (Arena's reset_on_respawn) clears a shot under way.
#
# - A bullet is a ray from the fixed muzzle at the point the warning locked
#   (the chest as the warning began), stopped by the scene, meeting the first
#   hit capsule of the body as it is posed when it fires (DfImpact). It
#   pushes once along its line at the point it hit.
# - The blast reaches every part within RADIUS that it can see, its damage
#   and its push falling off with distance and shared out by the parts' mass.
# The body is the df player's (PlayerDf.strike()): its health and its hurt
# view; a killing shot hands its pose and the pushes to the death ragdoll, or,
# with that off, throws the whole body. A player without it is not shot.

## How long the tracer and the burst stay up after the shot, seconds.
const AFTERMATH := 0.32
const TRACER := Color(1.0, 0.15, 0.04)
const TRACER_FIRED := Color(1.0, 0.82, 0.2)
const BURST := Color(1.0, 0.65, 0.12)
const BURST_RAYS := 48

var player: Node
var _shot: Dictionary = {}
var _time := 0.0
var _target: Variant = null
var _tracer: MeshInstance3D = null
var _burst: MeshInstance3D = null
var _banner: Label
var _layer: CanvasLayer

static func open(p_player: Node, parent: Node) -> DfImpactLab:
	var lab := DfImpactLab.new()
	lab.name = "ImpactLab"
	lab.player = p_player
	parent.add_child(lab)
	return lab

func _ready() -> void:
	add_to_group(Arena.RESET_ON_RESPAWN)
	_layer = CanvasLayer.new()
	_layer.layer = 4
	add_child(_layer)
	var anchor := Control.new()
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(anchor)
	anchor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_banner = Label.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_theme_font_size_override("font_size", 16)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#360d14dc")
	style.border_width_left = 4
	style.border_color = Color("#ff6254")
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	_banner.add_theme_stylebox_override("normal", style)
	anchor.add_child(_banner)
	_banner.visible = false

## A button's shot (its META_BUTTON record), unless one is under way.
func fire(shot: Dictionary) -> void:
	if not _shot.is_empty():
		return
	reset()
	_shot = shot
	_time = float(shot.warning)

func reset_for_respawn() -> void:
	reset()

func reset() -> void:
	_shot = {}
	_target = null
	_set_tracer([])
	_clear_burst()
	if _banner != null:
		_banner.visible = false

func _physics_process(delta: float) -> void:
	if _shot.is_empty() and _tracer == null:
		return
	_time -= delta
	if _shot.is_empty():
		if _burst != null:
			var t := maxf(0.0, _time / AFTERMATH)
			_burst.scale = Vector3.ONE * (1.0 - t * t)
			(_burst.material_override as StandardMaterial3D).albedo_color.a = t
		if _time <= 0.0:
			_set_tracer([])
			_clear_burst()
		return
	if not is_instance_valid(player) or not player.has_method("strike") or player.rules.dead \
			or player.noclip or player.figure == null:
		reset()
		return
	_banner.visible = true
	var explosion: bool = _shot.kind == "explosion"
	var blast: Vector3 = _shot.blast
	var radius: float = _shot.radius
	var muzzle: Vector3 = _shot.muzzle
	if _target == null:
		var worn: DfWornBody = player.figure.worn
		var chest := worn.skeleton.find_bone("Chest")
		_target = worn.pose.world_position(chest)
		if explosion:
			var ring: Array = []
			for i in 65:
				var angle := i * PI / 32.0
				ring.append(Vector3(blast.x + radius * cos(angle), 0.028, blast.z + radius * sin(angle)))
			_set_tracer(ring)
		else:
			_set_tracer([muzzle, _target])
	_banner.text = "%s  ·  %.1f s  ·  %s" % [_shot.label, maxf(0.0, _time), "离开红圈" if explosion else "避开射线"]
	_place_banner()
	if _time > 0.0:
		return

	var pose: DfRagdollPose = player.pose()
	var sweeper: DfShapeSweeper = player.sweeper
	var forces: Array = []
	var damage := 0.0
	if explosion:
		var lines: Array = []
		for i in BURST_RAYS:
			var y := float(i) / BURST_RAYS
			var r := sqrt(1.0 - y * y)
			var dir := Vector3(sin(i * 2.4) * r, y, cos(i * 2.4) * r)
			var wall := sweeper.raycast(blast, blast + dir * radius)
			var end := dir * (radius * wall.time)
			lines.append([end * 0.55, end])
		_make_burst(blast, lines)
		var total := pose.total_mass()
		var exposure := 0.0
		for part in pose.parts:
			var at := part.position
			var delta_to := at - blast
			var falloff := 1.0 - delta_to.length() / radius
			if falloff <= 0.0 or sweeper.raycast(blast, at).hit:
				continue
			var fraction := falloff * part.mass / total
			exposure += fraction
			forces.append({part = part, point = at, impulse = delta_to.normalized() * (float(_shot.impulse) * fraction)})
		damage = roundf(float(_shot.damage) * exposure)
	else:
		var direction: Vector3 = ((_target as Vector3) - muzzle).normalized()
		var wall := sweeper.raycast(muzzle, muzzle + direction * 30.0)
		var impact := DfImpact.first_impact(pose.parts, muzzle, direction, wall.time * 30.0)
		_set_tracer([muzzle, impact.point])
		if impact.hit != null:
			damage = float(_shot.damage)
			forces.append({part = impact.hit, impulse = direction * float(_shot.impulse), point = impact.point})
	_shot = {}
	_target = null
	_time = AFTERMATH
	_banner.visible = false
	if _tracer != null:
		(_tracer.material_override as StandardMaterial3D).albedo_color = TRACER_FIRED
	if damage > 0.0:
		player.strike(damage, PlayerContract.CAUSE_HAZARD, forces, pose)

func _place_banner() -> void:
	var size := get_viewport().get_visible_rect().size
	_banner.reset_size()
	_banner.position = Vector2((size.x - _banner.size.x) * 0.5, size.y * 0.18)

func _set_tracer(points: Array) -> void:
	if _tracer != null:
		_tracer.queue_free()
		_tracer = null
	if points.is_empty():
		return
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for p: Vector3 in points:
		mesh.surface_add_vertex(p)
	mesh.surface_end()
	_tracer = _lines_node(mesh, TRACER)
	add_child(_tracer)

func _make_burst(at: Vector3, lines: Array) -> void:
	_clear_burst()
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for pair: Array in lines:
		mesh.surface_add_vertex(pair[0])
		mesh.surface_add_vertex(pair[1])
	mesh.surface_end()
	_burst = _lines_node(mesh, BURST)
	add_child(_burst)
	_burst.global_position = at
	_burst.scale = Vector3.ONE * 0.1

func _clear_burst() -> void:
	if _burst != null:
		_burst.queue_free()
		_burst = null

static func _lines_node(mesh: Mesh, colour: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.top_level = true
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = colour
	node.material_override = material
	return node
