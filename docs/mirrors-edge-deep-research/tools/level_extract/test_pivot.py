import unittest

import common


class PivotTests(unittest.TestCase):
    def test_a_stretched_kick_target_covers_its_door(self):
        # Stormdrain's one-way door: the leaf stands from 41.70 to 44.10 m.
        actor = {'Location': (945.0, -2635.0, 4402.0), 'PrePivot': (0.0, 16.0, 256.0), 'DrawScale3D': (2.5, 0.25, 28.0)}
        origin = common.point(actor['Location'])[1] - common.pivot_offset(actor)[1]
        self.assertAlmostEqual(origin + 28.0 * 2.48, 41.78, places=2)
        self.assertAlmostEqual(origin + 28.0 * 2.56, 44.02, places=2)


if __name__ == '__main__':
    unittest.main()
