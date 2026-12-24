"""Bake a material's DiffuseColor and opacity to a small image by evaluating a
subset of its expression graph on the CPU.

Why evaluate instead of taking "the diffuse texture": the original packs data
into channels and tints with parameters. The skyscrapers' _D texture is R and G
detail plus a B glass mask, averaged and multiplied by a DiffuseColor parameter;
drawn as-is it is a yellow and blue stripe. Nodes that cannot be evaluated here
(cube maps, pixel depth, fresnel) contribute a neutral 0.5.

Mips are read inline from the package up to the configured size. A map
package's copy of a texture keeps only mips up to 64 px inline and flags the
rest as stored elsewhere; there is no texture cache file in the install, and
the full mips are in the shared .upk of the same name (packages.texture_sources).
"""
import base64
import collections
import hashlib
import json
import math
import os
import struct
import zlib

import numpy as np
from lzallright import LZOCompressor

import packages as pk
from common import ExtractError

CHUNK_TAG = 0x9E2A83C1
# A parameter-driven coordinate that is not a TextureCoordinate node (panners,
# math on UVs) cannot be baked; the bake uses UV set 0 at tiling 1 for it.
PLAIN_COORDINATE = (0, 1.0, 1.0)
# A material layers one texture over itself at several tilings, and one bake holds
# them all: a picture of the coarsest tile with the finer layers repeated in it.
# How many repeats of the most visible layer that tile may hold. A coarser layer --
# a stain stretched over forty tiles -- is reduced to its average instead, or it
# would leave the visible one a few pixels a tile.
MOST_REPEATS = 4.0
# A layer this much fainter than the most visible one does not set the tile.
FAINT_LAYER = 0.1
# A bake of layers may be this much larger than the largest mip it is made of.
LAYERED_SCALE = 2
# Past this mean share of its colour coming from a cube map, a surface is lit by
# the cube (ambient), not reflecting it: see MaterialBaker._mirror().
MIRROR_AMBIENT_SHARE = 0.9
# Brightest emissive value a lit surface must reach to get an emission map.
EMISSION_MIN = 0.05
# What a Fresnel term bakes to: see Evaluator.node().
FRESNEL_FACING = 0.2
# [ME:CONFIRMED CompilingShader-Material.usf] a Fresnel node's Exponent when it
# writes none.
FRESNEL_EXPONENT = 3.0
# Largest side of a cube map's face as the builder gets it.
CUBE_FACE_MAX = 128
# Where materials.json holds the cube maps its materials name.
CUBES_KEY = '#cubes'
# A cube's colour channel darker than this cannot say what share of a surface it is.
CUBE_MIN_LEVEL = 1e-3
# The most a cube's average may add to a surface, in linear colour, and still not
# be worth sampling: LOI's emissive term is one at LOI_Strength 0.
REFLECTION_MIN = 0.004
# A share map this close to one colour everywhere is carried as the colour.
UNIFORM_SHARE = 0.02
# Size of a coordinate gradient baked on its own, with no texture to set one.
COORDINATE_GRID = (64, 64)
# What a coverage input may reach and still be one number on every pixel of
# every placement: constants, parameters and arithmetic on them. A texture, a
# vertex or particle colour, a depth, fresnel or camera term, a time or a
# static switch (whose instance overrides are not collected) varies, or may,
# and DO NOT add one: a surface read as covering nothing is not drawn at all.
CONSTANT_NODES = frozenset('MaterialExpression' + n for n in (
    'Constant', 'Constant2Vector', 'Constant3Vector', 'Constant4Vector', 'ScalarParameter', 'VectorParameter',
    'Add', 'Subtract', 'Multiply', 'Divide', 'OneMinus', 'ComponentMask', 'AppendVector', 'ConstantClamp',
    'Clamp', 'Power', 'LinearInterpolate'))
# [ME:CONFIRMED Engine.u Default__Material] the OpacityMaskClipValue a masked
# material clips at when it writes none of its own.
DEFAULT_OPACITY_MASK_CLIP = 0.3333
# A tangent-space normal points mostly out of the surface, so its blue mean is
# near 1. Below this the evaluation did not produce a normal map: see
# MaterialBaker._normal().
NORMAL_MIN_BLUE = 0.6
# The baked normal's green channel is inverted on the way out: the original's
# maps are DirectX-handed (+Y down) and Godot samples the other way.
#
# SETTLED BY EYE, and it took two passes to settle. Which handedness Godot
# samples is written down both ways in its own sources -- a proposal to "switch
# from OpenGL-style (Y-)" sits beside a manual calling OpenGL Y+ -- so the
# question went to the surfaces. The first look said inside-out and this was
# turned off; the second, with mesh_library.normal_scale turned up so the
# relief could actually be seen, said the flip was right after all.
#
# DO NOT try to judge this at normal_scale 1.0. The original's maps sit two
# percent from flat, which is too little to tell which way a face points.
NORMAL_FLIP_GREEN = True
# How far a tangent channel's MEAN may sit from flat and still be a normal map.
# A real one averages 0.5 in red and green -- the original's are (0.498, 0.498,
# 0.98) and their relief is only a couple of percent, which is the art and not
# a loss. M_ChipBoardStack_01 reaches the Normal input with something that
# averages 0.93 across all three: not a normal map, and read as one it tilted
# every pixel of the stack the same way.
NORMAL_MAX_TANGENT_BIAS = 0.1
# Below this much colour of its own, a diffuse counts as taking none, and the
# baker's colour is carried instead: see baker_tint in MaterialBaker._bake().
BAKER_TINT_MAX_SATURATION = 0.06
# And below this much colour in the baker's own, there is nothing to carry.
BAKER_TINT_MIN_SATURATION = 0.1
# A baker colour dimmer than this carries no hue worth dividing out: a
# corrugated wall's (0.0078, 0, 0) is black, and normalised it reads as pure
# red. The colours that matter here all reach 1.0 in some channel.
BAKER_TINT_MIN_LEVEL = 0.25


def _colourless(rgba):
    """Is this bake grey, over the pixels it actually draws?"""
    alpha = rgba[..., 3:4]
    weight = float(alpha.sum())
    if weight < 1.0:
        return False
    mean = (rgba[..., :3] * alpha).reshape(-1, 3).sum(0) / weight
    top = float(mean.max())
    return top > 1e-6 and float(top - mean.min()) / top < BAKER_TINT_MAX_SATURATION


def _baker_tint(baker):
    """The baker's colour with its level divided out, or None.

    DO NOT carry the colour as stored. It is an albedo, and the bake already
    says how bright the surface is: multiplied by a grey (0.5, 0.5, 0.5) a
    plain wall came out half as bright for no reason. Only the colour in it is
    missing from the bake, so only the colour is carried.
    """
    colour = baker.get('color')
    if not baker.get('override') or not colour:
        return None
    top = max(colour)
    if top < BAKER_TINT_MIN_LEVEL or (top - min(colour)) / top < BAKER_TINT_MIN_SATURATION:
        return None
    return [c / top for c in colour]


# Every chapter bakes the materials of the packages it loads, and the shared
# packages are loaded by all of them: of 6537 bakes across the game, 2291 are
# distinct. The cache is keyed by this file's own source as well as the
# material, so editing the baker invalidates every entry without anyone having
# to remember a version number.
_SOURCE_HASH = hashlib.sha1(open(__file__, 'rb').read()).hexdigest()[:12]


def to_linear(c):
    c = np.clip(c, 0.0, None)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def within_white(c):
    """A lit surface's colour brought back under 1, all of it by one factor. The
    original lights diffuse values of 1.4 and 2.5 through its lightmaps; clipped,
    such a surface was one flat white with its texture gone."""
    brightest = float(np.percentile(c, 99.5))
    return c / brightest if brightest > 1.0 else c


def to_srgb(c):
    c = np.clip(c, 0.0, 1.0)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-9) ** (1.0 / 2.4) - 0.055)


def _write_whole(path, data):
    """JSON written whole and moved into place: chapters extract in parallel and
    two of them reaching the same shared material is the common case."""
    temporary = '%s.%d' % (path, os.getpid())
    with open(temporary, 'w', encoding='utf-8') as fh:
        json.dump(data, fh)
    os.replace(temporary, path)


IDENTITY = (1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0)
CUBE_FACES = ('FacePosX', 'FaceNegX', 'FacePosY', 'FaceNegY', 'FacePosZ', 'FaceNegZ')


