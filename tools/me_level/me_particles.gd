@tool
extends RefCounted

# The original's placed particle emitters, built from the extract's
# particles.json (docs/mirrors-edge-deep-research/tools/level_extract/
# particles.py): a node per Emitter actor where the actor stands, and under it
# one GPUParticles3D per emitter and LOD of its template. Holds no original
# data; the materials and textures it makes go into the mesh library.
#
# GPU, NOT CPU, PARTICLES: CPUParticles3D has no process shader, and the
# original's starting velocity is a box that ParticleProcessMaterial cannot
# express either (me_particle_process.gdshader says why).
#
# LODS ARE THE ORIGINAL'S. A template switches LOD by the camera's distance
# ([ME:CONFIRMED] VentSmoke_01_Big: LODDistances 0, 150, 750, 1250 ... uu) and
# its far LODs are not thinned copies of the near one -- they spawn fewer,
# larger particles: 75-100 uu up close, 225-250 past 12.5 m. Each LOD is its
# own node over its own visibility range, so what the player sees from across
# a roof is what the original drew there.
#
# PHYSX VENTS ARE BUILT TOO. The extract is the PhysX-enhanced level
# (particles.py, PHYSX_ENHANCED), and a PX_* vent is most of a roof's smoke
# there. Its LOD is an ordinary sprite emitter whose particles a PhysX fluid
# moves once spawned: here that is the fluid's acceleration (its own plus the
# scene's gravity), its damping and its motion limit, world space.
# [ME:INFERRED] what the fluid also does -- collide with the roof, push
# neighbours apart -- is left out; at a vent's spacing and speed neither shows.

const Common := preload("res://tools/me_level/me_level_common.gd")
const PROCESS_SHADER := preload("res://tools/me_level/me_particle_process.gdshader")
const ParticleGraph := preload("res://tools/me_level/me_particle_graph.gd")
const SPRITE_SHADER := preload("res://tools/me_level/me_particle_sprite.gdshader")

## Templates that are built, by name prefix. The other systems are extracted
## and counted but not built until each family has been judged against the
## original: one that happens to use only the modules below could still read
## nothing like itself (a flock of birds is a sprite emitter too).
const BUILT_FAMILIES: Array[String] = ["PS_FX_LevelFX_Smoke_VentSmoke_", "PX_Smoke_VentSmoke_",
		"PX_SteamSmoke_",
		# Fire, gas and the smoke of it.
		"PS_FX_LevelFX_Gas_SP09_", "PS_FX_Explosion_Corridor_GasFlame_", "PS_FX_Explosion_SP09_Corridor_MainExplosion_",
		"PX_Smoke_Sp09_Out-Deck_CoorExploSmoke_", "PS_FX_Explosion_Heli_BurningPieces_",
		"PS_FX_LevelFX_Collision_SP08_ConvoyWreckSmoke_", "PS_FX_LevelFX_Collision_SP08_EngineHitSmoke_",
		# Steam that hurts, and steam that does not.
		"PS_FX_LevelFX_Steam_DeadlySteam_", "PS_FX_LevelFX_Steam_SP02_DeadlySteam_", "PS_FX_LevelFX_Steam_SP09_StartSteam_",
		"PS_FX_LevelFX_Smoke_SP06_CoolantSmokeTank_", "PX_Smoke_SP06_Facto_CoolantSmoke_01", "PX_HalonGas_",
		"PX_Smoke_SP04_SmokeGrenade_", "PX_Smoke_SP04_VentHeliSmoke_", "PX_Smoke_Sp07_", "PX_Smoke_Sp09_Shaft_Creep_",
		"PX_GroundFog_SP02_OpenGate_", "PX_GroundFog_SP06_", "PX_GroundFog_SP09_",
		# Sparks.
		"PS_FX_LevelFX_Sparks_ElectricFence_", "PS_FX_LevelFX_Sparks_DoorWeldOutline_",
		"PS_FX_LevelFX_Sparks_SmallSparksDirected_", "PS_FX_LevelFX_Sparks_BreakingTrain_",
		"PS_FX_LevelFX_Sparks_ConstantElevator_", "PS_FX_LevelFX_Sparks_SP09_BrokenKeypad_",
		"PS_FX_LevelFX_Destruct_BrokenServer_01b",
		# Water.
		"PS_FX_LevelFX_Water_LedgeDripping_", "PS_FX_LevelFX_Water_WaterDrip_", "PS_FX_LevelFX_Water_WaterfallImpact_",
		"PX_Water_SP02_WaterSlide_"]
## The template name of the arcs drawn for a volume that shocks where the
## original shows nothing (mark_dangers).
const ARCS := "project/arcs"
## And of the flames that stand in a volume for as long as it burns. The
## original's fireball runs down the corridor in two seconds, while the volume
## hurts from end to end for three.
const FLAMES := "project/flames"
## The original's fire that fills a volume rather than burning at a point.
const FIREBALLS := "PS_FX_Explosion_SP09_Corridor_MainExplosion_"
const FIREBALL_FLAME := "FlameNEW"
## The original's fire that burns at a point: it reaches half a metre of the two
## its volume hurts for.
const JETS := "PS_FX_Explosion_Corridor_GasFlame_SP09_"
const JET_FLAME := "FireSmaller"
const JET_FLAMES := 14
## The fireball's flame standing on the floor: a life, a size and a rise of its own.
const FLAME_LIFE := [0.6, 1.0]
const FLAME_SIZE := [0.3, 0.6]
const FLAME_RISE := [0.6, 2.0]
## How high over the floor that fire is let loose, metres. The volume itself
## reaches down through the floor, and flames on its bottom are never seen.
const FIREBALL_HEIGHT := 1.4
## Flames alive at once for each square metre of floor, and the most.
const FLAMES_PER_M2 := 1.0
const MAX_FLAMES := 220
const ARC_SHADER := preload("res://tools/me_level/me_danger_arc.gdshader")
## The sparks that show a fence is live. ElectricFence_01 is not one of them: it
## gives off a spark or two in eight seconds.
const FENCE_SPARKS: Array[String] = ["PS_FX_LevelFX_Sparks_ElectricFence_02_", "PS_FX_LevelFX_Sparks_ElectricFence_03_"]
## How near its volume a fence's own sparks have to be to speak for it, metres.
const SPARKS_REACH := 2.0
## Arcs alive at once for each square metre of the volume's face, and the most.
const ARCS_PER_M2 := 0.12
const MAX_ARCS := 10
## The modules a LOD may use. Any other enabled module and the LOD is not built.
const MODULES: Array[String] = ["Lifetime", "Size", "Velocity", "Rotation", "SizeMultiplyLife",
		"ColorOverLife", "AccelerationOverLifetime", "SubUV", "Location", "Color", "ColorScaleOverLife",
		"Acceleration", "RotationRate", "RotationRateMultiplyLife", "VelocityOverLifetime", "LocationEmitter",
		"LocationPrimitiveCylinder", "LocationPrimitiveSphere"]
