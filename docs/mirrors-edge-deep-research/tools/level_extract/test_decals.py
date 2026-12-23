"""Checks for the decal extract.

    uv run --no-project --python 3.12 --with numpy --with lzallright \\
        -m unittest test_decals      (from this directory)

The bytes are built by hand and need no game assets.
"""
import struct
import unittest

import numpy as np

import decals as D
import lightmaps as L
from common import ExtractError, godot_basis
from test_lightmaps import vertex_ref


def vertex(position, normal=(0, 0, 1), uv=(0.0, 0.0), uv2=(0.0, 0.0)):
    packed = bytes(round((c + 1.0) * 127.5) for c in (1, 0, 0)) + b'\x80' \
        + bytes(round((c + 1.0) * 127.5) for c in normal) + b'\xff'
    return struct.pack('<3f', *position) + packed + struct.pack('<8f', *uv, *uv2, 1, 0, 0, 1)


def receiver(component, vertices, indices, lightmap=struct.pack('<i', L.NONE)):
    return struct.pack('<3i', component, D.VERTEX_SIZE, len(vertices)) + b''.join(vertices) \
        + struct.pack('<2i', 2, len(indices)) + struct.pack('<%dH' % len(indices), *indices) \
        + struct.pack('<i', len(indices) // 3) + lightmap


TRIANGLE = [vertex((0, 0, 0)), vertex((100, 0, 0)), vertex((0, 100, 0))]


class ReceiverTests(unittest.TestCase):
    def parse(self, *receivers, tail=b''):
        data = struct.pack('<i', len(receivers)) + b''.join(receivers) + tail
        return D.parse_receivers(data, 0, len(data), 'test')

    def test_reads_every_receiver_to_the_end(self):
        out = self.parse(receiver(7, [], []), receiver(9, TRIANGLE, [0, 1, 2], vertex_ref(3)))
        self.assertEqual([r['component'] for r in out], [7, 9])
        self.assertEqual(out[1]['indices'], (0, 1, 2))
        self.assertEqual(out[1]['lightmap']['samples']['count'], 3)

    def test_refuses_what_it_did_not_understand(self):
        with self.assertRaises(ExtractError):
            self.parse(receiver(7, TRIANGLE, [0, 1, 2]), tail=b'\0\0\0\0')
        with self.assertRaises(ExtractError):
            self.parse(receiver(7, TRIANGLE, [0, 1, 3]))


class FrameTests(unittest.TestCase):
    def test_a_bsp_receiver_stands_in_the_decals_frame(self):
        # On a wall facing -X, rolled a quarter turn: 30 uu along the projection,
        # 10 along the tangent (up), 20 along the binormal.
        origin, frame = D.decal_frame({'Location': (100.0, 200.0, 300.0), 'HitNormal': (-1.0, 0.0, 0.0),
                                       'HitTangent': (0.0, 0.0, 1.0), 'HitBinormal': (0.0, 1.0, 0.0)})
        positions = D.unpack(vertex((30, 10, 20)))[0]
        np.testing.assert_allclose((positions @ frame + origin)[0], (1.3, 3.1, 2.2), atol=1e-6)

    def test_faces_turn_to_their_normals_whatever_way_they_are_wound(self):
        positions, normals, *_ = D.unpack(b''.join(TRIANGLE))
        for indices in ((0, 1, 2), (0, 2, 1)):
            a, b, c = positions[D.facing(positions, normals, indices)[0]]
            # Godot's front is the clockwise side.
            self.assertLess(np.cross(b - a, c - a) @ normals[0], 0.0)

    def test_a_basis_is_applied_as_columns(self):
        # Yaw a quarter turn: UE +X goes to +Y, Godot's X to Z.
        basis = np.array(godot_basis((0, 16384, 0), (2.0, 1.0, 1.0)))
        np.testing.assert_allclose(np.array([1.0, 0.0, 0.0]) @ basis, (0.0, 0.0, 2.0), atol=1e-6)


class ImageTests(unittest.TestCase):
    def test_white_stays_exactly_white_at_any_level(self):
        for brightest in (1.2, 2.0, 3.0, 5.0, 100.0):
            level = D.image_level(brightest)
            stored = np.round(D.materials.to_srgb(np.array(1.0 / level)) * 255.0) / 255.0
            self.assertAlmostEqual(float(D.materials.to_linear(stored)) * level, 1.0, places=6)
            self.assertGreaterEqual(level, min(brightest, D.MAX_LEVEL))

    def test_what_draws_nothing_depends_on_the_blend(self):
        white, black, clear = np.ones((2, 2, 3)), np.zeros((2, 2, 3)), np.zeros((2, 2, 1))
        full = np.ones((2, 2, 1))
        self.assertTrue(D.draws_nothing('BLEND_Modulate', white, full))
        self.assertFalse(D.draws_nothing('BLEND_Modulate', white * 2.0, full))
        self.assertFalse(D.draws_nothing('BLEND_Translucent', black, full))
        self.assertTrue(D.draws_nothing('BLEND_Translucent', white, clear))
        self.assertTrue(D.draws_nothing('BLEND_Additive', black, full))


if __name__ == '__main__':
    unittest.main()
