@tool
extends RefCounted

# The original's placed decals (the extractor's decals.py) as meshes: the
# polygons the original cut out of each receiving surface, stood just off it.
#
# DO NOT use Godot's Decal nodes. The baked world puts its colour in EMISSION
# (me_lightmap.gdshaderinc), which a Decal does not touch, and a chapter's
# hundreds would run into the renderer's clustered-element limit.
#
# Nearly every decal is UNLIT, and right in a tunnel and in the sun alike:
#   modulate     multiplies what is behind it, by more than 1 for white paint
#   translucent  a colour of its own in the bake's units, blended over
#   additive     added
# A painted line is one flat colour, opaque. The rest (drains, posters, leaves) take the light of the surface they
# lie on, through its lightmap, as any baked surface does.
#
# Decals of one package, material and lightmap within CELL_M are one mesh, so
# hundreds are tens of draw calls. The package stays apart: PackagePresence
# shows and hides by it.

const Common := preload("res://tools/me_level/me_level_common.gd")
const MeLightmaps := preload("res://tools/me_level/me_lightmaps.gd")

const CELL_M := 32.0
## How far a decal stands off its surface, metres: lit ones, unlit ones over
## those, and a step for each of the original's SortOrder. Depth is a reversed
## 32-bit float, which tells 2 mm apart out to the far city. A dial.
const LIT_OFFSET_M := 0.002
const UNLIT_OFFSET_M := 0.004
const SORT_STEP_M := 0.0005
## Before anything else see-through: a decal lies on a solid surface, so a pane
## or smoke between it and the eye goes over it.
const RENDER_PRIORITY := -20

## A decal is not drawn past this many times its own size: a placement's rule
## (geometry_builder.gd), whose numbers cannot be named from here, as it loads this.
const VISIBLE_RANGE_PER_METRE := 40.0
const VISIBLE_RANGE_MIN := 30.0
const VISIBLE_RANGE_MAX := 3000.0

var library = null
var lightmaps = null

var _materials := {}


func _init(mesh_library, level_lightmaps) -> void:
	library = mesh_library
	lightmaps = level_lightmaps


## One mesh in the making.
class Batch:
	var decal: Dictionary
	var lightmap: Dictionary
	var sample_key := ""
	var positions := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var indices := PackedInt32Array()
	## [centre, visible range] of every part.
	var reaches: Array[Array] = []


