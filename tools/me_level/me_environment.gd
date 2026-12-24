extends Node3D

# An extracted level's own look, applied to the Arena it is instanced in: the
# sun the lightmaps were baked from, a sky built for that sun, the original's
# haze as distance fog, and its default tone curves. Lives in the geometry
# scene, which is rebuilt freely, so a level's hand-edited shell never has to be.
#
# RUNTIME ONLY. In the editor it would write into the shell's Environment
# resource, which is shared with every level using the same preset.
#
# The original's world is lit by baked lightmaps (Beast) under one warm sun
# and a modest blue sky light, seen under a painted dome several times
# brighter than that light, exposed by a bounded auto exposure and graded by
# per-channel tone curves. What stands in for each here:
#   - the sun: a DirectionalLight3D along the baked light's direction, in its
#     colour, with hard long shadows; energy from its BakerBrightness.
#   - the dome: me_dome.gdshader on an inverted sphere that rides with the
#     camera, unlit and out of the fog. It lights nothing.
#   - the sky light: the Environment's sky (me_sky.gdshader), a plain
#     gradient in the bake's SkyLight colours at the share the bake gave it,
#     feeding the ambient and SDFGI. Godot has one sky for what is seen and
#     what lights; with the dome bright enough to look right, a street canyon
#     under it came out in daylight. SDFGI reads that sky whatever the
#     ambient settings say, so the split has to be two skies, not two dials.
#   - lamps: direct light only. SDFGI in these levels bounces none of it
#     (measured: a test lamp lit a corridor the same with SDFGI on and off,
#     on Vulkan and D3D12), so an interior is as bright as its lamps reach.
#   - exposure: fixed, normalised by the sun's brightness so a sunlit white
#     lands in the same place in every level; the original's auto exposure
#     would have settled there. From inside a doorway the street is white and
#     from the street the interior is black, as in the original.
#   - the haze: depth fog in the haze colour, reaching the haze distance, that
#     dissolves the far city into the sky (aerial perspective) instead of
#     drawing a wall.
#   - reflections from SDFGI alone: no screen-space reflection (its
#     screen-edge fade drew an oval of city on every large facade) and no sky
#     fallback (clouds on floors indoors).
#
# A LIGHTMAPPED level (every one the extractor now writes) is graded with the
# original's tone mapping and eye adaptation (me_tone_map.gd), and lit as the
# lighting setting says (SettingsStore.LIGHTING_MODES):
#   - classic: the static world is drawn with the original's own bake
#     (me_lightmap.gdshaderinc); the sun and the lamps light only what moves,
#     there is no SDFGI, and the shadow light (me_shadow_light.gd) casts the
#     player's shadow onto the bake;
#   - hybrid: drawn with the bake as classic, but the live sun, in the bake's
#     own colour, lights the static world too and casts its shadows on it; the
#     shader takes the sun's share out of the bake, which is left as the
#     indirect light (me_lightmap.gdshaderinc). The lamps stay baked, there
#     is no SDFGI, and the shadow light is dark: the sun's own shadow is the
#     player's;
#   - modern: the static world takes its plain materials (me_lightmapped.gd)
#     under the live sun, lamps and SDFGI, as a level without a bake is lit,
#     but in the bake's own units and exposed by the same eye adaptation.
# The fixed exposure and the ControlPoint curves below are the older path's,
# kept for a geometry scene built before the bake was read.
#
# The data fields below come from the manifest (environment.py). The dials
# are judged against the owner's screenshots of the original
# (.private/docs/me-reference-shots) and are overridden per level from the
# level config's "look" block, by name.

const Common := preload("res://tools/me_level/me_level_common.gd")
const Lut := preload("res://tools/me_level/me_tone_curve.gd")
const ToneMap := preload("res://tools/me_level/me_tone_map.gd")
const VolumeScript := preload("res://tools/me_level/me_post_process_volume.gd")
const SKY_SHADER := preload("res://tools/me_level/me_sky.gdshader")
const DOME_SHADER := preload("res://tools/me_level/me_dome.gdshader")
const CLOUD_PANORAMA := preload("res://assets/sky/kloofendal_48d_partly_cloudy_puresky_2k.hdr")
## Inside the camera's far plane (4000 m) and beyond every backdrop.
const DOME_RADIUS_M := 2500.0
## The shader globals hybrid lighting is drawn by (me_lightmap.gdshaderinc).
const HYBRID_GLOBAL := &"me_lighting_hybrid"
const HYBRID_SUN_DIRECTION_GLOBAL := &"me_hybrid_sun_direction"
const HYBRID_SUN_COLOR_GLOBAL := &"me_hybrid_sun_color"

