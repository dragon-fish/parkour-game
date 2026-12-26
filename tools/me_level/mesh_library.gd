@tool
extends RefCounted

# One ArrayMesh resource per original StaticMesh, shared by every level.
#
# Collision rides along as metadata on the mesh resource, so a placement needs
# one file: "simple_shapes" (convex hulls and boxes), "per_poly_shape" (the
# triangles of the surfaces that collide), "bounds" (local AABB). Which one a
# placement uses is the placement's own collision class, decided at extraction.

const Common := preload("res://tools/me_level/me_level_common.gd")

## Multiplies every baked texture in the plain, live-lit materials. 1: the
## bake lit the diffuse maps as they are, and the live light is now in the
## bake's units and exposed by the original's eye adaptation. Measured in the
## tutorial's sunlit spots, modern lighting against the bake: at 0.85 the lit
## surfaces came out 0.64 to 0.76 times as bright, at 1 within 1.0 to 1.14 --
## SDFGI's bounce compounds the albedo, so the factor costs far more than 15%.
## (It was 0.85 when the frame had a fixed exposure and the near-white maps
## clipped under the sun.) A dial.
const TEXTURE_ALBEDO := Color(1.0, 1.0, 1.0)
## Roughness where a surface mirrors the sky (a facade's windows, a storefront):
## the original's cube map is a sharp reflection. A dial.
const MIRROR_ROUGHNESS := 0.05
## Roughness of a material the original gave no SpecularPower. The bakes that
## have one carry their own (materials.py: sqrt(2 / (n + 2))).
const DEFAULT_ROUGHNESS := 0.9
## The original's SpecularColor (0..several) onto Godot's specular (0..1,
## 0.5 = the default dielectric). A dial.
const SPECULAR_SCALE := 0.5
## How strongly a surface's sheen (the cube map share over all of it) becomes
## a clearcoat. A dial.
const SHEEN_SCALE := 0.5
## Part of every mesh's source hash. Bump when what a library file contains or
## references changes shape, so no mesh keeps pointing at a file that is gone.
const LIBRARY_FORMAT := 14
## Where the extract's materials hold the cube maps they name.
const CUBES_KEY := "#cubes"
## What a lightmapped surface draws with, by the original's blend mode. A blend
## that is not here (additive, modulate) is not lit by its lightmap.
const LIGHTMAP_SHADERS := {
	"opaque": preload("res://tools/me_level/me_lightmap.gdshader"),
	"masked": preload("res://tools/me_level/me_lightmap_masked.gdshader"),
	"translucent": preload("res://tools/me_level/me_lightmap_translucent.gdshader"),
}
## A surface that is all cube map, lit live.
const CUBE_ONLY_SHADER := preload("res://tools/me_level/me_lightmap_cube_only.gdshader")
const SELF_LIT_SHADER := preload("res://tools/me_level/me_lightmap_self_lit.gdshader")

## How strongly the baked normal maps read. The original's are genuinely
## subtle -- its tangent channels sit within a couple of percent of flat, which
## is the art rather than a loss -- so 1.0 is faithful and anything above it is
## a deliberate exaggeration. Useful above all for JUDGING one: at 1.0 a brick
## wall's relief is too slight to tell which way it faces. A dial.
var normal_scale := 1.0

## How much of a material's baker_tint reaches its albedo. The original's
## facades take their colour from the lightmap, not the diffuse; this is how
## far that colour is put back. 0 leaves every bake as it was evaluated. A dial.
var baker_tint_strength := 1.0

var _materials := {}
var _bakes := {}
## Cube map name -> its six faces, as the extractor wrote them.
var _cubes := {}
var _cube_textures := {}
var _bake_hashes := {}
var _textures := {}
var _lightmapped := {}


## Names the original gives a different model in each chapter: mostly the distant
## city, which every chapter draws round its own streets. DO NOT share these: the
## last chapter built puts its towers in the middle of every other's way.
const PER_CHAPTER: Array[String] = ["S_Base", "S_Policecar_01", "Vista_Ads", "Vista_Buildings_Bottom",
	"Vista_Buildings_Left", "Vista_Buildings_Miller", "Vista_Buildings_Right", "Vista_Buildings_Top",
	"Vista_Ground", "Vista_Miller", "Vista_Shoreline"]

## The id of the chapter being built, for path_for().
static var chapter := ""


static func path_for(mesh_name: String) -> String:
	var file := mesh_name if mesh_name not in PER_CHAPTER else "%s_%s" % [mesh_name, chapter]
	return Common.LIBRARY_DIR.path_join(file.validate_filename() + ".res")


