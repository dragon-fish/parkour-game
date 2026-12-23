@tool
extends Node3D

# Parent of an extracted level's lights. Each light keeps the original's baked
# brightness in meta "me_brightness"; its energy is that times energy_scale,
# or modern_energy_scale under modern lighting.
#
# Under classic and hybrid lighting (SettingsStore.LIGHTING_MODES) these light
# only what moves -- the player's body, movers, rigid bodies -- the static world
# being drawn from its bake, lamps and all (hybrid takes only the sun out of
# it), and the frame is exposed by the original's eye adaptation. energy_scale
# was judged against lit walls under the older fixed exposure, not for that:
# re-judge it against the body beside a baked wall (modern_energy_scale's
# measurement says the bake's own units want about 1). Under modern lighting
# they light the world too.
#
# energy_scale IS A DIAL, NOT A CONVERSION. The original is baked with Beast and there is no
# known mapping from its brightness to Godot energy. Judged against the
# owner's screenshots of the original (.private/docs/me-reference-shots)
# together with me_environment.gd's EXPOSURE: at exposure 1.0, 16 matched
# Stormdrain's pillar hall and overexposed its lift corridor and 8 left the
# hall too dark; 12 was right, and 17 at exposure 0.7 reads the same indoors.
# JUDGE IT IN THE GAME, not in the editor: the editor's preview environment
# auto-exposes, and a scale that looks right there (1) left every interior
# near black in play. Override it on the instanced geometry in the level's
# shell, so rebuilding the geometry does not reset it. DO NOT edit a light's
# energy instead: _apply() rewrites every one from its me_brightness whenever
# the scene is opened.
#
# LIT A FEW AT A TIME. Measured on Stormdrain's 1146 lights: drawn all at once
# they cost the first two frames 8.4 s and 4.0 s; switched on LIGHTS_PER_FRAME
# at a time they cost 0.64 s in all, no frame over 25 ms. The node sits in
# Arena.WARMING until its last light is on, which is what holds the loading
# curtain.
#
# A LAMP OUTLIVES ITS PACKAGE UNDER MODERN LIGHTING. The original streams a
# stretch's lamps (Stormdrain_boss_slc_Lgts) apart from its walls
# (Stormdrain_boss_slc), and some checkpoints hold the walls alone: their light
# is in their lightmaps, so nothing on screen misses the lamps. Lit live, that
# stretch is black. So a lamp the bake holds is lit while the walls it was baked
# into are in the level, whether its own package is or not (_is_wanted()). DO
# NOT do the same under classic or hybrid lighting: the lamps light only what
# moves there, and in the original an absent lamp does not.

const LIGHTS_PER_FRAME := 32
const Common := preload("res://tools/me_level/me_level_common.gd")
# On a light whose package is not in the level: it stays dark whoever asks.
const ABSENT_META := &"me_absent"
## PackagePresence.GROUP, which this cannot name: a build runs without the
## autoloads its Arena needs.
const PRESENCE_GROUP := &"package_presence"
## What tells a package of lamps, and one of the walls they light, from the
## stretch both belong to: Mall_Mall_Lgts_Pt1 lights Mall_Mall_Art_Pt1,
## Subway_Stat-Plat_Lgts lights Subway_Stat-Plat_Slc.
const LAMP_SUFFIX := "_lgts?(_pt\\d+)?$"
const WALL_SUFFIX := "_(art|slc)(_pt\\d+)?$"

@export var energy_scale: float = 17.0:
	set(value):
		energy_scale = value
		_apply()
## Godot energy per unit of BakerBrightness under modern lighting
## (SettingsStore.LIGHTING_MODES), where the frame is in the bake's units and
## exposed by the original's eye adaptation, as the sun's energy is its
## BakerBrightness. Measured against the bake's irradiance in the tutorial's
## lamp-lit corridor and storeroom (white albedo, lamps alone): at 1, with
## Godot's own falloff, the lamps light them 1.06 and 0.78 times as the bake
## does; at energy_scale's 35 they were 25 times over, which no exposure the
## original's limits allow could bring down. With omni_attenuation 0 (UE3's
## falloff has no inverse distance) they were 2 to 4 times over. Those are area
## lights; the others are modern_point_attenuation's. A dial.
@export var modern_energy_scale: float = 1.0:
	set(value):
		modern_energy_scale = value
		_apply()

## Distance attenuation of a point or spot light under modern lighting. 0 is
## UE3's own falloff, brightness fading to nothing at the radius with no inverse
## distance in it. Against the bake, median of the frame: at Godot's 1 the Boat's
## harbour, lit by spots of 70 m radius, had 0.11 of its light and a service hall
## of the Mall 0.53; at 0 they have 0.77 and 1.4. DO NOT give it to
## the area lights (AREA_LIGHT): the bake lights by their area, near and soft,
## and at 0 Subway's store room is 6 times over. A dial.
@export var modern_point_attenuation: float = 0.0:
	set(value):
		modern_point_attenuation = value
		_apply()
