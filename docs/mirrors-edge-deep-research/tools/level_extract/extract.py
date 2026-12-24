"""Extract one Mirror's Edge level (config-selected packages) into a manifest.

    uv run --no-project --python 3.12 --with lzallright \\
        docs/mirrors-edge-deep-research/tools/level_extract/extract.py <config.json>

Writes _local/me-reference/level-extract/<id>/{manifest,meshes}.json. Both are
regenerable and never committed. The Godot side (tools/me_level/) builds the
mesh library, geometry scene and shell from them.
"""
import base64
import json
import math
import os
import sys

sys.stdout.reconfigure(encoding='utf-8')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import numpy as np

from common import (UU, ExtractError, actor_scale, godot_basis, import_root_package, outer_class, pivot_offset,
                    point, ref_export, ref_import)
import annotations
import decals
import lights
import packages as pk
import materials as material_bake
import puppets as puppet_show
import rotors
import skeletal_anim
import skeletal_mesh
import static_mesh
import matinee
import particles
import environment
from flow import flow_of
import kismet
import lightmaps
import streaming

# InterpActors are movers: placed like any mesh, moved by matinee.py's data.
# A KActor is a rigid body, placed only when nothing but physics moves it:
# see free_rigid_body().
PLACED_CLASSES = ('StaticMeshActor', 'InterpActor', 'KActor')
# [ME:INFERRED] UE3's PhysX scale, 50 uu to a PhysX unit (U2PScale 0.02). A
# rigid body's mass is its PhysicalMaterial's Density over its collision's
# volume in those units, times the BodySetup's MassScale.
PHYSX_UNIT_M = 0.5
# [ME:CONFIRMED] Engine.u's Default__PhysicalMaterial: what a body without a
# PhysMaterial of its own is made of.
PHYS_MATERIAL_DEFAULTS = {'Density': 1.0, 'Friction': 0.7, 'Restitution': 0.3, 'LinearDamping': 0.01}
# A SkeletalMeshActor is placed only when its mesh is SCENERY that happens to
# be skinned, by these name prefixes: the news helicopter the Edge ends on and
# the Blackhawk the Scraper does, each hidden until its Matinee flies it in,
# and PX_SK_, the original's PhysX cloth -- plastic dividers, awnings, banners,
# 147 of them across the game. The rest of the 700-odd are people, pigeons,
# rats and flags, and a person in a reference pose is a worse sight than no
# person.
#
# Cloth arrives in its REST pose, which is a flat sheet: these are drawn, not
# simulated. Giving them motion is the builder's job, not this one's.
SKELETAL_SCENERY = ('SK_VH_', 'SK_SWAT_Blackhawk', 'PX_SK_')
# The Blackhawk's cabin is a second actor, hung on the first one's VH_Main bone
# by a SeqAct_AttachToActor. Nothing here follows a bone, so it would stay on
# the pad while the hull it belongs to flew off.
SKELETAL_SCENERY_LEFT_OUT = ('_interior',)
MESH_CLASSES = ('StaticMesh', 'SkeletalMesh')
# Matched case-insensitively: Stormdrain spells it S_Skydome_Sunrise_Steel,
# and a dome that slipped through filled the sky with a flat pale shell, cut
# into a circle by the camera's far plane.
FX_MESH_MARKERS = ('_fx_', 'skydome', 'sunflare', 'godray')
# [ME:INFERRED] a lightmap-bake occluder: S_LightSquare_01 planes in the _Lgts
# packages, standing in doorways and over rooms to keep light out of them.
# None shows in the original. Built as shadow casters only -- no picture, no
# collision: drawn, they were black walls, several of them solid; left out,
# the live sun came in where the bake had kept it out.
BAKE_ONLY_MATERIAL = 'M_BakeBlack'
# Checkpoints are taken from the persistent level when they fall inside the
# section's own placements (no slices, no _Bac skyline), grown by this.
SECTION_MARGIN_M = 2.0


def project_root():
    here = os.path.abspath(os.path.dirname(__file__))
    while not os.path.exists(os.path.join(here, 'project.godot')):
        parent = os.path.dirname(here)
        if parent == here:
            raise ExtractError('project.godot not found above %s' % __file__)
        here = parent
    return here