## Builds every mesh in `meshes` whose source changed. Returns false on error.
func build(meshes: Dictionary, bakes: Dictionary) -> bool:
	_bakes = bakes
	_cubes = bakes.get(CUBES_KEY, {})
	_bake_hashes = {}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(Common.LIBRARY_DIR.path_join("materials")))
	Common.hide_from_editor(Common.LIBRARY_DIR)
	var built := 0
	for mesh_name: String in meshes:
		var record: Dictionary = meshes[mesh_name]
		# Which package a mesh was read from differs between levels; the mesh does not.
		var content := record.duplicate()
		content.erase("source")
		# Which UV set a surface uses comes from its material's bake.
		content["uv_sets"] = record["surfaces"].map(func(s): return _uv_set(record, s))
		# And what its materials look like: an unchanged mesh is skipped
		# whole, so without this a re-baked material never reached its file
		# (the Mall's bridge stayed black after its bake was fixed).
		content["bakes"] = record["surfaces"].map(func(s): return _bake_hash(s))
		content["library_format"] = LIBRARY_FORMAT
		# The look dials belong in the MESH's hash, not only in the material's.
		# A mesh that is up to date is skipped whole, and its materials are built
		# from inside that build -- so a dial left out here is a dial that does
		# nothing until something else happens to invalidate the mesh.
		content["normal_scale"] = normal_scale
		content["baker_tint_strength"] = baker_tint_strength
		content["texture_albedo"] = str(TEXTURE_ALBEDO)
		var hash := JSON.stringify(content, "", true).sha256_text()
		var path := path_for(mesh_name)
		if ResourceLoader.exists(path):
			var existing: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
			if existing != null and existing.get_meta("source_hash", "") == hash:
				continue
		var mesh := _build_mesh(record)
		if mesh == null:
			return false
		mesh.set_meta("source_hash", hash)
		var error := ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			push_error("[me_level] saving %s: %s" % [path, error_string(error)])
			return false
		built += 1
	print("[me_level] mesh library: %d built, %d up to date" % [built, meshes.size() - built])
	return true