class MaterialBaker:
    def __init__(self, packages, max_px, report):
        self.packages = packages
        self.max_px = max_px
        self.stats = collections.Counter()
        report['materials'] = self.stats
        self._pixels = {}
        self._sampled = {}
        # (u, v) a coordinate read as a value stands at, instead of the baked
        # tile's gradient: see face_colours.
        self._at = None
        self._cubes = {}
        self._cache_dir = os.path.join(packages.cache_dir, 'bakes')
        os.makedirs(self._cache_dir, exist_ok=True)

    def _cache_path(self, mr, idx, at=None):
        key = '%s:%s:%s:%d' % (_SOURCE_HASH, mr.label, mr.pkg.full_name(idx), self.max_px)
        if at is not None:
            key += ':%.3f,%.3f' % at
        return os.path.join(self._cache_dir, hashlib.sha1(key.encode('utf-8')).hexdigest() + '.json')

    # -------------------------------------------------------------- lookup

    def resolve(self, mr, ref):
        """(reader, export index) of an object reference, crossing packages."""
        if ref > 0:
            return mr, ref
        if ref < 0:
            try:
                root, path = pk.import_path(mr.pkg, -ref - 1)
            except ExtractError:
                self.stats['import_under_export'] += 1
                return None, None
            shared = self.packages.shared_reader(root)
            target = pk.find_export(shared, path) if shared else None
            if target:
                return shared, target
        return None, None

    # ------------------------------------------------------------ textures

    def texture(self, mr, ref):
        tr, ti = self.resolve(mr, ref)
        if not tr or tr.pkg.class_of(tr.pkg.exports[ti - 1]) != 'Texture2D':
            return None
        key = (tr.label, ti)
        if key not in self._pixels:
            self._pixels[key] = self._decode(tr, ti)
            self.stats['texture_ok' if self._pixels[key] is not None else 'texture_unusable'] += 1
        return self._pixels[key]

    def sampled(self, mr, ref):
        """A texture as the material graph reads it: colour linear, alpha as
        stored. The constants and factors of a graph are linear, and so is
        every product and power in it. DO NOT evaluate on the stored values:
        a blue catwalk came out (0.04, 0.25, 0.94) where its BakerColor says
        (0.24, 0.52, 0.96), and evaluated linear it is (0.22, 0.51, 0.94).
        A colour is encoded again only where an image is written (to_srgb)."""
        tr, ti = self.resolve(mr, ref)
        if not tr:
            return None
        key = (tr.label, ti)
        if key not in self._sampled:
            pixels = self.texture(mr, ref)
            props = tr.props(ti)[0] or {}
            if pixels is not None and props.get('SRGB', True) is not False \
                    and 'Normalmap' not in str(props.get('CompressionSettings')):
                pixels = np.concatenate([to_linear(pixels[..., :3]), pixels[..., 3:]], -1)
            self._sampled[key] = pixels
        return self._sampled[key]

    def is_normal_map(self, mr, ref):
        """Whether the original unpacks a texture's samples from 0..1 to -1..1."""
        tr, ti = self.resolve(mr, ref)
        props = (tr.props(ti)[0] or {}) if tr else {}
        return 'UnpackMin' in props or 'Normalmap' in str(props.get('CompressionSettings'))

    def cube_name(self, mr, ref):
        """A cube map's path, package first, or None. Two chapters may spell one
        cube differently; they then carry it twice."""
        tr, ti = self.resolve(mr, ref)
        if not tr or tr.pkg.class_of(tr.pkg.exports[ti - 1]) != 'TextureCube':
            return None
        path = tr.pkg.full_name(ti)
        stem, extension = os.path.splitext(tr.label)
        return path if extension.lower() == '.me1' else '%s.%s' % (stem, path)

    def cube_faces(self, mr, ref):
        """The six faces of a cube map in CUBE_FACES order, linear HxWx3 of one
        size, or None. Whether they are stored encoded is the cube's own flag,
        not its faces'."""
        tr, ti = self.resolve(mr, ref)
        if not tr or tr.pkg.class_of(tr.pkg.exports[ti - 1]) != 'TextureCube':
            return None
        key = (tr.label, ti)
        if key not in self._cubes:
            props = tr.props(ti)[0] or {}
            faces = []
            for face in CUBE_FACES:
                link = props.get(face)
                pixels = self.texture(tr, link[1]) if isinstance(link, tuple) and link[0] == 'obj' else None
                if pixels is None:
                    break
                faces.append(pixels[..., :3] if props.get('SRGB', True) is False else to_linear(pixels[..., :3]))
            whole = len(faces) == len(CUBE_FACES)
            if whole:
                side = min(CUBE_FACE_MAX, *(max(f.shape[:2]) for f in faces))
                faces = [repeated(f, (side, side), (1, 1)) for f in faces]
            self._cubes[key] = np.stack(faces) if whole else None
        return self._cubes[key]

    def cube_colour(self, mr, ref):
        """The average colour, linear, of what a cube map reflects, or None."""
        faces = self.cube_faces(mr, ref)
        return None if faces is None else np.append(faces.mean(axis=(0, 1, 2)), 1.0)

    def _cube_path(self, name):
        key = '%s:cube:%s:%d' % (_SOURCE_HASH, name, self.max_px)
        return os.path.join(self._cache_dir, hashlib.sha1(key.encode('utf-8')).hexdigest() + '.json')

    def _keep_cube(self, name, faces):
        """Writes a cube where cubes() finds it: a bake read from the cache has
        only its name."""
        path = self._cube_path(name)
        if not os.path.exists(path):
            _write_whole(path, {'size': faces.shape[1], 'faces': [png_base64(to_srgb(f)) for f in faces]})

    def cubes(self, names):
        """{name: {'size', 'faces': six base64 PNGs, sRGB, in CUBE_FACES order}}."""
        out = {}
        for name in sorted(names):
            with open(self._cube_path(name), encoding='utf-8') as fh:
                out[name] = json.load(fh)
        return out

    def _decode(self, tr, ti, follow=True):
        props, native = tr.props(ti)
        fmt = str((props or {}).get('Format'))
        if fmt not in ('PF_DXT1', 'PF_DXT3', 'PF_DXT5'):
            return None
        d = tr.d
        source_size = struct.unpack_from('<i', d, native + 8)[0]
        p = native + 16 + max(source_size, 0)
        mips = struct.unpack_from('<i', d, p)[0]
        p += 4
        best = None
        stripped = False
        for _ in range(mips):
            flags, count, disk, _offset = struct.unpack_from('<4i', d, p)
            p += 16
            start = p
            inline = not (flags & 1)
            if inline:
                p += disk
            w, h = struct.unpack_from('<2i', d, p)
            p += 8
            if inline and disk > 0 and max(w, h) <= self.max_px and (best is None or w > best[0]):
                best = (w, h, start, disk, flags, count)
            elif not inline and max(w, h) <= self.max_px:
                stripped = True
        if stripped and follow:
            # A map package's copy, its larger mips left out: the shared
            # package of the same name has them (PackageSet.texture_sources).
            for source, si in self.packages.texture_sources(tr.pkg.exports[ti - 1]['name']):
                pixels = self._decode(source, si, follow=False)
                if pixels is not None and (best is None or pixels.shape[0] > best[1] or pixels.shape[1] > best[0]):
                    self.stats['texture_from_shared_package'] += 1
                    return pixels
        if not best:
            return None
        w, h, start, disk, flags, count = best
        raw = d[start:start + disk]
        if flags & 0x10:
            raw = unchunk(raw)
        if len(raw) != count:
            raise ExtractError('%s: mip is %d bytes, expected %d' % (tr.label, len(raw), count))
        return decode_dxt(raw, w, h, 'PF_DXT5' if fmt == 'PF_DXT3' else fmt)

    # ---------------------------------------------------------------- bake

    def value_set(self, mr, idx):
        """The UV set a material reads as a VALUE while none of its textures is
        sampled on it, or None.

        The one-way door paints red where set 0 is past (550, 150) of 1024, and
        draws its picture on set 1. On the picture's set that corner lands across
        the leaf; on set 0 it is one side of the door, the side it opens from.
        One image cannot hold both sets: the extractor bakes each side."""
        reader, root = self._collect_params(mr, idx, {})
        if not reader:
            return None
        ev = Evaluator(self, reader, {})
        link = ev.inputs(root).get('DiffuseColor')
        values, sampled, seen = set(), set(), set()
        todo = [(link['expr'], False)] if link and link['expr'] > 0 else []
        while todo:
            at = todo.pop()
            if at in seen:
                continue
            seen.add(at)
            expr, sampling = at
            if reader.pkg.class_of(reader.pkg.exports[expr - 1]) == 'MaterialExpressionTextureCoordinate':
                (sampled if sampling else values).add(ev.props(expr).get('CoordinateIndex', 0))
            todo.extend((l['expr'], sampling or name == 'Coordinates')
                        for name, l in ev.inputs(expr).items() if l and l['expr'] > 0)
        return next(iter(values)) if len(values) == 1 and sampled and not values & sampled else None

    def face_colours(self, mr, idx, points):
        """Nx3: the diffuse where the coordinate read as a value stands at each of
        `points` (Nx2), every texture as its average."""
        params = {}
        reader, root = self._collect_params(mr, idx, params)
        ev = Evaluator(self, reader, params, ('none', 1.0, 1.0))
        self._at = np.asarray(points, dtype=float)[None]
        try:
            colour = ev.value(ev.inputs(root).get('DiffuseColor'), np.full(3, 0.5))
        finally:
            self._at = None
        return np.broadcast_to(colour[..., :3], (1, len(points), 3))[0]

    def bake(self, mr, idx, at=None):
        """{'width', 'height', 'png' (base64 RGBA PNG), 'uv_set', 'tiling'} or None.
        `at` is the (u, v) of the face it is for, of a material with a value_set."""
        path = self._cache_path(mr, idx, at)
        try:
            with open(path, encoding='utf-8') as fh:
                self.stats['cached'] += 1
                return json.load(fh)['bake']
        except (OSError, ValueError, KeyError):
            pass
        self._at = None if at is None else np.array(at)
        try:
            baked = self._bake(mr, idx)
        finally:
            self._at = None
        _write_whole(path, {'bake': baked})
        return baked

    def _bake(self, mr, idx):
        params = {}
        baker = {}
        root_reader, root = self._collect_params(mr, idx, params, baker)
        if not root_reader:
            self.stats['no_root_material'] += 1
            return None
        # Two passes. The first finds which coordinate the image is baked in; the
        # second evaluates again with every sample that does not repeat within it
        # reduced to its average colour. Baking a whole-road dirt map (UV set 0,
        # tiling 1) into asphalt space (UV set 1) repeated the map in every tile.
        # An unlit surface shows its EmissiveColor and nothing else. Its
        # DiffuseColor is usually a black constant: baked from that, the glass
        # of every office, mall and walkway came out solid black.
        root_props = material_props(root_reader, root)
        unlit = root_props.get('LightingModel') == 'MLM_Unlit'
        # A masked surface clips on OpacityMask, every other blend reads
        # Opacity. An unconnected input still comes back as a link (expr 0),
        # so `OpacityMask or Opacity` took the office glass's empty mask and
        # baked it fully opaque.
        # Nothing but its own light, whatever stands around it: the night sea. Its
        # picture is what it shows without its cube, so it is baked in that one's
        # coordinate and not in the glints' multiplied into the cube.
        ev = Evaluator(self, root_reader, params)
        ins = ev.inputs(root)
        fed = {n for n, link in ins.items() if link and link['expr'] > 0}
        self_lit = not unlit and 'EmissiveColor' in fed and not fed & {'DiffuseColor', 'SpecularColor'} \
            and ev.reaches_cube(ins['EmissiveColor']['expr'])
        cube = 0.0 if self_lit else None
        opacity_input = 'OpacityMask' if root_props.get('BlendMode') == 'BLEND_Masked' else 'Opacity'
        coord = None
        for _ in range(2):
            ev = Evaluator(self, root_reader, params, coord)
            ev.cube = cube
            ins = ev.inputs(root)
            if unlit:
                diffuse = ins.get('EmissiveColor') or ins.get('DiffuseColor')
            else:
                diffuse = ins.get('DiffuseColor') or ins.get('EmissiveColor')
            if not diffuse or diffuse['expr'] <= 0:
                self.stats['no_diffuse_input'] += 1
                return None
            try:
                color = ev.value(diffuse, np.full(3, 0.5))
                alpha = ev.value(ins.get(opacity_input), np.ones(1))
            except (IndexError, ValueError) as error:
                self.stats['evaluation_error ' + type(error).__name__] += 1
                return None
            if coord is not None:
                break
            explicit = [c for has, c in ev.coords if has]
            chosen = explicit[0] if explicit else (ev.coords[0][1] if ev.coords else PLAIN_COORDINATE)
            if len({c for _, c in ev.coords}) <= 1:
                break
            chosen = self._tile(root_reader, params, diffuse, ev.coords, chosen, cube)
            coord = chosen
            self.stats['mixed_coordinates'] += 1
        for cls, n in ev.unsupported.items():
            self.stats['unsupported ' + cls] += n
        shape = ev.shape or (4, 4)
        color = color[..., :3] if color.shape[-1] >= 3 else np.repeat(color[..., :1], 3, -1)
        color = np.broadcast_to(color, shape + (3,)) if color.ndim == 1 else resize(color, shape)
        alpha = alpha[..., :1]
        alpha = np.broadcast_to(alpha, shape + (1,)) if alpha.ndim == 1 else resize(alpha, shape)
        if not unlit:
            color = within_white(color)
        rgba = np.concatenate([to_srgb(color), np.clip(alpha, 0.0, 1.0)], -1)
        coord = chosen
        if coord[0] == 'computed':
            self.stats['computed_coordinates'] += 1
            coord = PLAIN_COORDINATE
        self.stats['baked'] += 1
        out = {'width': shape[1], 'height': shape[0], 'png': png_base64(rgba),
               'uv_set': int(coord[0]), 'tiling': [float(coord[1]), float(coord[2])]}
        # [ME:INFERRED] A facade's colour is often not in its diffuse at all.
        # MI_C_04_Facade_Color_Yellow overrides NO parameter of its parent: it
        # differs only in the Beast baker's colour, which reached the player
        # through the lightmap. With no lightmap the surface bakes as white as
        # its parent, so the colour is carried here for the builder to tint by.
        # Only where the diffuse takes no colour of its own -- a material that
        # already tints itself, MI_Trashbin_02_Blue, would be tinted twice.
        tint = _baker_tint(baker)
        if tint is not None and _colourless(rgba):
            out['baker_tint'] = [round(c, 4) for c in tint]
            self.stats['baker_tint'] += 1
        normal = self._normal(ev, ins, shape)
        if normal is not None:
            out['normal_png'] = png_base64(normal)
            self.stats['normal_map'] += 1
        # How the surface shines, for the builder. The original reflects the sky
        # through a cube map sampled into one of the root inputs (a glass
        # facade's EmissiveColor, typically); the bake above reads that sample
        # as a flat 0.5, so which inputs reach one is recorded here instead.
        loi = _loi_colour(ev, ins, params)
        if loi is not None:
            # What the surface turns when Runner Vision picks it out. The
            # original fades LOI_Strength from 0 to 1 and this is the colour it
            # fades towards, per material and tuned by hand
            # (docs/mirrors-edge-deep-research/14-信使视觉LOI.md).
            out['loi_color'] = [round(float(c), 4) for c in loi[:3]]
            self.stats['loi_colour'] += 1
        reflection = sorted(n for n, link in ins.items() if link and link['expr'] > 0 and ev.reaches_cube(link['expr']))
        if not unlit:
            glow = self._emission(root_reader, root, params, ev.coordinate_filter, shape)
            if glow is not None:
                out['emissive_png'] = png_base64(glow)
                self.stats['emissive'] += 1
        if reflection and not unlit:
            out['reflection'] = reflection
            self.stats['reflective'] += 1
            mirror = self._mirror(root_reader, root, params, ev.coordinate_filter, shape)
            if mirror is not None:
                albedo, share, emissive_sheen, diffuse = mirror
                # The colour without the sky in it, for a surface the
                # original's lightmap lights: the white of a cube at 1 turned
                # every lit window white. The cube comes back per pixel: see
                # _reflection().
                out['diffuse_png'] = png_base64(np.concatenate([to_srgb(diffuse), rgba[..., 3:]], -1))
                rgba = np.concatenate([to_srgb(albedo), rgba[..., 3:]], -1)
                out['png'] = png_base64(rgba)
                # The share every pixel has is a sheen over the whole surface,
                # what rises above it is a mirror in part of it. One would cost
                # the other its sunlit shading if both were drawn metallic.
                floor = float(share.min())
                out['sheen'] = round(max(floor, emissive_sheen), 4)
                metallic = share - floor
                if metallic.max() >= 0.05:
                    out['metallic_png'] = png_base64(metallic[..., None])
                self.stats['mirrored'] += 1
            cube = self._reflection(root_reader, root, params, ev.coordinate_filter, shape)
            if cube is not None:
                diffuse, level, out['cube'], shares = cube
                out['diffuse_png'] = png_base64(np.concatenate([to_srgb(diffuse), rgba[..., 3:]], -1))
                out['diffuse_level'] = round(level, 4)
                for kind, share in shares.items():
                    out['cube_%s_png' % kind] = png_base64(to_srgb(share))
                # Nothing but its own light, whatever stands around it: the sea.
                if self_lit:
                    out['self_lit'] = True
                    out.pop('normal_png', None)
                    ripples = self._ripples(root_reader, root, params)
                    if ripples is not None:
                        # The mesh is drawn on the ripples' set; the picture is on
                        # the one the builder has beside it, the lightmap's.
                        out['picture_uv_set'], out['picture_tiling'] = out['uv_set'], out['tiling']
                        normal, (uv_set, *tiling) = ripples
                        out['normal_png'], out['uv_set'] = png_base64(normal), int(uv_set)
                        out['tiling'] = [float(t) for t in tiling]
                self.stats['cube_reflection'] += 1
                if 'sheen' not in out and not self_lit:
                    # All cube (see _mirror): the live-lit picture is its average,
                    # one flat colour. What brought that under white, for a
                    # shader that looks the cube up instead.
                    shown = ev.value(ins.get('DiffuseColor'), np.zeros(3))
                    out['cube_only'] = round(max(1.0, float(np.percentile(shown[..., :3], 99.5))), 4)
        for key, name in (('specular', 'SpecularColor'), ('specular_power', 'SpecularPower')):
            link = ins.get(name)
            if link and link['expr'] > 0:
                try:
                    out[key] = round(float(np.mean(ev.value(link, np.ones(1))[..., :3])), 4)
                except (IndexError, ValueError):
                    pass
        if 'specular_power' in out:
            # Blinn-Phong exponent to GGX roughness, the usual sqrt(2 / (n + 2)).
            out['roughness'] = round(math.sqrt(2.0 / (max(out['specular_power'], 0.0) + 2.0)), 4)
        return out

    def _tile(self, mr, params, diffuse, coords, fallback, cube=None):
        """The coordinate whose one tile the image is baked in.

        DO NOT take the first a graph mentions. That is often the faintest: the
        storm drain's floors and canals name a stain stretched over the whole
        channel first, and baked in it their concrete was a blank white."""
        seen = {}
        for c in dict.fromkeys(c for _, c in coords):
            if not c[1] or not c[2]:
                continue
            ev = Evaluator(self, mr, params, c, alone=True)
            ev.cube = cube
            try:
                v = ev.value(diffuse, np.full(3, 0.5))
            except (IndexError, ValueError):
                return fallback
            seen[c] = float(v[..., :3].mean(-1).std()) if v.ndim == 3 else 0.0
        if not seen or max(seen.values()) <= 0.0:
            return fallback
        by_set = collections.defaultdict(float)
        for c, contrast in seen.items():
            by_set[c[0]] += contrast ** 2
        uv_set = max(by_set, key=by_set.get)
        layers = {c: s for c, s in seen.items() if c[0] == uv_set}
        strongest = max(layers, key=layers.get)
        # The rooftops' tiles are on a coordinate worked out in the graph, the
        # dirt over them on a plain one: skipped here, the tiles were gone.
        if uv_set == 'computed':
            return strongest
        return min((c for c, s in layers.items() if s >= FAINT_LAYER * layers[strongest]
                    and all(abs(strongest[k] / c[k]) <= MOST_REPEATS for k in (1, 2))),
                   key=lambda c: abs(c[1] * c[2]))

    def draws_nothing(self, mr, idx):
        """Whether a material covers no pixel wherever it is drawn: translucent
        with an Opacity that is a constant 0, or masked with an OpacityMask that
        is a constant under its clip value. An unconnected input is 1 in the
        engine, and covers everything.

        [ME:CONFIRMED] the tutorial's PX_LightBlockMeshes.Materials.BlankBsp is
        translucent and unlit with Opacity a Constant left at 0 and nothing
        else connected. [ME:INFERRED from the package] the boxes it is on
        (PX_SlideUnder_01, under the slide duct) are there to block the
        PhysX-only light. Read without this it has no bake, and the builder
        drew it as the family colour at 35% -- two grey boxes the original
        never shows.
        """
        params = {}
        root_reader, root = self._collect_params(mr, idx, params)
        if not root_reader:
            return False
        props = material_props(root_reader, root)
        blend = props.get('BlendMode', 'BLEND_Opaque')
        if blend not in ('BLEND_Translucent', 'BLEND_Masked'):
            return False
        masked = blend == 'BLEND_Masked'
        ev = Evaluator(self, root_reader, params)
        link = ev.inputs(root).get('OpacityMask' if masked else 'Opacity')
        if not link or link['expr'] <= 0 or not ev.is_constant(link['expr']):
            return False
        coverage = float(np.max(ev.value(link, np.ones(1))[..., :1]))
        if masked:
            return coverage < float(props.get('OpacityMaskClipValue', DEFAULT_OPACITY_MASK_CLIP))
        return coverage <= 0.0

    def _emission(self, mr, root, params, coordinate, shape):
        """HxWx3 of the light a lit surface gives off itself, the sky's share
        left out, or None when it gives off none worth drawing: the ads and
        the lamps whose DiffuseColor is black and whose picture is emissive."""
        ev = Evaluator(self, mr, params, coordinate)
        ev.cube = 0.0
        link = ev.inputs(root).get('EmissiveColor')
        if not link or link['expr'] <= 0:
            return None
        try:
            v = ev.value(link, np.zeros(3))
        except (IndexError, ValueError):
            return None
        v = v[..., :3] if v.shape[-1] >= 3 else np.repeat(v[..., :1], 3, -1)
        v = np.broadcast_to(v, shape + (3,)) if v.ndim == 1 else resize(v, shape)
        v = to_srgb(v)
        return v if float(v.max()) >= EMISSION_MIN else None

    def _normal(self, ev, ins, shape):
        """The root's Normal input as a tangent-space map, or None.

        Evaluated in the -1..1 the original's shader works in, and stored back in
        0..1: DO NOT evaluate on the stored values, or every graph that adds two
        maps, or blends one with a constant (0, 0, 1), comes out as no normal.
        Two things are not maps and must not become one: a Normal that evaluates
        to a constant, and a Normal whose graph this baker cannot follow -- an
        unsupported node contributes a flat 0.5, which read as a normal tilts
        every pixel of the surface sideways.

        Green is left as the original stores it, NORMAL_FLIP_GREEN off: the
        two engines turn out to agree, and inverting it lit every bevel from
        the wrong side.
        """
        link = ins.get('Normal')
        if not link or link['expr'] <= 0:
            return None
        ev.unpack = True
        try:
            value = ev.value(link, np.zeros(3))
        except (IndexError, ValueError):
            return None
        finally:
            ev.unpack = False
        if value.ndim < 2 or value.shape[-1] < 3:
            return None
        shape = shape or value.shape[:2]
        vector = resize(value[..., :3], shape)
        rgb = vector / np.maximum(np.linalg.norm(vector, axis=-1, keepdims=True), 1e-6) * 0.5 + 0.5
        if float(rgb[..., 2].mean()) < NORMAL_MIN_BLUE:
            return None
        if max(abs(float(rgb[..., c].mean()) - 0.5) for c in (0, 1)) > NORMAL_MAX_TANGENT_BIAS:
            return None
        if NORMAL_FLIP_GREEN:
            rgb[..., 1] = 1.0 - rgb[..., 1]
        return np.concatenate([rgb, np.ones(shape + (1,))], -1)

    def _mirror(self, mr, root, params, coordinate, shape):
        """(albedo HxWx3, mirror share HxW, sheen share, diffuse HxWx3 with
        the cube at 0) where a cube map puts the sky into the surface, or None.

        Evaluated with the cube at 0 and at 1: what changes is the part of the
        colour that comes from the sky. Through DiffuseColor that is a masked
        mirror (a facade's windows) and becomes metallic per pixel; through
        EmissiveColor it is a wet or polished sheen added over the whole
        surface (a stormdrain floor, a pipe) and becomes a clearcoat only --
        drawn metallic, the airlock floor was a mirror showing the sky indoors.
        A surface whose diffuse comes from the cube almost everywhere is using
        it as ambient light, not as a mirror: no mirror there, and the colour
        is the one the cube really has. The Shard's towers are nothing else.

        What a Fresnel node lets through only at a grazing angle is a sheen as
        well. DO NOT draw it metallic: the helipad's cube is multiplied by 25
        there, and its painted deck was a mirror of the crates on it."""
        colours = {}
        fresnel_seen = False
        for cube in (0.0, 1.0, None, 'facing'):
            ev = Evaluator(self, mr, params, coordinate)
            ev.cube = cube
            if cube == 'facing':
                ev.cube, ev.fresnel = 1.0, 0.0
            ins = ev.inputs(root)
            for key in ('DiffuseColor', 'EmissiveColor'):
                link = ins.get(key)
                v = np.zeros(3)
                if link and link['expr'] > 0:
                    try:
                        v = ev.value(link, np.zeros(3))
                    except (IndexError, ValueError):
                        return None
                v = v[..., :3] if v.shape[-1] >= 3 else np.repeat(v[..., :1], 3, -1)
                colours[(key, cube)] = np.broadcast_to(v, shape + (3,)) if v.ndim == 1 else resize(v, shape)
            fresnel_seen = fresnel_seen or ev._fresnel_seen
        diffuse = colours[('DiffuseColor', 0.0)]
        mirror_sky = colours[('DiffuseColor', 1.0)] - diffuse
        sheen_sky = colours[('EmissiveColor', 1.0)] - colours[('EmissiveColor', 0.0)]
        albedo = np.clip(within_white(diffuse + mirror_sky), 0.0, 1.0)
        actual = np.clip(within_white(colours[('DiffuseColor', None)]), 0.0, 1.0)
        brightness = np.maximum(albedo.mean(-1), 1e-3)
        mirror = np.clip(np.abs(mirror_sky).mean(-1) / brightness, 0.0, 1.0)
        if mirror.mean() > MIRROR_AMBIENT_SHARE:
            mirror = np.zeros_like(mirror)
            albedo = diffuse = actual
        grazing = 0.0
        if fresnel_seen and mirror.max() > 0.0:
            whole = float(mirror.mean())
            facing = np.maximum(colours[('DiffuseColor', 'facing')] - diffuse, 0.0)
            albedo = np.clip(within_white(diffuse + facing), 0.0, 1.0)
            mirror = np.clip(facing.mean(-1) / np.maximum(albedo.mean(-1), 1e-3), 0.0, 1.0)
            grazing = max(whole - float(mirror.mean()), 0.0)
        sheen = max(grazing, float(np.clip(np.abs(sheen_sky).mean(-1) / brightness, 0.0, 1.0).mean()))
        if mirror.max() < 0.05 and sheen < 0.01:
            return None
        return albedo, mirror, sheen, diffuse

    def _ripples(self, mr, root, params):
        """(normal map, the coordinate it is baked in) of a Normal made of panned
        layers, or None: as they lie at time 0, in one tile of the coarsest."""
        coordinate = None
        for _ in range(2):
            ev = Evaluator(self, mr, params, coordinate)
            ev.follow_panners = True
            ins = ev.inputs(root)
            normal = self._normal(ev, ins, None)
            layers = [c for _, c in ev.coords if c[0] != 'computed' and c[1] and c[2]]
            if normal is None or not layers:
                return None
            coordinate = min(layers, key=lambda c: abs(c[1] * c[2]))
        return normal, coordinate

    def _reflection(self, mr, root, params, coordinate, shape):
        """What the original adds to a surface out of its cube map:
        (diffuse HxWx3 without the cube, the factor taken out of it to keep it
        under white, description, {'diffuse' | 'emissive': share HxWx3}), or
        None where that is nothing.

            DiffuseColor  = diffuse * level  + cube(R) * share_d * fresnel
            EmissiveColor = emissive         + cube(R) * share_e * fresnel

        `description` holds the rest, for the shader: the cube's name, `basis`
        (rows) and `space` and `by` taking the reflection vector to the
        direction the graph looks the cube up by, and `fresnel` (factor facing
        the surface, factor along it, exponent, whether the graph gives the node
        the surface's own normal). A share is a map, or `diffuse` / `emissive`
        in the description: a colour the map is multiplied by, or the whole
        share where there is no map.

        A graph is close to linear in its cube, so the share is taken through
        the cube's own average: a desaturated, powered or one-channel cube keeps
        its level at the cost of some contrast. A graph of two cubes is not
        linear in either (the sea multiplies them), so it gets one cube of its
        own, the graph evaluated in every direction: _composite_cube()."""
        def colours(cube, fresnel, at=coordinate, directions=None):
            ev = Evaluator(self, mr, params, at)
            ev.cube, ev.fresnel, ev.directions = cube, fresnel, directions
            ins = ev.inputs(root)
            out = {}
            for kind, name in (('diffuse', 'DiffuseColor'), ('emissive', 'EmissiveColor')):
                link = ins.get(name)
                v = ev.value(link, np.zeros(3)) if link and link['expr'] > 0 else np.zeros(3)
                out[kind] = v[..., :3] if v.shape[-1] >= 3 else np.repeat(v[..., :1], 3, -1)
            return out, ev

        try:
            _, seen = colours(None, None)
            if not seen.cubes:
                return None
            lookups = {}
            for reader, ref, link in seen.cubes:
                name = self.cube_name(reader, ref)
                if name is None or self.cube_faces(reader, ref) is None:
                    self.stats['cube_not_read'] += 1
                    return None
                lookups[(name,) + seen.cube_lookup_of(link)] = (reader, ref)
            if len({k[0] for k in lookups}) == 1:
                (name, by, space, basis), (reader, ref) = next(iter(lookups.items()))
                faces = self.cube_faces(reader, ref)
                average = faces.mean(axis=(0, 1, 2))
            else:
                by, space, basis = 'reflection', next(iter(lookups))[2], IDENTITY
                if len({k[1:3] for k in lookups}) > 1:
                    self.stats['cube_lookups_differ'] += 1
                name, faces, average = self._composite_cube(mr, root, colours)
            lit = [{k: resize(v, shape) if v.ndim == 3 else np.broadcast_to(v, shape + (3,))
                    for k, v in colours(cube, fresnel)[0].items()}
                   for fresnel in (0.0, 1.0) for cube in (0.0, None)]
            diffuse = colours(0.0, None)[0]['diffuse']
        except (IndexError, ValueError) as error:
            self.stats['reflection_error ' + type(error).__name__] += 1
            return None
        diffuse = resize(diffuse, shape) if diffuse.ndim == 3 else np.broadcast_to(diffuse, shape + (3,))
        added = {k: (np.maximum(lit[1][k] - lit[0][k], 0.0), np.maximum(lit[3][k] - lit[2][k], 0.0))
                 for k in ('diffuse', 'emissive')}
        if max(float(a.max()) for pair in added.values() for a in pair) < REFLECTION_MIN:
            return None
        facing, along = (sum(float(pair[k].sum()) for pair in added.values()) for k in (0, 1))
        strongest = 0 if facing > along else 1
        whole = max(facing, along)
        description = {'name': name, 'by': by, 'space': space, 'basis': [round(float(v), 4) for v in basis],
                       'fresnel': [round(facing / whole, 4), round(along / whole, 4), seen.fresnel_exponent,
                                   seen.fresnel_normal]}
        maps = {}
        # Where a channel of the cube is black the grey of it says the share.
        average = np.where(average > CUBE_MIN_LEVEL, average, max(float(average.mean()), CUBE_MIN_LEVEL))
        for kind, pair in added.items():
            share = pair[strongest] / average
            # Under the brightest few: a mask of them alone keeps its own scale.
            top = float(np.percentile(share, 99.5))
            top = top if top > 0.0 else float(share.max())
            if float(pair[strongest].max()) < REFLECTION_MIN:
                continue
            if float(np.ptp(share, axis=(0, 1)).max()) <= UNIFORM_SHARE * top:
                description[kind] = [round(float(v), 4) for v in share.mean(axis=(0, 1))]
            else:
                description[kind] = [round(top, 4)] * 3
                maps[kind] = np.clip(share / top, 0.0, 1.0)
        self._keep_cube(name, faces)
        level = max(1.0, float(np.percentile(diffuse, 99.5)))
        return np.clip(diffuse / level, 0.0, 1.0), level, description, maps

    def _composite_cube(self, mr, root, colours):
        """(name, faces, average) of what a graph of several cubes adds in every
        direction, its textures as their averages."""
        plain = ('none', 1.0, 1.0)
        directions = cube_directions(CUBE_FACE_MAX)

        def total(cube, looking=None):
            return sum(colours(cube, None, plain, looking)[0].values())

        faces = np.stack([np.broadcast_to(np.maximum(total(None, d) - total(0.0), 0.0), d.shape) for d in directions])
        # The shares are taken with every cube at its average, so this is what
        # one share of the composite stands for.
        average = np.maximum(total(None) - total(0.0), 0.0)
        top = max(float(faces.max()), CUBE_MIN_LEVEL)
        self.stats['composite_cube'] += 1
        # Encoded to a texture, so brought under white; the shares carry the rest.
        name = '%s.%s#sky' % (os.path.splitext(mr.label)[0], mr.pkg.full_name(root))
        return name, faces / top, average / top

    def _collect_params(self, mr, idx, params, baker=None, depth=0):
        """Walk MaterialInstanceConstant parents collecting overrides, nearest
        first; returns the root Material. `baker`, if given, collects the Beast
        baker's colour the same way -- see baker_tint in _bake()."""
        pkg = mr.pkg
        if pkg.class_of(pkg.exports[idx - 1]) == 'Material':
            return mr, idx
        chain = expression_chain(mr, idx)
        for (n, _typ, _extra, q, sz, _arr) in chain:
            if n not in ('VectorParameterValues', 'ScalarParameterValues', 'TextureParameterValues'):
                continue
            count = struct.unpack_from('<i', mr.d, q)[0]
            p, end = q + 4, q + sz
            for _ in range(count):
                _ok, tags, p = mr._chain(p, end)
                entry = {t[0]: t for t in tags}
                if 'ParameterName' not in entry or 'ParameterValue' not in entry:
                    continue
                name = mr.nm(struct.unpack_from('<i', mr.d, entry['ParameterName'][3])[0])
                vq = entry['ParameterValue'][3]
                if n == 'VectorParameterValues':
                    value = np.array(struct.unpack_from('<4f', mr.d, vq))
                elif n == 'ScalarParameterValues':
                    value = struct.unpack_from('<f', mr.d, vq)[0]
                else:
                    value = (mr, struct.unpack_from('<i', mr.d, vq)[0])
                params.setdefault(name, value)
        values = {n: mr._value(t, x, q, s) for (n, t, x, q, s, _a) in chain}
        if baker is not None:
            if 'override' not in baker and 'BakerColorOverride' in values:
                baker['override'] = values['BakerColorOverride'] is True
            colour = values.get('BakerColor')
            if 'color' not in baker and isinstance(colour, tuple) and colour[0] == 'color':
                baker['color'] = [float(c) for c in colour[1:4]]
        parent = values.get('Parent')
        if not isinstance(parent, tuple) or depth > 8:
            return None, None
        pr, pi = self.resolve(mr, parent[1])
        return self._collect_params(pr, pi, params, baker, depth + 1) if pr else (None, None)