class MeshTable:
    """Every referenced StaticMesh, parsed once and checked for consistency by name."""

    def __init__(self, packages, report, baker):
        self.packages = packages
        self.baker = baker
        self.bakes = {}
        # Material name -> (reader, export, UV set) of those painted face by
        # face: MaterialBaker.value_set.
        self.painted = {}
        # Material name -> radians a second, of the rotor blurs: rotors.split's.
        self.rotor_speeds = {}
        self.report = report
        self.records = {}
        # Meshes sharing a name with a different one already in `records`.
        self.variants = []
        self._soft = {}
        self._parsed = {}
        self._materials = {}
        # (package, mesh name) -> skeleton of a skinned mesh: skeletal_anim's.
        self.skeletons = {}
        # id(record) -> its BodySetup's PhysMaterial and MassScale.
        self.bodies = {}
        self._phys_values = {}

    def get(self, mr, export_idx):
        key = (mr.label, export_idx)
        if key in self._parsed:
            return self._parsed[key]
        self._parsed[key] = self._load(mr, export_idx)
        return self._parsed[key]

    def _load(self, mr, export_idx):
        name = mr.pkg.exports[export_idx - 1]['name']
        skinned = mr.pkg.class_of(mr.pkg.exports[export_idx - 1]) == 'SkeletalMesh'
        record = (skeletal_mesh if skinned else static_mesh).parse_render(mr, export_idx)
        if skinned:
            self.skeletons[(mr.label, name)] = record.pop('skeleton')
        body = record.pop('body_setup')
        shapes, material = static_mesh.simple_collision(mr, body)
        # What a rigid body needs of the BodySetup, kept out of the record: the
        # record is the library's hash, and every mesh would rebuild.
        self.bodies[id(record)] = {'material': material,
                                   'mass_scale': (mr.props(body)[0] or {}).get('MassScale', 1.0) if body > 0 else 1.0}
        record['name'] = name
        record['source'] = mr.label
        record['path'] = mr.pkg.full_name(export_idx)
        record['simple_shapes'] = shapes
        record['soft_landing'] = self._soft_landing(material)
        for surface in record['surfaces']:
            ref = surface.pop('material_ref')
            surface.update(self._material(mr, ref))
            surface['material'] = self._bake(mr, ref)
        known = self.records.get(name)
        if known is None:
            self.records[name] = record
            return record
        for other in [known] + [v for v in self.variants if v['name'] == name]:
            if _same_mesh(other, record):
                return other
        # A DIFFERENT mesh under the same name: Subway_Bac holds B_Vista.SP03
        # and B_Vista.SP04's Vista_Mountains, Mall two packages' S_Policecar_01.
        # Both get their path as a suffix when the manifest is written
        # (finish_names); the library is keyed by name, and one name for both
        # would have one level drawing the other's mesh.
        known['variant'] = True
        record['variant'] = True
        self.variants.append(record)
        return record

    def finish_names(self):
        """Every mesh by its final name, variants suffixed with their path."""
        out = {}
        for record in list(self.records.values()) + self.variants:
            # Popped, not kept: the library hashes the whole record, and a new
            # key would rebuild every mesh of every level once for nothing.
            path = record.pop('path')
            if record.pop('variant', False):
                record['name'] = '%s@%s' % (record['name'], path.rsplit('.', 1)[0] if '.' in path else record['source'])
            out[record['name']] = record
        return out

    def override(self, mr, reference):
        """A component's per-placement material: its name and how it draws,
        baked like any mesh material."""
        entry = {'material': self._bake(mr, reference)}
        entry.update(self._material(mr, reference))
        return entry

    def _bake(self, mr, reference):
        """The key a material is baked and drawn under, baking it once.

        DO NOT key by the object name alone. Every vehicle package has its own
        M_Outside, M_Tyre and M_Windows, and up to 29 names a chapter stand for
        materials that look different: by name, the first one read paints all.
        Always the path, not only on a clash: the library is shared by every
        chapter, and which names clash differs between them.
        """
        rr, ri = self.baker.resolve(mr, reference) if reference else (None, None)
        if rr is None:
            return mr.pkg.resolve(reference)
        name = material_path(rr, ri)
        if name not in self.bakes:
            self.bakes[name] = self.baker.bake(rr, ri)
            painted = self.baker.value_set(rr, ri)
            if painted is not None:
                self.painted[name] = (rr, ri, painted)
            if rotors.ROTOR_MATERIAL in name:
                reader, root = self.baker._collect_params(rr, ri, {})
                speed = rotors.speed_of(reader, root, material_bake.expression_chain, material_bake._link) if reader else None
                if speed:
                    self.rotor_speeds[name] = speed
        return name

    def resolve(self, mr, reference):
        """(record) for a StaticMesh object property, local or imported."""
        if isinstance(reference, tuple) and len(reference) == 3 and reference[0] == 'ext':
            mr, reference = reference[1], ('obj', reference[2])
        local = ref_export(reference)
        if local:
            return self.get(mr, local)
        imported = ref_import(reference)
        if imported is None:
            return None
        name = mr.pkg.imports[imported]['name']
        root, path = pk.import_path(mr.pkg, imported)
        full = '.'.join([root] + path)
        # By path, not by name alone: two different meshes can share a name.
        for known in [self.records.get(name)] + self.variants:
            if known is not None and known['name'] == name                     and full in (known['path'], '%s.%s' % (known['source'], known['path'])):
                return known
        shared = self.packages.shared_reader(import_root_package(mr.pkg, imported))
        if shared is None:
            raise ExtractError('%s: mesh %s imports from a package that is not installed' % (mr.label, name))
        idx = next((i for i, e in enumerate(shared.pkg.exports, 1)
                    if e['name'] == name and shared.pkg.class_of(e) in MESH_CLASSES), None)
        if idx is None:
            raise ExtractError('%s: mesh %s not found in %s' % (mr.label, name, shared.label))
        return self.get(shared, idx)

    def _material(self, mr, reference):
        """Blend mode, lighting model and two-sidedness of a surface's material, following
        MaterialInstance parents to the root Material across packages. A light
        shaft is an additive unlit card; drawn opaque it becomes a grey slab."""
        if not reference:
            return {'blend': 'opaque', 'unlit': False, 'nondirectional': False, 'two_sided': False,
                    'uncontrolled_slide': False}
        key = (mr.label, reference)
        if key not in self._materials:
            reader, idx = mr, reference
            phys = None
            for _ in range(16):
                if idx < 0:
                    root, path = pk.import_path(reader.pkg, -idx - 1)
                    shared = self.packages.shared_reader(root)
                    target = pk.find_export(shared, path) if shared else None
                    if target is None:
                        raise ExtractError('%s: material %s not found' % (mr.label, '.'.join([root] + path)))
                    reader, idx = shared, target
                props = material_bake.material_props(reader, idx)
                # The nearest PhysMaterial on the chain wins, as in the engine.
                if phys is None and props.get('PhysMaterial'):
                    phys = self._object_name(reader, props['PhysMaterial'])
                parent = props.get('Parent')
                if reader.pkg.class_of(reader.pkg.exports[idx - 1]) == 'Material' or not parent:
                    blend = str(props.get('BlendMode', 'BLEND_Opaque')).replace('BLEND_', '').lower()
                    unlit = props.get('LightingModel') == 'MLM_Unlit'
                    # [ME:CONFIRMED Engine/Shaders/BasePassPixelShader.usf] a
                    # non-directional surface takes every lightmap coefficient
                    # whole instead of weighting them by its normal.
                    nondirectional = props.get('LightingModel') == 'MLM_NonDirectional'
                    two_sided = props.get('TwoSided') is True
                    self._materials[key] = {'blend': blend, 'unlit': unlit, 'nondirectional': nondirectional,
                                            'two_sided': two_sided,
                                            'uncontrolled_slide': self._phys_flag(phys, 'bEnableUncontrolledSlide')}
                    # Written only where it holds: the library hashes the whole
                    # record, and a key on every surface would rebuild every
                    # mesh of every level once for nothing.
                    rr, ri = self.baker.resolve(mr, reference)
                    if rr and self.baker.draws_nothing(rr, ri):
                        self._materials[key]['invisible'] = True
                        names = self.report.setdefault('invisible_materials', [])
                        if rr.pkg.full_name(ri) not in names:
                            names.append(rr.pkg.full_name(ri))
                    flow = self._flow(rr, ri) if rr and blend not in ('opaque', 'masked') else None
                    if flow:
                        self._materials[key]['flow'] = flow
                    break
                idx = parent[1]
            else:
                raise ExtractError('%s: material parent chain too deep' % mr.label)
        return self._materials[key]

    def _flow(self, mr, idx):
        reader, root = self.baker._collect_params(mr, idx, {})
        return flow_of(reader, root, material_bake.expression_chain, material_bake._link) if reader else None

    @staticmethod
    def _object_name(reader, ref):
        """The bare name of an object reference, exported or imported."""
        idx = ref[1] if isinstance(ref, tuple) else ref
        if idx > 0:
            return reader.pkg.exports[idx - 1]['name']
        if idx < 0:
            return reader.pkg.imports[-idx - 1]['name']
        return None

    def _phys_flag(self, material, flag):
        """A boolean of the TdPhysicalMaterialProperty behind a PhysicalMaterial of
        TDPhysicalMaterials, by name. This is how the original marks a surface's
        behaviour: bEnableSoftLanding on a crash mat's material, and
        bEnableUncontrolledSlide (PM_ConcreteWetSlide, PM_Metal_Slide, PM_Water,
        ...) on the chutes the RumpSlide move runs down. Nothing on the level, the
        mesh or its collision says so; only the material's PhysMaterial does."""
        if not material:
            return False
        cache = self._soft.setdefault(flag, {})
        if material not in cache:
            library = self.packages.shared_reader('TDPhysicalMaterials')
            idx = next((i for i, e in enumerate(library.pkg.exports, 1) if e['name'] == material), None)
            value = False
            if idx is not None:
                prop = ref_export((library.props(idx)[0] or {}).get('PhysicalMaterialProperty'))
                value = bool(prop and (library.props(prop)[0] or {}).get(flag))
            cache[material] = value
        return cache[material]

    def _soft_landing(self, material):
        return self._phys_flag(material, 'bEnableSoftLanding')

    def phys_values(self, material):
        """Density, Friction, Restitution and LinearDamping of a PhysicalMaterial
        in TDPhysicalMaterials by name, each at the engine default where it
        writes none or where there is no material at all."""
        if material not in self._phys_values:
            values = dict(PHYS_MATERIAL_DEFAULTS)
            library = self.packages.shared_reader('TDPhysicalMaterials') if material else None
            idx = next((i for i, e in enumerate(library.pkg.exports, 1) if e['name'] == material), None) if library else None
            if idx is not None:
                props = library.props(idx)[0] or {}
                values.update({k: props[k] for k in values if isinstance(props.get(k), float)})
            self._phys_values[material] = values
        return self._phys_values[material]


def material_path(mr, idx):
    """'VH_Sedan_01.M_Outside': package and groups, the same whether the
    material was cooked into a map or read from its shared package.

    A map holds the package itself as an export, so the path already starts
    with it; a shared package leaves its own name out. DO NOT tell the two
    apart by the outermost export's class: a group is a Package export too.
    """
    path = mr.pkg.full_name(idx)
    outer = idx
    while mr.pkg.exports[outer - 1]['outer_idx'] > 0:
        outer = mr.pkg.exports[outer - 1]['outer_idx']
    stem, extension = os.path.splitext(mr.label)
    if extension.lower() == '.me1' and mr.pkg.class_of(mr.pkg.exports[outer - 1]) == 'Package':
        return path
    return '%s.%s' % (stem, path)