## Particles one LOD that plays a timeline may have alive. Past it births are dropped
## evenly: the corridor's smoke asks for five hundred two-metre sprites over the
## camera at once, and the picture is black either way.
const MAX_AMOUNT := 240
## The step a changing spawn rate is counted in, seconds.
const SPAWN_STEP := 0.002
## Cycles of a repeating emitter one Godot cycle may hold before it is refused.
const MAX_CYCLES := 60
## Points the path of another emitter's particle is baked to.
const PATH_POINTS := 64
## Bumped when the mapping changes, so every saved material is rebuilt.
const FORMAT := 3
const LIBRARY := Common.LIBRARY_DIR + "/particles"
## The original's frame rate, at which a fluid's per-step motion limit becomes
## a speed. [ME:CONFIRMED Engine/Config/BaseEngine.ini] MaxSmoothedFrameRate 62;
## [ME:CONFIRMED Engine.u WorldInfo] the fluid compartment is not fixed-step and
## takes one sub step, so it steps once a frame. VentSmoke's 1 uu a step is
## 0.62 m/s: DO NOT drop the limit as a detail, it is what keeps the plume a
## low billow over the unit instead of a column three metres high.
const ORIGINAL_FRAME_RATE := 62.0
## Points a curve is rebuilt from, and the width of the texture it bakes to.
const CURVE_TEXTURE_WIDTH := 64

var systems := {}
var textures := {}
## Where the materials, textures and the quad are saved. A test points it elsewhere.
var library_dir := LIBRARY
## The level's exposure (me_environment.gd), which every sprite undoes: see
## exposure_compensation in me_particle_sprite.gdshader. 1.0 for a level
## with no look of its own.
var exposure := 1.0
## What was built and what was not, and why, for the build log.
var counts := {}
var _built := {}
var _textures := {}
var _quad: QuadMesh = null


func _init(data: Dictionary = {}) -> void:
	systems = data.get("systems", {})
	textures = data.get("textures", {})