## How the original names its area lights, and so the nodes built from them.
const AREA_LIGHT := "TdAreaLight"

## Shared by every lights node: the budget is per frame, not per node, or a
## chapter's seven sections would each spend it.
static var _budget_frame := -1
static var _budget_left := 0

var _dark: Array[Light3D] = []
## The lighting the level is drawn with (SettingsStore.LIGHTING_MODES).
var _lighting := "classic"
var _presence: Node = null
## The stretches whose walls are in the level now, as a set.
var _walls := {}
static var _lamp_suffix := RegEx.create_from_string(LAMP_SUFFIX)
static var _wall_suffix := RegEx.create_from_string(WALL_SUFFIX)

func _ready() -> void:
	_apply()
	if Engine.is_editor_hint():
		return
	SettingsStore.follow_lighting(self)
	# Deferred: it stands beside this level's sections and joins its group in
	# its own _ready().
	_follow_presence.call_deferred()
	for light in get_children():
		if light is Light3D and light.visible:
			light.visible = false
			_dark.append(light)
	if _dark.is_empty():
		return
	add_to_group(Arena.WARMING)
	set_process(true)

func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or _dark.is_empty():
		set_process(false)
		return
	var frame := Engine.get_process_frames()
	if frame != _budget_frame:
		_budget_frame = frame
		_budget_left = LIGHTS_PER_FRAME
	while _budget_left > 0 and not _dark.is_empty():
		var light: Light3D = _dark.pop_back()
		if is_instance_valid(light):
			light.visible = _is_wanted(light)
		_budget_left -= 1
	if _dark.is_empty():
		remove_from_group(Arena.WARMING)
		set_process(false)

# PackagePresence's way in: a package arriving mid-level brings its lights on
# through the same budget as the load did, and one leaving takes them out at
# once. Through here rather than `visible`, which _process() also writes.
func set_present(light: Light3D, on: bool) -> void:
	light.set_meta(ABSENT_META, not on)
	_bring(light, _is_wanted(light))


func _bring(light: Light3D, on: bool) -> void:
	if not on:
		light.visible = false
	elif not light.visible and not _dark.has(light):
		_dark.append(light)
		set_process(true)


func _follow_presence() -> void:
	_presence = get_tree().get_first_node_in_group(PRESENCE_GROUP) if is_inside_tree() else null
	if _presence != null:
		_presence.connect(&"changed", func(_loaded: Array[String], _unloaded: Array[String]) -> void: _review_absent())
		_review_absent()


## Every lamp whose own package is not in the level, asked again whether the
## walls it was baked into are. DO NOT touch the others: Kismet switches a
## present lamp on and off by the same `visible`.
func _review_absent() -> void:
	_walls.clear()
	if _presence != null:
		for key: String in _presence.get("present"):
			if not is_lamp_package(key):
				_walls[package_stretch(key)] = true
	for light in get_children():
		if light is Light3D and light.get_meta(ABSENT_META, false):
			_bring(light, _is_wanted(light))


func _is_wanted(light: Light3D) -> bool:
	if not light.get_meta(ABSENT_META, false):
		return true
	if _lighting != "modern" or light.get_meta(Common.CHARACTER_ONLY_META, false):
		return false
	var key := String(light.get_meta(Common.PACKAGE_META, ""))
	return is_lamp_package(key) and _walls.has(package_stretch(key))


static func is_lamp_package(key: String) -> bool:
	return _lamp_suffix.search(key) != null


## The stretch of the level a package belongs to: its key without what says
## which part of the stretch it holds.
static func package_stretch(key: String) -> String:
	return _wall_suffix.sub(_lamp_suffix.sub(key, ""), "")


## Classic and hybrid: the baked world takes no lamp, its light is in the
## bake. Modern: every lamp but one that lights only what moves lights the
## world too.
func use_lighting(mode: String) -> void:
	_lighting = mode
	for light in get_children():
		if light is Light3D and not light.get_meta(Common.CHARACTER_ONLY_META, false):
			if mode == "modern":
				light.light_cull_mask |= Common.BAKED_LAYER
			else:
				light.light_cull_mask &= ~Common.BAKED_LAYER
	_apply()
	_review_absent()


func _apply() -> void:
	if not is_inside_tree():
		return
	var modern := _lighting == "modern"
	for light in get_children():
		if light is Light3D and light.has_meta("me_brightness"):
			light.light_energy = float(light.get_meta("me_brightness")) * (modern_energy_scale if modern else energy_scale)
			var point: bool = modern and not light.get_meta(Common.CHARACTER_ONLY_META, false) \
					and not String(light.name).begins_with(AREA_LIGHT)
			light.set_param(Light3D.PARAM_ATTENUATION, modern_point_attenuation if point else 1.0)