def _same_mesh(a, b):
    return all(a[k] == b[k] for k in ('vertex_count', 'triangle_count')) and         all(abs(x - y) <= 0.01 for x, y in zip(a['bounds']['extent'], b['bounds']['extent']))


def collision_class(actor, component, record, switched_on=False):
    # BlockNonZeroExtent off: only zero-extent traces (weapons, a kick's hit
    # test) stop here, never a capsule. Stormdrain's kick targets are hidden
    # InterpActors like this, standing in front of the doors they open.
    if component.get('BlockNonZeroExtent') is False:
        return 'none'
    # The rest are the switches SeqAct_ChangeCollision throws, on the actor and
    # its component both. `switched_on` asks what the thing is once it has.
    switched_off = (actor.get('bCollideActors') is False or component.get('CollideActors') is False
                    or component.get('BlockActors') is False)
    if switched_off and not switched_on:
        return 'none'
    # [ME:CONFIRMED decompile UStaticMeshComponent::LineCheck 0x00dbaef0,
    # PointCheck 0x00dbb710] An extent trace -- the pawn's every move and probe
    # -- takes a mesh's simple collision whenever UseSimpleBoxCollision is set
    # (the class default; no mesh in SP01 clears it), and a mesh with no
    # BodySetup then blocks NOTHING: there is no fall back to its triangles.
    # Triangles are only for a mesh that clears the flag. DO NOT give a
    # hull-less mesh per-triangle collision: pipes, cable ducts, vents, trims
    # and wall lamps then stand out of every wall as obstacles the original's
    # runner passes through, and a wall run dies on them.
    if record['use_simple_box_collision'] is not False:
        return 'simple' if record['simple_shapes'] else 'none'
    if record['collide_triangles'] == 0:
        return 'none'
    return 'per_poly'


# 'slide' is ours, never the original's: only the faces of an uncontrolled slide
# are solid. A chute drawn by a hull-less mesh lies over a brush that is steep and
# carries no slide flag, so whoever steps on it falls to their death instead.
COLLISION_CLASSES = ('none', 'simple', 'per_poly', 'slide')


def override_collision(name, wanted, record):
    """The config's collision class for a mesh, refused when the mesh has
    nothing to build it from."""
    if wanted not in COLLISION_CLASSES:
        raise ExtractError('collision_overrides: %s -> %r is not one of %s' % (name, wanted, COLLISION_CLASSES))
    if wanted == 'simple' and not record['simple_shapes']:
        raise ExtractError('collision_overrides: %s has no simple collision' % name)
    if wanted == 'per_poly' and record['collide_triangles'] == 0:
        raise ExtractError('collision_overrides: %s has no colliding triangles' % name)
    if wanted == 'slide' and not any(s.get('uncontrolled_slide') for s in record['surfaces']):
        raise ExtractError('collision_overrides: %s has no slide faces' % name)
    return wanted


def world_aabb(record, position, basis):
    origin, extent = record['bounds']['origin'], record['bounds']['extent']
    lo, hi = [math.inf] * 3, [-math.inf] * 3
    for sx in (-1, 1):
        for sy in (-1, 1):
            for sz in (-1, 1):
                local = [origin[0] + sx * extent[0], origin[1] + sy * extent[1], origin[2] + sz * extent[2]]
                world = [position[k] + sum(basis[c][k] * local[c] for c in range(3)) for k in range(3)]
                lo = [min(lo[k], world[k]) for k in range(3)]
                hi = [max(hi[k], world[k]) for k in range(3)]
    return lo, hi


def component_props(packages, mr, reference):
    if isinstance(reference, tuple) and len(reference) == 3 and reference[0] == 'ext':
        return pk.resolved_props(packages, reference[1], reference[2])[0]
    idx = ref_export(reference)
    return pk.resolved_props(packages, mr, idx)[0] if idx else {}


def flight_of(meshes, mr, actor_idx, group_idx, track_idx, length):
    """matinee.collect()'s `flight_of`: keys for skinned SCENERY an animation
    flies, None for anything else -- the people a cutscene animates are not
    built, and their keys would move nothing."""
    pkg = mr.pkg
    if pkg.class_of(pkg.exports[actor_idx - 1]) != 'SkeletalMeshActor':
        return None
    actor, _ = pk.resolved_props(meshes.packages, mr, actor_idx)
    mesh_ref = component_props(meshes.packages, mr, actor.get('SkeletalMeshComponent')).get('SkeletalMesh')
    if not (isinstance(mesh_ref, tuple) and len(mesh_ref) == 2 and mesh_ref[0] == 'obj' and mesh_ref[1]):
        return None
    name = str(pkg.resolve(mesh_ref[1]))
    if not name.startswith(SKELETAL_SCENERY):
        return None
    record = meshes.resolve(mr, mesh_ref)
    skeleton = meshes.skeletons.get((record['source'], record['name'].split('@')[0])) if record else None
    if not skeleton:
        return None
    return skeletal_anim.flight_keys(mr, group_idx, track_idx, skeleton, length,
                                     actor.get('Location') or (0.0, 0.0, 0.0), actor.get('Rotation') or (0, 0, 0))


def kismet_held(mr):
    """Export indices some Kismet variable in this package names: the actors
    the level's script drives."""
    held = set()
    for i, e in enumerate(mr.pkg.exports, 1):
        if mr.pkg.class_of(e).startswith(('SeqVar', 'TdSeqVar')):
            props = kismet._props(mr, i)
            held.add(ref_export(props.get('ObjValue')))
            held.update(matinee._int_array(mr, props.get('ObjList')))
    held.discard(None)
    held.discard(0)
    return held


def free_rigid_body(actor, component, hidden):
    """A KActor that nothing but physics moves and that physics can reach.

    Left out: PHYS_None (Stormdrain's concrete blocks, which Kismet drops), a
    hidden one (Subway's and the Scraper's cover plates), and one that neither
    collides with actors nor blocks rigid bodies -- Subway's pipes and button
    boxes, which nothing ever wakes, and the Cranes hook, which blocks nothing
    and would fall through the world. What Kismet drives (the Mall sculpture's
    68 pieces, Escape's door) is left out by the caller."""
    return (actor.get('Physics', 'PHYS_RigidBody') == 'PHYS_RigidBody' and not hidden
            and actor.get('bCollideActors', True) is not False
            and component.get('CollideActors', True) is not False
            and component.get('BlockRigidBody', True) is not False)


def rigid_body(meshes, mr, actor, component, record, basis):
    """What a free KActor's RigidBody3D needs."""
    body = meshes.bodies[id(record)]
    override = component.get('PhysMaterialOverride')
    material = MeshTable._object_name(mr, override) if override else body['material']
    phys = meshes.phys_values(material)
    volume = sum(_hull_volume(shape) for shape in record['simple_shapes']) * abs(_det(basis))
    return {
        'mass': round(phys['Density'] * volume / PHYSX_UNIT_M ** 3 * body['mass_scale'], 3),
        'friction': phys['Friction'], 'restitution': phys['Restitution'], 'linear_damping': phys['LinearDamping'],
        # [ME:CONFIRMED] Default__KActor wakes nothing: a KActor sleeps until
        # touched unless it says bWakeOnLevelStart. SP01a's boxes do, Cranes'
        # do not.
        'awake': bool(actor.get('bWakeOnLevelStart', False)),
        # BlockNonZeroExtent is what the pawn's cylinder sweeps against. SP01a's
        # boxes clear it: the player runs through them and shoves them aside.
        'blocks_player': component.get('BlockNonZeroExtent', True) is not False,
    }