## The level's emitters under one node, or null when none is built.
func build(emitters: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Particles"
	var names := Common.NameAllocator.new()
	for entry: Dictionary in emitters:
		var template: String = entry["template"]
		if template in [ARCS, FLAMES]:
			_count("built: %s" % template)
			root.add_child(_danger(entry, names))
			continue
		if not is_built_family(template):
			_count("not built: %s" % template.get_slice("@", 0))
			continue
		if entry.get("hidden", false):
			_count("hidden")
			continue
		var system: Dictionary = systems.get(template, {})
		if system.is_empty():
			push_error("[me_level] emitter %s names template %s, which the extract lacks" % [entry["name"], template])
			continue
		var holder := Node3D.new()
		holder.name = names.take(template.get_slice("@", 0).trim_prefix("PS_FX_"))
		holder.transform = Common.transform_of(entry)
		holder.set_meta(Common.PACKAGE_META, Common.package_key(str(entry["package"])))
		holder.set_meta(Common.ACTOR_META, Common.actor_id(str(entry["package"]), str(entry["name"])))
		holder.set_meta(&"me_template", template)
		var distances: Array = system.get("lod_distances_m", [0.0])
		for e in system["emitters"].size():
			var emitter: Dictionary = system["emitters"][e]
			var lods: Array = emitter["lods"]
			for lod: Dictionary in lods:
				var siblings := _siblings(system["emitters"], int(lod["level"]))
				var params := describe(lod, float(system.get("warmup", 0.0)), siblings)
				if params.has("unsupported"):
					_count("lod left out: %s" % params["unsupported"])
					continue
				var node := _particles(params, _materials_for(template, e, [lod, siblings.get(params.get("source_name", ""))], params))
				node.name = "%s_LOD%d" % [str(emitter.get("name", "Emitter%d" % e)).validate_node_name(), int(lod["level"])]
				var level := int(lod["level"])
				node.visibility_range_begin = float(distances[level]) if level < distances.size() else 0.0
				# Up to where the next LOD takes over; the last one never ends.
				var last := mini(lods.size(), distances.size()) - 1
				node.visibility_range_end = float(distances[level + 1]) if level < last else 0.0
				node.emitting = bool(entry.get("auto_activate", true))
				holder.add_child(node)
		if holder.get_child_count() == 0:
			holder.free()
			continue
		_count("built: %s" % template.get_slice("@", 0))
		root.add_child(holder)
	if root.get_child_count() == 0:
		root.free()
		return null
	return root


## This level's LODs of a system's emitters, by emitter name: where a
## LocationEmitter module finds the emitter it names.
static func _siblings(emitters: Array, level: int) -> Dictionary:
	var out := {}
	for emitter: Dictionary in emitters:
		for lod: Dictionary in emitter["lods"]:
			if int(lod["level"]) == level and not out.has(str(emitter.get("name"))):
				out[str(emitter.get("name"))] = lod
	return out


## Gives a volume an emitter entry of its own where the original does not show
## what hurts: arcs for one that shocks and has no sparks at it, flames for one a
## fireball is let loose in. Being hurt by nothing visible reads as a bug. The
## entry carries the volume's actor name, so whatever switches the volume
## switches what is drawn in it.
static func mark_dangers(manifest: Dictionary) -> void:
	var fires: Array = manifest.get("emitters", []).filter(func(e: Dictionary) -> bool:
			return str(e["template"]).begins_with(FIREBALLS) or str(e["template"]).begins_with(JETS))
	var sparks: Array = manifest.get("emitters", []).filter(func(e: Dictionary) -> bool:
			return FENCE_SPARKS.any(func(prefix: String) -> bool: return str(e["template"]).begins_with(prefix)))
	var marked: Array[AABB] = []
	var out := []
	for a: Dictionary in manifest.get("annotations", []):
		if a["kind"] != "pain":
			continue
		var box := _box_of(a)
		var inside := fires.filter(func(e: Dictionary) -> bool: return box.has_point(Common.v3(e["position"])))
		# The fireball's volume holds the jets as well, and it is the fireball's.
		inside.sort_custom(func(x: Dictionary, _y: Dictionary) -> bool: return str(x["template"]).begins_with(FIREBALLS))
		if not inside.is_empty():
			if str(inside[0]["template"]).begins_with(FIREBALLS):
				var ground := maxf(float(inside[0]["position"][1]) - FIREBALL_HEIGHT, box.position.y)
				box = AABB(Vector3(box.position.x, ground, box.position.z), Vector3(box.size.x, box.end.y - ground, box.size.z))
			var entry := _danger_entry(a, FLAMES, box)
			entry["fire"] = inside[0]["template"]
			out.append(entry)
			continue
		if a.get("damage_type") != "TdDmgType_ElectricShock":
			continue
		if sparks.any(func(e: Dictionary) -> bool: return box.grow(SPARKS_REACH).has_point(Common.v3(e["position"]))):
			continue
		# The two faces of one fence are two volumes a few centimetres apart.
		if marked.any(func(other: AABB) -> bool: return other.grow(0.3).encloses(box)):
			continue
		marked.append(box)
		out.append(_danger_entry(a, ARCS, box))
	if not out.is_empty():
		manifest["emitters"] = manifest.get("emitters", []) + out


static func _danger_entry(volume: Dictionary, template: String, box: AABB) -> Dictionary:
	var centre := box.get_center()
	return {name = volume["name"], package = volume["package"], section = volume.get("section", ""), template = template,
			position = [centre.x, centre.y, centre.z], size = [box.size.x, box.size.y, box.size.z],
			auto_activate = not volume.get("starts_off", false)}


static func _box_of(annotation: Dictionary) -> AABB:
	var at := Common.transform_of(annotation)
	var box := AABB()
	var first := true
	for hull: Dictionary in annotation.get("hull", []):
		for vertex: Array in hull["vertices"]:
			var point: Vector3 = at * Common.v3(vertex)
			box = AABB(point, Vector3.ZERO) if first else box.expand(point)
			first = false
	return box


func _danger(entry: Dictionary, names: Common.NameAllocator) -> Node3D:
	var holder := Node3D.new()
	holder.name = names.take("%s_%s" % [str(entry["template"]).get_file(), entry["name"]])
	holder.position = Common.v3(entry["position"])
	holder.set_meta(Common.PACKAGE_META, Common.package_key(str(entry["package"])))
	holder.set_meta(Common.ACTOR_META, Common.actor_id(str(entry["package"]), str(entry["name"])))
	holder.set_meta(&"me_template", entry["template"])
	var size := Common.v3(entry["size"])
	var node := _flames(entry["fire"], size) if entry["template"] == FLAMES else _arcs(size)
	node.visibility_aabb = AABB(-size * 0.5, size).grow(2.0)
	node.emitting = bool(entry.get("auto_activate", true))
	holder.add_child(node)
	return holder


## The original's own flame sprite all over the volume: standing on the floor of
## a fireball's, anywhere in a jet's.
func _flames(fire: String, size: Vector3) -> GPUParticles3D:
	var jet := fire.begins_with(JETS)
	var emitters: Array = systems[fire]["emitters"]
	var e: int = emitters.find_custom(func(emitter: Dictionary) -> bool:
			return emitter["name"] == (JET_FLAME if jet else FIREBALL_FLAME))
	var lod: Dictionary = emitters[e]["lods"][0]
	var params := describe(lod, 0.0, _siblings(emitters, 0))
	var half := size * 0.5
	params.merge({births = [], one_shot = false, source = {}, velocity_curve = {scale = Vector3.ONE}}, true)
	if jet:
		params.merge({
			amount = JET_FLAMES, location = [-half, half],
			velocity = [Vector3(-0.2, 0.1, -0.2), Vector3(0.2, 0.6, 0.2)]}, true)
	else:
		params.merge({
			life = FLAME_LIFE, size = FLAME_SIZE,
			amount = clampi(roundi(size.x * size.z * FLAMES_PER_M2), 4, MAX_FLAMES),
			location = [-half, Vector3(half.x, -half.y + 0.6, half.z)],
			velocity = [Vector3(-0.2, FLAME_RISE[0], -0.2), Vector3(0.2, FLAME_RISE[1], 0.2)]}, true)
	params.cycle = params.life[1]
	params.rate = float(params.amount) / float(params.cycle)
	var key := "%s_%s_%.1f_%.1f_%.1f" % [FLAMES, "jet" if jet else "fireball", size.x, size.y, size.z]
	return _particles(params, _materials_for(key, e,
			[lod, params.location, params.velocity, params.life, params.size, params.amount], params))


func _arcs(size: Vector3) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = size * 0.5
	process.gravity = Vector3.ZERO
	process.scale_min = 0.5
	process.scale_max = 1.1
	# Red is the number the shader draws its line from.
	var numbers := Gradient.new()
	numbers.colors = [Color(0, 0, 0), Color(1, 0, 0)]
	process.color_initial_ramp = GradientTexture1D.new()
	process.color_initial_ramp.gradient = numbers
	var material := ShaderMaterial.new()
	material.shader = ARC_SHADER
	material.set_shader_parameter("strength", 1.0 / maxf(exposure, 0.001))
	var quad := QuadMesh.new()
	quad.material = material
	var node := GPUParticles3D.new()
	node.name = "Arcs"
	node.process_material = process
	node.draw_pass_1 = quad
	var face := size.x * size.y + size.y * size.z + size.x * size.z
	node.amount = clampi(roundi(face * ARCS_PER_M2), 2, MAX_ARCS)
	node.lifetime = 0.35
	node.randomness = 1.0
	node.preprocess = node.lifetime
	node.visibility_range_end = 45.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func is_built_family(template: String) -> bool:
	for prefix in BUILT_FAMILIES:
		if template.begins_with(prefix):
			return true
	return false


func _count(what: String) -> void:
	counts[what] = counts.get(what, 0) + 1


# ---------------------------------------------------------------- mapping

## One LOD of an emitter as the flat parameters its node and materials are
## made from, or {unsupported: why}. Everything the original's data says and
## this cannot draw is a reason, never a silent default.
static func describe(lod: Dictionary, warmup: float, siblings: Dictionary = {}) -> Dictionary:
	if not lod.get("enabled", true):
		return {unsupported = "disabled"}
	var fluid: Variant = null
	if lod.has("type_data"):
		var type_data: Dictionary = lod["type_data"]
		if str(type_data["class"]) != "TypeDataPhysX" or not type_data.get("fluid") is Dictionary:
			return {unsupported = "type data %s" % type_data["class"]}
		fluid = type_data["fluid"]
	var required: Dictionary = lod.get("required", {}).get("props", {})
	if str(required.get("EmitterRenderMode", "")) == "ERM_None":
		return {unsupported = "not drawn"}
	var material: Variant = lod.get("material")
	if not material is Dictionary:
		return {unsupported = "material"}
	# The plain product of a texture and a colour has a shader of its own; the
	# rest is written out from its graph.
	var graph: ParticleGraph = null
	if not material.get("supported", false) or material.get("blend", "") != "translucent":
		if not material.get("unlit", false) or not material.has("graph"):
			return {unsupported = "material"}
		graph = ParticleGraph.new(material)
		if graph.problem != "":
			return {unsupported = "material %s" % graph.problem}
	elif not material.get("unlit", false):
		return {unsupported = "material lit"}
	var alignment := str(required.get("ScreenAlignment", "PSA_Square"))
	if alignment not in ["PSA_Square", "PSA_Rectangle", "PSA_Velocity"]:
		return {unsupported = "screen alignment %s" % alignment}
	var life := _lifetime(lod)
	if is_nan(life[0]) or life[1] <= 0.0:
		return {unsupported = "life is not a constant or a range"}
	var emission := emission_of(lod, float(life[1]))
	if emission.has("unsupported"):
		return emission
	var rate: float = emission.rate
	var params := {
		rate = rate, warmup = warmup, life = life, amount = emission.amount,
		births = emission.births, one_shot = emission.one_shot, cycle = emission.cycle,
		aligned_to_velocity = alignment == "PSA_Velocity", has_height = alignment != "PSA_Square",
		height = [1.0, 1.0], height_curve = {scale = 1.0}, random_images = 0, graph = graph,
		steady_accel = [Vector3.ZERO, Vector3.ZERO], velocity_curve = {scale = Vector3.ONE},
		rotation_rate = [0.0, 0.0], rotation_rate_curve = {scale = 1.0},
		primitive = 0, primitive_radius = 0.0, primitive_height = 0.0, primitive_surface = false,
		primitive_velocity = [0.0, 0.0], primitive_axis = 1, radial = [0.0, 0.0], source = {},
		local = bool(required.get("bUseLocalSpace", false)),
		location = [Vector3.ZERO, Vector3.ZERO], velocity = [Vector3.ZERO, Vector3.ZERO],
		size = [1.0, 1.0], rotation = [0.0, 0.0],
		size_curve = {scale = 1.0}, color = {scale = Vector3.ONE}, alpha = {scale = 1.0},
		accel = {scale = Vector3.ZERO}, sub_image = {scale = 0.0},
		world_accel = Vector3.ZERO, damping = 0.0, max_speed = 0.0,
		clamp_alpha = true,
		sub_images = Vector2(maxi(int(required.get("SubImages_Horizontal", 1)), 1),
				maxi(int(required.get("SubImages_Vertical", 1)), 1)),
		blend_sub_images = false,
	}
	if fluid != null:
		# [ME:INFERRED] PhysX simulates in its own scene, in the world:
		# bUseLocalSpace does not carry a fluid's particles with the emitter.
		params.local = false
		params.world_accel = Common.v3(fluid.get("acceleration", [0.0, 0.0, 0.0]))
		params.damping = float(fluid.get("damping", 0.0))
		params.max_speed = float(fluid.get("max_motion", 0.0)) * ORIGINAL_FRAME_RATE
	var interpolation := str(required.get("InterpolationMethod", "PSUVIM_None"))
	if interpolation in ["PSUVIM_Random", "PSUVIM_Random_Blend"]:
		params.random_images = int(params.sub_images.x * params.sub_images.y)
	elif interpolation == "PSUVIM_None" and graph != null:
		# Not a sub-image emitter to the original, whatever grid is left written
		# on it: the material samples its textures whole.
		params.sub_images = Vector2.ONE
	var start_color := {}
	var color_scale := {}
	for module: Dictionary in lod.get("modules", []):
		if not module.get("enabled", true):
			continue
		if str(module["class"]) not in MODULES:
			return {unsupported = "module %s" % module["class"]}
		var props: Dictionary = module["props"]
		match str(module["class"]):
			"Lifetime":
				pass
			"Size":
				var size := _vector_range(props.get("StartSize"))
				if size.is_empty():
					return {unsupported = "size is not a constant or a range"}
				params.size = [size[0].x, size[1].x]
				params.height = [size[0].y, size[1].y]
			"Velocity":
				if bool(props.get("bInWorldSpace", false)):
					return {unsupported = "velocity in world space"}
				params.radial = _range(props.get("StartVelocityRadial"))
				params.velocity = _vector_range(props.get("StartVelocity"))
				if params.velocity.is_empty():
					return {unsupported = "velocity is not a constant or a range"}
			"Location":
				params.location = _vector_range(props.get("StartLocation"))
				if params.location.is_empty():
					return {unsupported = "location is not a constant or a range"}
			"Rotation":
				# Turns in the original: 1.0 is a whole revolution.
				var turns := _range(props.get("StartRotation"))
				params.rotation = [turns[0] * TAU, turns[1] * TAU]
			"SizeMultiplyLife":
				# A square sprite takes X alone.
				if bool(props.get("MultiplyX", true)):
					params.size_curve = _channel(props.get("LifeMultiplier"), 0)
				if bool(props.get("MultiplyY", true)):
					params.height_curve = _channel(props.get("LifeMultiplier"), 1)
			"ColorOverLife":
				params.color = _vector_curve(props.get("ColorOverLife"))
				params.alpha = _channel(props.get("AlphaOverLife"), 0)
				params.clamp_alpha = bool(props.get("bClampAlpha", true))
				start_color = {}
			"Color":
				# The starting colour, which a ColorOverLife then writes over. A
				# range of them is drawn at its middle.
				start_color = {color = _middle(props.get("StartColor"), Vector3.ONE), alpha = _middle(props.get("StartAlpha"), Vector3.ONE).x}
			"ColorScaleOverLife":
				color_scale = {color = _vector_curve(props.get("ColorScaleOverLife")), alpha = _channel(props.get("AlphaScaleOverLife"), 0)}
			"Acceleration":
				params.steady_accel = _vector_range(props.get("Acceleration"))
				if params.steady_accel.is_empty():
					return {unsupported = "acceleration is not a constant or a range"}
			"RotationRate":
				var turning := _range(props.get("StartRotationRate"))
				params.rotation_rate = [params.rotation_rate[0] + turning[0] * TAU, params.rotation_rate[1] + turning[1] * TAU]
			"RotationRateMultiplyLife":
				params.rotation_rate_curve = _channel(props.get("LifeMultiplier"), 0)
			"VelocityOverLifetime":
				if bool(props.get("Absolute", false)):
					return {unsupported = "absolute velocity over life"}
				params.velocity_curve = _product(params.velocity_curve, _vector_curve(props.get("VelOverLife")))
			"LocationPrimitiveCylinder", "LocationPrimitiveSphere":
				var why := _primitive(params, str(module["class"]), props)
				if why != "":
					return {unsupported = why}
			"LocationEmitter":
				params.source_name = str(props.get("EmitterName", ""))
				params.source = source_of(siblings.get(params.source_name), not params.one_shot)
				if params.source.is_empty():
					return {unsupported = "starts on particles that move at random"}
				if params.source.kind == 0:
					params.source = {}
					continue
				params.source.inherit = float(props.get("InheritSourceVelocityScale", 1.0)) \
						if bool(props.get("InheritSourceVelocity", false)) else 0.0
			"AccelerationOverLifetime":
				if bool(props.get("bAlwaysInWorldSpace", false)) and params.local:
					return {unsupported = "world-space acceleration on a local emitter"}
				params.accel = _vector_curve(props.get("AccelOverLife"))
			"SubUV":
				# PSUVIM_None: the module does nothing and the sheet's first image stands.
				if params.random_images > 0:
					continue
				if interpolation not in ["PSUVIM_None", "PSUVIM_Linear", "PSUVIM_Linear_Blend"]:
					return {unsupported = "sub image interpolation %s" % interpolation}
				if interpolation != "PSUVIM_None":
					params.blend_sub_images = interpolation == "PSUVIM_Linear_Blend"
					params.sub_image = _channel(props.get("SubImageIndex"), 0)
			_:
				return {unsupported = "module %s" % module["class"]}
		for key in ["size", "rotation", "rotation_rate"]:
			if params[key] is Array and is_nan(float(params[key][0])):
				return {unsupported = "%s is not a constant or a range" % key}
	if not start_color.is_empty():
		params.color = {scale = start_color.color}
		params.alpha = {scale = start_color.alpha}
	if not color_scale.is_empty():
		params.color = _product(params.color, color_scale.color)
		params.alpha = _product(params.alpha, color_scale.alpha)
	params.material = material
	return params


## A module's properties when the LOD has it and it is on, else {}.
static func _module_of(lod: Dictionary, cls: String) -> Dictionary:
	for module: Dictionary in lod.get("modules", []):
		if module["class"] == cls and module.get("enabled", true):
			return module["props"]
	return {}


static func _lifetime(lod: Dictionary) -> Array:
	var props := _module_of(lod, "Lifetime")
	return _range(props["Lifetime"]) if props.has("Lifetime") else [1.0, 1.0]


## How a LOD gives birth: {rate, amount, cycle, one_shot, births}. `births` is
## empty for the plain case, a steady rate for ever, which a Godot node does by
## itself; else one [delay after its slot starts, burst] a particle slot.
##
## [ME:CONFIRMED Engine.u ParticleModuleRequired] EmitterLoops 0 repeats for
## ever. [ME:INFERRED] every loop waits EmitterDelay again, and the Spawn
## module's lists count, not Required's older copies.
static func emission_of(lod: Dictionary, life: float) -> Dictionary:
	var required: Dictionary = lod.get("required", {}).get("props", {})
	var spawn: Dictionary = lod.get("spawn", {}).get("props", {})
	# [ME:INFERRED] the Spawn module's Rate is the rate. Required's SpawnRate is
	# the engine's older field: Engine.u keeps it without CPF_Edit (flags
	# 0x480000, Spawn.Rate 0x480001), and holds one value copied to every LOD,
	# while Spawn.Rate changes per LOD and is 0 on every vent's last.
	var scale := _constant(spawn.get("RateScale"), 1.0)
	var rates: Array = []
	if lod.get("spawn_curve") is Array:
		rates = (lod["spawn_curve"] as Array).map(func(p: Array) -> Array: return [p[0], p[1] * scale])
	else:
		var range_of_rate := _range(spawn.get("Rate"))
		rates = [[0.0, (range_of_rate[0] + range_of_rate[1]) * 0.5 * scale]]
	if is_nan(scale) or is_nan(rates[0][1]):
		return {unsupported = "spawn rate is not a constant"}
	var bursts := (spawn.get("BurstList", []) as Array).filter(func(b: Dictionary) -> bool: return int(b.get("Count", 0)) > 0)
	var loops := int(required.get("EmitterLoops", 0))
	var duration := maxf(float(required.get("EmitterDuration", 1.0)), 0.01)
	var delay := float(required.get("EmitterDelay", 0.0))
	if loops == 0 and bursts.is_empty() and rates.size() == 1:
		if rates[0][1] <= 0.0:
			return {unsupported = "spawns nothing"}
		return {rate = rates[0][1], amount = maxi(ceili(rates[0][1] * life), 1),
				cycle = life, one_shot = false, births = []}
	var one_loop := _births_in_a_loop(rates, bursts, duration)
	if one_loop.is_empty():
		return {unsupported = "spawns nothing"}
	var length := duration + delay
	if loops > 0:
		var all := []
		for i in loops:
			for birth: Array in one_loop:
				all.append([birth[0] + delay + i * length, birth[1] + i * 1000])
		all = _thinned(all)
		return {rate = 0.0, amount = all.size(), cycle = float(all[-1][0]) + life, one_shot = true, births = all}
	# A Godot node starts its slots one by one, evenly over its cycle. Births that
	# are not even are held back from their slot's start, so every one of them
	# has to come after it, and to be over before the slot comes round again.
	one_loop = _thinned(one_loop)
	for loops_in_cycle in range(1, MAX_CYCLES):
		if one_loop.size() * loops_in_cycle > MAX_AMOUNT * 2:
			break
		var cycle := length * loops_in_cycle
		var count := one_loop.size() * loops_in_cycle
		var held := []
		var early := 0.0
		for i in count:
			var birth: Array = one_loop[i % one_loop.size()]
			var turn := i / one_loop.size()
			held.append([birth[0] + delay + turn * length - cycle * i / count, birth[1] + turn * 1000])
			early = minf(early, held[-1][0])
		var latest := 0.0
		for birth: Array in held:
			birth[0] -= early
			latest = maxf(latest, birth[0])
		if latest + life <= cycle:
			return {rate = 0.0, amount = count, cycle = cycle, one_shot = false, births = held}
	return {unsupported = "bursts too close for how long they live"}


## [seconds into the loop, burst] of every birth in one loop, in order.
static func _births_in_a_loop(rates: Array, bursts: Array, duration: float) -> Array:
	var out := []
	for b in bursts.size():
		if float(bursts[b].get("Time", 0.0)) <= duration:
			for i in int(bursts[b]["Count"]):
				out.append([float(bursts[b].get("Time", 0.0)), b])
	var owed := 0.0
	for step in int(duration / SPAWN_STEP):
		owed += _on_line(rates, step * SPAWN_STEP) * SPAWN_STEP
		while owed >= 1.0:
			owed -= 1.0
			out.append([step * SPAWN_STEP, 100 + out.size()])
	out.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	return out


static func _on_line(points: Array, at: float) -> float:
	for i in range(1, points.size()):
		if at < points[i][0]:
			return remap(at, points[i - 1][0], points[i][0], points[i - 1][1], points[i][1]) if at > points[i - 1][0] else float(points[i - 1][1])
	return float(points[-1][1])


static func _thinned(births: Array) -> Array:
	if births.size() <= MAX_AMOUNT:
		return births
	return range(MAX_AMOUNT).map(func(i: int) -> Array: return births[i * births.size() / MAX_AMOUNT])


## Where the particles of `lod` are, for one that starts on them, or {} when
## that is not known beforehand. Either it is a single particle on a set course
## -- {kind 1, seconds, path, speed}, the fireball that runs down the corridor
## -- or they stand still where they are born: {kind 2, box}, a place on a fence.
static func source_of(lod: Variant, endless: bool) -> Dictionary:
	if not lod is Dictionary or not lod.get("enabled", true):
		# No emitter to find, and the particle stays where its own puts it.
		return {kind = 0}
	var velocity := _vector_range(_module_of(lod, "Velocity").get("StartVelocity"))
	var place := _vector_range(_module_of(lod, "Location").get("StartLocation"))
	if velocity.is_empty() or place.is_empty():
		return {}
	var accel := _vector_range(_module_of(lod, "Acceleration").get("Acceleration"))
	var still: bool = velocity[0].is_zero_approx() and velocity[1].is_zero_approx() \
			and not accel.is_empty() and accel[0].is_zero_approx() and accel[1].is_zero_approx() \
			and _module_of(lod, "AccelerationOverLifetime").is_empty()
	if still:
		var box := {kind = 2, low = place[0], high = place[1]}
		for shape: String in ["LocationPrimitiveCylinder", "LocationPrimitiveSphere"]:
			var props := _module_of(lod, shape)
			if not props.is_empty():
				# As the box round it.
				var radius := float(_range(props.get("StartRadius"))[1])
				var half := float(_range(props.get("StartHeight"))[1]) * 0.5 if shape.ends_with("Cylinder") else radius
				box.low -= Vector3(radius, half, radius)
				box.high += Vector3(radius, half, radius)
		return box
	var life := _lifetime(lod)
	var emission := emission_of(lod, float(life[1]))
	if endless or emission.has("unsupported") or emission.amount != 1 or accel.is_empty() \
			or not velocity[0].is_equal_approx(velocity[1]) or not place[0].is_equal_approx(place[1]) \
			or not accel[0].is_equal_approx(accel[1]):
		return {}
	var over_life := _vector_curve(_module_of(lod, "VelocityOverLifetime").get("VelOverLife"))
	var born: float = emission.births[0][0]
	var seconds := born + float(life[1])
	var path := []
	var speeds := []
	var at: Vector3 = place[0]
	var substeps := 16
	for i in PATH_POINTS:
		var speed := Vector3.ZERO
		for j in substeps:
			var age := (i + float(j) / substeps) / (PATH_POINTS - 1.0) * seconds - born
			if age < 0.0:
				continue
			speed = (velocity[0] + accel[0] * age) * _at_age(over_life, age / float(life[1]))
			if j == 0:
				speeds.append(speed)
				path.append(at)
			at += speed * seconds / (PATH_POINTS - 1.0) / substeps
		if path.size() <= i:
			path.append(at)
			speeds.append(speed)
	return {kind = 1, seconds = seconds, path = path, speed = speeds}


## A vector channel ({scale, samples?}) at a share of life.
static func _at_age(channel: Dictionary, age: float) -> Vector3:
	if not channel.has("samples"):
		return channel.scale
	var samples: Array = channel.samples
	var at := clampf(age, 0.0, 1.0) * (samples.size() - 1)
	var i := mini(int(at), samples.size() - 2)
	return (samples[i] as Vector3).lerp(samples[i + 1], at - i) * channel.scale


static func _primitive(params: Dictionary, cls: String, props: Dictionary) -> String:
	var radius := _range(props.get("StartRadius"))
	var height := _range(props.get("StartHeight"))
	var velocity := _range(props.get("VelocityScale"))
	var offset := _vector_range(props.get("StartLocation"))
	if is_nan(radius[1]) or is_nan(height[1]) or is_nan(velocity[0]) or offset.is_empty():
		return "a shape that changes"
	if params.primitive != 0:
		return "two shapes"
	# The original's Y is Godot's Z and its Z is up.
	params.primitive_axis = {"PMLPC_HEIGHTAXIS_X": 0, "PMLPC_HEIGHTAXIS_Y": 2}.get(str(props.get("HeightAxis", "")), 1)
	params.primitive = 1 if cls == "LocationPrimitiveCylinder" else 2
	params.primitive_radius = float(radius[1])
	params.primitive_height = float(height[1])
	params.primitive_surface = bool(props.get("SurfaceOnly", false))
	params.primitive_velocity = velocity if bool(props.get("Velocity", false)) else [0.0, 0.0]
	params.location = [params.location[0] + offset[0], params.location[1] + offset[1]]
	return ""


## The middle of a constant or a range, as a vector whatever its width.
static func _middle(dist: Variant, fallback: Vector3) -> Vector3:
	if not dist is Dictionary:
		return fallback
	var low: Variant = dist.get("value", dist.get("min", dist.get("samples", [null])[0]))
	var high: Variant = dist.get("value", dist.get("max", low))
	if not low is Array or (low as Array).is_empty() or low[0] is Array:
		return fallback
	if low.size() < 3:
		return Vector3.ONE * (float(low[0]) + float(high[0])) * 0.5
	return (Vector3(low[0], low[1], low[2]) + Vector3(high[0], high[1], high[2])) * 0.5


## Two channels multiplied, sample by sample.
static func _product(a: Dictionary, b: Dictionary) -> Dictionary:
	var out := {scale = a.scale * b.scale}
	if a.has("samples") and b.has("samples"):
		out.samples = range(a.samples.size()).map(func(i: int) -> Variant: return a.samples[i] * b.samples[i])
	elif a.has("samples") or b.has("samples"):
		out.samples = a.samples if a.has("samples") else b.samples
	return out


## A constant distribution's value, NAN for any other kind. `fallback` when
## there is no distribution at all.
static func _constant(dist: Variant, fallback := 0.0) -> float:
	if not dist is Dictionary:
		return fallback
	if dist["kind"] == "constant":
		return float(dist["value"][0])
	return NAN


## [min, max] of a constant or uniform float distribution, NANs otherwise.
static func _range(dist: Variant) -> Array:
	if not dist is Dictionary:
		return [0.0, 0.0]
	match str(dist["kind"]):
		"constant":
			return [float(dist["value"][0]), float(dist["value"][0])]
		"uniform":
			return [float(dist["min"][0]), float(dist["max"][0])]
	return [NAN, NAN]


## [min, max] of a constant or uniform vector distribution, [] otherwise.
static func _vector_range(dist: Variant) -> Array:
	if not dist is Dictionary:
		return [Vector3.ZERO, Vector3.ZERO]
	match str(dist["kind"]):
		"constant":
			return [Common.v3(dist["value"]), Common.v3(dist["value"])]
		"uniform":
			return [Common.v3(dist["min"]), Common.v3(dist["max"])]
	return []


## {scale} for a constant, {scale = 1, samples} for a curve: one channel of a
## float or vector distribution.
static func _channel(dist: Variant, channel: int) -> Dictionary:
	if not dist is Dictionary:
		return {scale = 1.0}
	match str(dist["kind"]):
		"constant":
			return {scale = float(dist["value"][channel])}
		"curve":
			return {scale = 1.0, samples = (dist["samples"] as Array).map(func(s): return float(s[channel]))}
	return {scale = 1.0}


static func _vector_curve(dist: Variant) -> Dictionary:
	if not dist is Dictionary:
		return {scale = Vector3.ONE}
	match str(dist["kind"]):
		"constant":
			return {scale = Common.v3(dist["value"])}
		"curve":
			return {scale = Vector3.ONE, samples = (dist["samples"] as Array).map(func(s): return Common.v3(s))}
	return {scale = Vector3.ONE}


# ---------------------------------------------------------------- nodes

func _particles(params: Dictionary, materials: Array) -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.amount = int(params.amount)
	node.lifetime = maxf(float(params.cycle), 0.01)
	node.one_shot = bool(params.one_shot)
	# A one-shot's slots all start with it, each waiting for its own birth.
	node.explosiveness = 1.0 if node.one_shot else 0.0
	# A Godot system's state repeats every lifetime -- each particle slot is
	# re-emitted once a cycle -- so the original's WarmupTime only has to reach
	# one: fifteen seconds of a one-second plume is fifteen identical cycles.
	# Uneven births start a cycle late (emission_of), so those are run in too.
	node.preprocess = node.lifetime if not params.births.is_empty() and not node.one_shot \
			else minf(float(params.warmup), node.lifetime)
	node.local_coords = bool(params.local)
	node.process_material = materials[0]
	node.material_override = materials[1]
	node.draw_pass_1 = _quad_mesh()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_aabb = visibility_box(params)
	return node


## A box round the emitter that holds every particle, centred on the
## emitter: the visibility range is measured to the box's centre, and the
## original measures its LOD distance to the emitter itself.
static func visibility_box(params: Dictionary) -> AABB:
	var life := float(params.life[1])
	var speed := maxf((params.velocity[0] as Vector3).abs().length(), (params.velocity[1] as Vector3).abs().length())
	var accel := 0.0
	var scale: Vector3 = params.accel.scale
	for sample: Vector3 in params.accel.get("samples", [Vector3.ONE]):
		accel = maxf(accel, (sample * scale).length())
	accel += (params.world_accel as Vector3).length()
	accel += maxf((params.steady_accel[0] as Vector3).length(), (params.steady_accel[1] as Vector3).length())
	var size := maxf(absf(float(params.size[0])), absf(float(params.size[1])))
	var grow := float(params.size_curve.scale)
	for sample in params.size_curve.get("samples", [1.0]):
		grow = maxf(grow, absf(float(sample) * float(params.size_curve.scale)))
	if params.has_height:
		size = maxf(size, maxf(absf(float(params.height[0])), absf(float(params.height[1]))))
	var offset := maxf((params.location[0] as Vector3).abs().length(), (params.location[1] as Vector3).abs().length())
	offset += Vector2(params.primitive_radius, params.primitive_height).length()
	if offset > 0.0:
		speed += maxf(absf(params.radial[0]), absf(params.radial[1]))
	speed += offset * maxf(absf(params.primitive_velocity[0]), absf(params.primitive_velocity[1]))
	for place: Vector3 in params.source.get("path", [params.source.get("low", Vector3.ZERO), params.source.get("high", Vector3.ZERO)]):
		offset = maxf(offset, place.length())
	for handed: Vector3 in params.source.get("speed", []):
		speed = maxf(speed, handed.length() * float(params.source.inherit))
	var faster := 1.0
	for sample: Vector3 in params.velocity_curve.get("samples", [Vector3.ONE]):
		faster = maxf(faster, (sample * params.velocity_curve.scale).abs()[(sample * params.velocity_curve.scale).abs().max_axis_index()])
	speed *= faster
	accel *= faster
	var reach := offset + speed * life + 0.5 * accel * life * life + 0.5 * size * grow
	return AABB(-Vector3.ONE * reach, Vector3.ONE * reach * 2.0)


func _quad_mesh() -> QuadMesh:
	if _quad == null:
		var path := library_dir.path_join("sprite_quad.res")
		if ResourceLoader.exists(path):
			_quad = load(path)
		else:
			DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(library_dir))
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE
			ResourceSaver.save(quad, path)
			_quad = load(path)
	return _quad


