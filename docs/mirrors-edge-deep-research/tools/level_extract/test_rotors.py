"""Regression checks for the rotor discs' hub, axis and split; no game assets required."""
import unittest

import numpy as np

import rotors
from common import ExtractError


def quad(hub, u, v, flip=False):
    """A unit-UV quad spanned by u and v about `hub`, and its two triangles."""
    corners = [hub + (a - 0.5) * u + (b - 0.5) * v for a, b in ((0, 0), (1, 0), (1, 1), (0, 1))]
    faces = [[0, 1, 2], [0, 2, 3]]
    return corners, [[a, c, b] for a, b, c in faces] if flip else faces


def mesh(*quads):
    vertices, uvs, indices = [], [], []
    for corners, faces in quads:
        indices += [[len(vertices) + i for i in f] for f in faces]
        vertices += corners
        uvs += [(0, 0), (1, 0), (1, 1), (0, 1)]
    surface = {'material': 'P.M_RotorBlur', 'slot': 2, 'collide': True, 'indices': rotors._encode(np.array(indices), '<u2')}
    return {'name': 'Heli', 'source': 'x', 'vertices': rotors._encode(np.array(vertices), '<f4'), 'normals': None,
            'uvs': [rotors._encode(np.array(uvs), '<f4')], 'surfaces': [surface]}


X, Y, Z = np.eye(3)
MAIN, TAIL = np.array([0.0, 4.0, 0.0]), np.array([-11.0, 5.0, -0.7])


class RotorTests(unittest.TestCase):
    def helicopter(self):
        return mesh(quad(TAIL, 3 * X, 3 * Y), quad(TAIL + 0.03 * Z, 3 * X, 3 * Y, flip=True),
                    quad(MAIN, 20 * X, 20 * Z), quad(MAIN - 0.02 * Y, 20 * X, 20 * Z, flip=True))

    def test_each_disc_is_its_own_part_with_its_hub_at_the_origin(self):
        out = {'Heli': self.helicopter()}
        placement = {'mesh': 'Heli'}
        rotors.split([placement], out, {'P.M_RotorBlur': 2.0}, {})
        main, tail = placement['rotors']
        np.testing.assert_allclose(main['hub'], MAIN, atol=1e-4)
        np.testing.assert_allclose(tail['hub'], TAIL, atol=1e-4)
        # U to V, right-handed: X to Z is about -Y, X to Y about +Z.
        np.testing.assert_allclose(main['axis'], -Y, atol=1e-4)
        np.testing.assert_allclose(tail['axis'], Z, atol=1e-4)
        self.assertEqual(main['speed'], -2.0)
        part = out[main['mesh']]
        self.assertEqual((part['vertex_count'], part['triangle_count']), (8, 4))
        self.assertLess(abs(np.array(part['bounds']['origin'])).max(), 0.02)
        self.assertFalse(part['surfaces'][0]['collide'])

    def test_a_placement_that_draws_no_blur_gets_no_rotor(self):
        placement = {'mesh': 'Heli', 'materials': [None, None, {'material': 'M_Transparent', 'invisible': True}]}
        rotors.split([placement], {'Heli': self.helicopter()}, {'P.M_RotorBlur': 2.0}, {})
        self.assertNotIn('rotors', placement)

    def test_faces_that_would_turn_against_each_other_are_refused(self):
        record = mesh(quad(MAIN, 20 * X, 20 * Z), quad(MAIN, 20 * Z, 20 * X))
        with self.assertRaises(ExtractError):
            rotors.discs(record, record['surfaces'][0], 0)


if __name__ == '__main__':
    unittest.main()