def _hull_volume(shape):
    """Volume of a convex hull, whatever way its triangles wind."""
    v = shape['vertices']
    c = [sum(p[k] for p in v) / len(v) for k in range(3)]
    total = 0.0
    t = shape['triangles']
    for a, b, d in zip(t[0::3], t[1::3], t[2::3]):
        u = [v[a][k] - c[k] for k in range(3)]
        w = [v[b][k] - c[k] for k in range(3)]
        x = [v[d][k] - c[k] for k in range(3)]
        total += abs(u[0] * (w[1] * x[2] - w[2] * x[1]) - u[1] * (w[0] * x[2] - w[2] * x[0])
                     + u[2] * (w[0] * x[1] - w[1] * x[0])) / 6.0
    return total


def _det(b):
    return (b[0][0] * (b[1][1] * b[2][2] - b[1][2] * b[2][1]) - b[1][0] * (b[0][1] * b[2][2] - b[0][2] * b[2][1])
            + b[2][0] * (b[0][1] * b[1][2] - b[0][2] * b[1][1]))


def collect_placements(mr, meshes, config, report, atlases, keep=frozenset()):
    pkg = mr.pkg
    out = []
    held = kismet_held(mr)
    for i, e in enumerate(pkg.exports, 1):
        skinned = pkg.class_of(e) == 'SkeletalMeshActor'
        if (pkg.class_of(e) not in PLACED_CLASSES and not skinned) or outer_class(pkg, e) != 'Level':
            continue
        actor, _ = pk.resolved_props(meshes.packages, mr, i)
        if skinned:
            # Unwritten is the class default, the world's origin, and that is
            # where the Edge's helicopter stands: its animation is in world
            # coordinates and flies it in from there.
            actor.setdefault('Location', (0.0, 0.0, 0.0))
        if 'Location' not in actor:
            continue
        component_ref = actor.get('SkeletalMeshComponent' if skinned else 'StaticMeshComponent')
        component = component_props(meshes.packages, mr, component_ref)
        kactor = pkg.class_of(e) == 'KActor'
        if kactor and (i in held or not free_rigid_body(
                actor, component, bool(actor.get('bHidden', False) or component.get('HiddenGame', False)))):
            report['counts']['kactor_left_out'] = report['counts'].get('kactor_left_out', 0) + 1
            continue
        mesh_ref = component.get('SkeletalMesh' if skinned else 'StaticMesh')
        if skinned and not str(pkg.resolve(mesh_ref[1]) if isinstance(mesh_ref, tuple) and len(mesh_ref) == 2
                               and mesh_ref[0] == 'obj' and mesh_ref[1] else '').startswith(SKELETAL_SCENERY):
            continue
        if skinned and str(pkg.resolve(mesh_ref[1])).endswith(SKELETAL_SCENERY_LEFT_OUT):
            continue
        # A component that lives in ANOTHER package (an InterpActor's class
        # default in Engine.u) reports its references as indices into that
        # package; read against this one they name an unrelated object -- a
        # tutorial InterpActor resolved to a DecalComponent this way.
        foreign = isinstance(component_ref, tuple) and len(component_ref) == 3 and component_ref[0] == 'ext'
        plain = isinstance(mesh_ref, tuple) and len(mesh_ref) == 2 and mesh_ref[0] == 'obj'
        if foreign and plain:
            mesh_ref = ('ext', component_ref[1], mesh_ref[1])
        record = meshes.resolve(mr, mesh_ref)
        if record is None:
            # No StaticMesh anywhere in the archetype chain: an empty actor that
            # renders nothing in the original either. A reference that cannot be
            # FOUND raises inside resolve().
            report['counts']['empty_actor'] += 1
            continue
        name = record['name']
        if name in config['exclude_meshes'] or '%s.%s' % (mr.label, e['name']) in config['exclude_actors']:
            report['counts']['excluded_by_config'] += 1
            continue
        # A breakable pane is no effect, whatever its mesh is called: Factory's
        # outside glass is S_FX_OutsideGlassPlane_01.
        if e['name'] not in keep and any(marker in name.lower() for marker in FX_MESH_MARKERS):
            report['counts']['excluded_fx'] += 1
            continue
        shadow_only = bool(record['surfaces']) and all(BAKE_ONLY_MATERIAL in (s['material'] or '') for s in record['surfaces'])
        report['counts']['shadow_only'] = report['counts'].get('shadow_only', 0) + shadow_only
        position = point(actor['Location'])
        basis = godot_basis(actor.get('Rotation') or (0, 0, 0), actor_scale(actor))
        # The mesh sits PrePivot off the actor's origin, turned and scaled with it
        # (common.pivot_offset), and the origin stays the pivot a matinee turns
        # it about. Stormdrain's and the Prologue's red doors stood 2.24 m in the
        # air without it.
        pre_pivot = point(actor['PrePivot']) if actor.get('PrePivot') else [0.0, 0.0, 0.0]
        turned = pivot_offset(actor)
        lo, hi = world_aabb(record, [position[k] - turned[k] for k in range(3)], basis)
        collision = 'none' if shadow_only else collision_class(actor, component, record)
        rigid = None
        if kactor:
            if not record['simple_shapes']:
                raise ExtractError('%s.%s: a rigid body with no simple collision' % (mr.label, e['name']))
            # A rigid body collides by its hulls, whatever its component asks for.
            collision = 'simple'
            rigid = rigid_body(meshes, mr, actor, component, record, basis)
        # A placement's own entry goes before its mesh's.
        actor_key = '%s.%s' % (mr.label, e['name'])
        override = next((k for k in (actor_key, name) if k in config['collision_overrides']), None)
        if override is not None:
            report.setdefault('collision_overrides_used', []).append(override)
            collision = override_collision(override, config['collision_overrides'][override], record)
            report['counts']['collision_overridden'] = report['counts'].get('collision_overridden', 0) + 1
        # What it would be with its collision switched on, for the actors
        # Kismet switches: see switch_on_collision().
        if_on = 'none'
        if collision == 'none' and not shadow_only and override is None:
            if_on = collision_class(actor, component, record, switched_on=True)
        report['collision'][collision] += 1
        # bHidden actors are designer-placed invisible collision (group
        # Dummy_Collisions): they still block, they are just never drawn.
        # A HiddenGame component is the same, set on the component instead.
        hidden = bool(actor.get('bHidden', False) or component.get('HiddenGame', False))
        # What this actor is hard-attached to: it moves with that actor. A
        # Stormdrain gate rides a Trigger_Dynamic that its Matinee raises.
        # The component's own Materials: one entry per mesh element, 0 where the
        # mesh's material stands. A third of Stormdrain's placements carry one;
        # its orange containers and green pipes are these on white meshes.
        overrides = []
        component_idx = None if foreign else ref_export(component_ref)
        if component_idx:
            for tag in mr.chain_of(component_idx)[0]:
                if tag[0] == 'Materials':
                    refs = matinee._int_array(mr, matinee._value(mr, tag))
                    overrides = [meshes.override(mr, r) if r else None for r in refs]
        # A skinned actor's Base counts without bHardAttach. [ME:CONFIRMED] the
        # Edge's helicopter is TWO actors on one spot: SkeletalMeshActor_0,
        # which the sequences animate and which is never shown, and _1, based
        # on it, which is what "End of Roof" unhides.
        # A cloth's wind and how much of its simulation is drawn belong to the
        # placement, not the mesh: every vent's strips carry their own. UDK's
        # SkeletalMeshComponent.uc: ClothWind pushes each vertex by the dot of
        # the wind and its normal; ClothBlendWeight blends the simulation over
        # the skinned pose, class default 1.0. The wind is in the COMPONENT's
        # space and is written here as it stands: [ME:CONFIRMED] seen in the
        # original, SP01a's vent strips stand out into the duct and flap. Read
        # as world space the same wind blows them back into the grille.
        cloth = {}
        if skinned and 'pinned' in record.get('cloth', {}):
            if any(component.get('ClothWind') or ()):
                cloth['wind'] = point(component['ClothWind'])
            if component.get('ClothBlendWeight', 1.0) != 1.0:
                cloth['blend'] = round(component['ClothBlendWeight'], 4)
        # The original's baked light on this placement, from its own
        # component: a delta that often carries nothing else. A mover or a
        # rigid body has none and is lit live, as in the original.
        lightmap = atlases.entry(mr, lightmaps.component_lightmap(mr, component_idx), record['vertex_count'])             if component_idx and not skinned else None
        base_idx = ref_export(actor.get('Base')) if actor.get('bHardAttach') or skinned else None
        base = '%s.%s' % (mr.label, pkg.exports[base_idx - 1]['name']) if base_idx else None
        report['counts']['hidden'] += hidden
        out.append({'name': e['name'], 'package': mr.label, 'mesh': name, '_record': record, 'position': position,
                    'basis': basis, 'collision': collision, 'soft_landing': record['soft_landing'],
                    'hidden': hidden, 'mover': pkg.class_of(e) == 'InterpActor' or skinned,
                    'base': base, 'aabb': {'min': lo, 'max': hi}}
                   | ({'pre_pivot': pre_pivot} if any(abs(c) > 1e-4 for c in pre_pivot) else {})
                   | ({'collision_if_on': if_on} if if_on != 'none' else {})
                   | ({'materials': overrides} if any(overrides) else {})
                   | ({'shadow_only': True} if shadow_only else {})
                   | ({'lightmap': lightmap} if lightmap else {})
                   | ({'cloth': cloth} if cloth else {})
                   | ({'rigid': rigid} if rigid else {})
                   | ({'runner_vision': runner_vision(actor)} if actor.get('bLOIObject') else {}))
    return out


