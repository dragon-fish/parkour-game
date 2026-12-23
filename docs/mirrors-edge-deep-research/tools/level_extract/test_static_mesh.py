import unittest

import static_mesh


class DrawBySlotTests(unittest.TestCase):
    def drawn(self, *elements):
        rows = [{'material': m, 'material_ref': len(m or ''), 'slot': s} for m, s in elements]
        static_mesh.draw_by_slot(rows)
        return [row['material'] for row in rows]

    def test_the_material_is_the_one_standing_at_the_index(self):
        self.assertEqual(self.drawn(('structure', 0), ('roof', 3), ('structure2', 1), ('vent', 2)),
                         ['structure', 'vent', 'roof', 'structure2'])

    def test_an_index_that_names_nothing_leaves_the_element_its_own(self):
        self.assertEqual(self.drawn(('a', 5), ('b', 2), (None, 0)), ['a', 'b', 'a'])


if __name__ == '__main__':
    unittest.main()
