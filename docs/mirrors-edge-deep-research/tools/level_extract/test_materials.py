"""Regression checks for reading a material that covers nothing; no game assets
required. The expression graph is a stand-in for a package's exports."""
import collections
import unittest
from unittest import mock

import numpy as np

import materials


class FakePackage:
    def __init__(self, nodes):
        self.exports = [{'name': 'n%d' % i, 'class': nodes[i][0]} for i in sorted(nodes)]

    @staticmethod
    def class_of(export):
        return export['class']


class FakeReader:
    """Export i is nodes[i]: (class, props, {input: expression index})."""

    def __init__(self, nodes):
        self.nodes = nodes
        self.pkg = FakePackage(nodes)

    def props(self, idx):
        return self.nodes[idx][1], None


def graph(root_props, opacity, *nodes):
    """A root Material (export 1) whose coverage input is export `opacity`."""
    table = {1: ('Material', root_props, {'Opacity': opacity, 'OpacityMask': opacity})}
    for i, node in enumerate(nodes, 2):
        table[i] = node
    return FakeReader(table)


def _inputs(self, idx):
    return {name: {'expr': expr, 'mask': None} for name, expr in self.mr.nodes[idx][2].items()}


def _props(self, idx):
    return self.mr.nodes[idx][1]


TRANSLUCENT = {'BlendMode': 'BLEND_Translucent', 'LightingModel': 'MLM_Unlit'}
MASKED = {'BlendMode': 'BLEND_Masked'}


@mock.patch.object(materials.Evaluator, 'props', _props)
@mock.patch.object(materials.Evaluator, 'inputs', _inputs)
class DrawsNothingTests(unittest.TestCase):
    def setUp(self):
        self.baker = materials.MaterialBaker.__new__(materials.MaterialBaker)

    def draws_nothing(self, reader):
        return self.baker.draws_nothing(reader, 1)

    def test_a_translucent_material_with_a_zero_constant_opacity_covers_nothing(self):
        # [ME:CONFIRMED] BlankBsp: a Constant left at 0, nothing else connected.
        self.assertTrue(self.draws_nothing(graph(TRANSLUCENT, 2, ('MaterialExpressionConstant', {}, {}))))

    def test_a_translucent_material_with_any_opacity_covers_something(self):
        self.assertFalse(self.draws_nothing(
            graph(TRANSLUCENT, 2, ('MaterialExpressionConstant', {'R': 0.05}, {}))))

    def test_an_unconnected_opacity_is_one(self):
        self.assertFalse(self.draws_nothing(graph(TRANSLUCENT, 0)))

    def test_arithmetic_on_constants_is_still_a_constant(self):
        self.assertTrue(self.draws_nothing(graph(
            TRANSLUCENT, 2,
            ('MaterialExpressionMultiply', {}, {'A': 3, 'B': 4}),
            ('MaterialExpressionConstant', {'R': 0.8}, {}),
            ('MaterialExpressionScalarParameter', {'ParameterName': 'Fade', 'DefaultValue': 0.0}, {}))))

    def test_what_varies_per_pixel_is_never_read_as_covering_nothing(self):
        # Each of these evaluates to some placeholder here and to a real value
        # in the game: a smoke card's vertex alpha, a soft edge's depth.
        for varying in ('MaterialExpressionVertexColor', 'MaterialExpressionTextureSample',
                        'MaterialExpressionDepthBiasedAlpha', 'MaterialExpressionFresnel',
                        'MaterialExpressionTime', 'MaterialExpressionStaticSwitchParameter'):
            reader = graph(TRANSLUCENT, 2,
                           ('MaterialExpressionMultiply', {}, {'A': 3, 'B': 4}),
                           ('MaterialExpressionConstant', {}, {}),
                           (varying, {}, {}))
            self.assertFalse(self.draws_nothing(reader), varying)

    def test_a_masked_material_clips_at_its_own_value(self):
        under = graph(MASKED, 2, ('MaterialExpressionConstant', {'R': 0.2}, {}))
        self.assertTrue(self.draws_nothing(under), 'under the default clip of a third')
        clipped_lower = graph(dict(MASKED, OpacityMaskClipValue=0.1), 2,
                              ('MaterialExpressionConstant', {'R': 0.2}, {}))
        self.assertFalse(self.draws_nothing(clipped_lower))

    def test_an_opaque_or_additive_material_is_not_judged_by_its_opacity(self):
        for blend in ('BLEND_Opaque', 'BLEND_Additive', 'BLEND_Modulate'):
            reader = graph({'BlendMode': blend}, 2, ('MaterialExpressionConstant', {}, {}))
            self.assertFalse(self.draws_nothing(reader), blend)