# A ladder line is moved onto the mesh it climbs only this far, at most.
LADDER_SNAP_MAX_M = 0.5
LADDER_SNAP_SEARCH_M = 1.0
LADDER_MESH_TOKENS = ('ladder', 'pipe')


# A checkpoint belongs to the section of the floor under it, within this far
# below. A checkpoint stands on the ground it respawns the body onto; one with
# nothing under it (the Edge's "Cops", dropped on purpose) stays chapter-wide.
CHECKPOINT_FLOOR_DROP_M = 12.0
# A floor may also be this far ABOVE the checkpoint's own origin: the origin is
# the body's centre, and a checkpoint sunk into a step reads as below it.
CHECKPOINT_FLOOR_RISE_M = 1.0


def assign_checkpoint_sections(checkpoints, placements, bsp, report):
    """Give each checkpoint the section of the nearest surface straight below
    it, so its shell is the one whose geometry it stands on and can be dragged
    against. Vertical only: a section is a stretch of the route, and a
    checkpoint's floor decides which stretch it is in.

    Placements are tested by their bounds rather than their triangles. A floor
    is thin and lies under the point; a building whose bounds also contain it
    reaches far above it and is not a floor under anything.
    """
    report['checkpoint_sections'] = {}
    for c in checkpoints:
        x, y, z = c['position']
        best = None
        for p in placements:
            if p['collision'] == 'none' or p.get('hidden'):
                continue
            lo, hi = p['aabb']['min'], p['aabb']['max']
            if not (lo[0] <= x <= hi[0] and lo[2] <= z <= hi[2]):
                continue
            gap = y - hi[1]
            if gap < -CHECKPOINT_FLOOR_RISE_M or gap > CHECKPOINT_FLOOR_DROP_M:
                continue
            if best is None or gap < best[0]:
                best = (gap, p['section'], p['mesh'])
        for face in bsp:
            xs = [v[0] for v in face['vertices']]
            zs = [v[2] for v in face['vertices']]
            if not (min(xs) <= x <= max(xs) and min(zs) <= z <= max(zs)):
                continue
            gap = y - max(v[1] for v in face['vertices'])
            if gap < -CHECKPOINT_FLOOR_RISE_M or gap > CHECKPOINT_FLOOR_DROP_M:
                continue
            if best is None or gap < best[0]:
                best = (gap, face['section'], 'BSP')
        # '' is the chapter-wide layer, as section_of() spells it: a checkpoint
        # over nothing has no section's floor to be dragged against.
        c['section'] = best[1] if best else ''
        report['checkpoint_sections'][c.get('label') or c['name']] = \
            '%s (%.2f m over %s)' % (c['section'], best[0], best[2]) if best else 'nothing under it'


# ECollisionType values that stop a player; kismet_runner.gd's COLLISION_MODES
# is the same table.
BLOCKING_TYPES = ('COLLIDE_CustomDefault', 'COLLIDE_BlockAll', 'COLLIDE_BlockAllButWeapons')


def switch_on_collision(placements, graph, report):
    """A placement with no collision ONLY because its collision starts switched
    off gets its shapes after all when the chapter's Kismet switches it on:
    [ME:CONFIRMED] Stormdrain's `construction` respawn un-hides the girder's
    twin and sets it COLLIDE_BlockAll, and with no shapes to turn on the twin
    was a picture of a girder the player fell through. It starts off, as the
    original's does; the graph's actor says so for the level."""
    switched = set()
    if graph:
        for node in graph['nodes'].values():
            if node['cls'] != 'SeqAct_ChangeCollision':
                continue
            if node.get('props', {}).get('CollisionType', 'COLLIDE_CustomDefault') not in BLOCKING_TYPES:
                continue
            for var in node.get('vars', {}).get('Target', []):
                actor = graph['vars'].get(var, {}).get('actor')
                if actor:
                    switched.add(actor)
    count = 0
    for p in placements:
        if_on = p.pop('collision_if_on', None)
        actor = '%s.%s' % (streaming.package_key(p['package']), p['name'])
        if if_on and actor in switched:
            report['collision'][p['collision']] -= 1
            report['collision'][if_on] += 1
            p['collision'] = if_on
            graph['actors'][actor]['starts_off'] = True
            count += 1
    report['counts']['collision_switched_on_by_kismet'] = count


def names_of(records):
    """Either identity of a checkpoint or spawn: its own name is
    TdCheckpoint_15, its label is what the shell names the node and what a
    person reads."""
    return [r['name'] for r in records] + [r['label'] for r in records if r.get('label')]


# [ME:CONFIRMED] LOIDistance's class default, in uu: a placement that leaves it
# at 0 means this rather than "never".
LOI_DEFAULT_DISTANCE_UU = 1500.0


def runner_vision(actor):
    """An actor's Runner Vision settings, as RunnerVisionTarget's fields.
    See docs/mirrors-edge-deep-research/14-信使视觉LOI.md."""
    distance = float(actor.get('LOIDistance') or LOI_DEFAULT_DISTANCE_UU)
    return {'distance_m': round(distance / UU, 3),
            'flat_distance': bool(actor.get('LOIUse2DDistance')),
            'proximity_delay': round(float(actor.get('LOIProximityDelay') or 0.0), 3),
            'min_duration': round(float(actor.get('LOIMinDuration', 1.5)), 3)}


