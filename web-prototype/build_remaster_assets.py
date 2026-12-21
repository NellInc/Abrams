#!/usr/bin/env python3
"""Stage authored presentation assets for local Godot Web QA.

The visitor's PC game and optional Genesis ROM are never read by this builder.
Only the exact paths and bytes in tools/package/web-publication.json are
eligible. Decodes of original data are derived in the visitor's browser
(web-prototype/derived_art.mjs) and are never packed.

Usage: build_remaster_assets.py [--update-publication]
"""
from pathlib import Path, PurePosixPath
from contextlib import contextmanager
import hashlib
import json
import os
import re
import shutil
import stat
import sys
import tempfile
import zipfile
import zlib


# --- clone-first copies: APFS clones on macOS, plain shutil elsewhere (rule: "Reference inputs; clone, never copy") ---
import shutil as _cc_shutil


def _cc_build():
    import ctypes
    import os
    import sys

    names = ('copyfile', 'copy', 'copy2', 'copytree')
    orig = {n: getattr(_cc_shutil, n) for n in names}
    clonefile = None
    if sys.platform == 'darwin':
        try:
            clonefile = ctypes.CDLL(None, use_errno=True).clonefile
            clonefile.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint32)
            clonefile.restype = ctypes.c_int
        except (OSError, AttributeError):
            clonefile = None
    umask = os.umask(0)
    os.umask(umask)

    def clone(name, src, dst, follow):
        # Clone only when shutil is unpatched, src is a regular file and dst does not exist yet; else plain shutil.
        if clonefile is None or any(getattr(_cc_shutil, n) is not orig[n] for n in names):
            return False  # a test has patched shutil: let the patched function handle it
        if os.path.lexists(dst) or not (os.path.isfile(src) and (follow or not os.path.islink(src))):
            return False
        if clonefile(os.fsencode(src), os.fsencode(dst), 0 if follow else 1) != 0:
            return False
        os.chflags(dst, 0, follow_symlinks=False)  # clones inherit the source's flags (e.g. uchg)
        if name == 'copy2':
            _cc_shutil.copystat(src, dst, follow_symlinks=follow)
            os.chflags(dst, 0, follow_symlinks=False)  # copystat copies st_flags back on macOS
        else:
            if name == 'copy':
                _cc_shutil.copymode(src, dst, follow_symlinks=follow)
            else:
                os.chmod(dst, 0o666 & ~umask)
            os.utime(dst, None)
        return True

    def copyfile(src, dst, *, follow_symlinks=True):
        if clone('copyfile', src, dst, follow_symlinks):
            return dst
        if follow_symlinks:
            return getattr(_cc_shutil, 'copyfile')(src, dst)
        return getattr(_cc_shutil, 'copyfile')(src, dst, follow_symlinks=follow_symlinks)

    def make(name):
        def copier(src, dst, *, follow_symlinks=True):
            target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
            if clone(name, src, target, follow_symlinks):
                return target
            if follow_symlinks:
                return getattr(_cc_shutil, name)(src, dst)
            return getattr(_cc_shutil, name)(src, dst, follow_symlinks=follow_symlinks)
        return copier

    copy, copy2 = make('copy'), make('copy2')
    mapped = {orig['copy2']: copy2, orig['copy']: copy, orig['copyfile']: copyfile}

    def copytree(src, dst, *args, **kwargs):
        patched = any(getattr(_cc_shutil, n) is not orig[n] for n in names)
        if len(args) < 3 and not patched:  # copy_function not passed positionally; shutil not patched by a test
            fn = kwargs.get('copy_function', orig['copy2'])
            kwargs['copy_function'] = mapped.get(fn, fn)
        return getattr(_cc_shutil, 'copytree')(src, dst, *args, **kwargs)

    return copyfile, copy, copy2, copytree