# ---------------------------------------------------------------- materials

## [process material, sprite material] of one LOD, saved in the library and
## rebuilt only when what they are made from changed. The sprite material is
## one per exposure as well: every chapter is exposed for its own sun.
func _materials_for(template: String, emitter: int, made_from: Array, params: Dictionary) -> Array:
	var key := ("%s_%d_%d" % [template, emitter, int(made_from[0]["level"])]).validate_filename().replace("@", "_")
	var compensation := snappedf(1.0 / maxf(exposure, 0.0001), 0.001)
	var sprite_key := "%s_x%s" % [key, str(compensation).replace(".", "_")]
	if _built.has(sprite_key):
		return _built[sprite_key]
	var hash := JSON.stringify([made_from, params.warmup, FORMAT, params.graph.code if params.graph != null else ""], "", true).sha256_text()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(library_dir))
	var process: Resource = _saved(library_dir.path_join(key + "_process.res"), hash,
			func(): return process_material(params))
	var sprite: Resource = _saved(library_dir.path_join(sprite_key + "_sprite.res"), hash,
			func(): return _graph_material(params, compensation) if params.graph != null \
					else sprite_material(params.material, params, _texture(_sheet_name(params.material)), compensation))
	_built[sprite_key] = [process, sprite]
	return _built[sprite_key]