# ---- data: the original's, read from its packages ----

## Unit vector toward the sun, Godot axes. [ME:CONFIRMED] the baked
## DirectionalLight's rotation, falling back to HazeSunLocation.
@export var sun_direction := Vector3.UP
## [ME:CONFIRMED] BakerColor and BakerBrightness of that light.
@export var sun_color := Color.WHITE
@export var sun_brightness := 1.0
## [ME:CONFIRMED] WorldInfo.SkyColor. Not the dome's painted colour (the
## tutorial's dome is a far deeper blue) and not yet used by the look;
## recorded because it is the one per-level sky datum the packages hold.
@export var sky_color := Color(0.3, 0.7, 1.0)
## [ME:CONFIRMED] the haze: colour, the distance it is normalised by, the
## exponent of distance, and its strength.
@export var haze_color := Color(1.0, 0.9, 0.6)
@export var haze_distance_m := 750.0
@export var haze_curve := 0.25
@export var haze_multiplier := 1.0
## The original's tone curves: x, y pairs per channel; A applies to all three.
@export var curve_r := PackedVector2Array()
@export var curve_g := PackedVector2Array()
@export var curve_b := PackedVector2Array()
@export var curve_a := PackedVector2Array()
@export var midtones := Vector3.ONE
## Whether the level's static geometry is drawn with the original's lightmaps.
## Data, not a dial: the geometry builder sets it when the manifest has them.
@export var lightmapped := false
## The world's tone mapping settings (me_tone_settings.gd). Inside one of the
## PostProcessVolumes children, that volume's replace them.
@export var tone: Resource = null

# ---- dials ----