_cc_copyfile, _cc_copy, _cc_copy2, _cc_copytree = _cc_build()
# --- end clone-first copies ---


ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools.source_guard import inside_source
from tools.standalone.runtime import ROM_SHA
OUT = ROOT / 'web-prototype/.generated'
PUBLICATION = ROOT / 'tools/package/web-publication.json'
KINDS = {'.png', '.json', '.ttf', '.svg', '.wav'}
# Deflate the PCM soundtrack as well as text to keep the full Pages site
# under 1 GB. The browser inflates each track to its reviewed WAV bytes.
DEFLATED = {'.json', '.svg', '.wav'}
# Git accepts objects up to 100 MB; one part stays near 48 MB so the browser
# holds a bounded archive in memory while it verifies and installs it.
MAX_PART_BYTES = 48_000_000
# The authored roster keeps its existing native96MiB bound; archives stay48MB.
ROSTER_CATALOG = "local-art/pc-tactical-roster-v1/catalog.json"
MAX_ROSTER_CATALOG_BYTES = 96 * 1024 * 1024
# Families smaller than this share pooled parts; larger ones own theirs, so a
# change re-publishes only its own family's parts.
FAMILY_POOL_BYTES = 8_000_000
ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)
GODOT_FILES = ('index.js', 'index.wasm', 'index.pck', 'index.icon.png',
               'index.audio.worklet.js', 'index.audio.position.worklet.js')
# This receipt participates in local promotion and rollback, never publication.
GODOT_RECEIPT = 'abrams-export.json'
STALE_GODOT_FILES = ('index.html', 'index.service.worker.js', 'index.manifest.json',
                     'index.offline.html', 'index.144x144.png', 'index.180x180.png',
                     'index.512x512.png')


def guard_output(path, root):
    if inside_source(path, root):
        raise SystemExit('Refusing Web output inside original sources or pinned evidence')


def publication():
    """The reviewed public list; the desktop private allowlist is never used."""
    from tools.package.git_boundary import load_publication
    return load_publication(PUBLICATION.parents[2])


def _safe_asset_path(name: str) -> Path:
    error = f'Missing or linked published Web asset: {name}'
    if not isinstance(name, str) or not name or '\\' in name or '\x00' in name or name.startswith('/'):
        raise SystemExit(error)
    if any(part in ('', '.', '..') for part in name.split('/')):
        raise SystemExit(error)
    rel = PurePosixPath(name)
    if rel.is_absolute() or not rel.parts or any(part in ('', '.', '..') for part in rel.parts):
        raise SystemExit(error)
    cur = ROOT
    for part in rel.parts:
        cur = cur / part
        if cur.is_symlink():
            raise SystemExit(error)
    if not cur.is_file() or not cur.resolve().is_relative_to(ROOT.resolve()):
        raise SystemExit(error)
    return cur


# The browser uses separately reviewed office, damage and cockpit sheets.
# Keep the desktop originals intact and verify the same publication pins below.
WEB_ART = Path('.runtime/reviewed-web-art')
def reviewed_path(name):
    variant = WEB_ART / name
    # A portrait batch may still be rendering in local-art. Use the reviewed
    # snapshot only for a build that explicitly requests it. selected() checks
    # every member against the same publication hashes as a normal build.
    if os.environ.get("ABRAMS_WEB_PORTRAIT_SNAPSHOT") == "1" and name.startswith(
            ('local-art/pc-vance-modern-v1/', 'local-art/pc-tactical-art-v1/')):
        return _safe_asset_path(variant.as_posix())
    if (name.startswith(('local-art/pc-tactical-interior-v1/', 'local-art/genesis/status-damage-v1/'))
            or name in ('local-art/genesis/remastered/office-background-v1.png',
                        'local-art/genesis/remastered/wilson-black-v1/office-background-v1.png')):
        if (ROOT / variant).is_file():
            return _safe_asset_path(variant.as_posix())
    return _safe_asset_path(name)


