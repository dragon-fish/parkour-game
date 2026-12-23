"""Level config, package inference, decompression cache and shared-package index."""
import json
import os
import re
import struct
import subprocess
import sys

from common import ExtractError, TOOLS
from mapdump import MapReader

# Config schema. Every key the extractor reads is listed here with its default;
# a key not in this table is an error, so a typo cannot silently do nothing.
#
#   id              str   required   output names default from it
#   chapter         str   required   directory under CookedPC/Maps
#   sections        list  []         [{name: "StdP"}]; each infers its packages
#   packages        list  []         extra package file names, loaded as-is
#   exclude_meshes  list  []         mesh names never placed
#   exclude_actors  list  []         placements never made, as package.name: a twin the
#                                    original parks where our own mover has to arrive (the
#                                    Mall's second lift car stands in its shaft's top stop)
#   collision_overrides dict {}      {mesh name, or package.actor for one placement:
#                                    "none" | "simple" | "per_poly" | "slide"}: a dial over
#                                    the original's collision class -- potted
#                                    bushes that stop a climb, a coarse hull that stands in
#                                    a corridor the original never loads it next to
#   anchor_filter   dict  null       {radius_m: 20}: keep placements near anchors
#   interior        bool  false      first shell build: Sun off, SDFGI on
#   initial_spawn   str   null       object name of the starting checkpoint/spawn
#   outputs         dict  {}         {geometry: res path, shell: res path}
#   texture_max_px  int   64         largest mip a material bake may use; the bake is
#                                    stored as raw RGBA in materials.json, so 256 is
#                                    16x the file of 64 (Stormdrain: 130 MB)
#   persistent      str   null       the chapter's *_p.me1; required only when the
#                                    directory holds two maps (SP01: Edge_p, Escape_p)
#   split_sections  bool  false      tag everything with the section it belongs to;
#                                    the builder then writes one scene per section
#   teleports       list  []         where the original cuts to a cutscene and the body
#                                    wakes elsewhere (TeleportVolume): {at: [x,y,z],
#                                    size: [x,y,z], to: checkpoint name or label}. SP07
#                                    rides a truck from the harbour into the ship's hold.
#   lifts           list  []         hand-configured lifts for the builder (Lift):
#                                    {car, stop_doors, travel, travel_time, door_open_offset,
#                                     door_time, call?}; actors as package.name. The car's own
#                                    doors are whatever is hard-attached to it. `call` names
#                                    the landing's button trigger (package.name, as a matinee
#                                    starts from it): the lift then waits closed until used.
#   floating_checkpoints list []     checkpoint labels the original leaves in mid-air
#                                    on purpose; verify_level does not ask for a floor
#   checkpoint_restores dict {}      what a respawn onto a checkpoint must put the level
#                                    into, keyed by its CheckpointName. Each value takes
#                                    `hide`, `show` and `play`, all lists of actors as
#                                    package.name (the same spelling `lifts` uses). The
#                                    original stages a respawn onto something mid-flight by
#                                    hiding the ordinary actor and un-hiding a twin that
#                                    stood there all along, then playing the TWIN's own
#                                    animation -- so `play` names the driven ACTOR, and the
#                                    sequence that drives it is kept even though nothing
#                                    this module can read ever starts it (a remote event
#                                    does). Stormdrain's `construction` is the worked case.
#   sounds          dict  {}         {original cue name: "res://assets/audio/x.ogg"}. The
#                                     original's audio is never extracted; the extractor
#                                     records only the NAME a sequence plays, and this maps
#                                     it onto a sound of our own. A name absent here makes
#                                     no emitter and no error: the public repo has to build
#                                     and run with no private config at all.
#   kismet_overrides dict {}         {node id: {key: value}}: patches to the chapter's Kismet
#                                    (kismet.py), laid over the exported node. For what the
#                                    original's data does not say, or says for a game with
#                                    AI in it: `spawn_yaw_deg` turns what an ActorFactory
#                                    spawns (the Subway's spawn points carry no rotation and
#                                    its tunnel pieces only tile one way round); `props`
#                                    merges into the node's own, so {"props": {"bOpen": true}}
#                                    opens a Gate that waits on enemies nobody spawns.
#   look            dict  {}         dials of the level's look the builder sets on its
#                                    Environment node (tools/me_level/me_environment.gd
#                                    exports), by name; judged against the reference shots
CONFIG_DEFAULTS = {
    'sections': [], 'packages': [], 'exclude_meshes': [], 'exclude_actors': [], 'collision_overrides': {}, 'anchor_filter': None,
    'interior': False, 'initial_spawn': None, 'outputs': {}, 'texture_max_px': 64,
    'persistent': None, 'split_sections': False, 'lifts': [], 'teleports': [], 'floating_checkpoints': [],
    'sounds': {}, 'look': {}, 'checkpoint_restores': {}, 'kismet_overrides': {},
}
CONFIG_REQUIRED = ('id', 'chapter')