## The material whose shader is written from its graph. The shader is one per
## material name, shared by every LOD and template that uses it.
func _graph_material(params: Dictionary, compensation: float) -> ShaderMaterial:
	var graph: ParticleGraph = params.graph
	var dir := library_dir.path_join("shaders")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var hash := graph.code.sha256_text()
	var out := ShaderMaterial.new()
	out.shader = _saved(dir.path_join("%s_%s.res" % [str(params.material["name"]).validate_filename(), hash.left(8)]), hash,
			func() -> Shader:
				var shader := Shader.new()
				shader.code = graph.code
				return shader)
	for texture: String in graph.textures:
		out.set_shader_parameter(graph.textures[texture], _texture(texture))
	out.set_shader_parameter("exposure_compensation", compensation)
	out.set_shader_parameter("sub_images", params.sub_images)
	out.set_shader_parameter("blend_sub_images", params.blend_sub_images)
	out.set_shader_parameter("alignment", 1 if params.aligned_to_velocity else 0)
	return out


## The resource at `path` when it was made from `hash`, else `make`'s, saved there.
func _saved(path: String, hash: String, make: Callable) -> Resource:
	if ResourceLoader.exists(path):
		var existing: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if existing != null and existing.get_meta("source_hash", "") == hash:
			return load(path)
	var made: Resource = make.call()
	made.set_meta("source_hash", hash)
	ResourceSaver.save(made, path, ResourceSaver.FLAG_COMPRESS)
	return load(path)