func build(decals: Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Decals"
	var names := Common.NameAllocator.new()
	var parts := 0
	var batches := _batches(decals)
	for batch: Batch in batches:
		var instance := _instance(batch)
		instance.name = names.take(Common.material_own_name(batch.decal["material"]))
		root.add_child(instance)
		parts += batch.reaches.size()
	print("[me_level] decals: %d on %d surfaces, %d meshes" % [decals.size(), parts, batches.size()])
	return root


## The decals lit by a vertex lightmap, as MeLightmaps.prepare_vertex_samples
## wants placements: each needs its own run in the chapter's samples texture.
static func vertex_lit(manifest: Dictionary) -> Array:
	var out := []
	for decal: Dictionary in manifest.get("decals", []):
		for i: int in decal["parts"].size():
			var part: Dictionary = decal["parts"][i]
			if part.get("lightmap", {}).get("kind", "") == "vertex":
				out.append({package = decal["package"], name = _sample_name(decal, i), lightmap = part["lightmap"]})
	return out


static func _sample_name(decal: Dictionary, part: int) -> String:
	return "%s#%d" % [decal["name"], part]


func _batches(decals: Array) -> Array:
	var found := {}
	for decal: Dictionary in decals:
		var cell := Vector3i((Common.v3(decal["position"]) / CELL_M).floor())
		for i: int in decal["parts"].size():
			var part: Dictionary = decal["parts"][i]
			var lightmap: Dictionary = part.get("lightmap", {})
			var key := [decal["package"], decal["material"], decal["sort"], cell, ""]
			var sample_key := ""
			if lightmap.get("kind", "") == "vertex":
				# Its shader reads the samples by VERTEX_ID: nothing may join it.
				sample_key = Common.actor_id(str(decal["package"]), _sample_name(decal, i))
				key[4] = sample_key
			elif not lightmap.is_empty():
				key[4] = JSON.stringify(lightmap)
			if not found.has(key):
				var made := Batch.new()
				made.decal = decal
				made.lightmap = lightmap
				made.sample_key = sample_key
				found[key] = made
			_append(found[key], decal, part)
	return found.values()


static func _append(batch: Batch, decal: Dictionary, part: Dictionary) -> void:
	var base := batch.positions.size()
	var points := Marshalls.base64_to_raw(part["vertices"]).to_float32_array()
	var normals := Marshalls.base64_to_raw(part["normals"]).to_float32_array()
	var uvs := Marshalls.base64_to_raw(part["uvs"]).to_float32_array()
	var uv2 := Marshalls.base64_to_raw(part["uv2"]).to_float32_array()
	var offset := (UNLIT_OFFSET_M if decal["unlit"] else LIT_OFFSET_M) + float(decal["sort"]) * SORT_STEP_M
	var low := Vector3.INF
	var high := -Vector3.INF
	for i in points.size() / 3:
		var normal := Vector3(normals[i * 3], normals[i * 3 + 1], normals[i * 3 + 2])
		var at := Vector3(points[i * 3], points[i * 3 + 1], points[i * 3 + 2]) + normal * offset
		batch.positions.append(at)
		batch.normals.append(normal)
		batch.uvs.append(Vector2(uvs[i * 2], uvs[i * 2 + 1]))
		batch.uv2.append(Vector2(uv2[i * 2], uv2[i * 2 + 1]))
		low = low.min(at)
		high = high.max(at)
	batch.tangents.append_array(Marshalls.base64_to_raw(part["tangents"]).to_float32_array())
	var indices := Marshalls.base64_to_raw(part["indices"])
	for i in indices.size() / 2:
		batch.indices.append(base + indices.decode_u16(i * 2))
	batch.reaches.append([(low + high) * 0.5, clampf(low.distance_to(high) * VISIBLE_RANGE_PER_METRE,
			VISIBLE_RANGE_MIN, VISIBLE_RANGE_MAX)])


func _instance(batch: Batch) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = batch.positions
	arrays[Mesh.ARRAY_INDEX] = batch.indices
	arrays[Mesh.ARRAY_TEX_UV] = batch.uvs
	if not batch.decal["unlit"]:
		arrays[Mesh.ARRAY_NORMAL] = batch.normals
		arrays[Mesh.ARRAY_TANGENT] = batch.tangents
		arrays[Mesh.ARRAY_TEX_UV2] = batch.uv2
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Off its surface by millimetres: SDFGI would take it for a wall of its own.
	instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	instance.set_meta(Common.PACKAGE_META, Common.package_key(batch.decal["package"]))
	# Godot measures a visibility range to the middle of the bounds.
	var middle := mesh.get_aabb().get_center()
	for reach: Array in batch.reaches:
		instance.visibility_range_end = maxf(instance.visibility_range_end, middle.distance_to(reach[0]) + float(reach[1]))
	mesh.surface_set_material(0, _plain_material(batch.decal))
	if not batch.lightmap.is_empty() and lightmaps != null:
		_light(instance, batch)
	return instance


## Draws a batch from its surface's lightmap, and leaves the plain material for
## modern lighting to swap in (me_lightmapped.gd).
func _light(instance: MeshInstance3D, batch: Batch) -> void:
	var textures: Array = lightmaps.textures_of(batch.lightmap)
	if textures.is_empty():
		return
	var vertex: bool = batch.lightmap["kind"] == "vertex"
	var material: ShaderMaterial = library.lightmap_material(batch.decal, textures, vertex)
	if material == null:
		return
	var level := _level(batch.decal)
	if level != 1.0:
		var key := [material, level]
		if not _materials.has(key):
			var brighter := material.duplicate() as ShaderMaterial
			brighter.set_shader_parameter("albedo_color", Vector3.ONE * level)
			_materials[key] = brighter
		material = _materials[key]
	instance.set_surface_override_material(0, material)
	instance.set_meta(Common.MODERN_MATERIALS_META, [null])
	instance.layers = Common.BAKED_LAYER
	MeLightmaps.set_parameters(instance, batch.lightmap)
	if vertex:
		instance.set_instance_shader_parameter(&"lightmap_vertex_offset", int(lightmaps._sample_offsets[batch.sample_key]))


## What the baked image is multiplied by: the original's colours pass 1.
func _level(decal: Dictionary) -> float:
	return float((library._bakes[decal["material"]] as Dictionary).get("level", 1.0))


func _plain_material(decal: Dictionary) -> Material:
	var key := [decal["material"], decal["sort"]]
	if _materials.has(key):
		return _materials[key]
	var bake: Dictionary = library._bakes[decal["material"]]
	var level := _level(decal)
	# Linear in the bake, and a material's colour is taken as sRGB.
	var tint := Color(level, level, level).linear_to_srgb()
	var material: BaseMaterial3D
	if not decal["unlit"]:
		material = library.override_material(decal) as BaseMaterial3D
		if level != 1.0:
			material = material.duplicate() as BaseMaterial3D
			material.albedo_color = tint
	else:
		material = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_texture = library._bake_textures(decal["material"])["albedo"]
		material.albedo_color = tint
		material.uv1_scale = Vector3(bake["tiling"][0], bake["tiling"][1], 1.0)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if decal["two_sided"]:
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
		if decal["blend"] != "opaque":
			material.render_priority = clampi(RENDER_PRIORITY + int(decal["sort"]), -128, -1)
		match decal["blend"]:
			"modulate":
				material.blend_mode = BaseMaterial3D.BLEND_MODE_MUL
				# The haze is on what it multiplies already.
				material.disable_fog = true
			"additive":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				material.disable_fog = true
			"translucent":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			"masked":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				material.alpha_scissor_threshold = 0.4
	_materials[key] = material
	return material