# Suffixes that belong to a streaming section. Audio and localisation carry no
# geometry; TT_* packages are the time-trial mode, not the story level.
SECTION_SKIP = re.compile(r'(_aud|_loc_)', re.IGNORECASE)


def load_config(path):
    with open(path, encoding='utf-8') as fh:
        raw = json.load(fh)
    unknown = set(raw) - set(CONFIG_DEFAULTS) - set(CONFIG_REQUIRED)
    if unknown:
        raise ExtractError('unknown config keys %s in %s' % (sorted(unknown), path))
    for key in CONFIG_REQUIRED:
        if not raw.get(key):
            raise ExtractError('config %s lacks required key %r' % (path, key))
    config = dict(CONFIG_DEFAULTS)
    config.update(raw)
    for section in config['sections']:
        if not isinstance(section, dict) or not section.get('name'):
            raise ExtractError('every section must be a dict with a name: %r' % (section,))
    if not config['sections'] and not config['packages']:
        raise ExtractError('config %s names no sections and no packages' % path)
    return config


# The install is read-only to the extractor, so a second checkout (a git
# worktree) can read the main checkout's instead of linking one in: a link
# inside a worktree is followed by `git worktree remove` and deletes its target.
INSTALL_ENV = 'ME_INSTALL_DIR'


def find_install(project_root):
    install = os.environ.get(INSTALL_ENV) or os.path.join(project_root, '_local', 'mirrors edge')
    root = os.path.join(install, 'TdGame', 'CookedPC')
    if not os.path.isdir(root):
        raise ExtractError('Mirror\'s Edge install not found at %s' % root)
    return root


def persistent_package(chapter_dir, named=None):
    """The chapter's persistent level, e.g. Stormdrain_p.me1."""
    every = [f for f in os.listdir(chapter_dir) if f.lower().endswith('_p.me1')]
    # TT_ is the time-trial cut of a chapter and is not what "the chapter"
    # means, so it is never INFERRED. It can still be NAMED: SP00's guided
    # tutorials are TT_TutorialA01_p and its two siblings, which is the only
    # place in the game where a TT package is the level someone wants.
    found = [f for f in every if not f.startswith('TT_')]
    if named is not None:
        if named not in every:
            raise ExtractError('persistent %r is not one of %s in %s' % (named, every, chapter_dir))
        return named
    if len(found) != 1:
        raise ExtractError('expected one persistent *_p.me1 in %s, found %s' % (chapter_dir, found))
    return found[0]


def infer_section_packages(chapter_dir, prefix, section):
    """Packages of one streaming section plus the slices that touch it.

    `Stormdrain_StdP_Art.me1` belongs to StdP; `Stormdrain_Std-StdP_Slc.me1`
    is a slice between Std and StdP, so it belongs to both.
    """
    wanted = []
    head = (prefix + '_').lower()
    for name in sorted(os.listdir(chapter_dir)):
        low = name.lower()
        if not low.endswith('.me1') or not low.startswith(head) or SECTION_SKIP.search(low):
            continue
        stem = name[len(head):-4]
        first = stem.split('_', 1)[0]
        if first.lower() == section.lower() or section.lower() in [s.lower() for s in first.split('-')]:
            wanted.append(name)
    if not wanted:
        raise ExtractError('section %r matches no package under %s' % (section, chapter_dir))
    return wanted


def section_of(package, prefix, sections):
    """The one section a package belongs to, or '' for the chapter-wide layer.

    A slice `A-B_Slc` belongs to A, the section it leads out of; anything else
    to the section its name starts with. infer_section_packages() counts a
    slice on both sides because both sides LOAD it; ownership is a separate
    question with one answer, or the slice would be built twice.
    """
    stem = package[len(prefix):].rsplit('.', 1)[0]
    head = stem.split('_', 1)[0].split('-', 1)[0].lower()
    for name in sections:
        if head == name.lower():
            return name
    return ''


