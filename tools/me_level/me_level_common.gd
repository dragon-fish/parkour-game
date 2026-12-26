@tool
extends RefCounted

# Shared by the Mirror's Edge level builders: manifest paths, conversions,
# node naming and the material palette. Holds no original data.

const EXTRACT_DIR := "_local/me-reference/level-extract"
const LIBRARY_DIR := "res://scenes/local_debug_levels/mirrors_edge/mesh_library"
const LEVEL_DIR := "res://scenes/local_debug_levels/mirrors_edge"

# A small industrial palette keyed by use, never by a name hash. Rules match
# the MATERIAL name first, then the mesh name.
const MATERIAL_PALETTE := {
	"default": Color("9badb6"),
	"facade": Color("b5bec3"),
	"roof": Color("6c808b"),
	"metal": Color("59636a"),
	"wood": Color("9d805b"),
	"interaction": Color("a8584b"),
	"fabric": Color("b0aa95"),
	"glass": Color("526e7b"),
	"vegetation": Color("68705a"),
	"asphalt": Color("434a50"),
	"concrete": Color("a3a8a6"),
	"light": Color("e8eef0"),
}

const MATERIAL_RULES := [
	{family = "wood", tokens = ["plank", "planck", "wooden", "pallet", "chipboard", "cardboard", "runnerboard"]},
	{family = "interaction", tokens = ["swingpole", "laddersystem", "ziplinebase", "runnerramp"]},
	{family = "light", tokens = ["fluorescent", "lamp", "lightceiling", "lightwall", "lightbulb"]},
	{family = "glass", tokens = ["glass", "skylight", "solarpanel"]},
	{family = "fabric", tokens = ["tent", "plasticcover", "netting", "constructionpackages"]},
	{family = "vegetation", tokens = ["bush", "treea_"]},
	{family = "asphalt", tokens = ["road_", "tarmac", "parking", "garbagebag"]},
	{family = "metal", tokens = ["pipe", "airduct", "vent", "acunit", "acrooftop", "acsystem", "antenna", "parabol", "fence", "railing", "catwalk", "scaffolding", "metal", "cable", "wire", "crane", "cistern", "door", "hatch", "fusebox", "toolbox", "utilitycart", "shelf", "flagpole", "steel"]},
	{family = "concrete", tokens = ["concrete", "stormdrain", "pillar", "cement"]},
]


static func project_path(relative: String) -> String:
	return ProjectSettings.globalize_path("res://").path_join(relative)