def snap_ladders(placements, annotations, report):
    """Move each ladder line, along its WallNormal only, onto the centre of
    the ladder or pipe mesh it runs up.

    Measured in four levels: the cooked Start/End sit 0.18-0.27 m BEHIND a
    pipe's centre and up to 0.19 m behind a ladder's, toward the wall.
    LadderMove hangs the body stand_off in FRONT of the line, so a line that
    far back puts the climber into the wall. The mesh with the most height
    in common with the line wins, not the nearest: a ladder's top piece
    curves back over the lip and its bounds sit elsewhere.
    """
    report['ladders_snapped'] = []
    for a in annotations:
        if a['kind'] != 'ladder' or 'start' not in a or 'end' not in a or 'wall' not in a:
            continue
        low, high = sorted((a['start'][1], a['end'][1]))
        mid = [(a['start'][k] + a['end'][k]) / 2 for k in range(3)]
        normal = a['wall']
        best = None
        for p in placements:
            name = p['mesh'].lower()
            if not any(t in name for t in LADDER_MESH_TOKENS):
                continue
            lo, hi = p['aabb']['min'], p['aabb']['max']
            # Upright pieces only. An elbow or a horizontal run of the same
            # pipe system can share more height with the line than the
            # straight it runs up, and its centre is nowhere near the grip:
            # a tutorial pipe was pulled 0.31 m INTO its wall that way.
            tall = hi[1] - lo[1]
            if tall < 1.0 or tall < 2.0 * max(hi[0] - lo[0], hi[2] - lo[2]):
                continue
            overlap = min(high, hi[1]) - max(low, lo[1])
            if overlap <= 0.0:
                continue
            centre = [(lo[k] + hi[k]) / 2 for k in range(3)]
            if math.hypot(centre[0] - mid[0], centre[2] - mid[2]) > LADDER_SNAP_SEARCH_M:
                continue
            if best is None or overlap > best[0]:
                best = (overlap, p['mesh'], centre)
        if best is None:
            continue
        delta = (best[2][0] - mid[0]) * normal[0] + (best[2][2] - mid[2]) * normal[2]
        if abs(delta) > LADDER_SNAP_MAX_M or abs(delta) < 0.01:
            continue
        shift = [normal[0] * delta, 0.0, normal[2] * delta]
        for key in ('start', 'end', 'middle'):
            if key in a:
                a[key] = [round(a[key][k] + shift[k], 4) for k in range(3)]
        if 'spline' in a:
            a['spline'] = [[round(v[k] + shift[k], 4) for k in range(3)] for v in a['spline']]
        report['ladders_snapped'].append('%s.%s onto %s by %+.2f m' % (a['package'], a['name'], best[1], delta))


def distance_to_box(p, lo, hi):
    return math.sqrt(sum(max(lo[k] - p[k], 0.0, p[k] - hi[k]) ** 2 for k in range(3)))