func _build_mesh(record: Dictionary) -> ArrayMesh:
	var name: String = record["name"]
	var positions := _vectors(record["vertices"])
	var normals := PackedVector3Array() if record["normals"] == null else _vectors(record["normals"])
	if positions.size() != int(record["vertex_count"]):
		push_error("[me_level] %s: %d positions, expected %d" % [name, positions.size(), record["vertex_count"]])
		return null
	var mesh := ArrayMesh.new()
	# The colour this mesh turns under Runner Vision, carried on the resource
	# the way its collision is. [ME:CONFIRMED] every tagged material has its own
	# LOI_Color and they differ -- a lift button is (0.7, 0, 0) where a pipe is
	# (1.5, 0, 0) -- so the builder reads it here rather than repainting
	# everything one red.
	for surface: Dictionary in record["surfaces"]:
		var bake: Variant = _bakes.get(surface["material"] if surface["material"] != null else "")
		if bake is Dictionary and (bake as Dictionary).has("loi_color"):
			var rgb: Array = bake["loi_color"]
			mesh.set_meta("loi_color", Color(rgb[0], rgb[1], rgb[2]))
			break
	# The set the original's lightmap is sampled in, as UV2 on every surface,
	# and the tangents its specular is worked out in. Skinned scenery has
	# neither.
	var uv2 := PackedVector2Array()
	if record.has("lightmap_uv_set"):
		uv2 = _uvs(record, int(record["lightmap_uv_set"]), positions.size())
	var tangents := PackedFloat32Array()
	if record.get("tangents") != null:
		tangents = Marshalls.base64_to_raw(record["tangents"]).to_float32_array()
		if tangents.size() != positions.size() * 4:
			push_error("[me_level] %s: %d tangent values for %d vertices" % [name, tangents.size(), positions.size()])
			return null
	var collision_faces := PackedVector3Array()
	# Faces of surfaces whose material the original marks
	# bEnableUncontrolledSlide: a separate shape, so the placement can carry
	# them on a body of their own in the uncontrolled_slide group. One mesh
	# is both the chute and the wall beside it (S_Stdp_Stde_01).
	var slide_faces := PackedVector3Array()
	# The material slot every surface draws from, in surface order: what a
	# placement's Materials array indexes. NOT the element's position -- an
	# element carries its own MaterialIndex and the two orders differ. A
	# two-sided element becomes two surfaces while a modulate one becomes none,
	# so this cannot be recovered from the surface index either.
	var slots := PackedInt32Array()
	# What each surface draws, in surface order, for the level to give a
	# lightmapped placement its lightmapped materials: {material, blend, unlit,
	# nondirectional}.
	var drawn: Array[Dictionary] = []
	var painted_sides := PackedInt32Array()
	for element in record["surfaces"].size():
		var surface: Dictionary = record["surfaces"][element]
		var indices := _indices(surface["indices"])
		if indices.is_empty():
			continue
		if surface["collide"]:
			var faces := slide_faces if surface.get("uncontrolled_slide", false) else collision_faces
			for index in indices:
				faces.append(positions[index])
		if surface["blend"] == "modulate":
			# A modulate surface darkens what is behind it through its texture.
			# Without the texture it is only a dark patch: collide, do not draw.
			if not _flows(surface):
				continue
		elif surface["blend"] == "additive":
			# Light cones and glows drawn by their gradient texture. Without it
			# they were flat translucent panes, dozens of them in the pillar
			# hall, all glare: collide, do not draw. Running water is drawn.
			if not _flows(surface):
				continue
		if surface.get("invisible", false):
			# A material that covers no pixel (materials.py, draws_nothing):
			# the tutorial's light-block boxes under the slide duct. Drawn with
			# the family colour they were two grey boxes the original never
			# shows: collide, do not draw.
			continue
		var uvs := _uvs(record, _uv_set(record, surface), positions.size())
		var material_name: String = surface["material"] if surface["material"] != null else ""
		var material: Material
		if _flows(surface):
			material = _flow_material(surface)
		elif _bakes.has(material_name) and surface["blend"] != "additive":
			material = _textured_material(material_name, surface["blend"], surface["unlit"])
		else:
			material = _material(Common.material_family(material_name, name), surface["blend"], surface["unlit"])
		if material is ShaderMaterial and _bakes.get(material_name, {}).get("picture_uv_set", -1) \
				not in [-1, int(record.get("lightmap_uv_set", -1))]:
			push_warning("[me_level] %s: %s draws its picture on set %d, which this mesh is not built with"
					% [name, material_name, _bakes[material_name]["picture_uv_set"]])
		var described := {material = material_name, blend = surface["blend"], unlit = surface["unlit"],
				nondirectional = surface.get("nondirectional", false)}
		_add_surface(mesh, positions, normals, uvs, uv2, tangents, indices, material, material_name)
		slots.append(surface["slot"])
		drawn.append(described)
		if surface.get("face", false):
			painted_sides.append(slots.size() - 1)
		if surface.get("two_sided", false) and surface["blend"] != "additive" and not _flows(surface):
			# DO NOT draw two-sided surfaces with CULL_DISABLED. A placement with a
			# mirroring transform (negative scale) gets FRONT_FACING inverted,
			# so the lit side renders black and the side facing into the wall
			# renders lit. A second, reversed surface is lit correctly either way.
			var back_indices := indices.duplicate()
			for t in range(0, back_indices.size(), 3):
				back_indices[t + 1] = indices[t + 2]
				back_indices[t + 2] = indices[t + 1]
			var back_normals := PackedVector3Array()
			back_normals.resize(normals.size())
			for i in normals.size():
				back_normals[i] = -normals[i]
			_add_surface(mesh, positions, back_normals, uvs, uv2, tangents, back_indices, material, material_name + "_back")
			slots.append(surface["slot"])
			drawn.append(described)
	var simple: Array[Shape3D] = []
	for shape: Dictionary in record["simple_shapes"]:
		var convex := ConvexPolygonShape3D.new()
		var points := PackedVector3Array()
		for v: Array in shape["vertices"]:
			points.append(Common.v3(v))
		convex.points = points
		simple.append(convex)
	mesh.set_meta("surface_slots", slots)
	if not painted_sides.is_empty():
		mesh.set_meta("face_surfaces", painted_sides)
	mesh.set_meta("surface_materials", drawn)
	mesh.set_meta("simple_shapes", simple)
	# Whether a pawn's box takes the hulls rather than the triangles: with it
	# set and no hulls, the mesh blocks nothing (see the extractor's
	# collision_class).
	mesh.set_meta("use_simple_box_collision", record.get("use_simple_box_collision", true) != false)
	if not collision_faces.is_empty():
		var concave := ConcavePolygonShape3D.new()
		concave.set_faces(collision_faces)
		mesh.set_meta("per_poly_shape", concave)
	if not slide_faces.is_empty():
		var slide := ConcavePolygonShape3D.new()
		slide.set_faces(slide_faces)
		mesh.set_meta("slide_shape", slide)
	var bounds: Dictionary = record["bounds"]
	var extent := Common.v3(bounds["extent"])
	mesh.set_meta("bounds", AABB(Common.v3(bounds["origin"]) - extent, extent * 2.0))
	# What the original's PhysX cloth was given, for the placements the level
	# hangs rather than draws. Empty on everything else.
	var cloth: Dictionary = record.get("cloth", {})
	if not cloth.is_empty():
		mesh.set_meta("cloth", cloth)
	return mesh


func _add_surface(mesh: ArrayMesh, positions: PackedVector3Array, normals: PackedVector3Array,
		uvs: PackedVector2Array, uv2: PackedVector2Array, tangents: PackedFloat32Array,
		indices: PackedInt32Array, material: Material, surface_name: String) -> void:
	var arrays := []
	var format := 0
	if normals.is_empty():
		# The original cooked this mesh without normals: shade it flat. One
		# vertex per corner, so VERTEX_ID is no longer the original's vertex:
		# CUSTOM0.r carries it, plus one, for a vertex lightmap's samples
		# (me_lightmap.gdshaderinc).
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.set_smooth_group(-1)
		st.set_custom_format(0, SurfaceTool.CUSTOM_R_FLOAT)
		for index in indices:
			st.set_custom(0, Color(index + 1, 0.0, 0.0, 0.0))
			if not uvs.is_empty():
				st.set_uv(uvs[index])
			if not uv2.is_empty():
				st.set_uv2(uv2[index])
			st.add_vertex(positions[index])
		st.generate_normals()
		arrays = st.commit_to_arrays()
		format = Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	else:
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = indices
		if not uvs.is_empty():
			arrays[Mesh.ARRAY_TEX_UV] = uvs
		if not uv2.is_empty():
			arrays[Mesh.ARRAY_TEX_UV2] = uv2
		if not tangents.is_empty():
			arrays[Mesh.ARRAY_TANGENT] = tangents
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)