## Keeps the editor's scan out of a folder of generated resources: a library of
## twenty thousand files cost every editor start half its time. They still load
## by path, as the levels do; an export gets them from addons/me_level_export.
static func hide_from_editor(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var marker := dir.path_join(".gdignore")
	if not FileAccess.file_exists(marker):
		FileAccess.open(marker, FileAccess.WRITE).close()


static func read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("[me_level] cannot read %s" % path)
		return null
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		push_error("[me_level] invalid JSON in %s" % path)
	return parsed


static func v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func basis_of(columns: Array) -> Basis:
	return Basis(v3(columns[0]), v3(columns[1]), v3(columns[2]))


## An actor whose Location is left out of the package stands at the origin.
static func transform_of(entry: Dictionary) -> Transform3D:
	return Transform3D(basis_of(entry["basis"]), v3(entry.get("position", [0.0, 0.0, 0.0])))


## Node name of a mover (an InterpActor placement), from its package and
## object name. Deterministic, so a Matinee can address it by path.
## On every node built from a package, the package: what PackagePresence
## (scripts/level/package_presence.gd, PACKAGE_META) shows and hides by. Not
## named from there -- a build runs without the autoloads Arena needs.
const PACKAGE_META := &"me_package"
## ...and the actor it was, as "<package key>.<actor name>": how the level's
## Kismet (scripts/level/kismet/kismet_runner.gd, ACTOR_META) finds what a
## node of the original's script refers to.
const ACTOR_META := &"me_actor"
## On a Matinee node, the sequence it plays, as the extractor names it.
const MATINEE_META := &"me_matinee"

## Render layers of a lightmapped level and its shadow light (me_shadow_light.gd).
## BAKED: the static world drawn from its bake (me_lightmap.gdshaderinc),
## reached under classic lighting by no light but the shadow light, whose only
## job there is to darken it where a character blocks the sun; under hybrid by
## the live sun instead (me_environment.gd). CHARACTER_SHADOW: what casts into that
## light -- the player's body, tagged at runtime -- and nothing else. Not the
## static world: the bake already holds every shadow it throws, and casting
## them again drew each one twice as dark. Not the level's movers, rigid bodies
## or props either: [ME:CONFIRMED TdGame.u, Engine scripts] their light
## environments are disabled by default (DynamicSMActor, SkeletalMeshActor:
## bEnabled=false), so in the original only characters cast the modulated
## shadow.
const BAKED_LAYER := 1 << 10
const CHARACTER_SHADOW_LAYER := 1 << 11

## On a baked instance, what modern lighting draws it with
## (SettingsStore.LIGHTING_MODES; me_lightmapped.gd): per surface, the override
## material, null for the mesh's own. The mesh's own are the plain, live-lit
## materials. Absent: every surface its mesh's own.
const MODERN_MATERIALS_META := &"me_modern_materials"
## On a lamp that lights only what moves, whichever the lighting.
const CHARACTER_ONLY_META := &"me_character_only"

## PHYSICS layer of what keeps the sun off a character: the only layer the
## shadow light's sun trace (me_shadow_light.gd) reads, and nothing masks it.
## [ME:CONFIRMED MirrorsEdge.exe 0xff11e0, 0xdbaef0] the original's light
## visibility test is a line check with TRACE_ShadowCast (flags 0x2397), and a
## static mesh answers that one with the triangles of its colliding elements,
## never its hulls. So the meshes the runner passes through (hull-less props,
## the far shells, the pipes a hand grips) keep the sun off her, and the
## invisible blocking volumes and air walls (TRACE_Volumes is not in the
## flags) do not. DO NOT point the sun trace back at the movement collision:
## a fifth of the tutorial's rooftops then stood in a sun the bake has them
## out of, and the shadow swung from straight down to the sun's slant there.
const SUN_OCCLUDER_LAYER := 1 << 21


static func actor_id(package: String, actor: String) -> String:
	return "%s.%s" % [package_key(package), actor]


## A package as the streaming tables spell it: lower case, no extension. The
## original's own spelling varies (Convoy_Roof-Conv_slc_lgts). The extractor's
## streaming.package_key() is the same rule.
static func package_key(package: String) -> String:
	var lower := package.to_lower()
	return lower.trim_suffix(".me1")


static func mover_name(package: String, actor: String) -> String:
	return ("%s_%s" % [package.get_basename(), actor]).validate_node_name()


## Where every mover hangs, as {actor id: {name, base}}. A mover whose base is
## ALSO a mover hangs UNDER it, so the base moving carries it -- which is what
## the original means by hard attachment, and is why a lift's door must not
## ALSO be driven as a passenger of the lift: two sequences writing one node
## fight, and the door is left behind for as long as the shorter one runs.
##
## A base that is not itself a mover -- the Stormdrain hangs a piece off a
## Trigger_Dynamic -- has no node to hang under, so it is left flat and
## whatever drives the base carries it as a passenger, as before.
static func mover_tree(placements: Array) -> Dictionary:
	var out := {}
	for p: Dictionary in placements:
		if p.get("mover", false):
			out[actor_id(str(p["package"]), str(p["name"]))] = {
				name = mover_name(str(p["package"]), str(p["name"])), base = "",
			}
	for p: Dictionary in placements:
		var base = p.get("base")
		if not p.get("mover", false) or base == null:
			continue
		var split := str(base).rsplit(".", true, 1)
		if split.size() < 2:
			continue
		var base_id := actor_id(split[0], split[1])
		if out.has(base_id):
			out[actor_id(str(p["package"]), str(p["name"]))]["base"] = base_id
	return out


## That mover's path under Movers: its own name, or its base's path then its
## own. Chains nest as deep as they go -- the Scraper has three.
static func mover_path(id: String, tree: Dictionary) -> String:
	if not tree.has(id):
		return ""
	var parts := PackedStringArray()
	var seen := {}
	var at := id
	while tree.has(at) and not seen.has(at):
		seen[at] = true
		parts.insert(0, str(tree[at]["name"]))
		at = str(tree[at]["base"])
	return "/".join(parts)


static func output_paths(config: Dictionary) -> Dictionary:
	var outputs: Dictionary = config.get("outputs", {})
	var id: String = config["id"]
	return {
		geometry = outputs.get("geometry") if outputs.get("geometry") else LEVEL_DIR.path_join(id + "_geometry.scn"),
		shell = outputs.get("shell") if outputs.get("shell") else LEVEL_DIR.path_join(id + ".tscn"),
	}


## A material goes by its whole path (extract.py, material_path): every vehicle
## has an M_Outside of its own. Its own name is what comes after the last dot,
## and the only part to judge it by: the package it sits in says "glass" or
## "metal" of materials that are neither.
static func material_own_name(material_path: String) -> String:
	return material_path.substr(material_path.rfind(".") + 1)


static func material_family(material_path: String, mesh_name: String) -> String:
	var material_name := material_own_name(material_path)
	for candidate in [material_name.to_lower(), mesh_name.to_lower()]:
		if candidate.is_empty():
			continue
		for rule: Dictionary in MATERIAL_RULES:
			for token: String in rule["tokens"]:
				if candidate.contains(token):
					return rule["family"]
	var name := mesh_name.to_lower()
	if name.begins_with("s_r_") or name.begins_with("s_c_"):
		var parts := name.split("_")
		return "roof" if parts.size() > 4 and parts[4].begins_with("r") else "facade"
	if name.contains("rooftopplatform"):
		return "roof"
	if name.contains("building") or name.begins_with("s_bd_") or name.contains("_bac"):
		return "facade"
	return "default"


## Unique, valid node names under one parent. DO NOT let Godot name a node:
## a clash becomes "@Path3D@9002", which is not a legal name, spams warnings
## and changes between builds.
class NameAllocator:
	var _used := {}

	func take(raw: String) -> String:
		var base := raw.validate_node_name().replace("@", "_")
		if base.is_empty():
			base = "Node"
		var count: int = _used.get(base, 0) + 1
		_used[base] = count
		return base if count == 1 else "%s_%d" % [base, count]