def main(config_path):
    config = pk.load_config(config_path)
    root = project_root()
    out_dir = os.path.join(root, '_local', 'me-reference', 'level-extract', config['id'])
    packages = pk.PackageSet(root, config, os.path.join(root, '_local', 'me-reference', 'level-extract', '_cache'))
    report = {'packages': packages.names, 'unstreamed': packages.unstreamed, 'unmapped': {},
              'collision': {'none': 0, 'simple': 0, 'per_poly': 0, 'slide': 0},
              'counts': {'empty_actor': 0, 'excluded_by_config': 0, 'excluded_fx': 0,
                         'excluded_by_anchor': 0, 'hidden': 0}}
    meshes = MeshTable(packages, report, material_bake.MaterialBaker(packages, int(config['texture_max_px']), report))
    atlases = lightmaps.Atlases(os.path.join(out_dir, 'lightmaps'), report)
    defaults = annotations.blocking_defaults(packages)
    placements, found_lights, bsp, matinees, end_links, emitters = [], [], [], [], [], []
    # Particle textures are baked like any material's, at the level's texture size.
    templates = particles.Templates(packages, meshes.baker)
    puppets, readers = {}, {}
    notes = {'annotations': [], 'spawns': [], 'anchors': [], 'checkpoints': []}
    # Actors named by a checkpoint's `play`: their sequence is kept even with
    # no start this module can read, because a remote event is what plays it.
    wanted_sequences = frozenset(
        actor for entry in config['checkpoint_restores'].values()
        for actor in entry.get('play', []))
    for name in packages.names:
        mr = packages.reader(name)
        glass = matinee.collect_glass(packages, mr, report)
        panes = frozenset(g['name'] for g in glass)
        placements += collect_placements(mr, meshes, config, report, atlases, panes)
        emitters += particles.collect_emitters(packages, mr, templates, report)
        collected = annotations.collect(packages, mr, defaults, report)
        once = matinee.self_disabling(mr)
        for a in collected['annotations']:
            if a['kind'] == 'pain' and a['name'] in once:
                a['once'] = True
        # What the volumes riding a mover do when touched. Read per package:
        # a Base never crosses one, so neither does the sequence behind it.
        effects = matinee.rider_effects(mr, {a['name'] for a in collected['annotations']
                                             if a.get('base')}, report)
        for a in collected['annotations']:
            if a['name'] in effects:
                a['effects'] = effects[a['name']]
        for key, values in collected.items():
            notes[key] += values
        found_lights += lights.collect_lights(mr)
        # Only a chapter that runs its Kismet has anything to play a cutscene.
        cast, plays = puppet_show.collect(packages, mr, report, SKELETAL_SCENERY) if config['split_sections'] else ({}, {})
        puppets.update(cast)
        readers[mr.label] = mr
        matinees += matinee.collect(packages, mr, report, wanted_sequences, keep_all=config['split_sections'],
                                    flight_of=lambda *where: flight_of(meshes, *where), puppet_plays=plays)
        notes['annotations'] += glass
        end_links.append((name, matinee.level_end_links(packages, mr)))
        bsp_lightmaps = lightmaps.bsp_lightmaps(mr)
        for face in lights.collect_bsp(mr):
            face['package'] = name
            # The element of a ModelComponent that owns the node carries the
            # lightmap; its coordinates are the node's own ShadowTexCoords.
            lightmap = atlases.entry(mr, bsp_lightmaps.get(face.pop('node')))
            uvs = face.pop('lightmap_uvs')
            if lightmap:
                face['lightmap'] = lightmap
                face['lightmap_uvs'] = uvs
            # Baked and described like any placement's material, so the builder
            # reads a BSP face and a per-placement override the same way.
            ref = face.pop('material_ref')
            if ref:
                face.update(meshes.override(mr, ref))
            bsp.append(face)
        print('%-36s placements so far %5d' % (name, len(placements)))

    if packages.persistent:
        end_links.append((packages.persistent, matinee.level_end_links(packages, packages.reader(packages.persistent))))
    for label, trigger in matinee.level_ends(end_links):
        notes['annotations'].append({'kind': 'level_end', 'name': trigger['name'], 'package': label,
                                     'position': trigger.get('position', [0.0, 0.0, 0.0]), 'trigger': trigger})
    report['level_ends'] = sum(1 for a in notes['annotations'] if a['kind'] == 'level_end')

    # A rider is only a rider if something actually moves what it rides. A
    # Trigger bolted to a door frame nobody animates is an ordinary trigger,
    # and an `effect` volume no sequence listens to is nothing at all: each
    # Mall train hangs some forty 0.4 m Triggers of that kind.
    driven = {actor for m in matinees for g in m['groups'] for actor in g['actors']}
    kept, dropped = [], 0
    for a in notes['annotations']:
        base = a.get('base')
        if base is None:
            kept.append(a)
        elif base not in driven:
            if a['kind'] in annotations.RIDER_ONLY_KINDS.values():
                dropped += 1
                continue
            # A volume that is what it is wherever it stands: it simply does
            # not move, so the attachment is not worth carrying.
            a.pop('base', None)
            a.pop('hard', None)
            kept.append(a)
        elif a['kind'] == 'effect' and not a.get('effects'):
            dropped += 1
        else:
            kept.append(a)
    notes['annotations'] = kept
    report['counts']['riders_dropped'] = dropped
    report['counts']['riders'] = sum(1 for a in kept if a.get('base'))

    unused = set(config['collision_overrides']) - set(report.get('collision_overrides_used', []))
    if unused:
        raise ExtractError('collision_overrides name meshes placed nowhere: %s' % sorted(unused))

    for a in notes['annotations']:
        if a.get('physical_material'):
            a['uncontrolled_slide'] = meshes._phys_flag(a['physical_material'], 'bEnableUncontrolledSlide')
            a['soft_landing'] = meshes._phys_flag(a['physical_material'], 'bEnableSoftLanding')

    if config['sections']:
        persistent = annotations.collect(packages, packages.reader(packages.persistent), defaults, {'unmapped': {}})
        prefix = packages.persistent[:-len('_p.me1')].lower() + '_'
        own = tuple(prefix + s['name'].lower() for s in config['sections'])
        # The section's own packages only: slices reach deep into the
        # neighbouring sections, and _Bac is the skyline.
        section = [p for p in placements
                   if any(p['package'].lower() == o + '.me1' or p['package'].lower().startswith(o + '_') for o in own)
                   and '_bac' not in p['package'].lower()]
        if not section:
            raise ExtractError('no non-background placements to bound the section')
        lo = [min(p['position'][k] for p in section) - SECTION_MARGIN_M for k in range(3)]
        hi = [max(p['position'][k] for p in section) + SECTION_MARGIN_M for k in range(3)]
        notes['checkpoints'] += [c for c in persistent['checkpoints']
                                 if all(lo[k] <= c['position'][k] <= hi[k] for k in range(3))]

    # What a respawn onto each named checkpoint has to put the level into.
    # Carried on the checkpoint rather than kept as a side table: the builder
    # already walks these, and a name that matches nothing is a typo worth
    # hearing about now instead of as a silent no-op in the shell.
    restores = dict(config['checkpoint_restores'])
    for c in notes['checkpoints']:
        entry = restores.pop(c.get('label', ''), None)
        if entry:
            c['restores'] = {key: list(entry.get(key, [])) for key in ('hide', 'show', 'play')}
    if restores:
        raise ExtractError('checkpoint_restores names no such checkpoint: %s' % sorted(restores))

    notes['checkpoints'].sort(key=lambda c: c.get('weight', 0))

    if config['anchor_filter']:
        radius = float(config['anchor_filter']['radius_m'])
        anchors = notes['anchors'] + [s['position'] for s in notes['spawns']] \
            + [a['position'] for a in notes['annotations']] + [c['position'] for c in notes['checkpoints']]
        kept = [p for p in placements
                if min(distance_to_box(a, p['aabb']['min'], p['aabb']['max']) for a in anchors) <= radius]
        report['counts']['excluded_by_anchor'] = len(placements) - len(kept)
        placements = kept
        emitters = [e for e in emitters
                    if min(math.dist(a, e['position']) for a in anchors) <= radius]

    if config['initial_spawn']:
        names = names_of(notes['spawns'] + notes['checkpoints'])
        if config['initial_spawn'] not in names:
            raise ExtractError('initial_spawn %r is not among %s' % (config['initial_spawn'], names))

    for spot in config['teleports']:
        if spot['to'] not in names_of(notes['checkpoints']):
            raise ExtractError('teleport destination %r is not among %s'
                               % (spot['to'], names_of(notes['checkpoints'])))

    snap_ladders(placements, notes['annotations'], report)

    # Once the placements are settled: a decal goes with the surface it lies on.
    painted = decals.Decals(packages, meshes, report, material_path)
    found_decals = [d for name in packages.names
                    for d in painted.collect(packages.reader(name), placements, atlases)]
    meshes.bakes.update(painted.bakes)

    if config['split_sections']:
        prefix = packages.persistent[:-len('p.me1')]
        names = [s['name'] for s in config['sections']]
        report['sections'] = {}
        for record in placements + found_lights + notes['annotations'] + bsp + matinees + list(puppets.values()) + emitters + found_decals:
            record['section'] = pk.section_of(record['package'], prefix, names)
            counts = report['sections'].setdefault(record['section'] or '(chapter)', {'packages': []})
            if record['package'] not in counts['packages']:
                counts['packages'].append(record['package'])
        assign_checkpoint_sections(notes['checkpoints'], placements, bsp, report)
        for record in placements:
            report['sections'][record['section'] or '(chapter)']['placements'] =                report['sections'][record['section'] or '(chapter)'].get('placements', 0) + 1

    # Only a chapter built section by section runs the original's Kismet and
    # streams: a single-scene level names the packages it wants, keeps them
    # all, and is scripted by hand.
    built_actors = {'%s.%s' % (streaming.package_key(r['package']), r['name'])
                    for r in placements + found_lights + notes['annotations']}
    # Glass is BreakableGlass's, shatter and all: see kismet.mark_useful().
    panes = {'%s.%s' % (streaming.package_key(a['package']), a['name'])
             for a in notes['annotations'] if a['kind'] == 'glass'}
    graph = kismet.collect(packages, report, built_actors, {m['name'] for m in matinees}, panes,
                           meshes.resolve, config['kismet_overrides']) \
        if config['split_sections'] else None
    if graph:
        kismet.settle_teleports(graph, matinees)
        kismet.mark_cutscenes(graph)
        report['kismet']['cutscenes'] = sorted(k for k, n in graph['nodes'].items() if n.get('cutscene'))
    records = meshes.finish_names()
    for p in placements:
        p['mesh'] = p.pop('_record')['name']
    report['mesh_variants'] = sorted(n for n in records if '@' in n)
    used = {p['mesh'] for p in placements}
    # What the level's Kismet swaps in is placed nowhere, and is used all the
    # same: the subway's tunnel changes an obstacle every lap.
    for node in (graph['nodes'].values() if graph else []):
        if '_mesh_record' in node:
            node['mesh'] = node.pop('_mesh_record')['name']
            used.add(node['mesh'])
    mesh_out = {n: r for n, r in records.items() if n in used}
    _split_painted_faces(placements, mesh_out, meshes)
    _override_uv_sets(placements, mesh_out, meshes.bakes, report)
    report['meshes'] = len(mesh_out)
    report['meshes_without_normals'] = sorted(n for n, r in mesh_out.items() if r['normals'] is None)
    report['kdop_mismatch'] = sorted(n for n, r in mesh_out.items() if r['kdop_triangles'] != r['collide_triangles'])
    report['rotors'] = {m: len(r) for m, r in rotors.split(placements, mesh_out, meshes.rotor_speeds, meshes.bakes).items()}
    report['lights'] = {}
    for light in found_lights:
        report['lights'][light['class']] = report['lights'].get(light['class'], 0) + 1
    report['annotations'] = {}
    for a in notes['annotations']:
        report['annotations'][a['kind']] = report['annotations'].get(a['kind'], 0) + 1
    report['spawns'] = len(notes['spawns'])
    report['checkpoints'] = len(notes['checkpoints'])
    report['placements'] = len(placements)
    report['bsp_polygons'] = len(bsp)
    report['emitters'] = {}
    for e in emitters:
        report['emitters'][e['template']] = report['emitters'].get(e['template'], 0) + 1

    # The persistent package's WorldInfo is the chapter's; a level without one
    # (the tutorial lists its packages by hand) takes the first that has a sun.
    look = None
    for name in ([packages.persistent] if packages.persistent else []) + packages.names:
        look = environment.collect(packages.reader(name))
        if look and look.get('sun_direction'):
            break
    # The sun the lightmaps were baked from, wherever its _Lgts package is; the
    # Convoy keeps its in the persistent package. Its direction replaces the
    # haze's approximation of it.
    for name in packages.names + ([packages.persistent] if packages.persistent else []):
        sun = environment.baked_sun(packages.reader(name))
        if sun:
            look = look or {'package': None, 'post_process': {}, 'haze': {}}
            look['sun'] = sun
            look['sun_direction'] = sun['direction']
            break
    # What a character's light environment casts its shadow from (the sun and
    # sky light it sees, not the bake's).
    if look:
        look['character_shadow'] = [light for name in packages.names
                                    for light in environment.character_shadow_lights(packages.reader(name))]
        report['character_shadow_lights'] = ['%s.%s' % (l['package'], l['name']) for l in look['character_shadow']]
    # The areas the original grades apart: inside one, its settings replace
    # the world's, the world's PC modifier still added where its own is 0.
    if look:
        world_modifier = look.pop('_modifier', None) or environment.settings_block(None, None)
        look['volumes'] = [v for name in packages.names
                           for v in environment.post_process_volumes(
                               packages, packages.reader(name), world_modifier, report)]
        report['post_process_volumes'] = len(look['volumes'])
    report['environment'] = look.get('package') if look else None
    report['sun'] = '%s.%s' % (look['sun']['package'], look['sun']['name']) if look and look.get('sun') else None

    flow = {'managed': streaming.managed(notes['checkpoints'], graph)} if graph else None
    switch_on_collision(placements, graph, report)

    os.makedirs(out_dir, exist_ok=True)
    cast = puppet_show.write_bodies(puppets, readers, os.path.join(out_dir, 'puppets'), report)
    manifest = {'puppets': cast, 'config': config, 'streaming': flow, 'environment': look, 'placements': placements, 'bsp': bsp, 'lights': found_lights,
                'emitters': emitters, 'decals': found_decals,
                'annotations': notes['annotations'], 'spawns': notes['spawns'],
                'checkpoints': notes['checkpoints'], 'matinees': matinees, 'report': report}
    with open(os.path.join(out_dir, 'manifest.json'), 'w', encoding='utf-8') as fh:
        json.dump(manifest, fh, ensure_ascii=False, separators=(',', ':'))
    # Its own file: a chapter's graph is thousands of nodes, and nothing that
    # reads the manifest for geometry wants to parse them.
    kismet_path = os.path.join(out_dir, 'kismet.json')
    if graph:
        with open(kismet_path, 'w', encoding='utf-8') as fh:
            json.dump(graph, fh, ensure_ascii=False, separators=(',', ':'))
    elif os.path.exists(kismet_path):
        os.remove(kismet_path)
    with open(os.path.join(out_dir, 'meshes.json'), 'w', encoding='utf-8') as fh:
        json.dump(mesh_out, fh, ensure_ascii=False, separators=(',', ':'))
    # The templates the emitters draw, and the textures their materials sample.
    used_systems = {e['template'] for e in emitters}
    with open(os.path.join(out_dir, 'particles.json'), 'w', encoding='utf-8') as fh:
        json.dump({'systems': {n: s for n, s in templates.systems.items() if n in used_systems},
                   'textures': templates.textures_of(used_systems)}, fh, ensure_ascii=False, separators=(',', ':'))
    used_materials = {s['material'] for r in mesh_out.values() for s in r['surfaces']}
    used_materials |= {o[k] for p in placements for o in p.get('materials', []) if o
                       for k in ('material', 'face_material') if k in o}
    used_materials |= {f['material'] for f in bsp if f.get('material')}
    used_materials |= {d['material'] for d in found_decals}
    with open(os.path.join(out_dir, 'materials.json'), 'w', encoding='utf-8') as fh:
        baked = {n: b for n, b in meshes.bakes.items() if b and n in used_materials}
        # Beside the materials, no material's name: the cube maps they reflect, each once.
        cubes = meshes.baker.cubes({b['cube']['name'] for b in baked.values() if 'cube' in b})
        json.dump(baked | {material_bake.CUBES_KEY: cubes}, fh, separators=(',', ':'))
    print(json.dumps(report, ensure_ascii=False, indent=1))
    print('-> %s' % out_dir)


