"""Which way a material's texture runs: its fastest Panner.

A module of its own because materials.py's source is part of every bake's cache
key, and nothing here changes a bake.
"""
import struct

# Under this it is dust drifting in a light cone, not water.
SLOWEST = 0.09


def flow_of(mr, root, chain_of, link_of):
    """[u, v] in texture lengths a second, as the original adds them to the
    coordinate, or None where nothing the eye sees runs."""
    fastest, seen = None, set()

    def walk(idx):
        nonlocal fastest
        if idx in seen:
            return
        seen.add(idx)
        cls = mr.pkg.class_of(mr.pkg.exports[idx - 1])
        speed = [0.0, 0.0]
        for (name, kind, _extra, at, size, _arr) in chain_of(mr, idx):
            if idx == root and name not in ('DiffuseColor', 'EmissiveColor', 'Opacity', 'OpacityMask'):
                continue
            if kind == 'FloatProperty' and name in ('SpeedX', 'SpeedY'):
                speed[name == 'SpeedY'] = round(struct.unpack_from('<f', mr.d, at)[0], 4)
            elif kind == 'StructProperty':
                linked = link_of(mr, at, size)['expr']
                if linked > 0:
                    walk(linked)
        if cls == 'MaterialExpressionPanner' and max(map(abs, speed)) >= SLOWEST:
            if fastest is None or max(map(abs, speed)) > max(map(abs, fastest)):
                fastest = speed

    walk(root)
    return fastest