## One shared material per (family, blend, unlit). The original's blend mode and
## lighting model decide how a surface reads without its texture:
##   additive     light shafts and glows: unshaded, added, faint
##   translucent  glass and water sheets: see-through
##   masked       gratings and fences cut out by texture: drawn solid for now
##   unlit        lamp faces and cards: unshaded
func _material(family: String, blend: String, unlit: bool) -> StandardMaterial3D:
	var key := family if blend in ["opaque", "masked"] else ("light" if blend == "additive" else family)
	key += "" if blend in ["opaque", "masked"] else "_" + blend
	key += "_unlit" if unlit and blend != "additive" else ""
	if _materials.has(key):
		return _materials[key]
	var path := Common.LIBRARY_DIR.path_join("materials").path_join(key + ".tres")
	var material: StandardMaterial3D
	if ResourceLoader.exists(path):
		material = load(path)
	else:
		# Created once; afterwards the file is the look, edit it there.
		material = StandardMaterial3D.new()
		var color: Color = Common.MATERIAL_PALETTE[family if blend != "additive" else "light"]
		material.albedo_color = color
		material.roughness = 0.7 if family in ["metal", "glass"] else 0.95
		if unlit or blend == "additive":
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		match blend:
			"additive":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
				material.cull_mode = BaseMaterial3D.CULL_DISABLED
				material.albedo_color = Color(color, 1.0) * Color(0.12, 0.12, 0.12, 1.0)
			"translucent":
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				material.albedo_color = Color(color, 0.35)
		ResourceSaver.save(material, path)
		material = load(path)
	_materials[key] = material
	return material


## Whether Runner Vision can light this material: see RunnerVisionTarget.surfaces.
func takes_paint(material_name: String) -> bool:
	return (_bakes.get(material_name, {}) as Dictionary).has("loi_color")


## The placement's own material for a surface of `mesh`, {} where the mesh's stands.
static func override_of(placement: Dictionary, mesh: Mesh, surface: int) -> Dictionary:
	var overrides: Array = placement.get("materials", [])
	var slots: PackedInt32Array = mesh.get_meta("surface_slots", PackedInt32Array())
	if surface >= slots.size() or slots[surface] >= overrides.size() or not overrides[slots[surface]] is Dictionary:
		return {}
	var entry: Dictionary = overrides[slots[surface]]
	# The side a material paints differently is a surface of its own: see the
	# extractor's _split_painted_faces.
	if entry.has("face_material") and surface in mesh.get_meta("face_surfaces", PackedInt32Array()):
		entry = entry.merged({material = entry["face_material"]}, true)
	return entry


## The material a placement's override names, or null when it has no bake: the
## mesh's own stays. A blend that is not drawn hides the surface: DO NOT leave the
## mesh's own there, nor draw a modulate one opaque -- the sprays over Stormdrain's
## falls were grey panels across the shaft.
func override_material(entry: Dictionary) -> Material:
	var name: String = entry.get("material", "")
	if _flows(entry):
		return _flow_material(entry)
	if entry.get("blend", "opaque") in ["additive", "modulate"] or entry.get("invisible", false):
		return _undrawn_material()
	if not _bakes.has(name):
		return null
	return _textured_material(name, entry.get("blend", "opaque"), entry.get("unlit", false))


## Whether a surface is drawn as running water: the original pans its texture, it
## takes no light, and there is a picture of it.
func _flows(entry: Dictionary) -> bool:
	if not entry.has("flow") or not _bakes.has(entry.get("material", "")):
		return false
	# Dust in a light cone drifts slower than any water does, and cones stay undrawn.
	if entry["blend"] == "additive":
		return Vector2(entry["flow"][0], entry["flow"][1]).length() > 0.3
	return (entry["blend"] == "modulate" or (entry["blend"] == "translucent" and entry.get("unlit", false)))


## Wet concrete whose mirror the original breaks up with running normal maps. Still
## here, so a mirror on it is one clean sheet of glare.
const RUNNING_CHUTE := "M_WaterChute_01"

const FLOW_SHADERS := {
	"additive": preload("res://tools/me_level/me_flow_add.gdshader"),
	"modulate": preload("res://tools/me_level/me_flow_mul.gdshader"),
	"translucent": preload("res://tools/me_level/me_flow_mix.gdshader"),
}

func _flow_material(entry: Dictionary) -> Material:
	var name: String = entry["material"]
	var key := "%s_flow_%s" % [name.validate_filename(), entry["blend"]]
	if _materials.has(key):
		return _materials[key]
	var textures := _bake_textures(name)
	var material := ShaderMaterial.new()
	material.shader = FLOW_SHADERS[entry["blend"]]
	material.set_shader_parameter("albedo_texture", textures.get("albedo"))
	material.set_shader_parameter("streaks", _streaks())
	material.set_shader_parameter("uv1_scale", Vector2(_bakes[name]["tiling"][0], _bakes[name]["tiling"][1]))
	material.set_shader_parameter("flow", Vector2(entry["flow"][0], entry["flow"][1]).limit_length(FASTEST_FLOW))
	return _save_shared(material, key)