def _split_painted_faces(placements, mesh_out, meshes):
    """Divides a surface drawn by a material that paints by the place in a UV set
    its textures are not on (MaterialBaker.value_set) into the two colours it
    paints, each with a bake of its own.

    The second surface keeps the slot and carries `face`: an override of the
    slot draws it with `face_material`. Any other override draws both alike.
    """
    split = {}
    for placement in placements:
        record = mesh_out.get(placement['mesh'])
        for slot, override in enumerate(placement.get('materials') or []) if record else []:
            if override and override['material'] in meshes.painted:
                split.setdefault((placement['mesh'], slot), []).append(override)
    for (mesh, slot), overrides in sorted(split.items()):
        record = mesh_out[mesh]
        reader, idx, uv_set = meshes.painted[overrides[0]['material']]
        if uv_set >= len(record['uvs']):
            continue
        uvs = np.frombuffer(base64.b64decode(record['uvs'][uv_set]), '<f4').reshape(-1, 2)
        vertices = np.frombuffer(base64.b64decode(record['vertices']), '<f4').reshape(-1, 3)
        for surface in [s for s in record['surfaces'] if s['slot'] == slot]:
            faces = np.frombuffer(base64.b64decode(surface['indices']), '<u2').reshape(-1, 3)
            corners = vertices[faces]
            area = np.linalg.norm(np.cross(corners[:, 1] - corners[:, 0], corners[:, 2] - corners[:, 0]), axis=1)
            places = uvs[faces].mean(axis=1)
            colours = meshes.baker.face_colours(reader, idx, places)
            first = int(area.argmax())
            apart = np.abs(colours - colours[first]).max(axis=1)
            second = int((area * (apart > 0.05)).argmax())
            if apart[second] <= 0.05:
                continue
            # Two sides of one door have the same area: the brighter is the plain one.
            if colours[second].sum() > colours[first].sum():
                first, second = second, first
            is_face = np.abs(colours - colours[second]).sum(1) < np.abs(colours - colours[first]).sum(1)
            for override in overrides:
                name = override['material']
                override['face_material'] = name + '#face'
                painted = meshes.painted[name][:2]
                meshes.bakes[name] = meshes.baker.bake(*painted, at=tuple(map(float, places[first])))
                meshes.bakes[name + '#face'] = meshes.baker.bake(*painted, at=tuple(map(float, places[second])))
            other = dict(surface, face=True)
            for part, which in ((surface, ~is_face), (other, is_face)):
                part['indices'] = base64.b64encode(faces[which].astype('<u2').tobytes()).decode('ascii')
            record['surfaces'].insert(record['surfaces'].index(surface) + 1, other)


def _override_uv_sets(placements, mesh_out, bakes, report):
    """The UV set each surface needs once the level's material overrides are
    taken into account.

    A surface's set comes from the material that DRAWS it, which on an
    overridden slot is the override, not the element's own material. The
    billboards' ad elements carry M_TestAd_01, a 4x4 placeholder sampling set
    0, while every ad painted over it wants set 1. Built on the placeholder's
    set, an ad reads the lightmap patch and shows one stretched corner of
    itself.

    One mesh in the library serves every placement of it, so a slot that two
    overrides want on different sets cannot be satisfied; it keeps the
    element's own set and is reported.
    """
    wanted = {}
    for placement in placements:
        record = mesh_out.get(placement['mesh'])
        if record is None:
            continue
        for slot, override in enumerate(placement.get('materials') or []):
            bake = bakes.get(override['material']) if override else None
            if not bake:
                continue
            for i, surface in enumerate(record['surfaces']):
                if surface['slot'] == slot:
                    wanted.setdefault((placement['mesh'], i), set()).add(bake['uv_set'])
    clash = []
    for (name, i), sets in sorted(wanted.items()):
        if len(sets) == 1:
            mesh_out[name]['surfaces'][i]['override_uv_set'] = sets.pop()
        else:
            clash.append('%s surface %d: %s' % (name, i, sorted(sets)))
    report['uv_set_clashes'] = clash


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(2)
    try:
        main(sys.argv[1])
    except ExtractError as error:
        print('EXTRACT FAILED: %s' % error)
        sys.exit(1)