static func process_material(params: Dictionary) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = PROCESS_SHADER
	var life: Array = params.life
	material.set_shader_parameter("lifetime_min_ratio", clampf(float(life[0]) / maxf(float(life[1]), 0.0001), 0.0, 1.0))
	material.set_shader_parameter("life_max", float(life[1]))
	material.set_shader_parameter("amount", int(params.amount))
	material.set_shader_parameter("location_min", params.location[0])
	material.set_shader_parameter("location_max", params.location[1])
	material.set_shader_parameter("velocity_min", params.velocity[0])
	material.set_shader_parameter("velocity_max", params.velocity[1])
	material.set_shader_parameter("velocity_radial", Vector2(params.radial[0], params.radial[1]))
	material.set_shader_parameter("size_min", float(params.size[0]))
	material.set_shader_parameter("size_max", float(params.size[1]))
	material.set_shader_parameter("rotation_min", float(params.rotation[0]))
	material.set_shader_parameter("rotation_max", float(params.rotation[1]))
	material.set_shader_parameter("clamp_alpha", bool(params.clamp_alpha))
	material.set_shader_parameter("color_scale", params.color.scale)
	material.set_shader_parameter("alpha_scale", float(params.alpha.scale))
	material.set_shader_parameter("accel_scale", params.accel.scale)
	material.set_shader_parameter("world_accel", params.world_accel)
	material.set_shader_parameter("damping", float(params.damping))
	material.set_shader_parameter("max_speed", float(params.max_speed))
	material.set_shader_parameter("sub_image_scale", float(params.sub_image.scale))
	material.set_shader_parameter("random_images", int(params.random_images))
	material.set_shader_parameter("steady_accel_min", params.steady_accel[0])
	material.set_shader_parameter("steady_accel_max", params.steady_accel[1])
	material.set_shader_parameter("rotation_rate_min", float(params.rotation_rate[0]) * float(params.rotation_rate_curve.scale))
	material.set_shader_parameter("rotation_rate_max", float(params.rotation_rate[1]) * float(params.rotation_rate_curve.scale))
	if params.has_height:
		material.set_shader_parameter("has_height", true)
		material.set_shader_parameter("height_min", float(params.height[0]))
		material.set_shader_parameter("height_max", float(params.height[1]))
		if params.height_curve.has("samples"):
			material.set_shader_parameter("height_curve", curve_texture(params.height_curve.samples))
	if params.primitive != 0:
		material.set_shader_parameter("primitive", int(params.primitive))
		material.set_shader_parameter("primitive_radius", float(params.primitive_radius))
		material.set_shader_parameter("primitive_axis", int(params.primitive_axis))
		material.set_shader_parameter("primitive_height", float(params.primitive_height))
		material.set_shader_parameter("primitive_surface", bool(params.primitive_surface))
		material.set_shader_parameter("primitive_velocity", Vector2(params.primitive_velocity[0], params.primitive_velocity[1]))
	if params.velocity_curve.scale != Vector3.ONE or params.velocity_curve.has("samples"):
		material.set_shader_parameter("has_velocity_curve", true)
		material.set_shader_parameter("velocity_scale", params.velocity_curve.scale)
	if not params.births.is_empty():
		material.set_shader_parameter("timeline", true)
		material.set_shader_parameter("births", _row_texture(params.births.map(
				func(b: Array) -> Vector3: return Vector3(b[0], b[1], 0.0))))
	if not params.source.is_empty():
		material.set_shader_parameter("source", int(params.source.kind))
		material.set_shader_parameter("source_inherit", float(params.source.inherit))
		if params.source.kind == 1:
			material.set_shader_parameter("source_seconds", float(params.source.seconds))
			material.set_shader_parameter("source_path", _row_texture(params.source.path))
			material.set_shader_parameter("source_velocity", _row_texture(params.source.speed))
		else:
			material.set_shader_parameter("source_min", params.source.low)
			material.set_shader_parameter("source_max", params.source.high)
	for channel in [["size_curve", params.size_curve], ["alpha_curve", params.alpha],
			["sub_image_curve", params.sub_image], ["rotation_rate_curve", params.rotation_rate_curve]]:
		if (channel[1] as Dictionary).has("samples"):
			material.set_shader_parameter(channel[0], curve_texture(channel[1].samples))
	for channel in [["color_curve", params.color], ["accel_curve", params.accel],
			["velocity_curve", params.velocity_curve]]:
		if (channel[1] as Dictionary).has("samples"):
			material.set_shader_parameter(channel[0], curve_xyz_texture(channel[1].samples))
	return material