def selected():
    # Only exact reviewed paths and bytes publish. The private desktop kit's
    # allowlist includes original GAME files and decodes; it is not a source.
    reviewed = publication()
    for name, row in sorted(reviewed['files'].items()):
        path = reviewed_path(name)
        if path.suffix.lower() not in KINDS:
            raise SystemExit(f'Unsupported published Web asset format: {name}')
        if fingerprint(path)[-1] != row['sha256']:
            raise SystemExit(f'Published Web asset differs from its reviewed entry: {name}. Review the change, '
                             'then run web-prototype/build_remaster_assets.py --update-publication')
        yield path


def asset_set(name, reviewed=None):
    row = (reviewed or publication())['files'].get(name)
    return row['set'] if row else 'common'


def family(name):
    """Stable packing group: set plus the first two path components."""
    parts = name.split('/')
    return '/'.join(parts[:2]) if len(parts) > 2 else parts[0]


def plan_parts(rows, deflated_sizes=None):
    """Group (name, set, size) rows into ordered parts that stay stable.

    Each large family owns its parts; small families share one pooled run per
    set. Adding a file only changes parts of its own family (or its pool).
    """
    deflated_sizes = deflated_sizes or {}
    families = {}
    for name, kind, size in rows:
        families.setdefault((kind, family(name)), []).append((name, size))
    groups = {}
    for (kind, key), members in families.items():
        total = sum(size for _, size in members)
        groups.setdefault((kind, key if total >= FAMILY_POOL_BYTES else '~pool'), []).extend(members)
    plan = []
    for (kind, _), members in sorted(groups.items(), key=lambda item: (item[0][0] != 'common', item[0][1])):
        current, used = [], 22
        for name, size in sorted(members):
            stored = size
            if size > MAX_PART_BYTES:
                if name != ROSTER_CATALOG or size > MAX_ROSTER_CATALOG_BYTES:
                    raise SystemExit(f'One authored asset exceeds a Web part: {name}')
                stored = deflated_sizes.get(name, 0)
                if not isinstance(stored, int) or not 0 < stored <= MAX_PART_BYTES:
                    raise SystemExit('Oversize roster requires measured bounded DEFLATE size')
            estimated = stored + 100 + 2 * len(name.encode())
            if estimated + 22 > MAX_PART_BYTES:
                raise SystemExit(f'One authored asset exceeds a Web part: {name}')
            if size > MAX_PART_BYTES:
                # Keep the one larger expanded member separate. Consumer aggregate
                # accounting then reserves a full part for its96MiB native bound.
                if current:
                    plan.append((kind, current)); current, used = [], 22
                plan.append((kind, [name]))
                continue
            if current and used + estimated > MAX_PART_BYTES:
                plan.append((kind, current)); current, used = [], 22
            current.append(name); used += estimated
        if current: plan.append((kind, current))
    return plan


def update_publication():
    """Re-pin reviewed paths after a human has reviewed their changed bytes."""
    guard_output(PUBLICATION, ROOT)
    from tools.package.git_boundary import (
        _parse_publication, asset_member_unsafe, decoded_payload, known_inputs, secret_match,
    )
    if PUBLICATION.is_symlink() or not PUBLICATION.is_file():
        raise SystemExit(f'Missing or linked Web publication list: {PUBLICATION}')
    data = _parse_publication(PUBLICATION.read_text(encoding='utf-8'))
    originals = known_inputs()
    changed = []
    for name, row in data['files'].items():
        path = reviewed_path(name)
        if path.suffix.lower() not in KINDS:
            raise SystemExit(f'Unsupported published Web asset format: {name}')
        if asset_member_unsafe(name) or name.lower().startswith(('game/', 'genesis/')):
            raise SystemExit(f'Unsafe published Web asset path: {name}')
        before = fingerprint(path)
        raw = path.read_bytes()
        digest = hashlib.sha256(raw).hexdigest()
        if fingerprint(path) != before or digest != before[-1]:
            raise SystemExit(f'Published Web asset changed while reading: {name}')
        if raw and digest in originals:
            raise SystemExit(f'Refusing to publish original game or ROM bytes: {name}')
        if digest in data['decoded_denylist']:
            raise SystemExit(f'Refusing to publish a known original decode: {name}')
        if path.suffix.lower() == '.json' and decoded_payload(raw) and name not in data['exceptions']:
            raise SystemExit(f'Refusing to publish decoded original data: {name}')
        if secret_match(raw):
            raise SystemExit(f'Refusing to publish credential signature: {name}')
        if digest != row['sha256']:
            row['sha256'] = digest
            changed.append(name)
    payload = json.dumps(data, indent=1) + '\n'
    fd, raw_tmp = tempfile.mkstemp(prefix='.abrams-pub-', dir=PUBLICATION.parent)
    try:
        try:
            os.fchmod(fd, 0o644)
        except BaseException:
            os.close(fd)
            raise
        with os.fdopen(fd, 'w', encoding='utf-8') as stream:
            stream.write(payload)
        os.replace(raw_tmp, PUBLICATION)
    except BaseException:
        Path(raw_tmp).unlink(missing_ok=True)
        raise
    print(f'Re-pinned {len(changed)} reviewed Web asset(s): ' + (', '.join(changed) or 'none'))