class Evaluator:
    """Expression graph of one root Material, evaluated per pixel with numpy.

    Values are arrays whose last axis is the channel count (1-4); a constant
    has no spatial axes and broadcasts. The first texture sample fixes the
    image size; later samples are resampled onto it.
    """

    def __init__(self, baker, mr, params, coordinate=None, alone=False):
        self.baker = baker
        self.coordinate_filter = coordinate
        # Only the samples on that very coordinate, not those repeating within it.
        self.alone = alone
        self.mr = mr
        self.params = params
        self.shape = None
        self.coords = []
        self.unsupported = collections.Counter()
        # A cube map sample's value, or None for the cube's own average colour.
        self.cube = None
        # HxWx3 reflection vectors to sample the cubes along, instead of either.
        self.directions = None
        # What a Fresnel node is, or None for FRESNEL_FACING.
        self.fresnel = None
        # The first Fresnel met: its exponent, and whether it is given a normal.
        self.fresnel_exponent = FRESNEL_EXPONENT
        self.fresnel_normal = False
        self._fresnel_seen = False
        # Every cube sampled: (reader, reference, coordinate link).
        self.cubes = []
        # Samples as the original's shader has them: normal maps in -1..1.
        self.unpack = False
        # A panned coordinate read as the one it pans, where it stands at time 0.
        self.follow_panners = False
        # The vector standing in for the reflection or camera vector while a
        # cube's lookup is worked out, which of them it met, and its space.
        self._vector = None
        self._looks = set()

    def inputs(self, idx):
        return {n: _link(self.mr, q, sz) for (n, _typ, extra, q, sz, _arr) in expression_chain(self.mr, idx)
                if extra and ('ExpressionInput' in extra or 'MaterialInput' in extra)}

    def reaches_cube(self, idx, depth=0, seen=None):
        """Whether a cube map sample feeds expression `idx`."""
        seen = set() if seen is None else seen
        if idx in seen or depth > 32:
            return False
        seen.add(idx)
        pkg = self.mr.pkg
        cls = pkg.class_of(pkg.exports[idx - 1])
        if 'Cube' in cls:
            return True
        if cls == 'MaterialExpressionTextureSample':
            ref = (self.props(idx).get('Texture') or (None, 0))[1]
            if ref and self.mr.pkg.resolve(ref) and 'Cube' in str(self._class_of_ref(ref)):
                return True
        return any(self.reaches_cube(link['expr'], depth + 1, seen)
                   for link in self.inputs(idx).values() if link and link['expr'] > 0)

    def cube_lookup_of(self, link):
        """('reflection' | 'camera', 'tangent' | 'world', basis as nine numbers, row
        by row) taking a cube sample's coordinate from the vector it is made of.

        [ME:CONFIRMED CompilingShader-Material.usf] a ReflectionVector is
        TangentReflectionVector: DO NOT turn it to world space where the graph
        has no Transform. The original's generic cubes are looked up relative to
        the surface, a glint that slides over a pipe and not a room."""
        if not link or link['expr'] <= 0:
            return 'reflection', 'tangent', IDENTITY
        self._looks = set()
        try:
            columns = []
            for vector in (np.zeros(3), *np.eye(3)):
                self._vector = vector
                columns.append(np.broadcast_to(self.value(link, np.zeros(3))[..., :3], (3,)))
        except (IndexError, ValueError):
            return 'reflection', 'tangent', IDENTITY
        finally:
            self._vector = None
        by = 'camera' if self._looks >= {'camera'} and 'reflection' not in self._looks else 'reflection'
        space = 'world' if 'world' in self._looks else 'tangent'
        basis = np.stack(columns[1:], -1) - columns[0][:, None]
        if np.abs(columns[0]).max() > 1e-6 or abs(np.linalg.det(basis)) < 1e-9:
            # Not a turn of the vector: a bump offset, a constant.
            self.baker.stats['cube_lookup_not_linear'] += 1
            return by, space, IDENTITY
        return by, space, tuple(float(v) for v in basis.ravel())

    def _is_cube_sample(self, idx, cls, props):
        if 'Cube' in cls:
            return True
        if cls == 'MaterialExpressionTextureSample':
            ref = (props.get('Texture') or (None, 0))[1]
            return bool(ref) and 'Cube' in str(self._class_of_ref(ref))
        return False

    def _class_of_ref(self, ref):
        pkg = self.mr.pkg
        if ref > 0:
            return pkg.class_of(pkg.exports[ref - 1])
        return pkg.imports[-ref - 1].get('class', '')

    def is_constant(self, idx, depth=0):
        """Whether expression `idx` reaches nothing but CONSTANT_NODES."""
        cls = self.mr.pkg.class_of(self.mr.pkg.exports[idx - 1])
        if cls not in CONSTANT_NODES or depth > 32:
            return False
        return all(self.is_constant(link['expr'], depth + 1)
                   for link in self.inputs(idx).values() if link and link['expr'] > 0)

    def props(self, idx):
        return {name: self.mr._value(typ, extra, q, sz) for (name, typ, extra, q, sz, _arr) in expression_chain(self.mr, idx)}

    def value(self, link, default):
        if not link or link['expr'] <= 0:
            return default
        v = self.node(link['expr'])
        if link['mask'] is not None:
            if max(link['mask']) >= v.shape[-1]:
                # A missing alpha reads as 1; missing colour channels repeat the last.
                pad = [np.ones(v.shape[:-1] + (1,)) if k == 3 else v[..., -1:] for k in range(v.shape[-1], 4)]
                v = np.concatenate([v] + pad, -1)
            v = v[..., link['mask']]
        return v

    def node(self, idx):
        mr = self.mr
        cls = mr.pkg.class_of(mr.pkg.exports[idx - 1])
        props = self.props(idx)
        ins = self.inputs(idx)
        one, zero = np.ones(1), np.zeros(1)
        # A parameter whose name was never set is named 'None', and the
        # instance overriding it stores that name literally: read as a missing
        # name, every light card whose colour is one such parameter kept the
        # root's black default instead of the instance's colour.
        name = props.get('ParameterName', 'None')
        if self._is_cube_sample(idx, cls, props):
            # DO NOT let it into `coords`: its coordinate is a reflection vector,
            # and chosen as the one the image is baked in, every real texture of
            # the facade is reduced to its average and the tower comes out flat.
            reader, ref = mr, (props.get('Texture') or (None, 0))[1]
            if isinstance(self.params.get(name), tuple):
                reader, ref = self.params[name]
            self.cubes.append((reader, ref, ins.get('Coordinates')))
            if self.cube is not None:
                return np.full(4, self.cube)
            faces = self.baker.cube_faces(reader, ref) if self.directions is not None and ref else None
            if faces is not None:
                _, _, basis = self.cube_lookup_of(ins.get('Coordinates'))
                colour = cube_lookup(faces, self.directions @ np.reshape(basis, (3, 3)).T)
                return np.concatenate([colour, np.ones(colour.shape[:2] + (1,))], -1)
            colour = self.baker.cube_colour(reader, ref) if ref else None
            if colour is None:
                self.unsupported['cube map'] += 1
                return np.full(4, 0.5)
            return colour
        if cls in ('MaterialExpressionTextureSample', 'MaterialExpressionTextureSampleParameter2D'):
            reader, ref = mr, (props.get('Texture') or (None, 0))[1]
            if isinstance(self.params.get(name), tuple):
                reader, ref = self.params[name]
            link = ins.get('Coordinates')
            self.coords.append((bool(link and link['expr'] > 0), self.coordinate(link)))
            pixels = self.baker.sampled(reader, ref)
            if pixels is None:
                return np.array([0.0, 0.0, 1.0, 1.0]) if self.unpack else np.full(4, 0.5)
            if self.unpack and self.baker.is_normal_map(reader, ref):
                pixels = np.concatenate([pixels[..., :3] * 2.0 - 1.0, pixels[..., 3:]], -1)
            repeats = self.repeats(self.coords[-1][1])
            if repeats is None:
                return pixels.mean(axis=(0, 1))
            if self.shape is None:
                self.shape = pixels.shape[:2]
                if self.coordinate_filter is not None and not self.alone:
                    self.shape = tuple(side * LAYERED_SCALE for side in self.shape)
            return resize(pixels, self.shape) if repeats == (1, 1) else repeated(pixels, self.shape, repeats)
        if cls == 'MaterialExpressionTextureCoordinate':
            # A coordinate read as a VALUE, not as a sample's Coordinates: the
            # gradient a train tunnel darkens along. Read flat it became one
            # constant, and that constant through a pow() was black. The bake
            # holds one tile of `coordinate_filter`, so the gradient spans that
            # tile in proportion to their tilings, and repeats with it.
            shape = self.shape or COORDINATE_GRID
            tiling = (props.get('UTiling', 1.0), props.get('VTiling', 1.0))
            if self.baker._at is not None:
                return self.baker._at * np.array(tiling)
            base = self.coordinate_filter[1:] if self.coordinate_filter else (1.0, 1.0)
            u = np.linspace(0.0, 1.0, shape[1], endpoint=False) * (tiling[0] / (base[0] or 1.0))
            v = np.linspace(0.0, 1.0, shape[0], endpoint=False) * (tiling[1] / (base[1] or 1.0))
            self.baker.stats['coordinate_as_value'] += 1
            return np.stack(np.broadcast_arrays(u[None, :], v[:, None]), -1)
        if cls == 'MaterialExpressionConstant':
            return np.array([props.get('R', 0.0)])
        if cls == 'MaterialExpressionConstant2Vector':
            return np.array([props.get('R', 0.0), props.get('G', 0.0)])
        if cls in ('MaterialExpressionConstant3Vector', 'MaterialExpressionConstant4Vector'):
            # [ME:CONFIRMED] this engine stores the colour as R, G, B (, A)
            # floats, a channel left at 0 not written at all; not as a
            # LinearColor 'Constant'. Read as that, every constant colour came
            # out black: the Mall's blue-white bridge was solid black.
            c = np.array([props.get(k, 0.0) for k in 'RGBA'])
            return c[:3] if cls.endswith('3Vector') else c
        if cls == 'MaterialExpressionVectorParameter':
            v = self.params.get(name)
            if isinstance(v, np.ndarray):
                return v
            c = _linear_color(mr, idx, 'DefaultValue')
            return c if c is not None else np.zeros(4)
        if cls == 'MaterialExpressionScalarParameter':
            v = self.params.get(name)
            return np.array([v if isinstance(v, float) else props.get('DefaultValue', 0.0)])
        if cls in ('MaterialExpressionAdd', 'MaterialExpressionSubtract',
                   'MaterialExpressionMultiply', 'MaterialExpressionDivide'):
            neutral = one if cls in ('MaterialExpressionMultiply', 'MaterialExpressionDivide') else zero
            a, b = match(self.value(ins.get('A'), neutral), self.value(ins.get('B'), neutral))
            if cls == 'MaterialExpressionAdd':
                return a + b
            if cls == 'MaterialExpressionSubtract':
                return a - b
            if cls == 'MaterialExpressionMultiply':
                return a * b
            return a / np.where(b == 0, 1, b)
        if cls == 'MaterialExpressionLinearInterpolate':
            a, b = match(self.value(ins.get('A'), zero), self.value(ins.get('B'), one))
            t = self.value(ins.get('Alpha'), np.array([0.5]))[..., :1]
            a, t = match(a, t)
            b, t = match(b, t)
            return a + (b - a) * t
        if cls == 'MaterialExpressionConstantClamp':
            return np.clip(self.value(ins.get('Input'), zero), props.get('Min', 0.0), props.get('Max', 1.0))
        if cls == 'MaterialExpressionClamp':
            v = self.value(ins.get('Input'), zero)
            lo, hi = self.value(ins.get('Min'), zero)[..., :1], self.value(ins.get('Max'), one)[..., :1]
            v, lo = match(v, lo)
            v, hi = match(v, hi)
            return np.clip(v, lo, hi)
        if cls == 'MaterialExpressionOneMinus':
            return 1 - self.value(ins.get('Input'), zero)
        if cls == 'MaterialExpressionComponentMask':
            v = self.value(ins.get('Input'), np.zeros(4))
            keep = [k for k, c in enumerate('RGBA') if props.get(c) and k < v.shape[-1]]
            return v[..., keep] if keep else v
        if cls == 'MaterialExpressionAppendVector':
            a, b = broadcast_space(self.value(ins.get('A'), zero), self.value(ins.get('B'), zero))
            return np.concatenate([a, b], -1)
        if cls == 'MaterialExpressionDesaturation':
            v = self.value(ins.get('Input'), np.zeros(3))
            base = v[..., :3] if v.shape[-1] >= 3 else v
            gray = base.mean(-1, keepdims=True)
            pct = self.value(ins.get('Percent'), one)[..., :1]
            base, gray = match(base, gray)
            base, pct = match(base, pct)
            return base + (gray - base) * pct
        if cls == 'MaterialExpressionPower':
            base = np.clip(self.value(ins.get('Base'), one), 0, None)
            base, exponent = match(base, self.value(ins.get('Exponent'), one)[..., :1])
            return base ** exponent
        if cls == 'MaterialExpressionStaticComponentMaskParameter':
            # Its channels are DefaultR..DefaultA, not R..A, and a channel left
            # off is not written at all. Static parameter overrides are not
            # collected, so the root's defaults are what a bake gets.
            v = self.value(ins.get('Input'), np.zeros(4))
            keep = [k for k, c in enumerate('RGBA') if props.get('Default' + c) and k < v.shape[-1]]
            return v[..., keep] if keep else v
        if cls == 'MaterialExpressionIf':
            a, b = match(self.value(ins.get('A'), zero), self.value(ins.get('B'), zero))
            a, b = a[..., :1], b[..., :1]
            greater = self.value(ins.get('AGreaterThanB'), zero)
            less = self.value(ins.get('ALessThanB'), zero)
            equal = self.value(ins.get('AEqualsB'), greater)
            greater, less = match(greater, less)
            greater, equal = match(greater, equal)
            less, equal = match(less, equal)
            cond_g, greater = match(a > b, greater)
            cond_l, less = match(a < b, less)
            return np.where(cond_g, greater, np.where(cond_l, less, equal))
        if cls == 'MaterialExpressionCosine':
            period = props.get('Period', 1.0) or 1.0
            return np.cos(self.value(ins.get('Input'), zero) * (2.0 * math.pi / period))
        if cls == 'MaterialExpressionFresnel':
            # View-dependent: 0 head-on, 1 at a grazing angle. A bake has no
            # camera, and most of a surface is seen closer to head-on than to
            # its silhouette. A dial.
            if not self._fresnel_seen:
                self._fresnel_seen = True
                exponent = self.value(ins.get('Exponent'), None) if ins.get('Exponent') else None
                self.fresnel_exponent = float(np.mean(exponent)) if exponent is not None \
                    else float(props.get('Exponent', FRESNEL_EXPONENT))
                self.fresnel_normal = bool(ins.get('Normal') and ins['Normal']['expr'] > 0)
            return np.array([FRESNEL_FACING if self.fresnel is None else self.fresnel])
        if cls in ('MaterialExpressionReflectionVector', 'MaterialExpressionCameraVector') and self._vector is not None:
            self._looks.add('camera' if 'Camera' in cls else 'reflection')
            return self._vector
        if cls == 'MaterialExpressionTransform' and self._vector is not None:
            # World is the default and is not written.
            if 'TransformType' not in props:
                self._looks.add('world')
            return self.value(ins.get('Input'), np.zeros(3))
        if cls == 'MaterialExpressionNormalize':
            v = self.value(ins.get('VectorInput'), np.zeros(3))
            return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
        if cls in ('MaterialExpressionStaticSwitchParameter', 'MaterialExpressionStaticSwitch'):
            on = props.get('DefaultValue', False)
            return self.value(ins.get('A') if on else ins.get('B'), zero)
        self.unsupported[cls] += 1
        return np.array([0.5])

    def repeats(self, coordinate):
        """(down, across) times a sample on `coordinate` repeats in the baked tile,
        or None when it does not. To a whole number, or the tile would show a seam."""
        base = self.coordinate_filter
        if base is None or coordinate == base:
            return (1, 1)
        if self.alone or coordinate[0] != base[0] or 'computed' in (coordinate[0], base[0]):
            return None
        across, down = (abs(coordinate[k] / base[k]) if base[k] else 0.0 for k in (1, 2))
        if min(across, down) < 0.75:
            return None
        return (max(1, round(down)), max(1, round(across)))

    def coordinate(self, link):
        """(uv set, u tiling, v tiling) feeding a sample, through static switches."""
        if not link or link['expr'] <= 0:
            return PLAIN_COORDINATE
        idx = link['expr']
        for _ in range(8):
            cls = self.mr.pkg.class_of(self.mr.pkg.exports[idx - 1])
            props = self.props(idx)
            if cls == 'MaterialExpressionTextureCoordinate':
                return (props.get('CoordinateIndex', 0), props.get('UTiling', 1.0), props.get('VTiling', 1.0))
            moved = {'MaterialExpressionPanner': 'Coordinate', 'MaterialExpressionAdd': 'A'}.get(cls)
            if self.follow_panners and moved:
                nxt = self.inputs(idx).get(moved)
                if not nxt or nxt['expr'] <= 0:
                    return PLAIN_COORDINATE
                idx = nxt['expr']
                continue
            if not cls.startswith('MaterialExpressionStaticSwitch'):
                return ('computed', 1.0, 1.0)
            nxt = self.inputs(idx).get('A' if props.get('DefaultValue', False) else 'B')
            if not nxt or nxt['expr'] <= 0:
                return PLAIN_COORDINATE
            idx = nxt['expr']
        return ('computed', 1.0, 1.0)