class PackageSet:
    """Decompressed map packages for one level, plus lazily indexed shared .upk files."""

    def __init__(self, project_root, config, cache_dir):
        self.cooked = find_install(project_root)
        self.chapter_dir = os.path.join(self.cooked, 'Maps', config['chapter'])
        if not os.path.isdir(self.chapter_dir):
            raise ExtractError('chapter directory not found: %s' % self.chapter_dir)
        self.cache_dir = cache_dir
        os.makedirs(cache_dir, exist_ok=True)
        self.persistent = persistent_package(self.chapter_dir, config['persistent'])
        prefix = self.persistent[:-len('_p.me1')]
        self._readers = {}
        self._upk_index = None
        self._texture_index = None
        names = []
        for section in config['sections']:
            names += infer_section_packages(self.chapter_dir, prefix, section['name'])
        # [ME:CONFIRMED] a package the persistent level never streams is never
        # in the game. Escape ships two elevator slices twice, _Slc and _Spt,
        # and streams only _Spt: with both, a second car stood in the shaft
        # and crushed whoever rode the first.
        streamed = self.streamed_packages() if names else set()
        self.unstreamed = list(dict.fromkeys(n for n in names if n[:-len('.me1')].lower() not in streamed))
        names = [n for n in names if n not in self.unstreamed] + config['packages']
        self.names = list(dict.fromkeys(names))
        for name in self.names:
            if not os.path.exists(os.path.join(self.chapter_dir, name)):
                raise ExtractError('package not found: %s' % name)

    def streamed_packages(self):
        """Lower-case names of every package the persistent level streams."""
        mr = self.reader(self.persistent)
        out = set()
        for i, e in enumerate(mr.pkg.exports, 1):
            if mr.pkg.class_of(e).startswith('LevelStreaming'):
                name = (mr.props(i)[0] or {}).get('PackageName')
                if name:
                    out.add(str(name).lower())
        if not out:
            raise ExtractError('%s streams no packages' % self.persistent)
        return out

    def reader(self, name):
        """MapReader over a map package in this chapter, decompressing once."""
        if name not in self._readers:
            self._readers[name] = _labelled(MapReader(self._decompressed(os.path.join(self.chapter_dir, name))), name)
        return self._readers[name]

    def shared_reader(self, package_name):
        """MapReader over a shared package by name (e.g. P_Renovation), or None."""
        key = 'upk:' + package_name.lower()
        if key not in self._readers:
            if self._upk_index is None:
                self._upk_index = {}
                for root, _dirs, files in os.walk(self.cooked):
                    for f in files:
                        stem, ext = os.path.splitext(f)
                        if ext.lower() in ('.upk', '.u'):
                            self._upk_index.setdefault(stem.lower(), os.path.join(root, f))
            path = self._upk_index.get(package_name.lower())
            self._readers[key] = _labelled(MapReader(self._decompressed(path)), package_name) if path else None
        return self._readers[key]

    def texture_sources(self, texture_name):
        """(reader, export index) of every Texture2D of that name in the shared
        .upk packages under CookedPC, indexed once (about three seconds).

        A map package carries copies of the textures its materials use with
        only the mips up to 64 px inline; the larger mips are flagged as stored
        elsewhere, and there is no .tfc in the install to hold them. The full
        texture is in its own shared package (Buildings/B_R_05.upk holds
        T_R_05_Facade_D at 2048), under the same name: every one of Stormdrain's
        4139 stripped textures was found that way.
        """
        if self._texture_index is None:
            self._texture_index = {}
            for root, _dirs, files in os.walk(self.cooked):
                for f in files:
                    path = os.path.join(root, f)
                    if not f.lower().endswith('.upk') or compression_flags(path) != 0:
                        continue
                    reader = _labelled(MapReader(path), os.path.splitext(f)[0])
                    for ti, e in enumerate(reader.pkg.exports, 1):
                        if reader.pkg.class_of(e) == 'Texture2D':
                            self._texture_index.setdefault(e['name'], []).append((reader, ti))
        return self._texture_index.get(texture_name, [])

    def cooked_reader(self, file_name):
        """MapReader over a top-level CookedPC file such as Engine.u."""
        key = 'cooked:' + file_name.lower()
        if key not in self._readers:
            self._readers[key] = _labelled(MapReader(self._decompressed(os.path.join(self.cooked, file_name))), file_name)
        return self._readers[key]

    def _decompressed(self, path):
        # Shared packages ship uncompressed (CompressionFlags 0); maps are LZO.
        if compression_flags(path) == 0:
            return path
        out = os.path.join(self.cache_dir, os.path.basename(path) + '.dec')
        if not os.path.exists(out):
            subprocess.run([sys.executable, os.path.join(TOOLS, 'ue3_decompress.py'), path, out],
                           check=True, capture_output=True)
        return out