## Exposure, before the curves, of a sun of brightness 1. The level's exposure
## is this over its sun's brightness, times exposure_scale: a sunlit white
## then lands at the same value whatever the bake's units.
const EXPOSURE_PER_SUN := 0.85
@export var exposure_scale := 1.0
## A sun this dim lit nothing in the bake -- the Boat's is 0.025, its decks and
## holds lit by lamps alone -- and dividing by it exposed the level a hundred
## times over, every interior white. Such a level is exposed for its lamps,
## which are in the same units everywhere, so it takes the exposure of a
## nominal sun instead. A dial.
const SUNLESS_BRIGHTNESS := 0.25
## Stands in for the sun of a level that has none. The chapters that are lit by
## one bake between 1.15 and 2.5.
const NOMINAL_SUN_BRIGHTNESS := 2.0
## Godot light energy per unit of BakerBrightness.
@export var sun_energy_scale := 1.0
## How much of the baked sun's colour the live sun keeps, 0 white to 1 all
## of it. The bake mixed its warm sun with a blue sky light into whites that
## read neutral; the live sun alone reads yellow at 1. Not under hybrid
## lighting, where the bake's sky light is still there: the sun takes its
## whole colour.
@export var sun_tint := 0.2
## Soft edge of the sun's shadows, degrees of sun disc. [ME:CONFIRMED] the
## bake's SoftShadowAngle is 2.0, but DO NOT raise this above 0: Godot's
## soft directional shadows (PCSS) let the sun through a roof 80 m above the
## camera, and the Stormdrain pillar hall was lit sand-yellow by a sun that
## never reaches it. Hard shadows, filtered by the project's shadow quality.
@export var sun_softness_deg := 0.0
## How far from the camera the sun still casts shadows, metres. The city's
## far blocks stand in each other's shadow in every overview shot.
@export var shadow_distance_m := 300.0
## The sky light, relative to a sun of brightness 1: its radiance from above
## and from below (the ground's bounce), and its colours. [ME:CONFIRMED] the
## tutorial bakes with a SkyLight of brightness 0.4 in (0.64, 0.70, 0.85) over
## a LowerBrightness 0.25 in (0.74, 0.63, 0.45), under a sun of 2.5.
## [ME:DERIVED] 0.4 / 2.5 = 0.16 and 0.25 / 2.5 = 0.1. The dome is a painting
## and owes the sky light nothing: it is not what lights the shadows.
@export var ambient_energy := 0.16
@export var ambient_color := Color(0.64, 0.70, 0.85)
@export var ambient_ground_energy := 0.1
@export var ambient_ground_color := Color(0.74, 0.63, 0.45)
## How much bounced light SDFGI adds, sun and lamps alike. Measured against
## the bake's irradiance in the tutorial's sunlit spots (white albedo): at 1
## the shade got 1.8 to 3.6 times less light than the bake gives it, sunlit
## ground and walls as much; at 2, 0.9 to 2 times less in the shade and the lit
## parts within 0.7 to 1.2. Beast bounces the sun off the city's near-white
## roofs far more than SDFGI does. A dial.
@export var bounce_energy := 2.0
## The dome's own brightness in the frame.
@export var sky_energy := 1.0
## The dome's colours, linear, at the brightness the frame should show them.
## Zenith is also the hue of every shadow.
@export var sky_zenith := Color(0.04, 0.09, 0.3)
@export var sky_horizon := Color(0.1, 0.22, 0.5)
@export var sky_ground := Color(0.3, 0.36, 0.5)
@export var sky_horizon_falloff := 0.6
@export var cloud_amount := 1.0
@export var cloud_yaw_deg := 0.0
## Bloom off the sunlit whites: the softness the original's screen has.
@export var glow_intensity := 0.3
@export var glow_bloom := 0.06
## Distance fog strength relative to the haze data; 0 turns the haze off.
@export var haze_strength := 1.0
## Where the haze starts, metres, and how it ramps toward the haze distance:
## a ramp above 1 keeps the near blocks clear and thickens toward the far
## city. [ME:UNKNOWN] how HazeDistanceCurve maps onto this; at 0.25 taken as
## Godot's depth curve the haze stood on the street in front of the camera.
@export var haze_start_m := 60.0
@export var haze_ramp := 1.6
## The haze tint is the haze colour pulled toward the dome's horizon: the
## far city dissolves into the sky it stands against, not into yellow.
@export var haze_sky_mix := 0.65
## The dome takes the same tint in a band above the horizon, so the sky the
## haze fades toward is a sky that has the haze in it.
@export var sky_haze_band := 0.35
## Contact shadow in corners (SSAO). The bake has it everywhere.
@export var ao_intensity := 1.5
## Volumetric fog density inside the volumetric range; 0 leaves it off.
## For interiors whose lamps should glow in the air (the Stormdrain halls).
@export var volumetric_density := 0.0
@export var volumetric_distance_m := 64.0

## The lighting the level is drawn with now (SettingsStore.LIGHTING_MODES).
## Only a lightmapped level has more than one.
var lighting := "classic"

## Seconds the exposure takes to close about two thirds of the way to a brighter
## or a darker view. DO NOT put the mod's own speeds back: they cover 98% of a
## darkening in ONE frame, and a lamp crossing the edge of the screen made the
## whole frame jump in brightness and in tint with every turn of the head.
@export var exposure_darken_s := 0.6
@export var exposure_brighten_s := 1.2

var _dome: MeshInstance3D
var _env: Environment
var _sun: DirectionalLight3D
var _tone_effect: CompositorEffect
var _tone_now: Resource
var _tone_target: Resource
var _volumes: Array[Node] = []
var _blend_start := 0.0
var _blend_last := 0.0
## SDFGI's innermost cell, and the hair a rescan changes it by.
const CELL_M := 0.2
const CELL_NUDGE_M := 0.0002