## The material's graph (particles.py's reading of it) as the sprite shader's
## uniforms. describe() has already refused a graph this cannot draw.
static func sprite_material(material: Dictionary, params: Dictionary, sheet: Texture2D,
		compensation := 1.0) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = SPRITE_SHADER
	out.set_shader_parameter("exposure_compensation", compensation)
	out.set_shader_parameter("alignment", 1 if params.aligned_to_velocity else 0)
	out.set_shader_parameter("sheet", sheet)
	out.set_shader_parameter("sub_images", params.sub_images)
	out.set_shader_parameter("blend_sub_images", params.blend_sub_images)
	var emissive := _factors(material.get("emissive", {}))
	out.set_shader_parameter("emissive_textured", emissive.textured)
	out.set_shader_parameter("emissive_mask", emissive.mask)
	out.set_shader_parameter("emissive_rgb", emissive.rgb)
	out.set_shader_parameter("emissive_particle_color", emissive.particle)
	out.set_shader_parameter("emissive_scale", emissive.scale)
	var opacity := _factors(material.get("opacity", {}))
	out.set_shader_parameter("opacity_textured", opacity.textured)
	out.set_shader_parameter("opacity_mask", opacity.mask)
	out.set_shader_parameter("opacity_particle_alpha", opacity.particle)
	out.set_shader_parameter("opacity_scale", opacity.scale)
	var limits: Array = material.get("opacity", {}).get("clamp", [0.0, 1.0])
	out.set_shader_parameter("opacity_clamp", Vector2(float(limits[0]), float(limits[1])))
	out.set_shader_parameter("depth_fade_m", depth_fade_m(material.get("opacity", {}).get("depth_fade", {})))
	return out