def compression_flags(path):
    """CompressionFlags out of a UE3 package header (same walk as ue3_decompress.py)."""
    with open(path, 'rb') as fh:
        raw = fh.read(4096)
    off = 12
    slen, = struct.unpack_from('<i', raw, off); off += 4
    off += slen if slen >= 0 else -slen * 2
    off += 4 + 28 + 16
    gencount, = struct.unpack_from('<i', raw, off); off += 4
    off += gencount * 12 + 8
    return struct.unpack_from('<I', raw, off)[0]


def _labelled(reader, label):
    from lights import install_color_decoding
    reader.label = label
    install_color_decoding(reader)
    return reader


def import_path(pkg, index):
    """(root package, [outer names..., name]) of import #index (0-based)."""
    names = []
    entry = pkg.imports[index]
    while True:
        names.append(entry['name'])
        outer = entry.get('outer', 0)
        if outer < 0:
            entry = pkg.imports[-outer - 1]
            continue
        if outer > 0:
            # A forced export: the package or group the import lives in was
            # cooked INTO this package, as a Package export (Scraper's
            # M_FNMinimi). Its export chain spells the rest of the path.
            while outer > 0:
                export = pkg.exports[outer - 1]
                if pkg.class_of(export) != 'Package':
                    raise ExtractError('import %s has a %s export as outer' % (entry['name'], pkg.class_of(export)))
                names.append(export['name'])
                outer = export['outer_idx']
            if outer < 0:
                entry = pkg.imports[-outer - 1]
                continue
        root = names.pop()
        return root, list(reversed(names))


def resolved_props(packages, mr, idx, depth=0, widest=False):
    """Properties of export #idx with its WHOLE archetype chain merged, crossing
    into shared packages. Prefab instances (PF_*_Arc) keep their StaticMesh on
    an archetype component that lives in a prefab package; reading only the
    level package loses the mesh. `widest` as MapReader.chain_of()."""
    if depth > 16:
        raise ExtractError('%s: archetype chain too deep at export %d' % (mr.label, idx))
    chain, cur = [], idx
    while cur > 0:
        chain.append(cur)
        cur = mr.pkg.exports[cur - 1]['archetype']
    merged = {}
    if cur < 0:
        root, path = import_path(mr.pkg, -cur - 1)
        shared = packages.shared_reader(root)
        if shared is None:
            raise ExtractError('%s: archetype package %s is not installed' % (mr.label, root))
        target = find_export(shared, path)
        if target is None:
            raise ExtractError('%s: archetype %s not found in %s' % (mr.label, '.'.join(path), root))
        for key, value in resolved_props(packages, shared, target, depth + 1, widest)[0].items():
            # Object references are indices into the package that wrote them.
            if isinstance(value, tuple) and len(value) == 2 and value[0] == 'obj' and value[1]:
                value = ('ext', shared, value[1])
            merged[key] = value
    for i in reversed(chain):
        props, _ = mr.props(i, widest)
        if props:
            merged.update(props)
    return merged, mr


def find_export(mr, path):
    """1-based export index whose outer chain spells `path`, or None.

    Indexed by leaf name on first use: a material's every texture is looked up
    this way, and scanning tens of thousands of exports each time was an eighth
    of a chapter's extraction.
    """
    pkg = mr.pkg
    by_name = getattr(pkg, '_exports_by_name', None)
    if by_name is None:
        by_name = {}
        for i, e in enumerate(pkg.exports, 1):
            by_name.setdefault(e['name'], []).append(i)
        pkg._exports_by_name = by_name
    for i in by_name.get(path[-1], ()):
        e = pkg.exports[i - 1]
        names, outer = [e['name']], e['outer_idx']
        while outer > 0:
            names.append(pkg.exports[outer - 1]['name'])
            outer = pkg.exports[outer - 1]['outer_idx']
        if list(reversed(names)) == path:
            return i
    return None
