"""Regression checks for the names the extractor looks things up by; no game
assets required."""
import unittest

import common
import extract


class FakePackage:
    """exports: [(name, class, 1-based outer or 0)]"""

    def __init__(self, exports):
        self.exports = [{'name': n, 'class': c, 'outer_idx': o} for n, c, o in exports]

    @staticmethod
    def class_of(export):
        return export['class']

    def full_name(self, idx):
        parts = []
        while idx > 0:
            parts.append(self.exports[idx - 1]['name'])
            idx = self.exports[idx - 1]['outer_idx']
        return '.'.join(reversed(parts))


class FakeReader:
    def __init__(self, label, exports):
        self.label, self.pkg = label, FakePackage(exports)


class Names(unittest.TestCase):
    def test_two_vehicles_materials_of_one_name_stay_apart(self):
        level = FakeReader('Boat_End.me1', [('VH_Sedan_01', 'Package', 0), ('M_Outside', 'Material', 1),
                                            ('VH_Van_02', 'Package', 0), ('M_Outside', 'Material', 3)])
        self.assertNotEqual(extract.material_path(level, 2), extract.material_path(level, 4))

    def test_a_material_is_one_whether_cooked_into_a_map_or_shared(self):
        level = FakeReader('Boat_End.me1', [('VH_Sedan_01', 'Package', 0), ('Module', 'Package', 1),
                                            ('M_Outside', 'Material', 2)])
        shared = FakeReader('VH_Sedan_01', [('Module', 'Package', 0), ('M_Outside', 'Material', 1)])
        ungrouped = FakeReader('EngineMaterials', [('DefaultMaterial', 'Material', 0)])
        self.assertEqual(extract.material_path(level, 3), 'VH_Sedan_01.Module.M_Outside')
        self.assertEqual(extract.material_path(ungrouped, 1), 'EngineMaterials.DefaultMaterial')
        self.assertEqual(extract.material_path(shared, 2), extract.material_path(level, 3))

    def test_a_group_and_its_variable_link_match_whatever_their_case(self):
        self.assertEqual(common.name_key('swat1'), common.name_key('Swat1'))


if __name__ == '__main__':
    unittest.main()