class FakeBaker:
    """Texture `ref` is a flat image of the value given for it; 9 is a cube."""

    def __init__(self, stored):
        self.stored = stored
        self.stats = collections.Counter()

    def sampled(self, _mr, ref):
        return np.full((8, 8, 4), materials.to_linear(np.array(self.stored[ref])))

    def cube_colour(self, _mr, _ref):
        return np.array([0.1, 0.2, 0.3, 1.0])


@mock.patch.object(materials.Evaluator, 'props', _props)
@mock.patch.object(materials.Evaluator, 'inputs', _inputs)
@mock.patch.object(materials.Evaluator, 'coordinate', lambda self, link: (1, 1.0, 1.0) if link else (0, 1.0, 1.0))
@mock.patch.object(materials.Evaluator, '_is_cube_sample', lambda self, idx, cls, props: 'Cube' in cls)
class EvaluationTests(unittest.TestCase):
    def test_a_cube_map_does_not_choose_the_coordinates_the_image_is_baked_in(self):
        # A facade is a picture plus a reflection. The reflection vector as the
        # baking coordinate reduced the picture to its average colour.
        reader = graph({}, 2,
                       ('MaterialExpressionAdd', {}, {'A': 3, 'B': 4}),
                       ('MaterialExpressionTextureSampleParameterCube', {'Texture': ('obj', 9)}, {'Coordinates': 5}),
                       ('MaterialExpressionTextureSample', {'Texture': ('obj', 7)}, {'Coordinates': 5}),
                       ('MaterialExpressionReflectionVector', {}, {}))
        evaluator = materials.Evaluator(FakeBaker({7: 0.0}), reader, {})
        value = evaluator.node(2)
        self.assertEqual(len(evaluator.coords), 1, 'the picture alone is on a coordinate')
        np.testing.assert_allclose(value[0, 0, :3], [0.1, 0.2, 0.3], atol=1e-6)

    def test_a_colour_written_and_read_back_is_itself(self):
        c = np.linspace(0.0, 1.0, 33)
        np.testing.assert_allclose(materials.to_srgb(materials.to_linear(c)), c, atol=1e-6)


class LayersTests(unittest.TestCase):
    """A material that lays textures over each other at several tilings."""

    def repeats(self, base, coordinate):
        return materials.Evaluator(None, None, {}, base).repeats(coordinate)

    def test_a_finer_layer_repeats_in_the_tile_and_a_coarser_one_does_not(self):
        self.assertEqual(self.repeats((0, 0.5, 0.5), (0, 1.0, 2.0)), (4, 2))
        self.assertIsNone(self.repeats((0, 0.5, 0.5), (0, 0.025, 0.025)))
        self.assertIsNone(self.repeats((0, 0.5, 0.5), (1, 1.0, 1.0)), 'another UV set is another surface')

    def test_a_repeated_layer_is_whole_in_every_repeat(self):
        half = np.zeros((8, 8, 3))
        half[:, 4:] = 1.0
        out = materials.repeated(half, (8, 16), (1, 2))
        self.assertEqual(out.shape, (8, 16, 3))
        np.testing.assert_array_equal(out[0, :, 0], [0, 0, 0, 0, 1, 1, 1, 1] * 2)

    def test_a_surface_brighter_than_white_keeps_its_texture(self):
        bright = np.linspace(1.5, 2.5, 48).reshape(4, 4, 3)
        self.assertGreater(float(np.clip(materials.within_white(bright), 0.0, 1.0).std()), 0.1)


@mock.patch.object(materials.Evaluator, 'props', _props)
@mock.patch.object(materials.Evaluator, 'inputs', _inputs)
class PaintedFacesTests(unittest.TestCase):
    """A door whose picture is on one UV set and whose paint goes by another."""

    def baker(self, paint_set):
        reader = graph({}, 0,
                       ('MaterialExpressionMultiply', {}, {'A': 3, 'B': 5}),
                       ('MaterialExpressionTextureSample', {'Texture': ('obj', 7)}, {'Coordinates': 4}),
                       ('MaterialExpressionTextureCoordinate', {'CoordinateIndex': 1}, {}),
                       ('MaterialExpressionTextureCoordinate', {'CoordinateIndex': paint_set}, {}))
        reader.nodes[1][2]['DiffuseColor'] = 2
        baker = materials.MaterialBaker.__new__(materials.MaterialBaker)
        baker._collect_params = lambda mr, idx, params, baker=None: (reader, 1)
        return baker

    def test_only_paint_on_another_set_than_the_picture_is_told_apart(self):
        self.assertEqual(self.baker(0).value_set(None, 1), 0)
        self.assertIsNone(self.baker(1).value_set(None, 1))


if __name__ == '__main__':
    unittest.main()
