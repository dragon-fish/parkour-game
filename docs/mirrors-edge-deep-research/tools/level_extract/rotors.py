"""The blurred discs a helicopter's rotors are drawn as, split off to turn.

[ME:CONFIRMED] what turns a helicopter's main rotor in the original is its
MATERIAL: M_UH_60_RotorBlur and M_Helicopter_RotorBlur sample the disc's
picture through a MaterialExpressionRotator (Speed 2 and 3), and no
AnimSequence of the Blackhawk moves a rotor bone. The static helicopters wear
the same two materials, so the discs are found by material and not by bone.
DO NOT turn the hub and its stubs with them: the original's stand still.

The Edge's news helicopter also has its TAIL disc's bone turned, by some of its
sequences; that part is not carried over, only the material's own turn is.

A disc is two quads back to back, and the point and axis it turns about are
read off its UVs: the picture turns about (0.5, 0.5) of them.
"""
import base64
import struct

import numpy as np

from common import ExtractError

# Other materials turn their texture too (fans, clocks, smoke); these are the
# ones that are rotors.
ROTOR_MATERIAL = 'RotorBlur'
# UMaterialExpressionRotator's class default, for one that writes no Speed.
DEFAULT_SPEED = 0.25
# Quads whose hubs are nearer than this are the two faces of one disc.
SAME_HUB_M = 0.2


def speed_of(mr, root, chain_of, link_of):
    """Radians a second the material `root` turns its picture by, or None."""
    seen, todo = set(), [root]
    while todo:
        idx = todo.pop()
        if idx in seen:
            continue
        seen.add(idx)
        chain = chain_of(mr, idx)
        if mr.pkg.class_of(mr.pkg.exports[idx - 1]) == 'MaterialExpressionRotator':
            return next((round(struct.unpack_from('<f', mr.d, tag[3])[0], 4) for tag in chain if tag[0] == 'Speed'),
                        DEFAULT_SPEED)
        for (name, kind, _extra, at, size, _arr) in chain:
            if kind == 'StructProperty' and (idx != root or name in ('EmissiveColor', 'Opacity')):
                linked = link_of(mr, at, size)['expr']
                if linked > 0:
                    todo.append(linked)
    return None


def _decode(encoded, kind, width):
    return np.frombuffer(base64.b64decode(encoded), kind).reshape(-1, width)


def _encode(array, kind):
    return base64.b64encode(np.ascontiguousarray(array).astype(kind).tobytes()).decode('ascii')


def _hub_and_axis(corners, uvs):
    """Where the picture's middle lies on a triangle's plane, and the axis that
    carries +U towards +V by a right-handed turn."""
    du_dv = np.linalg.solve(np.array([uvs[1] - uvs[0], uvs[2] - uvs[0]], dtype=float),
                            np.array([corners[1] - corners[0], corners[2] - corners[0]], dtype=float))
    axis = np.cross(du_dv[0], du_dv[1])
    return corners[0] + (np.array([0.5, 0.5]) - uvs[0]) @ du_dv, axis / np.linalg.norm(axis)


def discs(record, surface, uv_set):
    """[{hub, axis, faces}] of a rotor surface, widest first."""
    vertices = _decode(record['vertices'], '<f4', 3)
    uvs = _decode(record['uvs'][uv_set], '<f4', 2)
    out = []
    for face in _decode(surface['indices'], '<u2', 3):
        hub, axis = _hub_and_axis(vertices[face], uvs[face])
        disc = next((d for d in out if np.linalg.norm(d['hub'] - hub) < SAME_HUB_M), None)
        if disc is None:
            disc = {'hub': hub, 'axis': axis, 'faces': []}
            out.append(disc)
        elif disc['axis'] @ axis < 0.99:
            # Its two faces would turn against each other: one node cannot.
            raise ExtractError('%s: the faces of a rotor disc turn opposite ways' % record['name'])
        disc['faces'].append(face)
    return sorted(out, key=lambda d: -np.ptp(vertices[np.array(d['faces']).ravel()], axis=0).max())


def _part(record, surface, disc, name):
    """The disc as a mesh of its own, its hub at the origin."""
    faces = np.array(disc['faces'])
    kept, indices = np.unique(faces, return_inverse=True)
    vertices = _decode(record['vertices'], '<f4', 3)[kept] - disc['hub']
    lo, hi = vertices.min(axis=0), vertices.max(axis=0)
    part = {'name': name, 'source': record['source'],
            'vertices': _encode(vertices, '<f4'),
            'normals': _encode(_decode(record['normals'], '<f4', 3)[kept], '<f4') if record['normals'] else None,
            'uvs': [_encode(_decode(channel, '<f4', 2)[kept], '<f4') for channel in record['uvs']],
            'vertex_count': len(kept), 'triangle_count': len(faces),
            'bounds': {'origin': [float(c) for c in (lo + hi) * 0.5], 'extent': [float(c) for c in (hi - lo) * 0.5]},
            'surfaces': [dict(surface, collide=False, indices=_encode(indices.reshape(-1), '<u2'))],
            'simple_shapes': [], 'soft_landing': False}
    return part


def split(placements, mesh_out, speeds, bakes):
    """Adds each rotor disc to `mesh_out` as its own mesh and, to every
    placement of a mesh that has any, `rotors`: {slot, mesh, hub, axis, speed}.

    The helicopter's own mesh is left whole. The library is shared by every
    chapter, and one built from an older extract still draws its discs from
    it; whoever places the discs hides that surface on the placement."""
    of_mesh = {}
    for name in sorted({p['mesh'] for p in placements}):
        record = mesh_out[name]
        for surface in record['surfaces']:
            speed = speeds.get(surface['material'])
            if not speed:
                continue
            bake = bakes.get(surface['material']) or {}
            for disc in discs(record, surface, bake.get('uv_set', 0)):
                rotors = of_mesh.setdefault(name, [])
                part = _part(record, surface, disc, '%s@Rotor%d' % (name, len(rotors)))
                mesh_out[part['name']] = part
                rotors.append({'slot': surface['slot'], 'mesh': part['name'],
                               'hub': [round(float(c), 5) for c in disc['hub']],
                               'axis': [round(float(c), 5) for c in disc['axis']],
                               # [ME:INFERRED] UE3's Rotator turns the
                               # COORDINATE from U to V, so the picture the
                               # other way.
                               'speed': -speed})
    for p in placements:
        # An override that draws nothing is a helicopter parked without its
        # blur: the Subway's, whose solid blades are an actor of their own.
        overrides = p.get('materials') or []
        rotors = [r for r in of_mesh.get(p['mesh'], [])
                  if not (r['slot'] < len(overrides) and (overrides[r['slot']] or {}).get('invisible'))]
        if rotors:
            p['rotors'] = rotors
    return of_mesh