def expression_chain(mr, idx):
    """Tagged properties of a material or expression node, read from the start
    of the object. DO NOT use MapReader.chain_of() here: it keeps the LONGEST
    chain found at any offset, and a Multiply whose A input is a five-field
    ExpressionInput struct then reads as that struct, losing A and B."""
    export = mr.pkg.exports[idx - 1]
    end = export['offset'] + export['size']
    for offset in (4, 0):
        ok, chain, _native = mr._chain(export['offset'] + offset, end)
        if ok and chain:
            return chain
    return mr.chain_of(idx)[0]


def material_props(mr, idx):
    """A material's or instance's own properties by name. DO NOT read them with
    MapReader.props(): one with few of them loses them to a struct inside it, as
    expression_chain() says. The painted lines, a modulate decal of four
    properties, came out opaque that way and glowed across every dark wall."""
    return {name: mr._value(typ, extra, q, sz) for (name, typ, extra, q, sz, _arr) in expression_chain(mr, idx)}


def _link(mr, q, sz):
    """An ExpressionInput is itself tagged: Expression plus MaskR/G/B/A flags."""
    _ok, tags, _ = mr._chain(q, q + sz)
    out = {'expr': 0, 'mask': None}
    masks = []
    for (tn, _tt, _tx, tq, _tsz, _ta) in tags:
        v = struct.unpack_from('<i', mr.d, tq)[0]
        if tn == 'Expression':
            out['expr'] = v
        elif tn in ('MaskR', 'MaskG', 'MaskB', 'MaskA') and v:
            masks.append('RGBA'.index(tn[-1]))
    out['mask'] = masks or None
    return out