## Past this, streaks alias into a flicker at 60 frames a second.
const FASTEST_FLOW := 1.5

func _streaks() -> Texture2D:
	if _materials.has("flow_streaks"):
		return _materials["flow_streaks"]
	var path := Common.LIBRARY_DIR.path_join("materials").path_join("flow_streaks.res")
	if not ResourceLoader.exists(path):
		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.frequency = 0.03
		var image := noise.get_seamless_image(256, 256)
		image.generate_mipmaps()
		ResourceSaver.save(ImageTexture.create_from_image(image), path, ResourceSaver.FLAG_COMPRESS)
	_materials["flow_streaks"] = load(path)
	return _materials["flow_streaks"]


func _undrawn_material() -> Material:
	if _materials.has("undrawn"):
		return _materials["undrawn"]
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.albedo_color = Color(0, 0, 0, 0)
	return _save_shared(material, "undrawn")


func _save_shared(material: Material, key: String) -> Material:
	var path := Common.LIBRARY_DIR.path_join("materials").path_join(key + ".res")
	ResourceSaver.save(material, path, ResourceSaver.FLAG_COMPRESS)
	_materials[key] = load(path)
	return _materials[key]


func _bake_hash(surface: Dictionary) -> String:
	var name: String = surface["material"] if surface["material"] != null else ""
	if not _bakes.has(name):
		return ""
	if not _bake_hashes.has(name):
		_bake_hashes[name] = JSON.stringify(_bakes[name], "", true).sha256_text()
	return _bake_hashes[name]


## How far across a channel's coordinates spread before it counts as one the
## mesh actually carries. A channel left at zero is not a coordinate set.
const MIN_UV_SPAN := 0.05

## Which of a mesh's coordinate sets a surface is drawn in: the one its
## material samples, when the mesh has it and it holds a layout.
##
## A material names its set by index and is shared by meshes that do not all
## carry it. The truck's M_Outside samples set 2; its rear doors carry three
## sets whose third is all zeros, the forklift only two. Falling back to the
## LAST set a mesh has draws it in the lightmap's atlas UVs -- stretched and
## offset, which is how the doors and the forklift looked. Set 0 is where the
## cooked meshes keep the picture.
##
## Unless that last set is a layout of its own and not the lightmap's: the engine
## repeats a mesh's last set for every one it lacks, and the office doors' glass
## asks for set 3 of three. Its last is the law firm's sign laid over both panes;
## on set 0 a corner of it was smeared across them.
func _uv_set(record: Dictionary, surface: Dictionary) -> int:
	var bake: Variant = _bakes.get(surface["material"] if surface["material"] != null else "")
	var wanted: int = int(bake["uv_set"]) if bake is Dictionary else 0
	# Where a placement overrides this slot, the override is what draws the
	# surface, so its set is the one that matters. The element's own material
	# can be a placeholder that samples something else entirely.
	if surface.has("override_uv_set"):
		wanted = int(surface["override_uv_set"])
	var sets: Array = record.get("uvs", [])
	if wanted >= sets.size() and sets.size() - 1 != int(record.get("lightmap_uv_set", 0)):
		wanted = sets.size() - 1
	if wanted >= 0 and wanted < sets.size() and _uv_span(sets[wanted]) >= MIN_UV_SPAN:
		return wanted
	return 0


static func _uv_span(encoded: String) -> float:
	var raw := Marshalls.base64_to_raw(encoded).to_float32_array()
	if raw.is_empty():
		return 0.0
	var low := Vector2(raw[0], raw[1])
	var high := low
	for i in range(0, raw.size(), 2):
		low = low.min(Vector2(raw[i], raw[i + 1]))
		high = high.max(Vector2(raw[i], raw[i + 1]))
	return maxf(high.x - low.x, high.y - low.y)


static func _uvs(record: Dictionary, uv_set: int, count: int) -> PackedVector2Array:
	var sets: Array = record.get("uvs", [])
	if sets.is_empty():
		return PackedVector2Array()
	var raw := Marshalls.base64_to_raw(sets[mini(uv_set, sets.size() - 1)]).to_float32_array()
	var out := PackedVector2Array()
	if raw.size() != count * 2:
		return out
	out.resize(count)
	for i in count:
		out[i] = Vector2(raw[i * 2], raw[i * 2 + 1])
	return out