## How far behind a sprite the scene has to be before the sprite is fully
## opaque, in metres. [ME:CONFIRMED Engine/Shaders/MaterialTemplate.usf
## DepthBiasedAlpha] saturate((scene depth - sprite depth) / ((1 - Bias) *
## BiasScale)) in uu: the smoke's 0.5 and 400 fade it in over 2 m.
static func depth_fade_m(fade: Dictionary) -> float:
	if fade.is_empty():
		return 0.0
	return maxf((1.0 - float(fade.get("bias", 0.0))) * float(fade.get("bias_scale", 1.0)), 0.0) / 100.0


## A product of factors as textured, mask, rgb, particle and scale: whether a
## texture is in it at all, the one channel it takes (or the texture's RGB),
## whether the particle's colour is in it, and every constant multiplied
## together. DO NOT stand a missing texture in with a mask: the shader samples
## the sheet the OTHER term reads, and M_PX_VentSmoke_01's brightness (the
## particle's colour alone) came out as the mean of its opacity texture.
static func _factors(term: Dictionary) -> Dictionary:
	var out := {textured = false, mask = Vector4.ZERO, rgb = false, particle = false, scale = 1.0}
	for factor: Dictionary in term.get("factors", []):
		match str(factor["kind"]):
			"particle_color":
				out.particle = true
			"constant":
				out.scale *= float(factor["value"])
			"texture":
				out.textured = true
				var channels := str(factor["channels"])
				if channels.length() == 1:
					var mask := Vector4.ZERO
					mask["RGBA".find(channels)] = 1.0
					out.mask = mask
				else:
					out.rgb = true
	return out


static func _sheet_name(material: Dictionary) -> String:
	for term in [material.get("emissive", {}), material.get("opacity", {})]:
		for factor: Dictionary in term.get("factors", []):
			if factor["kind"] == "texture":
				return str(factor["texture"])
	return ""


func _texture(name: String) -> Texture2D:
	if name.is_empty() or not textures.has(name):
		return null
	if _textures.has(name):
		return _textures[name]
	var bake: Dictionary = textures[name]
	var hash := JSON.stringify([bake, FORMAT]).sha256_text()
	var dir := library_dir.path_join("textures")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := dir.path_join(name.validate_filename() + ".res")
	if ResourceLoader.exists(path):
		var existing: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if existing != null and existing.get_meta("source_hash", "") == hash:
			_textures[name] = load(path)
			return _textures[name]
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(bake["png"])) != OK:
		push_error("[me_level] particle texture %s: unreadable" % name)
		return null
	image.convert(Image.FORMAT_RGBA8)
	# The sprite shader samples as sRGB: a linear texture is encoded so that
	# what it reads back is what the original stored.
	if not bake.get("srgb", true):
		image.linear_to_srgb()
	image.generate_mipmaps()
	image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta("source_hash", hash)
	ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)
	_textures[name] = load(path)
	return _textures[name]


# ---------------------------------------------------------------- curves

## A curve through evenly spaced samples over [0, 1], baked to a texture the
## process shader reads by a particle's age. DO NOT add the points before the
## value range is set: a Curve clamps every point into [min_value, max_value],
## 0 to 1 by default, and an acceleration of -128 becomes 0.
static func curve_of(samples: Array) -> Curve:
	var curve := Curve.new()
	var low := 0.0
	var high := 1.0
	for s in samples:
		low = minf(low, float(s))
		high = maxf(high, float(s))
	curve.min_value = low
	curve.max_value = high
	for i in samples.size():
		var t := float(i) / float(maxi(samples.size() - 1, 1))
		curve.add_point(Vector2(t, float(samples[i])), 0.0, 0.0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	return curve


static func curve_texture(samples: Array) -> CurveTexture:
	var texture := CurveTexture.new()
	texture.width = CURVE_TEXTURE_WIDTH
	texture.curve = curve_of(samples)
	return texture


static func curve_xyz_texture(samples: Array) -> CurveXYZTexture:
	var texture := CurveXYZTexture.new()
	texture.width = CURVE_TEXTURE_WIDTH
	texture.curve_x = curve_of(samples.map(func(v: Vector3): return v.x))
	texture.curve_y = curve_of(samples.map(func(v: Vector3): return v.y))
	texture.curve_z = curve_of(samples.map(func(v: Vector3): return v.z))
	return texture


## Values a shader looks up by position rather than by age: one texel each,
## not clamped and not filtered into a range as a Curve would.
static func _row_texture(values: Array) -> ImageTexture:
	var image := Image.create_empty(values.size(), 1, false, Image.FORMAT_RGBAF)
	for i in values.size():
		image.set_pixel(i, 0, Color(values[i].x, values[i].y, values[i].z))
	return ImageTexture.create_from_image(image)