def _linear_color(mr, idx, name):
    for (n, _typ, extra, q, sz, _arr) in expression_chain(mr, idx):
        if n == name and extra == 'LinearColor' and sz == 16:
            return np.array(struct.unpack_from('<4f', mr.d, q))
    return None


def match(a, b):
    return broadcast_space(*broadcast_channels(a, b))


def broadcast_channels(a, b):
    ca, cb = a.shape[-1], b.shape[-1]
    if ca == cb:
        return a, b
    if ca == 1:
        return np.repeat(a, cb, -1), b
    if cb == 1:
        return a, np.repeat(b, ca, -1)
    n = min(ca, cb)
    return a[..., :n], b[..., :n]


def broadcast_space(a, b):
    if a.ndim == b.ndim:
        if a.ndim == 3 and a.shape[:2] != b.shape[:2]:
            b = resize(b, a.shape[:2])
        return a, b
    if a.ndim == 3:
        return a, np.broadcast_to(b, a.shape[:2] + b.shape[-1:])
    return np.broadcast_to(a, b.shape[:2] + a.shape[-1:]), b


def cube_directions(side):
    """6 x side x side x 3: the direction each texel of a cube map is looked up
    by, faces in CUBE_FACES order. The original's axes; Direct3D's layout."""
    at = (np.arange(side) + 0.5) / side * 2.0 - 1.0
    s, t = np.meshgrid(at, at)
    one = np.ones_like(s)
    faces = [(one, -t, -s), (-one, -t, s), (s, one, t), (s, -one, -t), (s, -t, one), (-s, -t, -one)]
    return np.stack([np.stack(f, -1) for f in faces])


