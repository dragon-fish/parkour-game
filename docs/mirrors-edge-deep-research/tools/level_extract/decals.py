"""The original's placed decals (DecalActor): the geometry it drew for each,
read from the package.

A DecalComponent ends, after its tagged properties, in its StaticReceivers: per
surface the decal falls on, the polygons cut out of that surface.

  Component     i32, the receiving StaticMeshComponent or ModelComponent
  Vertices      i32 stride 52, i32 count, each: position 3f, TangentX and
                TangentZ as packed normals, the decal's own UV 2f, the
                receiver's lightmap coordinate 2f, a 2x2 normal transform
  Indices       i32 stride 2, i32 count, u16 each
  NumTriangles  i32
  LightMap      an FLightMapRef, written only on a vertex-lit receiver

Every DecalComponent of the game reads to its last byte this way. Two frames:
on a static mesh, position and tangents are in the RECEIVER's space; on the BSP
the position is in the DECAL's, (-HitNormal, HitTangent, HitBinormal) at its
Location, and the tangents are the world's. DO NOT build that second frame from
Orientation: it misses the roll, and half the BSP decals land off their wall.

The UVs are final, tiling and offset included. A decal without StaticReceivers
has no geometry in the package and is left out: nearly all of them lie on a
surface of another package, which cooking could not refer to.
"""
import base64
import hashlib
import math
import os

import numpy as np

import lightmaps
import lights
import materials
import packages as pk
from common import UU, ExtractError, actor_scale, godot_basis, pivot_offset, point
from static_mesh import godot_tangent

VERTEX_SIZE = 52
# A decal multiplies by, or shows, more than 1: white paint is a modulate decal
# of 2 to 5. The image is stored divided by its `level`, at most this. One
# server room label asks for 100, which 8 bits a channel cannot divide by.
MAX_LEVEL = 8.0
# A modulate image this near to 1 everywhere, or a coverage this near to 0,
# draws nothing: burn marks and explosions wait for a script to turn them up.
NOTHING = 0.004
# How far a decal's corner may lie off the BSP polygon that receives it, metres.
FACE_SLACK_M = 0.02

_SOURCE_HASH = hashlib.sha1(open(__file__, 'rb').read()).hexdigest()[:12]


class DecalBaker(materials.MaterialBaker):
    """Bakes a DecalMaterial, a Material under another class name. The bake
    gains `level`, what the image is multiplied by, and `blank` where it draws
    nothing."""

    def _cache_path(self, mr, idx, at=None):
        path = super()._cache_path(mr, idx, at)
        name = 'decal:%s:%s' % (_SOURCE_HASH, os.path.basename(path))
        return os.path.join(os.path.dirname(path), hashlib.sha1(name.encode('utf-8')).hexdigest() + '.json')

    def _collect_params(self, mr, idx, params, baker=None, depth=0):
        if mr.pkg.class_of(mr.pkg.exports[idx - 1]) == 'DecalMaterial':
            return mr, idx
        return super()._collect_params(mr, idx, params, baker, depth)

    def _bake(self, mr, idx):
        params = {}
        reader, root = self._collect_params(mr, idx, params)
        if not reader:
            return None
        props = reader.props(root)[0] or {}
        blend = props.get('BlendMode', 'BLEND_Opaque')
        baked = super()._bake(mr, idx)
        ev = materials.Evaluator(self, reader, params)
        ins = ev.inputs(root)
        # The painted lines are lit materials with nothing for a light to fall
        # on: one emissive colour, up to 2, flat in the dark as in the sun.
        unlit = props.get('LightingModel') == 'MLM_Unlit' or 'DiffuseColor' not in ins
        link = ins.get('EmissiveColor' if unlit else 'DiffuseColor')
        # An unconnected emissive is black: the Boat's stencilled lettering.
        color = ev.value(link, np.zeros(3))
        alpha = ev.value(ins.get('Opacity'), np.ones(1))[..., :1] if blend != 'BLEND_Masked' else np.ones(1)
        color = color[..., :3] if color.shape[-1] >= 3 else np.repeat(color[..., :1], 3, -1)
        if baked is None:
            baked = {'uv_set': 0, 'tiling': [1.0, 1.0]}
        if unlit and len({c for _, c in ev.coords}) <= 1:
            shape = ev.shape or (4, 4)
            color = np.broadcast_to(color, shape + (3,)) if color.ndim == 1 else materials.resize(color, shape)
            alpha = np.broadcast_to(alpha, shape + (1,)) if alpha.ndim == 1 else materials.resize(alpha, shape)
            level = image_level(float(color.max()))
            rgba = np.concatenate([materials.to_srgb(color / level), np.clip(alpha, 0.0, 1.0)], -1)
            baked.update(width=shape[1], height=shape[0], png=materials.png_base64(rgba), level=level)
            baked['unlit'] = True
            baked.pop('emissive_png', None)
            baked['blank'] = draws_nothing(blend, color, np.clip(alpha, 0.0, 1.0))
        elif not unlit and 'diffuse_png' not in baked:
            # materials.within_white took this much out of it.
            baked['level'] = max(1.0, float(np.percentile(color, 99.5)))
        if 'png' not in baked:
            return None
        return baked