func _ready() -> void:
	if Engine.is_editor_hint():
		return
	var arena := _arena()
	if arena == null:
		return
	var world := arena.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world != null and world.environment != null:
		var env: Environment = world.environment.duplicate()
		_env = env
		_apply_sky(env)
		_apply_light(env)
		if lightmapped and tone != null:
			_apply_tone_map(env, world)
		else:
			_apply_post(env)
		world.environment = env
		# The base level's auto exposure would undo the fixed exposure above.
		world.camera_attributes = null
	_apply_haze(arena)
	_apply_sun(arena)
	_add_dome()
	if lightmapped:
		SettingsStore.follow_lighting(self)
	# Deferred: it stands beside this level's sections and joins its group in
	# its own _ready().
	_follow_streaming.call_deferred()
	# Deferred: the sections are instanced by a sibling's _ready().
	_open_one_way_sheets.call_deferred(arena)


## The original's bake occluders (geometry_builder.gd, shadow_only) are
## one-sided sheets, and one that faces away from the sun throws no shadow: the
## sun comes in through its back, as it does in the bake. SDFGI reads a sheet as
## solid from both sides, so it had the sun shut out of rooms it stands in.
## Factory's training hall, with a sheet 512 m wide 139 m over its open windows,
## bounced a sixteenth of the light the bake has there. Such a sheet stays out
## of SDFGI. DO NOT take the ones that face the sun out with it: they throw
## their shadow, and SDFGI would light the room behind them by a sun that never
## gets in.
func _open_one_way_sheets(level: Node) -> void:
	for node in level.find_children("*", "MeshInstance3D", true, false):
		var sheet := node as MeshInstance3D
		if sheet.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY or sheet.mesh == null \
				or not sheet.get_parent().has_meta(Common.PACKAGE_META):
			continue
		var faces := sheet.mesh.get_faces()
		var facing := Vector3.ZERO
		for i in range(0, faces.size(), 3):
			facing += Plane(faces[i], faces[i + 1], faces[i + 2]).normal
		# A normal goes by the inverse transpose: the sheets are stretched.
		if (sheet.global_basis.inverse().transposed() * facing).dot(sun_direction) < 0.0:
			sheet.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## SDFGI reads the static world only where a cascade moves into it. A package
## streamed in around a player who is already there is never read: the pillar
## hall, walked into, was lit by the sky through a ceiling that had arrived
## after the scan -- twenty times too bright, and right again on a jump to the
## checkpoint. So the world is read afresh once a change of packages is through.
func _follow_streaming() -> void:
	var presence := get_tree().get_first_node_in_group(&"package_presence") if is_inside_tree() else null
	if presence == null:
		return
	presence.connect(&"settled", _rescan_light.bind(presence))


## DO NOT take the first `settled` at its word: one change's Finished may load the
## next, and that has begun by the time this hears of the first. Read then, the
## pillar hall was still arriving, and stayed lit through its missing ceiling.
func _rescan_light(presence: Node) -> void:
	if not presence.call(&"is_settled") or not presence.call(&"take_changed_nearby"):
		return
	if _env == null or not _env.sdfgi_enabled:
		return
	# Another cell size, by a hair, is what throws the cascades away. DO NOT
	# switch SDFGI off and on for it: the frames between are lit by the open sky,
	# a third brighter, and the whole picture flashes.
	_env.sdfgi_min_cell_size = CELL_M if _env.sdfgi_min_cell_size > CELL_M + CELL_NUDGE_M * 0.5 else CELL_M + CELL_NUDGE_M


func use_lighting(mode: String) -> void:
	lighting = mode
	if _env != null:
		_apply_light(_env)
	_apply_sun_mode()


## The globals outlive the level: the next one would be drawn with this one's
## sun taken out of its bake until its own Environment set them.
func _exit_tree() -> void:
	if lightmapped:
		RenderingServer.global_shader_parameter_set(HYBRID_GLOBAL, false)


## The dome rides with the camera: what it shows depends on direction only.
func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null and _dome != null:
		_dome.global_position = camera.global_position
	if camera != null and _tone_effect != null:
		_update_tone(camera.global_position, delta)