def cube_lookup(faces, directions):
    """The texel of `faces` each of `directions` (..., 3) meets: cube_directions
    the other way round."""
    d = np.asarray(directions, dtype=float)
    size = np.abs(d)
    axis = size.argmax(-1)
    major = np.take_along_axis(d, axis[..., None], -1)[..., 0]
    x, y, z = d[..., 0], d[..., 1], d[..., 2]
    sign = np.where(major < 0, -1.0, 1.0)
    s = np.choose(axis, [-sign * z, x, sign * x])
    t = np.choose(axis, [-y, sign * z, -y])
    scale = np.maximum(np.abs(major), 1e-9)
    side = faces.shape[1]
    column, row = (np.clip(((v / scale + 1.0) * 0.5 * side).astype(int), 0, side - 1) for v in (s, t))
    return faces[axis * 2 + (major < 0), row, column]


def png_base64(pixels):
    """A float image (h, w, 1 | 3 | 4) in 0..1 as a base64 PNG string.

    PNG, not raw bytes: a bake is mostly flat colour and compresses 5 to 20
    times, which is what keeps materials.json readable by the Godot side once
    the bakes are 256 or 512 px. Stdlib only: IHDR, one filter-0 IDAT, IEND.
    """
    h, w, channels = pixels.shape
    colour_type = {1: 0, 3: 2, 4: 6}[channels]
    rows = (pixels * 255 + 0.5).astype(np.uint8)
    raw = b''.join(b'\x00' + rows[y].tobytes() for y in range(h))

    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body) & 0xFFFFFFFF)

    png = (b'\x89PNG\r\n\x1a\n'
           + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, colour_type, 0, 0, 0))
           # LEVEL 1, not 9. A bake is a regenerable intermediate and the
           # compression was 44% of a chapter's extraction; level 1 is four
           # times faster and a fifth larger.
           + chunk(b'IDAT', zlib.compress(raw, 1))
           + chunk(b'IEND', b''))
    return base64.b64encode(png).decode('ascii')