def image_level(brightest):
    """What to divide a colour by so that it fits an 8-bit sRGB image and a 1 in
    it comes back as exactly 1: a modulate decal is 1 all round its picture,
    and half a percent off shows as a rectangle on a plain wall."""
    if brightest <= 1.0:
        return 1.0
    code = math.floor(float(materials.to_srgb(np.array(1.0 / min(brightest, MAX_LEVEL)))) * 255.0)
    return 1.0 / float(materials.to_linear(np.array(code / 255.0)))


def draws_nothing(blend, color, alpha):
    if blend == 'BLEND_Modulate':
        return bool(np.abs(color - 1.0).max() <= NOTHING)
    if blend == 'BLEND_Additive':
        return bool((color * alpha).max() <= NOTHING)
    return blend == 'BLEND_Translucent' and bool(alpha.max() <= NOTHING)


def parse_receivers(data, start, end, where):
    """[{'component', 'vertices' (raw bytes), 'indices', 'lightmap'}]."""
    cur = lightmaps.Cursor(data, start, end, where)
    out = []
    for _ in range(cur.count(65536)):
        component, stride, count = cur.take('3i')
        if stride != VERTEX_SIZE or count < 0 or cur.p + stride * count > end:
            raise ExtractError('%s: %d decal vertices of %d bytes' % (where, count, stride))
        vertices = data[cur.p:cur.p + stride * count]
        cur.p += stride * count
        size, index_count = cur.take('2i')
        if size != 2 or index_count < 0:
            raise ExtractError('%s: %d decal indices of %d bytes' % (where, index_count, size))
        indices = cur.take('%dH' % index_count)
        triangles = cur.i32()
        if triangles * 3 != index_count or (indices and max(indices) >= count):
            raise ExtractError('%s: decal index buffer out of range' % where)
        out.append({'component': component, 'vertices': vertices, 'indices': indices,
                    'lightmap': lightmaps.read_lightmap_ref(cur)})
    if cur.p != end:
        raise ExtractError('%s: %d bytes after the receivers' % (where, end - cur.p))
    return out


def unpack(raw):
    """Raw vertices in Godot axes: positions (metres), normals, tangents (x, y,
    z, w), UVs and lightmap coordinates."""
    count = len(raw) // VERTEX_SIZE
    floats = np.frombuffer(raw, '<f4').reshape(count, 13)
    packed = np.frombuffer(raw, 'u1').reshape(count, VERTEX_SIZE)
    normals = packed[:, 16:19] / 127.5 - 1.0
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-6)
    tangents = np.array([godot_tangent(bytes(row[12:20])) for row in packed]).reshape(count, 4)
    return floats[:, [0, 2, 1]] / UU, normals[:, [0, 2, 1]], tangents, floats[:, 5:7], floats[:, 7:9]


def decal_frame(props):
    """(origin, 3x3 rows) taking a BSP receiver's positions to the world."""
    rows = [[-c for c in props['HitNormal']], props['HitTangent'], props['HitBinormal']]
    ue = np.array(rows, dtype=float)
    # Rows and columns both go through the axis map.
    return np.array(props.get('Location') or (0.0, 0.0, 0.0), dtype=float)[[0, 2, 1]] / UU, ue[[0, 2, 1]][:, [0, 2, 1]]


def facing(positions, normals, indices):
    """Triangles wound for Godot (clockwise seen from the front), the front
    being the side their vertices' normals point to."""
    tri = np.array(indices, dtype=np.int64).reshape(-1, 3)
    a, b, c = (positions[tri[:, k]] for k in range(3))
    away = (np.cross(b - a, c - a) * normals[tri].sum(axis=1)).sum(axis=1) > 0.0
    tri[away] = tri[away][:, [0, 2, 1]]
    return tri


