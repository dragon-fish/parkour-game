# Mirror's Edge level extractor

Turns a section of an original Mirror's Edge (2008) level, read from a local
install, into a playable level of this project: render meshes, collision,
lights, and gameplay volumes. Design: `docs/superpowers/specs/2026-09-17-me-level-extractor-design.md`.

**Nothing produced here may enter this public repository.** Configs and
outputs live in the `.private` submodule; the extractor and the Godot builders
contain no original data.

## Use

Several chapters at once, extraction and build together:

```powershell
bun tools/extract_levels.ts                  # every chapter
bun tools/extract_levels.ts sp05 sp07        # only those
bun tools/extract_levels.ts --build          # extract, then build each
```

A full pass is about three minutes cold and half of one with the bake cache
warm (`_local/me-reference/level-extract/_cache/bakes`, keyed by the baker's
own source, so editing it invalidates every entry). Extraction runs six
chapters at a time -- each peaks around 1.2 GB -- and the build stays serial,
because every chapter writes the same mesh library.

The install is read from `_local/mirrors edge` unless `ME_INSTALL_DIR` names
another (the folder holding `TdGame/`). A second checkout of this repository,
such as a git worktree, sets it to the main checkout's install instead of
linking one in: `git worktree remove` follows a link and deletes what it
points at. Outputs always go to the checkout's own `_local/me-reference`.

One chapter at a time, which is what the tool above runs:

```powershell
# 1. Extract (Python via uv; writes _local/me-reference/level-extract/<id>/)
uv run --no-project --python 3.12 --with lzallright --with numpy `
    docs/mirrors-edge-deep-research/tools/level_extract/extract.py `
    .private/scenes/local_debug_levels/mirrors_edge/levels/sp02_stdp.json

# 2. Build the mesh library, geometry scene, and (first time only) the shell
.engine/Godot_v4.7.1-stable_win64_console.exe --headless --path . `
    --script res://tools/me_level/build_level.gd -- `
    res://scenes/local_debug_levels/mirrors_edge/levels/sp02_stdp.json

# 3. Structural checks
.engine/Godot_v4.7.1-stable_win64_console.exe --headless --path . `
    --script res://tools/me_level/verify_level.gd -- `
    res://scenes/local_debug_levels/mirrors_edge/levels/sp02_stdp.json