def _loi_colour(ev, ins, params, depth=12):
    """The LOI_Color a material fades towards, or None when it has no such
    parameter. Walked from the root's inputs rather than scanned for over the
    whole package: a material names the parameter once, in its own graph."""
    if isinstance(params.get('LOI_Color'), np.ndarray):
        return params['LOI_Color']
    seen = set()
    queue = [link['expr'] for link in ins.values() if link and link['expr'] > 0]
    while queue and depth > 0:
        nxt = []
        for idx in queue:
            if idx in seen:
                continue
            seen.add(idx)
            props = ev.props(idx)
            if props.get('ParameterName') == 'LOI_Color':
                colour = _linear_color(ev.mr, idx, 'DefaultValue')
                if colour is not None:
                    return colour
            nxt += [link['expr'] for link in ev.inputs(idx).values() if link and link['expr'] > 0]
        queue = nxt
        depth -= 1
    return None


def resize(img, shape):
    h, w = shape
    if img.shape[:2] == (h, w):
        return img
    return img[np.arange(h) * img.shape[0] // h][:, np.arange(w) * img.shape[1] // w]


def repeated(img, shape, times):
    """`img` tiled `times` (down, across) into `shape`, each repeat averaged down to
    its own size: picked pixel by pixel, a fine layer turns to noise."""
    for axis in (0, 1):
        want = max(1, shape[axis] // times[axis])
        while img.shape[axis] >= 2 * want and img.shape[axis] % 2 == 0:
            a = np.moveaxis(img, axis, 0)
            img = np.moveaxis((a[0::2] + a[1::2]) * 0.5, 0, axis)
    at = [((np.arange(side) + 0.5) * n / side % 1.0 * have).astype(int)
          for side, n, have in zip(shape, times, img.shape)]
    return img[at[0]][:, at[1]]


def unchunk(raw):
    tag, _block, _csize, usize = struct.unpack_from('<4I', raw, 0)
    if tag != CHUNK_TAG:
        raise ExtractError('compressed mip without a chunk tag')
    p, blocks, total = 16, [], 0
    while total < usize:
        bc, bu = struct.unpack_from('<2I', raw, p)
        p += 8
        blocks.append((bc, bu))
        total += bu
    out = b''
    for bc, bu in blocks:
        out += LZOCompressor.decompress(raw[p:p + bc], bu)
        p += bc
    return out


def decode_dxt(data, w, h, fmt):
    bw, bh = max(1, (w + 3) // 4), max(1, (h + 3) // 4)
    step = 8 if fmt == 'PF_DXT1' else 16
    blocks = np.frombuffer(data[:bw * bh * step], dtype=np.uint8).reshape(bh * bw, step)
    color = blocks[:, step - 8:]
    c0 = color[:, 0].astype(np.uint16) | (color[:, 1].astype(np.uint16) << 8)
    c1 = color[:, 2].astype(np.uint16) | (color[:, 3].astype(np.uint16) << 8)

    def rgb(c):
        return np.stack([((c >> 11) & 31) * 255 / 31, ((c >> 5) & 63) * 255 / 63, (c & 31) * 255 / 31], -1)
    p0, p1 = rgb(c0), rgb(c1)
    four = (c0 > c1) | (fmt != 'PF_DXT1')
    p2 = np.where(four[:, None], (2 * p0 + p1) / 3, (p0 + p1) / 2)
    p3 = np.where(four[:, None], (p0 + 2 * p1) / 3, 0)
    palette = np.stack([p0, p1, p2, p3], 1)
    bits = color[:, 4:8].astype(np.uint32)
    index = bits[:, 0] | (bits[:, 1] << 8) | (bits[:, 2] << 16) | (bits[:, 3] << 24)
    sel = np.stack([(index >> (2 * k)) & 3 for k in range(16)], 1)
    px = np.take_along_axis(palette, sel[:, :, None].repeat(3, 2), 1)
    if fmt == 'PF_DXT1':
        alpha = np.where((~four[:, None]) & (sel == 3), 0.0, 255.0)
    else:
        a0, a1 = blocks[:, 0].astype(float), blocks[:, 1].astype(float)
        abits = np.zeros(len(blocks), dtype=np.uint64)
        for k in range(6):
            abits |= blocks[:, 2 + k].astype(np.uint64) << np.uint64(8 * k)
        asel = np.stack([(abits >> np.uint64(3 * k)) & np.uint64(7) for k in range(16)], 1).astype(int)
        table = np.zeros((len(blocks), 8))
        table[:, 0], table[:, 1] = a0, a1
        big = a0 > a1
        for k in range(2, 8):
            table[:, k] = np.where(big, ((8 - k) * a0 + (k - 1) * a1) / 7, 0)
        for k in range(2, 6):
            table[:, k] = np.where(big, table[:, k], ((6 - k) * a0 + (k - 1) * a1) / 5)
        table[:, 6] = np.where(big, table[:, 6], 0)
        table[:, 7] = np.where(big, table[:, 7], 255)
        alpha = np.take_along_axis(table, asel, 1)
    rgba = np.concatenate([px, alpha[:, :, None]], -1).reshape(bh, bw, 4, 4, 4).transpose(0, 2, 1, 3, 4)
    return rgba.reshape(bh * 4, bw * 4, 4)[:h, :w] / 255.0