class BspFaces:
    """The polygons of a package's BSP, to find which lightmap a decal's
    triangle lies in: a receiver is a whole ModelComponent, a lightmap one of
    its elements'."""

    def __init__(self, mr):
        self.lightmaps = lightmaps.bsp_lightmaps(mr)
        self.faces = lights.collect_bsp(mr)
        self.origin = np.array([f['vertices'][0] for f in self.faces])
        self.normal = np.array([f['normal'] for f in self.faces], dtype=float)
        self.low = np.array([np.min(f['vertices'], axis=0) for f in self.faces]) - FACE_SLACK_M
        self.high = np.array([np.max(f['vertices'], axis=0) for f in self.faces]) + FACE_SLACK_M

    def lightmap_at(self, corners, normal):
        """The lightmap under a triangle, None where no polygon holds it."""
        off = np.abs(((corners[:, None] - self.origin[None]) * self.normal[None]).sum(-1)).max(axis=0)
        middle = corners.mean(axis=0)
        holds = ((middle >= self.low) & (middle <= self.high)).all(axis=1) & (self.normal @ normal > 0.9)
        off = np.where(holds, off, np.inf)
        best = int(off.argmin())
        return self.lightmaps.get(self.faces[best]['node']) if off[best] < FACE_SLACK_M else None


def nearest_samples(samples, mesh_vertices, vertices):
    """A receiver's vertex lightmap at a decal's corners, from the mesh vertex
    nearest to each: raw FColor triples."""
    source = np.frombuffer(samples, 'u1').reshape(len(mesh_vertices), -1)
    apart = ((vertices[:, None] - mesh_vertices[None]) ** 2).sum(-1)
    return source[apart.argmin(axis=1)].tobytes()