## One material per original material and blend mode, carrying its baked
## image. Rebuilt when the bake changes.
func _textured_material(material_name: String, blend: String, unlit: bool) -> Material:
	var key := "%s_%s%s" % [material_name.validate_filename(), blend, "_unlit" if unlit else ""]
	if _materials.has(key):
		return _materials[key]
	var bake: Dictionary = _bakes[material_name]
	if bake.get("self_lit", false) and blend == "opaque" and not unlit:
		return _save_shared(_self_lit_material(material_name), key)
	if bake.has("cube_only") and bake.has("cube") and blend == "opaque" and not unlit:
		return _save_shared(_cube_only_material(material_name), key)
	if material_name.ends_with(RUNNING_CHUTE):
		bake = bake.duplicate()
		bake.erase("metallic_png")
	var hash := JSON.stringify([bake, blend, unlit, TEXTURE_ALBEDO, baker_tint_strength,
			normal_scale, LIBRARY_FORMAT]).sha256_text()
	var dir := Common.LIBRARY_DIR.path_join("materials").path_join("textured")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := dir.path_join(key + ".res")
	if ResourceLoader.exists(path):
		var existing: StandardMaterial3D = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if existing != null and existing.get_meta("source_hash", "") == hash:
			_materials[key] = load(path)
			return _materials[key]
	var textures := _bake_textures(material_name)
	if not textures.has("albedo"):
		return _material("default", blend, unlit)
	var material := StandardMaterial3D.new()
	material.albedo_texture = textures["albedo"]
	material.albedo_color = TEXTURE_ALBEDO
	if bake.has("baker_tint"):
		# The colour the original's lightmap carried and the diffuse does not
		# (materials.py, baker_tint). Off at strength 0, the bake as it is.
		var tint: Array = bake["baker_tint"]
		material.albedo_color *= Color(1.0, 1.0, 1.0).lerp(
				Color(tint[0], tint[1], tint[2]), clampf(baker_tint_strength, 0.0, 1.0))
	material.uv1_scale = Vector3(bake["tiling"][0], bake["tiling"][1], 1.0)
	if textures.has("normal"):
		material.normal_enabled = true
		material.normal_texture = textures["normal"]
		material.normal_scale = normal_scale
	var roughness: float = float(bake.get("roughness", DEFAULT_ROUGHNESS))
	material.roughness = roughness
	if bake.has("specular"):
		material.metallic_specular = clampf(float(bake["specular"]) * SPECULAR_SCALE, 0.0, 1.0)
	if bake.has("metallic_png"):
		# Mirror where the original put the sky into the colour through a cube
		# map, and sharp there: metallic and roughness from one mask.
		var mask := Image.new()
		mask.load_png_from_buffer(Marshalls.base64_to_raw(bake["metallic_png"]))
		mask.convert(Image.FORMAT_L8)
		var rough := Image.create(mask.get_width(), mask.get_height(), false, Image.FORMAT_L8)
		for y in mask.get_height():
			for x in mask.get_width():
				var m := mask.get_pixel(x, y).r
				rough.set_pixel(x, y, Color.from_hsv(0.0, 0.0, lerpf(roughness, MIRROR_ROUGHNESS, m)))
		mask.generate_mipmaps()
		rough.generate_mipmaps()
		material.metallic = 1.0
		material.metallic_texture = ImageTexture.create_from_image(mask)
		material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		material.roughness = 1.0
		material.roughness_texture = ImageTexture.create_from_image(rough)
		material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	if float(bake.get("sheen", 0.0)) > 0.01:
		material.clearcoat_enabled = true
		material.clearcoat = clampf(float(bake["sheen"]) * SHEEN_SCALE, 0.0, 1.0)
		material.clearcoat_roughness = roughness
	if unlit:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	match blend:
		"masked":
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.4
		"translucent":
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.set_meta("source_hash", hash)
	ResourceSaver.save(material, path, ResourceSaver.FLAG_COMPRESS)
	_materials[key] = load(path)
	return _materials[key]


func _cube_only_material(material_name: String) -> ShaderMaterial:
	var bake: Dictionary = _bakes[material_name]
	var textures := _bake_textures(material_name)
	var material := ShaderMaterial.new()
	material.shader = CUBE_ONLY_SHADER
	material.set_shader_parameter("uv1_scale", Vector2(bake["tiling"][0], bake["tiling"][1]))
	material.set_shader_parameter("base_texture", textures.get("diffuse"))
	material.set_shader_parameter("base_level", float(bake["diffuse_level"]))
	material.set_shader_parameter("white", float(bake["cube_only"]))
	material.set_shader_parameter("roughness", float(bake.get("roughness", DEFAULT_ROUGHNESS)))
	if bake.has("specular"):
		material.set_shader_parameter("specular", clampf(float(bake["specular"]) * SPECULAR_SCALE, 0.0, 1.0))
	if textures.has("normal"):
		material.set_shader_parameter("normal_texture", textures["normal"])
		material.set_shader_parameter("use_normal_texture", true)
		material.set_shader_parameter("normal_scale", normal_scale)
	_set_reflection(material, bake, textures)
	return material


func _self_lit_material(material_name: String) -> ShaderMaterial:
	var bake: Dictionary = _bakes[material_name]
	var textures := _bake_textures(material_name)
	var material := ShaderMaterial.new()
	material.shader = SELF_LIT_SHADER
	material.set_shader_parameter("uv1_scale", Vector2(bake["tiling"][0], bake["tiling"][1]))
	if bake.has("picture_uv_set"):
		material.set_shader_parameter("picture_on_uv2", true)
		material.set_shader_parameter("uv2_scale", Vector2(bake["picture_tiling"][0], bake["picture_tiling"][1]))
	if textures.has("emissive"):
		material.set_shader_parameter("emissive_texture", textures["emissive"])
	if textures.has("normal"):
		material.set_shader_parameter("normal_texture", textures["normal"])
		material.set_shader_parameter("use_normal_texture", true)
		material.set_shader_parameter("normal_scale", normal_scale)
	_set_reflection(material, bake, textures)
	return material