func _sky_parameters(material: ShaderMaterial, energy: float) -> void:
	material.set_shader_parameter("zenith_color", Vector3(sky_zenith.r, sky_zenith.g, sky_zenith.b))
	material.set_shader_parameter("horizon_color", Vector3(sky_horizon.r, sky_horizon.g, sky_horizon.b))
	material.set_shader_parameter("ground_color", Vector3(sky_ground.r, sky_ground.g, sky_ground.b))
	material.set_shader_parameter("horizon_falloff", sky_horizon_falloff)
	material.set_shader_parameter("energy", energy)
	material.set_shader_parameter("cloud_panorama", CLOUD_PANORAMA)
	material.set_shader_parameter("cloud_amount", cloud_amount)
	material.set_shader_parameter("cloud_yaw", deg_to_rad(cloud_yaw_deg))
	material.set_shader_parameter("sun_glow_color", Vector3(haze_color.r, haze_color.g, haze_color.b))
	var haze := _haze_tint()
	material.set_shader_parameter("haze_band_color", Vector3(haze.r, haze.g, haze.b))
	material.set_shader_parameter("haze_band", 0.0)
	var tint := _sun_color()
	material.set_shader_parameter("sun_disc_color", Vector3(tint.r, tint.g, tint.b))


func _apply_sky(env: Environment) -> void:
	var material := ShaderMaterial.new()
	material.shader = SKY_SHADER
	# The sky light, not the dome: the bake's colours from above and below,
	# relative to the sun, so undoing the exposure keeps the share whatever
	# the sun is worth. No clouds, no glare.
	# A lightmapped level is exposed as the original exposes it, so its sky
	# light is in the bake's own units: the share times the sun it is a share
	# of. The older path undid its fixed exposure instead.
	_sky_parameters(material, sun_brightness if lightmapped else 1.0 / _exposure())
	var above := ambient_color * ambient_energy
	var below := ambient_ground_color * ambient_ground_energy
	material.set_shader_parameter("zenith_color", Vector3(above.r, above.g, above.b))
	material.set_shader_parameter("horizon_color", Vector3(above.r, above.g, above.b))
	material.set_shader_parameter("ground_color", Vector3(below.r, below.g, below.b))
	material.set_shader_parameter("cloud_amount", 0.0)
	material.set_shader_parameter("sun_glow_energy", 0.0)
	var sky := Sky.new()
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.background_energy_multiplier = 1.0
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 1.0


func _add_dome() -> void:
	var mesh := SphereMesh.new()
	mesh.radius = DOME_RADIUS_M
	mesh.height = DOME_RADIUS_M * 2.0
	mesh.radial_segments = 48
	mesh.rings = 24
	mesh.flip_faces = true
	var material := ShaderMaterial.new()
	material.shader = DOME_SHADER
	_sky_parameters(material, sky_energy / _exposure())
	material.set_shader_parameter("haze_band", sky_haze_band)
	material.set_shader_parameter("sun_direction", sun_direction.normalized())
	_dome = MeshInstance3D.new()
	_dome.name = "SkyDome"
	_dome.mesh = mesh
	_dome.material_override = material
	_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dome.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_dome.ignore_occlusion_culling = true
	_dome.extra_cull_margin = DOME_RADIUS_M
	_dome.top_level = true
	add_child(_dome)


## Whether the static world is drawn from its bake right now.
func baked() -> bool:
	return lightmapped and lighting != "modern"


## Whether the live sun takes the bake's sunlight over right now.
func hybrid() -> bool:
	return lightmapped and lighting == "hybrid"


func _apply_light(env: Environment) -> void:
	if baked():
		# The bake is the world's light, and its occlusion: nothing static takes
		# live light but hybrid's sun, which brings its shadows, so neither GI
		# nor SSAO has anything left to do.
		env.sdfgi_enabled = false
		env.ssao_enabled = false
		env.ssil_enabled = false
		env.ssr_enabled = false
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		return
	env.sdfgi_enabled = true
	# In as few frames as it can: every rescan starts the bounce from black. At
	# thirty the picture is a third down and takes fifty to come back; at five it
	# is back in five, and no less steady standing still.
	RenderingServer.environment_set_sdfgi_frames_to_converge(RenderingServer.ENV_SDFGI_CONVERGE_IN_5_FRAMES)
	# Eight cascades, not four: the reflections SDFGI gives end where its
	# cascades do, and at four that edge drew a sphere on every tower's
	# glass, city inside it and bare sky beyond.
	env.sdfgi_cascades = 8
	env.sdfgi_energy = bounce_energy
	env.sdfgi_read_sky_light = true
	env.ssr_enabled = false
	# Reflections from SDFGI only, never the sky directly: a sky fallback
	# put clouds on every glossy floor and wall indoors (the airlock's).
	# SDFGI covers the level and reflects the sky only where it is seen.
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ssao_enabled = ao_intensity > 0.0
	env.ssao_intensity = ao_intensity
	env.ssao_radius = 1.0
	env.ssil_enabled = false