class Decals:
    def __init__(self, packages, meshes, report, material_path):
        self.packages, self.meshes, self.material_path = packages, meshes, material_path
        self.baker = DecalBaker(packages, meshes.baker.max_px, {})
        self.bakes = {}
        self.counts = report.setdefault('decals', {'read': 0, 'drawn': 0})

    def _count(self, key, n=1):
        self.counts[key] = self.counts.get(key, 0) + n

    def collect(self, mr, placements, atlases):
        """The package's decals. `placements` are the ones the level builds: a
        decal on anything else would hang in the air."""
        pkg, out, bsp = mr.pkg, [], None
        built = {p['name']: p for p in placements if p['package'] == mr.label}
        for idx, export in enumerate(pkg.exports, 1):
            outer = export['outer_idx']
            # Not the ones a TdPhysicalMaterialDecals holds: bullet holes.
            if pkg.class_of(export) != 'DecalComponent' or outer <= 0 \
                    or pkg.class_of(pkg.exports[outer - 1]) != 'DecalActor':
                continue
            self._count('read')
            actor = pk.resolved_props(self.packages, mr, outer)[0]
            props = pk.resolved_props(self.packages, mr, idx)[0]
            name = pkg.exports[outer - 1]['name']
            where = '%s.%s' % (mr.label, name)
            if actor.get('bHidden') or props.get('HiddenGame'):
                self._count('hidden')
                continue
            start = mr.props(idx)[1]
            receivers = parse_receivers(mr.d, start, export['offset'] + export['size'], where) if start else []
            if not any(r['indices'] for r in receivers):
                self._count('no geometry in the package')
                continue
            entry = self._material(mr, props, where)
            if entry is None:
                continue
            parts = []
            for receiver in receivers:
                if not receiver['indices']:
                    continue
                if pkg.class_of(pkg.exports[receiver['component'] - 1]) == 'ModelComponent':
                    if bsp is None and not entry['unlit']:
                        bsp = BspFaces(mr)
                    parts += self._on_bsp(mr, props, receiver, None if entry['unlit'] else bsp, atlases)
                else:
                    parts += self._on_mesh(mr, receiver, built, entry['unlit'], atlases)
            if not parts:
                self._count('on nothing the level draws')
                continue
            self._count('drawn')
            self._count('drawn ' + entry['blend'])
            out.append({'name': name, 'package': mr.label, 'position': point(props.get('Location') or (0.0, 0.0, 0.0)),
                        'sort': int(props.get('SortOrder', 0)), 'parts': parts} | entry)
        return out

    def _material(self, mr, props, where):
        ref = props.get('DecalMaterial')
        reader = mr
        if isinstance(ref, tuple) and len(ref) == 3:
            reader, ref = ref[1], ('obj', ref[2])
        index = ref[1] if isinstance(ref, tuple) else 0
        rr, ri = self.baker.resolve(reader, index) if index else (None, None)
        if rr is None:
            self._count('no material')
            return None
        name = self.material_path(rr, ri)
        if name not in self.bakes:
            self.bakes[name] = self.baker.bake(rr, ri)
        if self.bakes[name] is None:
            raise ExtractError('%s: decal material %s does not bake' % (where, name))
        if self.bakes[name].get('blank'):
            self._count('material draws nothing')
            return None
        look = self.meshes._material(reader, index)
        return {'material': name} | {k: look[k] for k in ('blend', 'nondirectional', 'two_sided')} \
            | {'unlit': look['unlit'] or self.bakes[name].get('unlit', False)}

    def _on_bsp(self, mr, props, receiver, bsp, atlases):
        positions, normals, tangents, uvs, uv2 = unpack(receiver['vertices'])
        origin, frame = decal_frame(props)
        positions = positions @ frame + origin
        tri = facing(positions, normals, receiver['indices'])
        if bsp is None:
            return [part(positions, normals, tangents, uvs, uv2, tri)]
        by_light = {}
        for t in tri:
            ref = bsp.lightmap_at(positions[t], normals[t[0]])
            by_light.setdefault(id(ref), (ref, []))[1].append(t)
        return [part(positions, normals, tangents, uvs, uv2, np.array(ts), self._lightmap(atlases, mr, ref))
                for ref, ts in by_light.values()]

    def _on_mesh(self, mr, receiver, built, unlit, atlases):
        pkg = mr.pkg
        actor_idx = pkg.exports[receiver['component'] - 1]['outer_idx']
        placement = built.get(pkg.exports[actor_idx - 1]['name'])
        if pkg.class_of(pkg.exports[actor_idx - 1]) != 'StaticMeshActor':
            self._count('receivers left out: a mover')
            return []
        if placement is None or placement['hidden'] or placement.get('shadow_only'):
            self._count('receivers left out: not drawn')
            return []
        actor = pk.resolved_props(self.packages, mr, actor_idx)[0]
        local, normals, tangents, uvs, uv2 = unpack(receiver['vertices'])
        basis = np.array(godot_basis(actor.get('Rotation') or (0, 0, 0), actor_scale(actor)))
        positions = local @ basis + np.array(point(actor.get('Location') or (0, 0, 0))) - np.array(pivot_offset(actor))
        normals = normals @ np.linalg.inv(basis).T
        normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
        along = tangents[:, :3] @ basis
        along /= np.maximum(np.linalg.norm(along, axis=1, keepdims=True), 1e-9)
        tangents = np.concatenate([along, tangents[:, 3:] * math.copysign(1.0, np.linalg.det(basis))], axis=1)
        tri = facing(positions, normals, receiver['indices'])
        lightmap = None
        if not unlit:
            ref = lightmaps.component_lightmap(mr, receiver['component'])
            if ref and ref['kind'] == lightmaps.VERTEX:
                lightmap = self._vertex_lightmap(mr, receiver, ref, placement, local)
            else:
                lightmap = self._lightmap(atlases, mr, ref)
        return [part(positions, normals, tangents, uvs, uv2, tri, lightmap)]

    def _vertex_lightmap(self, mr, receiver, ref, placement, local):
        own = receiver['lightmap']
        if own['kind'] == lightmaps.VERTEX:
            at = own['samples']
            samples, scales = mr.d[at['start']:at['start'] + at['size']], own['scales']
        else:
            at = ref['samples']
            mesh = np.frombuffer(base64.b64decode(placement['_record']['vertices']), '<f4').reshape(-1, 3)
            samples = nearest_samples(mr.d[at['start']:at['start'] + at['size']], mesh, local)
            scales = ref['scales']
        return {'kind': 'vertex', 'scales': [[round(c, 6) for c in s] for s in scales],
                'samples': lightmaps.vertex_samples_rgb(samples)}

    def _lightmap(self, atlases, mr, ref):
        if ref is None or ref['kind'] == lightmaps.NONE:
            self._count('lit parts without a lightmap')
            return None
        return atlases.entry(mr, ref)


def part(positions, normals, tangents, uvs, uv2, triangles, lightmap=None):
    out = {'vertices': _b64('<f4', positions), 'normals': _b64('<f4', normals), 'tangents': _b64('<f4', tangents),
           'uvs': _b64('<f4', uvs), 'uv2': _b64('<f4', uv2), 'indices': _b64('<u2', triangles)}
    return out | ({'lightmap': lightmap} if lightmap else {})


def _b64(kind, values):
    return base64.b64encode(np.asarray(values).astype(kind).tobytes()).decode('ascii')