```

`--rebuild-interactions` on step 2 **replaces the shell and every edit in it**.
Without it an existing shell is never touched. `verify_level.gd` compares the
shell against the manifest, so it only holds for a shell nobody has edited;
the tutorial has its own `levels/verify_sp00_tutorial.gd`.

Config keys are documented at the top of `packages.py`. Chapter names and the
original checkpoint descriptions are in the install's
`TdGame/Localization/CHS/TdGame.chs` (UTF-16): look there, not in memory.

The SP01 resource directory contains **two** story maps: SP01a (Prologue,
`Edge_p.me1`) and SP01b (chapter 1, `Escape_p.me1`). Their private configs
are `sp01a_edge.json` and `sp01b_escape.json`; both retain `chapter: SP01`
and select the map with `persistent`. SP02 is chapter 2, not chapter 1.

Both SP01 configs enable `split_sections`. The builder writes a chapter
shell, one editable shell and geometry per section, and shared chapter
geometry. Open an individual section to edit its blockout, or set the
chapter's `Sections.editor_preview` to a section name. At runtime every
section is instantiated, and which of the original's PACKAGES are in the
level at any moment is the original's own streaming, replayed (see "Two
stretches in one place" below). `verify_level.gd` checks all sections
together, including interaction counts, mover targets and floors under
checkpoints.

The build puts a `.gdignore` in `mesh_library/` and every `*_lightmaps/`: their
twenty thousand files are not listed in the FileSystem dock and cost no scan at
editor start, and still load by path. An export takes the ones the levels reach
through `addons/me_level_export`; without that plugin the levels do not load in
a build.

## Traps, each of which silently lost part of a level

**Coordinates.** UE3 is left-handed. The axis map `(x, z, y) / 100` has
determinant -1; a map with +1 produces a perfectly measured mirror image.
Triangle winding flips with it (`static_mesh.py`).

**Property offsets are not fixed.** Archetypes start their tagged properties
at +4, placed actors at +32. `MapReader.props()` tries every candidate offset.

**Cooked objects are deltas against their archetype.** A placed
StaticMeshComponent often carries only a lightmap; the mesh is on the
archetype. Prefab instances (`PF_*_Arc*`) keep it on an archetype in a
different package, and the chain can end in `Engine.u` class defaults.
`packages.resolved_props()` follows the whole chain across packages, and an
object reference read from another package is carried as `('ext', reader,
index)` because an index only means something in the package that wrote it.

**Meshes are imports.** `Tutorial_p` exports zero StaticMesh objects; its
placements import from shared `.upk` packages, which ship uncompressed.

**Prefab templates are not placements.** Only actors whose outer is a `Level`
are placed. The tutorial's old manifest carried a whole building at the origin
(`S_C_02_02_F`, `S_C_02_02_R`) that exists in no level.

**No convex hull means no collision -- for the pawn.** Collision class per
placement: `CollideActors`/`BlockActors` false on actor or component means none;
a mesh that keeps `UseSimpleBoxCollision` (the class default, which no SP01 mesh
clears) collides by its simple shapes, and with none it collides with nothing;
only a mesh that clears the flag collides per triangle with the surfaces whose
`EnableCollision` is set. `[ME:CONFIRMED decompile]` `UStaticMeshComponent::
LineCheck` (0x00dbaef0) and `PointCheck` (0x00dbb710) take the simple path for
every extent trace when the flag is set, and return no hit when the mesh has no
`BodySetup`; triangles are read only without the flag, for a trace flagged
complex (0x20100), or for a component with no owner. Pipes, cable ducts, vents,
trims and wall lamps are hull-less: per-triangle, they stood out of every wall
and ended wall runs the original carries on through. Filling hull-less meshes
with bounding boxes is wrong for the same reason, and turned light-shaft cards
and hollow rings into walls. The one complex trace the moves make, WallClimb's
head-height check (flags 0x224ce), does see a hull-less mesh's triangles in the
original and sees nothing here.

**Materials decide what a surface is.** A light shaft is an `BLEND_Additive`,
`MLM_Unlit` material; drawn opaque it is a grey slab. The extractor follows
MaterialInstance parents to the root Material for `BlendMode` and
`LightingModel`; the mesh library maps additive, translucent, modulate and
unlit surfaces to distinct materials. Masked surfaces (gratings) are drawn
solid until textures exist. A translucent material whose Opacity is a constant
0 (or a masked one whose mask is a constant under its clip) covers nothing:
the surface carries `invisible` and collides without being drawn. The
tutorial's `BlankBsp` boxes under the slide duct are the case that showed it.
Additive and modulate surfaces are not drawn, with one exception: where the
graph pans a texture (`flow.py`, carried as `flow`) the surface is running water
and is drawn by `me_flow_*.gdshader`, the bake standing still and streaks
running over it.

**Two-sided means the material says so.** `TwoSided` is read from the root
Material; masked and translucent are not two-sided by themselves, and drawing
a storefront from both sides lit the inside of its building. A two-sided
surface is built as a second, reversed copy, never with `CULL_DISABLED`: a
placement with a mirroring transform (negative DrawScale) gets Godot's
`FRONT_FACING` inverted, so its outside renders black.

**Normals.** The packed normal is at byte 4 of each vertex (TangentZ). A few
meshes were cooked with none on some or all vertices, every byte 127 or 128
(a zero vector, rounded either way); those are shaded flat and
listed in the report. Any other non-unit normal is a parse error.

**Lights are baked with Beast.** With `bUseBakerColorAndBrightness`, the
brightness that mattered is the actor's `BakerBrightness`; the component's
`Brightness` is usually 0. There is no known conversion: `me_lights.gd`'s
`energy_scale` is a dial. `TdAreaLight` carries a PointLightComponent.

**BSP carries floors.** The compiled world BSP holds ground some starts stand
on. Brushes are not triangulated separately: that would fill CSG holes.

**Volume data is partly stale.** Barbed wire Start/End/SplineLocations can be
zero or NaN, so the wire follows its brush's long axis. Swing volumes are
vertical triggers: the bar is the horizontal pole or pipe mesh inside (the
Stormdrain swings on ceiling pipes). Ladder facing is the volume's WallNormal,
which points out of the wall.

Some ladders have identical cooked Start/End and spline points. As with
out-of-bounds cooked splines, the extractor reconstructs these from the
original `PawnLadderLocations`; the builder must not create a zero-length
interaction line. Swing bars can also be horizontally rotated catwalk supports.

**A brush that was never built cooks down to a plane.** Its `BrushAggGeom`
holds one four-point "hull" spanning UE's whole world, 524288 uu, so the
volume covers the level. Eight across the corpus are like this, and sp02's
`PhysicsVolume_5` came out 5243 x 5243 x 0 m: a pain volume with no thickness
standing across the Storm Drain, which cost health wherever the player crossed
z = -374. `annotations.built()` drops them, and an annotation left with no
shape at all is dropped with it.

**A volume's brush can sit off its Location.** UE3 places a brush at
`Location + R*S*(v - PrePivot)`, and `annotations.collect()` builds every
volume at its Location. Only `TdFallHeightVolume` subtracts the pivot
(`annotations.fall_height()`), checked against the volume's own cooked
`Center`, which the extraction stops on if it falls outside the brush:
Stormdrain's chute volume sits 255 m from its Location. About a hundred other
volumes in the corpus carry a PrePivot too -- 50 BlockingVolumes on the Boat,
21 in Escape -- and are built without it; whether that misplaces them has
not been checked.

**Section bounds.** Chapter checkpoints live in the persistent `*_p` package.
Only those inside the section's own packages are kept: slices reach deep into
neighbouring sections and `_Bac` is the skyline.

**Blocking volume flags.** `bExludeHandMoves` / `bExludeFootMoves` (sic) default
from `Engine.u`'s `Default__BlockingVolume`; the extractor refuses a volume whose
archetype is outside its package and does not set both.

**A material goes by its path**, `VH_Sedan_01.M_Outside`, never by its name: every
vehicle has an `M_Outside`, and up to 29 names a chapter stand for materials that
look different. Names are compared without case wherever the original looks one
up (`common.name_key`).

**The graph is evaluated in linear light.** Colour textures are decoded first,
normal maps and whatever stores `SRGB=False` are not, and an image is encoded
again only as it is written. A cube map reads as its own average colour.

**Textures are baked, not copied.** The original packs data into channels and
tints with parameters: the skyscrapers' `_D` texture is R and G detail plus a
B glass mask, averaged and multiplied by a `DiffuseColor` parameter, and drawn
as-is it is a yellow and blue stripe. `materials.py` evaluates the part of each
material's expression graph that reaches `DiffuseColor` and `Opacity`/`OpacityMask`
per pixel (texture samples with channel masks, arithmetic, lerp, parameters with
MaterialInstance overrides, static switches at their defaults). Pixel depth
and fresnel become 0.5. An `ExpressionInput` is itself a tagged
struct: `Expression` plus `MaskR/G/B/A`.

**A map package's texture keeps only mips up to 64 px.** The rest are flagged
as stored elsewhere, and there is no `.tfc` in the install: the full texture is
in the shared `.upk` of the same name under `CookedPC` (`packages.texture_sources`,
indexed once). Mips are LZO-chunked (tag `0x9E2A83C1`); `texture_max_px` caps
the mip taken. Bakes are stored as PNG in `materials.json`.

**Surface behaviour is a PhysicalMaterial flag.** Soft landing
(`bEnableSoftLanding`) and the RumpSlide chute (`bEnableUncontrolledSlide`) are
booleans of the `TdPhysicalMaterialProperty` behind a `PhysicalMaterial` in
`TDPhysicalMaterials.upk`. The mesh's BodySetup names one; so does each surface
material's `PhysMaterial`, and the two disagree: Stormdrain's chute is one
surface of a mesh whose other surface is a wall. Surfaces carry
`uncontrolled_slide`, and the Godot library splits their collision into a
second shape the builder puts on its own body. A BlockingVolume's
BrushComponent can carry one too, as `PhysMaterialOverride`: Escape's
slanted-building chute is a volume with `PM_Glass_BulletproofSlide` lying a few
centimetres over a mesh with no slide flag, and the capsule stands on the
volume. Air walls carry the flags like surfaces do.

**A package in the chapter directory is not necessarily in the game.** Only
what the persistent level lists as `LevelStreaming*` ever loads. Escape ships
its two elevator slices twice, `_Slc` and `_Spt`, and streams only `_Spt`;
extracted together, a second car stood in the shaft. Section inference drops
unstreamed packages and lists them in the report as `unstreamed`.

**A name is not a mesh.** Subway_Bac holds two different `Vista_Mountains`
(`B_Vista.SP03` and `B_Vista.SP04`), Mall two `S_Policecar_01` from different
packages. The mesh library is keyed by name, so a clash would have one level
draw the other's mesh: both get their path as a suffix (`name@path`), and the
report lists them as `mesh_variants`. A clash BETWEEN chapters nothing reports:
eleven names, mostly the distant city, are a different model in each, and the
library keeps a file per chapter for those (`PER_CHAPTER` in `mesh_library.gd`). Imports are matched by path for the same
reason.

**An import's outer can be an export.** A package cooked into a map (a forced
export, class `Package`) holds imports of its own: Scraper's `M_FNMinimi`.
The export chain spells the rest of the path.

**A prefab's volume keeps its brush on the prefab.** Factory's server-rack
BlockingVolumes carry a delta BrushComponent; the hull and the move flags are
on the archetype in the prefab's package, read through the whole chain.

**Pain volumes are PhysicsVolumes.** `bPainCausing`, `DamagePerSec` and a
`DamageType` (the class default when unset, `None` when set to nothing) make
Escape's electric fences. One whose own Touch switches its collision off
(Factory's falling lift) hurts once per life.

**A section's swing bar can be another section's placement.** Section shells
search the whole chapter's placements for bars; a bar is any horizontal member
passing through the volume, and a member is the whole mesh only when it is
thin: Cranes hangs its bar on rods.

**The chapter's end is a touch, a long way up.** `SeqAct_TdLevelCompleted`
is reached from a touch through the outro (input off, a matinee, a delay, a
fade) and usually a remote event sent from another package. The extractor
walks up through all of it, only through a Gate's In (Edge's roof end opens
the gate; grabbing the helicopter goes through it), and records the touches
as `level_end`. The tutorial, the Mall and the Boat reach it no other way and have
none.

**A builder script is loaded without the autoloads.** A level script that
names one (`PauseUi`) fails to compile there and the shell saves the node
with no script at all; `verify_level.gd` checks that the Glass and LevelEnds
nodes have theirs. Grep a build log for `SCRIPT ERROR`, not only `ERROR`.

**Two stretches in one place.** The original streams some fifty packages a
chapter and leans on two of them never being loaded together: a distant shell
of a building stands where the next stretch's corridor is (Escape's St1 box
over R1's corridor, a Boat container interior across the chase corridor), and
shells stacked over a room keep the sun out of it. A split chapter therefore
runs the original's own Kismet, streaming included (`kismet.py`,
`docs/kismet-runtime.md`; the presence half is designed in
`docs/superpowers/specs/2026-09-21-me-level-streaming-design.md`):

- every TdCheckpoint's `StreamingLevels` is the level as a restore there loads
  it, and `SeqAct_MultiLevelStreaming` is what changes it on the way;
- the LevelStreamingVolumes are all `bDisabled` and NOTHING activates a
  `SeqAct_StreamingZone`: neither drives anything, do not read them;
- DO NOT read a fact out of the graph by walking it. Which button unloads a
  stretch was walked once, through Gates that start shut and Switches routed
  by an Int, and the answer unloaded the floor under the player. The graph is
  exported whole and the level runs it;
- a remote event's sender can be in a package with no geometry (Convoy unloads
  a corridor from a music package), so every streamed package's Kismet is
  exported, not only the configured ones'.

The builder puts a `Streaming` node (`PackagePresence`) with the `Kismet`
runner under it into the chapter GEOMETRY, which is rebuilt every time.
A chapter with a graph builds no `Lift` and keeps every matinee: the first
build after this needs `--rebuild-interactions`. `collision_overrides` remains
for collision that is faithful but unwanted (potted bushes that stop a climb),
by mesh or by `package.actor` for one placement. Its class `slide` makes only a
mesh's uncontrolled-slide faces solid: Stormdrain's big chute has no hull, and
the brush under it carries no slide flag.

**A moving hazard is not its mesh.** The Mall's train has `collision: none` and
kills nothing; what kills is a `DynamicTriggerVolume` hard-attached to the head,
one box around all four cars. Two more ride with it — a box 48 m ahead that
sounds the horn, a `Trigger` cylinder around the head that shakes the camera —
plus two `LensFlareSource` headlights. `Base`/`bHardAttach` used to be read for
mesh placements only, so every one of these was silently dropped and the train
glided through the player. 40 `DynamicTriggerVolume`s and 265 `Trigger`s ride
movers across nine chapters; `LensFlareSource` rides with `bHardAttach` unset,
so the rider scan follows `Base` whether or not the attachment is hard.

**A looping sequence has no start to find.** A matinee whose only path in is its
own `Completed → Delay → itself` is started by nothing the extractor can see,
and stood still. `autostart` marks exactly that shape and nothing looser: a
sequence opened by a remote event from another package looks startless too, and
starting everything untraceable would run a level's whole cast at once. The
Delay's `Duration` can also come from a linked `SeqVar_RandomFloat` — reading
only the literal gave every Mall train a 1 s gap instead of 5 to 10.

**UV set and tiling come from the TextureCoordinate node** feeding the sample,
sometimes through a static switch; facade materials sample set 1. When a graph
samples several coordinates, the first sample with an explicit coordinate
decides: an unconnected sample is usually a tiling-1 variation mask, and taking
its tiling turned the chain-link fence into one knot per panel.

## Baked lighting: the original's lightmaps

`lightmaps.py` reads the Beast bake the original draws its static world with,
and the builder draws it the same way (`tools/me_level/me_lightmap.gdshaderinc`).
A placed StaticMeshComponent ends in its LODData; LOD0's `FLightMapRef` is a
texture lightmap (three coefficient atlases, a ScaleVector each, a coordinate
scale and bias), a vertex lightmap (three FColors per vertex of the LOD) or
none. A ModelComponent's elements each carry one for the BSP nodes they own,
sampled at the nodes' own `ShadowTexCoord`s.

- **The bias is x then y.** The vertex shader adds `ShadowCoordinateScaleBias.wz`,
  which the engine fills so the result is (x, y). Read the other way, the
  tutorial's allocations overlap 285 times; read this way, never
  (`test_lightmaps.py`).
- **The 4th texture is a placeholder.** Each ref carries four textures and four
  scales; the fourth is the cooked-out simple lightmap, a 1x1 white.
- **The coordinate set is the mesh's `LightMapCoordinateIndex`** (class default
  0), not a guess from the spans. The library puts it in UV2 for every surface.
- **The atlases are written, not decoded.** Each `LightMapTexture2D` becomes a
  DDS around its own DXT1 blocks and mips. The 2x2 and 1x1 mips record 4x4,
  the one block they take.
- **A mover or a rigid body has none.** InterpActors and KActors carry no
  LODData: the original lights them live (DynamicLightEnvironment), and so does
  the level here. Static geometry takes no live light at all: its one light is
  the shadow light, which only darkens it where the player's body blocks the sun.

**The player's shadow is the character light environment's, not the bake's.**
`environment.character_shadow_lights()` writes the manifest's
`environment.character_shadow`: the lights a pawn's DynamicLightEnvironment
casts its modulated shadow from. Only through the CompositeDynamic channel (the
pawn's meshes are on Dynamic alone), and only with bCastCompositeShadow (by
default the directional and sky lights). A sun counts its live Brightness *
LightColor ^ 2.2 -- not BakerBrightness -- and whether the pawn traces it; a sky
light its two hemispheres. In the tutorial that is DirectionalLight_0 (1.95, not
the bake's 2.5) and SkyLight_0; the PhysXOnly lights reach no one.
`tools/me_level/me_shadow_light.gd` builds the shadow from them.
- **Tangent space is the original's.** The directional weights need only the
  material's tangent-space normal, so the baked normal map's green is flipped
  back. The specular term needs the frame too: `static_mesh.godot_tangent()`
  turns the binormal sign round for the axis map, which is a reflection.

**The grade is the original's tone mapping, fed as the game feeds it.**
`environment.tone_map()` resolves what the pass receives (`_local/me-re/findings/TM1.md`):
a settings block over the PostProcessSettings struct defaults, the PC modifier
added on (Ms one less), the curves as their 16 stored Ms/Bs segments --
ControlPoints are an editor's, never read at runtime. A PostProcessVolume
REPLACES the world's settings inside its brush: the tutorial's corridor is one,
with its own exposure limits and an identity curve.

## Particle emitters: the rooftop vapour

`particles.py` reads every placed `Emitter` actor (template, Location,
Rotation, DrawScale, Base, `bAutoActivate`, Group) into the manifest's
`emitters`, and the templates they name -- every emitter, every LOD, every
module with its distributions decoded -- into `particles.json`, with the
textures their materials sample baked like any material's. The builder
(`tools/me_level/me_particles.gd`) builds the families it has been judged on
(`BUILT_FAMILIES`: fire, smoke, steam, sparks and water, each looked at) and counts the rest.

- **A module records no archetype.** Its export's archetype field is 0, and it
  is a delta against its class default in Engine.u (`Default__ParticleModule
  Required` holds EmitterDuration, MaxDrawCount, SpawnRate). A distribution
  does record one, a subobject of that default. Read without the default, a
  Spawn module's RateScale is missing; read with it, it is 1.
- **Templates arrive in copies.** A map package cooks in every template it
  places (`Edge_Pt2_Art.FX_LevelEffects.Effects.PS_...`); copies that decode
  the same are one template.
- **The rate is the Spawn module's.** Required's SpawnRate is the older field:
  Engine.u keeps it without CPF_Edit, and it holds one value copied to every
  LOD, while Spawn.Rate changes per LOD and is 0 on every vent's last.
- **LODs are not optional.** A vent's far LODs spawn fewer, LARGER particles
  (75-100 uu up close, 200-400 past 52 m) and its last spawns none. Each LOD
  is its own node over its own distance band. `ParticleLODBias` is 0 at every
  compat level. The component's cooked `LODLevel` is editor state (10 on a
  five-LOD template) and is not read.
- **The level is the PhysX-enhanced one.** `GameInfo.CheckRelevance` shuts
  down a `bPhysXMutatable` actor in the `PhysXOnly` group when PhysX is off and
  one in `PhysXRemove` when it is on; the extract keeps what a PhysX game
  plays, because the reference shots are of one. The PhysXOnly emitters are
  PX_* vents standing over the ordinary ones, and they are most of what a roof's
  smoke looks like there. A PhysX LOD's `type_data.fluid` is its
  PhysXParticleSystem: `acceleration` (ExternalAcceleration plus the scene's
  -800 uu/s^2 gravity), `damping`, `max_motion` (MaxMotionDistance in metres:
  the furthest a particle moves in one fluid step), and the rest as `props`.
- **Static arrays** (`MirrorFlags[3]`) come back element by element; a struct
  that is natively serialised (Guid, Matrix) is carried raw, never parsed.

## Decals: signs, arrows, lines and dirt

`decals.py` reads every placed `DecalActor` into the manifest's `decals`: the
polygons the cooked DecalComponent carries for each surface it falls on
(StaticReceivers, laid out in the module's header), in world space, with the
decal's own UVs. `tools/me_level/me_decals.gd` builds them as meshes a few
millimetres off the surface, merged by package, material, lightmap and 32 m
cell. `report.decals` counts what was read, drawn and left out, and why.

- **Two frames.** On a static mesh the positions are in the receiver's space;
  on the BSP they are in the decal's, built from HitNormal, HitTangent and
  HitBinormal. `Orientation` misses the roll.
- **Colours pass 1.** White paint is a *modulate* decal of 2 to 5: clipped to
  an image it becomes white, which multiplies by nothing and is invisible. The
  bake is stored divided by its `level`, and white must come back as exactly 1.
- **A DecalMaterial is a root material** under another class name, and one with
  no emissive input is black, not unbaked.
- **A decal with no receivers has no geometry in the package.** Nearly all of
  them lie on a surface of another package. They are counted and not drawn.
- Lit ones (drains, posters, leaves) carry no lightmap of their own but the
  coordinate into their receiver's. The painted lines are lit materials with
  only an emissive colour: flat, and as bright in the dark as in the sun.

## Skinned scenery: the helicopters

Two chapters end on a helicopter, and neither is a static mesh or flies on a
move track. `skeletal_mesh.py` reads a SkeletalMesh's LOD0 at its reference
pose into the same record a StaticMesh gives, for the meshes `extract.py`
names in `SKELETAL_SCENERY` and no others (the rest of the game's skinned
actors are people, animals, flags and cloth). `skeletal_anim.py` reads the
AnimSequences their Matinee groups play -- the flight IS the animation of the
root and `VH_Main` bones -- and writes the path of the bone the hull is skinned
to as ABSOLUTE move-track keys, ten a second. The Blackhawk's cabin, a second
actor hung on a bone, is left out.

A rotor is turned by its MATERIAL, a Rotator node on the blurred disc's
picture, on the static helicopters as much as on the skinned ones. `rotors.py`
gives each disc a mesh of its own (`<mesh>@Rotor0` the main one, `@Rotor1` the
tail's) and each placement its `rotors`: hub, axis and speed, which the level
stands under the helicopter as a `Rotor` node.

The Edge's helicopter is two actors at the world's origin: `_0` is animated
and never shown, `_1` is based on it and is what Kismet unhides. A skinned
actor's `Base` therefore counts without `bHardAttach`, and rides as any
hard-attached mover does.

## Puppets: the people a cutscene animates

`puppets.py` finds every SkeletalMeshActor an InterpTrackAnimControl plays on
(sp09: 25 -- Jacknife, Kate, SWAT, their guns and handcuffs, rats, pigeons) and
`skeletal_glb.py` writes one `.glb` per package and mesh into `<chapter>/puppets/`:
the original's mesh with its skin weights, its skeleton under its own bone
names, and each AnimSequence played on it. A Matinee that animates one carries
`puppets`: per actor, which animation begins when, from what offset, at what
rate, looping or not. Such a sequence is kept though it moves nothing.

The builder turns each `.glb` into a scene with GLTFDocument (the extract
directory is outside anything Godot imports, and a level is built headless),
stands a `Puppet` where each actor stands, and hands each Matinee its cast; the
Matinee poses them from its own clock. Nothing is textured yet.

### The first-person body

A cutscene seen through Faith's eyes names a one-bone placeholder
(`CINE_Female1p`, a SkeletalMeshActorMAT) AND the player in the same group: the
animation is played on the pawn. That puppet is built from the pawn's own
first-person body instead -- `SK_UpperBody` + `SK_LowerBody` of
`CH_TKY_Crim_Fixer_1P`, one 74-bone skeleton ending Head -> EyeJoint ->
CameraJoint -- stood 94 uu higher than the placeholder (a pawn's origin is the
middle of its capsule), and marked `first_person`. While its sequence plays the
view is that bone's (looking along the bone's +Y, -Z up), the player's input is
silenced and their own body hidden; the jump key skips, as in the original.
Where two AnimSets of a group have a sequence of one name (`cs3_r1_faith` in
both the 1P and the 3P set) the one whose tracks fit the skeleton is taken.