func _apply_post(env: Environment) -> void:
	# Linear, not AgX or Filmic: the original clips. From inside a doorway
	# its street is white, and its sunlit walls sit just under white with the
	# glow taking the edge off. A filmic curve rolled those whites down to
	# grey and desaturated the orange with them.
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = _exposure()
	env.glow_enabled = glow_intensity > 0.0
	env.glow_intensity = glow_intensity
	env.glow_bloom = glow_bloom
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 1.0
	env.glow_hdr_scale = 2.0
	env.adjustment_enabled = true
	env.adjustment_brightness = 1.0
	env.adjustment_contrast = 1.0
	env.adjustment_saturation = 1.0
	env.adjustment_color_correction = Lut.texture(curve_r, curve_g, curve_b, curve_a, midtones)


## The original's eye adaptation and tone mapping, on the HDR frame
## (me_tone_map.gd). Godot's own tone mapper is left linear at exposure 1 and
## everything after the original's pass is off: its output is what the screen
## shows. [ME:CONFIRMED TM1] bloom is added before the original's pass
## (DOFAndBloom, modded); not reproduced, and Godot's glow, which runs after
## this pass on its output, would not stand in for it.
func _apply_tone_map(env: Environment, world: WorldEnvironment) -> void:
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.0
	env.glow_enabled = false
	env.adjustment_enabled = false
	_tone_effect = ToneMap.new()
	var settings := SettingsStore.load_settings()
	_tone_effect.set("display_gamma", display_gamma(float(settings.brightness)))
	_tone_effect.set("contrast", contrast(float(settings.contrast)))
	var compositor := Compositor.new()
	compositor.compositor_effects = [_tone_effect]
	world.compositor = compositor
	_tone_now = tone.duplicate()
	_tone_target = tone
	_tone_now.apply(_tone_effect)
	for node in find_children("*", "Node3D", true, false):
		if node.get_script() == VolumeScript and node.get("enabled"):
			_volumes.append(node)
	_volumes.sort_custom(func(a: Node, b: Node) -> bool: return a.get("priority") > b.get("priority"))


## [ME:CONFIRMED TM1] the Brightness slider, 0..10 (SettingsStore):
## SetGamma(Brightness / 10) makes DisplayGamma g * 1.5 + 1.25.
static func display_gamma(brightness: float) -> float:
	return brightness / 10.0 * 1.5 + 1.25


## [ME:CONFIRMED TM1] the Contrast slider, 0..10: c * 0.6 + 0.7, added less one
## to every curve segment's slope.
static func contrast(slider: float) -> float:
	return slider / 10.0 * 0.6 + 0.7


## [ME:CONFIRMED TM1 0x00c15ee0, 0x00b3e810] the settings in force are those of
## the first enabled volume by priority that holds the view, the world's
## otherwise, and the view blends toward them: each frame by dT over the time
## left of the new settings' Scene_InterpolationDuration since they were chosen.
func _update_tone(at: Vector3, delta: float) -> void:
	var wanted: Resource = tone
	for volume in _volumes:
		if volume.contains(at):
			wanted = volume.get("tone")
			break
	var now := Time.get_ticks_msec() / 1000.0
	if wanted != _tone_target:
		_tone_target = wanted
		_blend_start = now
	var elapsed := maxf(_blend_last - _blend_start, 0.0)
	var remaining := maxf(float(wanted.get("interpolation_s")) - elapsed, 0.0)
	var dt := maxf(now - _blend_last, 0.0) if _blend_last > 0.0 else 0.0
	var fade := clampf(dt / remaining, 0.0, 1.0) if remaining > dt else 1.0
	_blend_last = now
	_tone_now.blend_toward(wanted, fade)
	_tone_now.apply(_tone_effect)
	_tone_effect.set("delta", delta)
	_tone_effect.set("darken_s", exposure_darken_s)
	_tone_effect.set("brighten_s", exposure_brighten_s)