## The cube map a surface reflects and how much of it, onto a shader that
## includes me_lightmap_reflection.gdshaderinc. A material without one keeps
## the shader's `use_cube` off.
func _set_reflection(material: ShaderMaterial, bake: Dictionary, textures: Dictionary) -> void:
	if not bake.has("cube"):
		return
	var cube: Dictionary = bake["cube"]
	var texture := _cube_texture(cube["name"])
	if texture == null:
		return
	material.set_shader_parameter("use_cube", true)
	material.set_shader_parameter("cube_texture", texture)
	material.set_shader_parameter("cube_world", cube["space"] == "world")
	material.set_shader_parameter("cube_by_camera", cube["by"] == "camera")
	var rows: Array = cube["basis"]
	material.set_shader_parameter("cube_basis", Basis(Vector3(rows[0], rows[3], rows[6]),
			Vector3(rows[1], rows[4], rows[7]), Vector3(rows[2], rows[5], rows[8])))
	var fresnel: Array = cube["fresnel"]
	material.set_shader_parameter("cube_fresnel", Vector3(fresnel[0], fresnel[1], fresnel[2]))
	material.set_shader_parameter("cube_fresnel_normal", bool(fresnel[3]))
	for kind: String in ["diffuse", "emissive"]:
		if cube.has(kind):
			material.set_shader_parameter("cube_" + kind, Vector3(cube[kind][0], cube[kind][1], cube[kind][2]))
		if textures.has("cube_" + kind):
			material.set_shader_parameter("cube_%s_texture" % kind, textures["cube_" + kind])


## A cube map of the chapter as a file of the library, one for every material
## that reflects it. Faces in Direct3D's order and layout, which are Vulkan's.
func _cube_texture(cube_name: String) -> Cubemap:
	if _cube_textures.has(cube_name):
		return _cube_textures[cube_name]
	if not _cubes.has(cube_name):
		push_error("[me_level] cube map %s is not in the extract" % cube_name)
		return null
	var hash := JSON.stringify([_cubes[cube_name], LIBRARY_FORMAT]).sha256_text()
	var dir := Common.LIBRARY_DIR.path_join("materials").path_join("cubes")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := dir.path_join(cube_name.validate_filename() + ".tres")
	if ResourceLoader.exists(path):
		var existing: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if existing != null and existing.get_meta("source_hash", "") == hash:
			_cube_textures[cube_name] = load(path)
			return _cube_textures[cube_name]
	var images: Array[Image] = []
	for png: String in _cubes[cube_name]["faces"]:
		var image := Image.new()
		if image.load_png_from_buffer(Marshalls.base64_to_raw(png)) != OK:
			push_error("[me_level] cube map %s: unreadable face" % cube_name)
			return null
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		image.compress(Image.COMPRESS_BPTC, Image.COMPRESS_SOURCE_SRGB)
		images.append(image)
	if not _write_cubemap(path, images, hash):
		push_error("[me_level] cube map %s: cannot write %s" % [cube_name, path])
		return null
	_cube_textures[cube_name] = load(path)
	return _cube_textures[cube_name]


## DO NOT save it through ResourceSaver: a Cubemap reads its faces back from the
## renderer, and the headless one the build runs under keeps none, so the file
## comes out empty and every reflection magenta. The faces go in as text.
static func _write_cubemap(path: String, images: Array[Image], hash: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_line('[gd_resource type="Cubemap" format=4]\n')
	var faces := PackedStringArray()
	for i in images.size():
		var data: Dictionary = images[i].get("data")
		file.store_line('[sub_resource type="Image" id="face_%d"]' % i)
		file.store_line('data = {"data": PackedByteArray("%s"), "format": "%s", "height": %d, "mipmaps": %s, "width": %d}\n' % [
				Marshalls.raw_to_base64(data["data"]), data["format"], data["height"], data["mipmaps"], data["width"]])
		faces.append('SubResource("face_%d")' % i)
	file.store_line("[resource]")
	file.store_line("_images = [%s]" % ", ".join(faces))
	file.store_line('metadata/source_hash = "%s"' % hash)
	return file.get_error() == OK


## The images a material's bake carries, each a texture file of its own in
## the library: the plain material and every lightmapped one draw the same
## file. {albedo, diffuse, normal, emissive, cube_diffuse, cube_emissive},
## whichever the bake has.
func _bake_textures(material_name: String) -> Dictionary:
	if _textures.has(material_name):
		return _textures[material_name]
	var bake: Dictionary = _bakes[material_name]
	var hash := JSON.stringify([bake, LIBRARY_FORMAT]).sha256_text()
	var out := {}
	for kind: Array in [["albedo", "png", Image.COMPRESS_SOURCE_SRGB],
			["diffuse", "diffuse_png", Image.COMPRESS_SOURCE_SRGB],
			["normal", "normal_png", Image.COMPRESS_SOURCE_NORMAL],
			["emissive", "emissive_png", Image.COMPRESS_SOURCE_SRGB],
			["cube_diffuse", "cube_diffuse_png", Image.COMPRESS_SOURCE_SRGB],
			["cube_emissive", "cube_emissive_png", Image.COMPRESS_SOURCE_SRGB]]:
		if bake.has(kind[1]):
			var texture := _texture_file(material_name, kind[0], bake[kind[1]], kind[2], hash)
			if texture != null:
				out[kind[0]] = texture
	_textures[material_name] = out
	return out


func _texture_file(material_name: String, kind: String, png: String, source: Image.CompressSource,
		hash: String) -> Texture2D:
	var dir := Common.LIBRARY_DIR.path_join("materials").path_join("textures")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := dir.path_join("%s_%s.res" % [material_name.validate_filename(), kind])
	if ResourceLoader.exists(path):
		var existing: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if existing != null and existing.get_meta("source_hash", "") == hash:
			return load(path)
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(png)) != OK:
		push_error("[me_level] material %s: unreadable %s bake" % [material_name, kind])
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	# Block-compressed in VRAM (BC7, one byte a pixel against four): the
	# bakes are 256 px now and a chapter carries hundreds. The mips are what
	# let a far wall sample a small level of it; no streaming in Godot 4.7,
	# so the whole chain is resident and this is where the memory is saved.
	image.compress(Image.COMPRESS_BPTC, source)
	var texture := ImageTexture.create_from_image(image)
	texture.set_meta("source_hash", hash)
	ResourceSaver.save(texture, path, ResourceSaver.FLAG_COMPRESS)
	return load(path)