def fingerprint(path):
    if path.is_symlink() or not path.is_file():
        raise SystemExit(f'Missing or linked build file: {path}')
    stat = path.stat()
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    after = path.stat()
    identity = (stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns)
    if identity != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns):
        raise SystemExit(f'Build file changed while reading: {path}')
    return (*identity, digest.hexdigest())


@contextmanager
def generated_lock(out, exclusive=True):
    """Cooperating writers/readers hold one stable lock inode; never unlink it."""
    import fcntl  # These pinned local Web build tools run on POSIX hosts.
    guard_output(out, ROOT)
    if out.is_symlink() or (out.exists() and not out.is_dir()):
        raise SystemExit('Refusing a linked or non-directory generated target')
    out.mkdir(parents=True, exist_ok=True)
    # Writers can replace or retire existing children. Checking the directory
    # alone cannot see a gate pin on a file below it.
    if exclusive:
        for child in out.rglob('*'):
            guard_output(child, ROOT)
    path = out / '.abrams-build.lock'
    guard_output(path, ROOT)
    if path.is_symlink() or (path.exists() and not path.is_file()):
        raise SystemExit('Invalid generated build lock')
    descriptor = os.open(path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        opened = os.fstat(descriptor)
        if not stat.S_ISREG(opened.st_mode) or not os.path.samestat(opened, path.lstat()):
            raise SystemExit('Invalid generated build lock')
        try:
            fcntl.flock(descriptor, (fcntl.LOCK_EX if exclusive else fcntl.LOCK_SH) | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise SystemExit('Generated build is in use by another builder or packager') from error
        yield
    finally:
        os.close(descriptor)


def output_identity(out, include_godot=False):
    if out.is_symlink() or (out / 'godot').is_symlink():
        raise SystemExit('Refusing a linked generated target')
    names = {'remaster-assets.json', 'genesis-input.json', 'remaster-assets.zip'}
    names.update(p.name for p in out.glob('remaster-assets-*.zip')
                 if re.fullmatch(r'remaster-assets-\d{2}\.zip', p.name))
    if include_godot:
        names.update('godot/' + name for name in GODOT_FILES + (GODOT_RECEIPT,) + STALE_GODOT_FILES)
    return {name: fingerprint(out / name) if (out / name).exists() or (out / name).is_symlink() else None
            for name in sorted(names)}


def install_outputs(inputs, out, expected, include_godot=False):
    """Recover handled failures, preserving unrelated generated files.

    Call under generated_lock. This is a guarded multi-file promotion, not
    atomic visibility or power-loss durability. An incomplete recovery retains
    its journal and backup. Working if: failed promotion restores old bytes,
    concurrent target edits are refused, and foreign generated files stay exact.
    """
    guard_output(out, ROOT)
    allowed = {'remaster-assets.json', 'genesis-input.json'}
    if include_godot: allowed.update('godot/' + name for name in GODOT_FILES + (GODOT_RECEIPT,))
    if not inputs or any(name not in allowed and not re.fullmatch(r'remaster-assets-\d{2}\.zip', name) for name in inputs):
        raise SystemExit('Unsafe generated output name')
    # Retiring an obsolete part also writes to its original location.
    for name in expected.keys() | inputs.keys():
        guard_output(out / name, ROOT)
    temporary = Path(tempfile.mkdtemp(prefix='.abrams-promotion-', dir=out))
    candidate, backup = temporary / 'candidate', temporary / 'previous'
    moved, installed, rows = [], [], {}
    retain = False
    try:
        for name, source in inputs.items():
            before = fingerprint(source)
            destination = candidate / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            _cc_copy2(source, destination)
            if fingerprint(source) != before or fingerprint(destination)[-1] != before[-1]:
                raise SystemExit(f'Generated candidate changed during copying: {name}')
            rows[name] = {'bytes': before[2], 'sha256': before[-1]}
        if output_identity(out, include_godot) != expected:
            raise SystemExit('Generated target changed during building; previous build retained')
        # Persist recovery information before the first target mutation.
        journal = {'managed_before': expected, 'candidate': rows,
                   'moved': moved, 'installed': installed}
        def record():
            (temporary / 'recovery.json').write_text(json.dumps(journal, indent=2) + '\n')
        record()
        try:
            for name, identity in expected.items():
                if identity is not None:
                    saved = backup / name
                    saved.parent.mkdir(parents=True, exist_ok=True)
                    (out / name).replace(saved)
                    moved.append(name); record()
            for name in inputs:
                destination = out / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                (candidate / name).replace(destination)
                installed.append(name); record()
        except BaseException as error:
            failures = []
            for name in reversed(installed):
                try:
                    path = out / name
                    if path.exists() and fingerprint(path)[-1] != rows[name]['sha256']:
                        raise RuntimeError('Installed output changed during recovery')
                    path.unlink(missing_ok=True)
                except BaseException as failure: failures.append(f'{name}: {failure}')
            for name in reversed(moved):
                try:
                    if (out / name).exists() or (out / name).is_symlink():
                        raise RuntimeError('Recovery destination is occupied')
                    (backup / name).replace(out / name)
                except BaseException as failure: failures.append(f'{name}: {failure}')
            if failures:
                retain = True
                raise RuntimeError(f'Generated replacement failed; recovery retained at {temporary}: {failures}') from error
            raise
    finally:
        if not retain: shutil.rmtree(temporary)
    return rows


def stage_assets(out):
    from tools.package.git_boundary import (
        asset_member_unsafe, decoded_payload, known_inputs, secret_match,
    )
    guard_output(out, ROOT)
    if out.is_symlink() or (out.exists() and (not out.is_dir() or any(out.iterdir()))):
        raise SystemExit('Asset staging requires an empty private directory')
    out.mkdir(parents=True, exist_ok=True)
    control = PUBLICATION
    control_identity = fingerprint(control)
    paths = list(selected())
    if not 1 <= len(paths) <= 10000:
        raise SystemExit('Authored asset inventory is empty or exceeds its consumer limit')
    identities = {path: fingerprint(path) for path in paths}
    reviewed = publication()
    originals = known_inputs()
    by_name = {}
    for path in paths:
        base = ROOT / WEB_ART if path.is_relative_to(ROOT / WEB_ART) else ROOT
        name = path.relative_to(base).as_posix()
        if (not re.fullmatch(r'[A-Za-z0-9_./-]+', name) or
                any(p in ('', '.', '..') for p in name.split('/')) or
                name.lower().startswith(('game/', 'genesis/')) or
                asset_member_unsafe(name)):
            raise SystemExit(f'Unsafe authored asset path: {name}')
        by_name[name] = path
    deflated_sizes = {}
    if ROSTER_CATALOG in by_name and identities[by_name[ROSTER_CATALOG]][2] > MAX_PART_BYTES:
        compressor = zlib.compressobj(9, zlib.DEFLATED, -15)
        size = 0
        with by_name[ROSTER_CATALOG].open('rb') as stream:
            for block in iter(lambda: stream.read(1024 * 1024), b''):
                size += len(compressor.compress(block))
        deflated_sizes[ROSTER_CATALOG] = size + len(compressor.flush())
    plan = plan_parts([(name, asset_set(name, reviewed), identities[path][2]) for name, path in by_name.items()], deflated_sizes)
    if len(plan) > 100:
        raise SystemExit('Too many authored asset parts')
    # Entry-aligned ZIP parts load one at a time in the browser. Fixed entry
    # metadata makes unchanged inputs rebuild to byte-identical parts.
    parts = []
    manifest = []
    for index, (kind, names) in enumerate(plan):
        archive = out / f'remaster-assets-{index:02d}.zip'
        with zipfile.ZipFile(archive, 'w', allowZip64=False) as bundle:
            for name in names:
                path = by_name[name]
                raw = path.read_bytes()
                digest = hashlib.sha256(raw).hexdigest()
                if fingerprint(path) != identities[path] or digest != identities[path][-1]:
                    raise SystemExit(f'Authored asset changed during building: {name}')
                if raw and digest in originals:
                    raise SystemExit(f'Refusing to stage original game or ROM bytes: {name}')
                if digest in reviewed['decoded_denylist']:
                    raise SystemExit(f'Refusing to stage a known original decode: {name}')
                if path.suffix.lower() == '.json' and decoded_payload(raw) and name not in reviewed['exceptions']:
                    raise SystemExit(f'Refusing to stage decoded original data: {name}')
                if secret_match(raw):
                    raise SystemExit(f'Refusing to stage credential signature: {name}')
                entry = zipfile.ZipInfo(name, date_time=ZIP_EPOCH)
                entry.create_system = 3
                entry.external_attr = 0o644 << 16
                entry.compress_type = zipfile.ZIP_DEFLATED if path.suffix.lower() in DEFLATED else zipfile.ZIP_STORED
                bundle.writestr(entry, raw, compresslevel=9 if entry.compress_type == zipfile.ZIP_DEFLATED else None)
                manifest.append({'path': name, 'bytes': len(raw), 'sha256': digest, 'set': kind})
        if not 22 <= archive.stat().st_size <= MAX_PART_BYTES:
            raise SystemExit('Completed authored asset part exceeds its Web limit')
        parts.append({'name': archive.name, 'bytes': archive.stat().st_size,
                      'sha256': hashlib.sha256(archive.read_bytes()).hexdigest(), 'set': kind})
    if fingerprint(control) != control_identity or list(selected()) != paths or any(fingerprint(p) != identities[p] for p in paths):
        raise SystemExit('Authored inventory changed during building; previous build retained')
    (out / 'remaster-assets.json').write_text(json.dumps({
        'schema': 3, 'parts': parts,
        'files': manifest}, separators=(',', ':')) + '\n')
    (out / 'genesis-input.json').write_text(json.dumps({
        'sha256': ROM_SHA, 'bytes': 524288}, separators=(',', ':')) + '\n')
    print(f'Staged {len(manifest)} authored files in {len(parts)} parts '
          f'({sum(part["bytes"] for part in parts)} bytes); no original PC game files')
    return {name: out / name for name in ['remaster-assets.json', 'genesis-input.json'] + [p['name'] for p in parts]}


def main(argv=()):
    if list(argv) == ['--update-publication']:
        update_publication()
        return
    if argv:
        raise SystemExit('usage: build_remaster_assets.py [--update-publication]')
    with generated_lock(OUT):
        expected = output_identity(OUT)
        with tempfile.TemporaryDirectory(prefix='.abrams-assets-', dir=OUT) as workspace:
            inputs = stage_assets(Path(workspace))
            install_outputs(inputs, OUT, expected)


if __name__ == '__main__':
    main(sys.argv[1:])