## The haze as Arena's FogConfig, which Arena writes into the Environment
## every frame: setting the Environment directly would last one frame.
func _apply_haze(arena: Arena) -> void:
	if arena.fog == null:
		return
	var fog: FogConfig = arena.fog.duplicate()
	arena.fog = fog
	fog.enabled = haze_strength > 0.0 or volumetric_density > 0.0
	fog.fade_begin_distance = haze_start_m
	fog.fade_end_distance = haze_distance_m
	fog.max_opacity = clampf(haze_multiplier * haze_strength, 0.0, 1.0)
	fog.tint = _haze_tint()
	# No aerial perspective: the Environment's sky is the dim lighting sky,
	# and blending toward it darkened the far city instead of lifting it.
	fog.sky_blend = 0.0
	fog.sky_affect = 0.0
	fog.volumetric_enabled = volumetric_density > 0.0
	fog.volumetric_density = volumetric_density
	fog.volumetric_distance = volumetric_distance_m
	fog.volumetric_ambient_inject = 0.5
	var world := arena.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world != null and world.environment != null:
		# Arena leaves the depth curve alone.
		world.environment.fog_depth_curve = maxf(haze_ramp, 0.05)


func _haze_tint() -> Color:
	return haze_color.lerp(sky_horizon, clampf(haze_sky_mix, 0.0, 1.0))


func _apply_sun(arena: Arena) -> void:
	var sun := arena.get_node_or_null("Sun") as DirectionalLight3D
	if sun == null or sun_direction.length_squared() == 0.0:
		return
	var up := Vector3.UP if absf(sun_direction.normalized().y) < 0.99 else Vector3.FORWARD
	sun.global_basis = Basis.looking_at(-sun_direction.normalized(), up)
	sun.visible = true
	sun.light_energy = sun_brightness * sun_energy_scale
	sun.light_angular_distance = sun_softness_deg
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = shadow_distance_m
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.15
	sun.directional_shadow_split_3 = 0.4
	sun.directional_shadow_fade_start = 0.9
	_sun = sun
	_apply_sun_mode()


func _apply_sun_mode() -> void:
	var hybrid_on := hybrid() and _sun != null
	if lightmapped:
		RenderingServer.global_shader_parameter_set(HYBRID_GLOBAL, hybrid_on)
	if hybrid_on:
		# The sun as the bake has it, which is what the shader takes out.
		var bake_sun := sun_color * sun_brightness
		RenderingServer.global_shader_parameter_set(HYBRID_SUN_DIRECTION_GLOBAL, sun_direction.normalized())
		RenderingServer.global_shader_parameter_set(HYBRID_SUN_COLOR_GLOBAL, Vector3(bake_sun.r, bake_sun.g, bake_sun.b))
	if _sun == null:
		return
	_sun.light_color = sun_color if hybrid_on else _sun_color()
	if baked() and not hybrid_on:
		# What moves only: the classic bake has this sun in it already, and
		# its shadow light (me_shadow_light.gd) is the only light it takes.
		_sun.light_cull_mask &= ~Common.BAKED_LAYER
	else:
		_sun.light_cull_mask |= Common.BAKED_LAYER


func _sun_color() -> Color:
	return Color.WHITE.lerp(sun_color, clampf(sun_tint, 0.0, 1.0))


func _exposure() -> float:
	var reference := sun_brightness if sun_brightness > SUNLESS_BRIGHTNESS else NOMINAL_SUN_BRIGHTNESS
	return EXPOSURE_PER_SUN / reference * exposure_scale


## The level's exposure, for what is built to be seen at a brightness of its
## own whatever the exposure is (the particle sprites; me_particles.gd). 1 for
## a lightmapped level: its frame is in the original's own units and exposed
## as the original exposes it, sprites included.
func exposure() -> float:
	return 1.0 if lightmapped else _exposure()


func _arena() -> Arena:
	var node := get_parent()
	while node != null and not node is Arena:
		node = node.get_parent()
	return node as Arena