## The material a surface lit by its lightmap draws with, or null for one the
## lightmap does not light: an unlit surface shows its own colour, and an
## additive or modulate one is not drawn. `atlas` is a texture lightmap's
## three coefficient textures, or for a `vertex` lightmap the chapter's
## samples texture.
##
## No baker_tint: it stands in for what the lightmap carries itself, the
## colour Beast was told the surface has.
func lightmap_material(entry: Dictionary, atlas: Array, vertex := false) -> ShaderMaterial:
	var blend: String = entry.get("blend", "opaque")
	if entry.get("unlit", false) or not LIGHTMAP_SHADERS.has(blend):
		return null
	var material_name: String = entry["material"] if entry.get("material") != null else ""
	var key := "%s|%s|%s|%s|%s" % [material_name, blend, entry.get("nondirectional", false), vertex,
			",".join(atlas.map(func(t: Texture2D) -> String: return t.resource_path))]
	if _lightmapped.has(key):
		return _lightmapped[key]
	var material := ShaderMaterial.new()
	material.shader = LIGHTMAP_SHADERS[blend]
	if _bakes.has(material_name):
		var bake: Dictionary = _bakes[material_name]
		var textures := _bake_textures(material_name)
		# A mirroring surface's colour without the sky the plain material's
		# metallic stands in for: the lightmap multiplies it.
		var albedo: Texture2D = textures.get("diffuse", textures.get("albedo"))
		if albedo != null:
			material.set_shader_parameter("albedo_texture", albedo)
			material.set_shader_parameter("use_albedo_texture", true)
			# What was taken out of the picture to keep it under white: the cube's
			# share is not divided by it.
			var level := float(bake.get("diffuse_level", 1.0))
			material.set_shader_parameter("albedo_color", Vector3(level, level, level))
		if textures.has("normal"):
			material.set_shader_parameter("normal_texture", textures["normal"])
			material.set_shader_parameter("use_normal_texture", true)
			material.set_shader_parameter("normal_scale", normal_scale)
		if textures.has("emissive"):
			material.set_shader_parameter("emissive_texture", textures["emissive"])
			material.set_shader_parameter("use_emissive_texture", true)
		material.set_shader_parameter("uv1_scale", Vector2(bake["tiling"][0], bake["tiling"][1]))
		if bake.has("specular"):
			material.set_shader_parameter("specular", maxf(float(bake["specular"]), 0.0))
		if bake.has("specular_power"):
			material.set_shader_parameter("specular_power", float(bake["specular_power"]))
		_set_reflection(material, bake, textures)
	else:
		# No bake (DefaultMaterial, or one whose graph did not evaluate): the
		# family colour, lit by the bake like any other.
		var color: Color = Common.MATERIAL_PALETTE[Common.material_family(material_name, "")].srgb_to_linear()
		material.set_shader_parameter("albedo_color", Vector3(color.r, color.g, color.b))
	material.set_shader_parameter("nondirectional", entry.get("nondirectional", false))
	if vertex:
		material.set_shader_parameter("vertex_lightmap", true)
		material.set_shader_parameter("vertex_samples", atlas[0])
	else:
		for k in atlas.size():
			material.set_shader_parameter("lightmap_%d" % k, atlas[k])
	_lightmapped[key] = material
	return material


static func _vectors(encoded: String) -> PackedVector3Array:
	var floats := Marshalls.base64_to_raw(encoded).to_float32_array()
	var out := PackedVector3Array()
	out.resize(floats.size() / 3)
	for i in out.size():
		out[i] = Vector3(floats[i * 3], floats[i * 3 + 1], floats[i * 3 + 2])
	return out


static func _indices(encoded: String) -> PackedInt32Array:
	var raw := Marshalls.base64_to_raw(encoded)
	var out := PackedInt32Array()
	out.resize(raw.size() / 2)
	for i in out.size():
		out[i] = raw.decode_u16(i * 2)
	return out
