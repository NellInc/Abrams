#!/usr/bin/env python3
"""Archive verified, locally patched DOSBox Pure corresponding source, offline.

Reads Git objects and regular source files only. Never builds, downloads, changes
source, or includes the compiled core. Outputs are exclusive and deterministic.
"""
from __future__ import annotations

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import shlex
import stat
import subprocess
import tarfile

# The builder's patch table is the single source of truth for which upstream
# files its receipt fingerprints; a separate list here silently drifted once.
from tools.build_pc_trace_core import PATCHED_SOURCES as PATCHED, WINDOWS_LDFLAGS
from tools.pc_state_store import is_link

ROOT = Path(__file__).resolve().parents[2]
UPSTREAM = '73e03aa145e0549ed4d5a20f8e65532714da33f5'
UPSTREAM_URL = 'https://github.com/schellingb/dosbox-pure'
PREFIX = 'dosbox-pure-abrams-source'
HEADERS = {
    'src/cpu/abrams_trace.h': 'trace_header_sha256',
    'src/cpu/abrams_vga_ownership.h': 'ownership_header_sha256',
    'src/cpu/abrams_plate_ownership.h': 'plate_ownership_header_sha256',
    'src/cpu/abrams_observer_checkpoint.h': 'observer_checkpoint_header_sha256',
    'src/dos/abrams_state_overlay.h': 'state_overlay_header_sha256',
}
# Platform heading and toolchain for each distributed core, matching the
# release builds (macOS locally, Windows/Linux in portable-alpha.yml).
PLATFORMS = {
    '.dylib': ('macOS ARM64', "Install Apple's command-line developer tools (make and a C++ compiler)"),
    '.dll': ('Windows x86_64', 'Install MSYS2 with the make and mingw-w64-x86_64-gcc packages and '
             'use its MINGW64 shell (the release build used this toolchain)'),
    '.so': ('Linux x86_64', 'Install GNU make and a C++ compiler such as g++'),
}
ORIGINAL_ARCHIVE_SHA ='c1821239d91a23883a44c4484ca13091479bf0c75347f01b8cb7b3a089565d05'
ROM_SHA = 'ff83dc53b33252d42ac624e11a2ce717428b75f48f2e56a20b3d38f78e6ca4ea'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encoded(value):
    return (json.dumps(value, sort_keys=True, indent=2) + '\n').encode()


def git(source, *args):
    return subprocess.check_output(['git', '-C', str(source), *args])


def validate_name(name):
    parts = name.split('/')
    banned = {'.git', '.runtime', '.ssh', 'game', 'rom', 'roms', 'saves',
              'states', 'private', 'build', 'obj', '__pycache__'}
    suffixes = {'.exe', '.com', '.dll', '.dylib', '.so', '.a', '.o', '.obj',
                '.zip', '.rom', '.sav', '.state', '.env', '.pem', '.key'}
    if (not name or '\\' in name or any(ord(c) < 32 for c in name)
            or any(p in ('', '.', '..') for p in parts)
            or any(p.lower() in banned or p.lower().startswith('.env') for p in parts)
            or PurePosixPath(name).suffix.lower() in suffixes):
        raise ValueError('Unsafe source name: ' + name)


def regular_bytes(base, name):
    validate_name(name)
    path = base
    for part in name.split('/'):
        path = path / part
        if is_link(path):
            raise ValueError('Symlink source input: ' + name)
    if not path.is_file() or not stat.S_ISREG(path.stat().st_mode):
        raise ValueError('Missing regular source input: ' + name)
    return path.read_bytes()


def built_source(root, receipt):
    """Return the checkout the receipt's `make -C` built, when it lies in root.

    The active core may come from a task tree rather than the default checkout;
    only that tree is its corresponding source. Paths outside root (or the
    builder's '<source>' placeholder) fall back to the default checkout."""
    resolved_root = root.resolve()
    command = receipt.get('build')
    if isinstance(command, list) and '-C' in command[:-1]:
        recorded = command[command.index('-C') + 1]
        if isinstance(recorded, str) and recorded != '<source>':
            path = Path(recorded) if Path(recorded).is_absolute() else root / recorded
            try:
                path.resolve().relative_to(resolved_root)
                return path
            except ValueError:
                pass
    return root / '.runtime/dosbox-pure-source'


def build_instructions(receipt, suffix):
    """Return the README build section for this core's platform.

    The make arguments come from the receipt's recorded command (run inside
    source/, so its `-C <checkout>` pair is dropped). Receipts that predate
    recorded commands get the builder's command for that platform instead."""
    platform, toolchain = PLATFORMS[suffix]
    command = receipt.get('build')
    if (isinstance(command, list) and command[:1] == ['make']
            and all(isinstance(part, str) and part.isprintable() for part in command)):
        if '-C' in command[:-1]:
            at = command.index('-C')
            command = command[:at] + command[at + 2:]
        origin = 'This is the build command recorded in CORE-BUILD.json.'
    else:
        command = ['make', '-j4'] + ([WINDOWS_LDFLAGS] if suffix == '.dll' else [])
        origin = ('CORE-BUILD.json records no build command; this is the trace-core '
                  'builder\'s command for this platform.')
    return f'''## Build on {platform}

{toolchain}, unpack this archive into a new directory, then run:

    cd source
    {shlex.join(command)}

{origin} The output is dosbox_pure_libretro{suffix}. The recorded compiler was:
{receipt['compiler']}
The distributed binary is named abrams-trace{suffix}.'''


def collect(root, source=None, suffix='.dylib'):
    # Normalize the caller-selected root (macOS /var aliases /private/var);
    # links within the source and runtime inputs remain forbidden.
    root = root.resolve()
    # Runtime input paths are deliberately outside the archive-name policy.
    receipt_path = root / '.runtime/pc-core/abrams-trace.json'
    if suffix not in ('.dylib', '.dll', '.so'):
        raise ValueError('Unrecognized native core suffix')
    core_path = root / ('.runtime/pc-core/abrams-trace' + suffix)
    for path in (receipt_path, core_path):
        if any(is_link(p) for p in (path, *path.parents)) or not path.is_file():
            raise ValueError('Core receipt/core must be regular non-symlink files')
    receipt_bytes = receipt_path.read_bytes()
    receipt = json.loads(receipt_bytes)
    source = Path(source) if source is not None else built_source(root, receipt)
    if is_link(source):
        raise ValueError('Symlink source checkout')
    cur = source if source.is_absolute() else (Path.cwd() / source)
    inside_chain = []
    reached_root = False
    for parent in (cur, *cur.parents):
        if parent == root:
            reached_root = True
            break
        if not is_link(parent):
            try:
                if parent.resolve() == root:
                    reached_root = True
                    break
            except OSError:
                pass
        inside_chain.append(parent)
    if reached_root and any(is_link(p) for p in inside_chain):
        raise ValueError('Symlink source checkout')
    if (receipt['commit'] != UPSTREAM or receipt['upstream'] != UPSTREAM_URL
            or git(source, 'rev-parse', 'HEAD').decode().strip() != UPSTREAM):
        raise ValueError('Unreviewed upstream identity')
    if digest(core_path.read_bytes()) != receipt['trace_sha256']:
        raise ValueError('Core fingerprint mismatch')
    if set(receipt['video_patch_hashes']) != PATCHED:
        raise ValueError('Unrecognized source patch set')
    extra = set(git(source, 'ls-files', '--others', '--exclude-standard', '-z').decode().split('\0')) - {''}
    if extra - HEADERS.keys():
        raise ValueError('Unrecognized untracked source files: ' + repr(sorted(extra - HEADERS.keys())))
    # Read the complete commit tree, not a suffix allowlist that could omit
    # vendored source, resources, copyright notices or platform build files.
    tracked = {}
    for row in git(source, 'ls-tree', '-rz', UPSTREAM).split(b'\0'):
        if not row:
            continue
        metadata, raw_name = row.split(b'\t', 1)
        mode, kind, _ = metadata.decode().split()
        name = raw_name.decode()
        validate_name(name)
        if kind != 'blob' or mode not in ('100644', '100755'):
            raise ValueError('Non-regular upstream entry: ' + name)
        tracked[name] = int(mode, 8) & 0o777
    if not {'LICENSE', 'Makefile', 'README.md', 'src/cpu/core_normal.cpp'} <= tracked.keys():
        raise ValueError('Missing upstream source/build/license closure')
    with tarfile.open(fileobj=io.BytesIO(git(source, 'archive', '--format=tar', UPSTREAM))) as archive:
        originals = {item.name: archive.extractfile(item).read()
                     for item in archive.getmembers() if item.isfile()}
    if set(originals) != set(tracked):
        raise ValueError('Upstream archive/tree disagreement')
    patches = dict(receipt['video_patch_hashes'])
    patches['src/cpu/core_normal.cpp'] = {
        'original': receipt['source_core_normal_sha256'],
        'patched': receipt['patched_core_normal_sha256'],
    }
    empty_sha256 = hashlib.sha256(b'').hexdigest()
    banned = {ORIGINAL_ARCHIVE_SHA, ROM_SHA}
    banned.update(row['sha256'] for row in json.loads(
        (root / 'tools/package/game-inputs.json').read_text(encoding='utf-8'))['files'] if row['sha256'] != empty_sha256)
    files = {}
    for name, mode in sorted(tracked.items()):
        current = regular_bytes(source, name)
        if name in patches:
            if (digest(originals[name]) != patches[name]['original']
                    or digest(current) != patches[name]['patched']):
                raise ValueError('Patched source fingerprint mismatch: ' + name)
        elif current != originals[name]:
            raise ValueError('Unrecognized tracked source changes: ' + name)
        files['source/' + name] = (current, mode)
    for name, key in HEADERS.items():
        current = regular_bytes(source, name)
        authored = regular_bytes(root, 'tools/pc_core/' + PurePosixPath(name).name)
        if digest(current) != receipt[key] or current != authored:
            raise ValueError('Header fingerprint mismatch: ' + name)
        files['source/' + name] = (current, 0o644)
    for name, (data, _) in files.items():
        if data and digest(data) in banned:
            raise ValueError('Original game input detected: ' + name)
        if data[:4] in (b'\x7fELF', b'\xcf\xfa\xed\xfe', b'\xfe\xed\xfa\xcf', b'\xca\xfe\xba\xbe') or data[:2] == b'MZ':
            raise ValueError('Compiled executable detected: ' + name)
    readme = f'''# DOSBox Pure: Abrams corresponding source

Upstream: {UPSTREAM_URL}
Upstream commit: {UPSTREAM}
Corresponding compiled core SHA-256: {receipt['trace_sha256']}

The source/ directory contains every tracked upstream file at this commit,
with the local source modifications recorded in CORE-BUILD.json and five
additional Abrams headers. All upstream licence and copyright notices remain
in their original files, including source/LICENSE, DOSBOX-AUTHORS and
DOSBOX-THANKS. DOSBox Pure and the Abrams modifications are GPL-2.0-or-later;
retain applicable component notices in source files when redistributing.

Local changes add instruction/render observation, VGA and plate ownership,
video presentation/raster callbacks, observer checkpoint/save-overlay
interfaces, and native save format 9, which stores the DOS calendar. The
complete modified files and added headers are included.
SOURCE-FILES.json records every included source file's SHA-256 and mode.
CORE-BUILD.json is the original compiled-core build receipt.

{build_instructions(receipt, suffix)} No patching step, game
installation, ROM, save data, baseline binary or network download is required
to compile this supplied patched source. See source/README.md and Makefile for
upstream build instructions and other target platforms. Recompilation was not
performed during archive creation; matching the recorded binary byte-for-byte
also depends on the original toolchain and build environment.

This archive contains emulator source and upstream resources only. It contains
no original Abrams game files or game ROM and confers no rights to those works.
'''
    rows = [{'path': name, 'sha256': digest(data), 'size': len(data), 'mode': mode}
            for name, (data, mode) in sorted(files.items())]
    inventory = {'schema': 1, 'upstream_commit': UPSTREAM,
                 'core_sha256': receipt['trace_sha256'], 'files': rows}
    files['SOURCE-FILES.json'] = (encoded(inventory), 0o644)
    files['CORE-BUILD.json'] = (receipt_bytes, 0o644)
    files['README.md'] = (readme.encode(), 0o644)
    return files, inventory


def build(root, output, source=None, suffix='.dylib'):
    if output.exists() or is_link(output):
        raise ValueError('Output must be a new exclusive path')
    files, inventory = collect(root, source, suffix)
    buf = io.BytesIO()
    with gzip.GzipFile(filename='', mode='wb', fileobj=buf, mtime=0) as compressed:
        with tarfile.open(fileobj=compressed, mode='w', format=tarfile.USTAR_FORMAT) as archive:
            for name, (data, mode) in sorted(files.items()):
                info = tarfile.TarInfo(PREFIX + '/' + name)
                info.size = len(data)
                info.mode = mode
                info.mtime = info.uid = info.gid = 0
                info.uname = info.gname = ''
                archive.addfile(info, io.BytesIO(data))
    payload = buf.getvalue()
    output.parent.mkdir(parents=True, exist_ok=True)
    stream = output.open('xb')
    try:
        with stream:
            stream.write(payload)
    except BaseException:
        output.unlink(missing_ok=True)
        raise
    return {'schema': 1, 'archive_sha256': digest(payload),
            'archive_bytes': len(payload), 'members': len(files),
            'source_files': len(inventory['files']), 'upstream_commit': UPSTREAM,
            'core_sha256': inventory['core_sha256'],
            'source_inventory_sha256': digest(encoded(inventory)),
            'originals_included': False, 'rebuilt': False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--root', type=Path, default=ROOT, help='Payload root containing the matching core/receipt')
    parser.add_argument('--source', type=Path, help='Pinned upstream source checkout (default: the tree the receipt records building, else .runtime/dosbox-pure-source)')
    parser.add_argument('--core-suffix', choices=['.dylib', '.dll', '.so'], default='.dylib')
    args = parser.parse_args()
    from tools.source_guard import inside_source
    out = args.output.resolve()
    if inside_source(out) or inside_source(out, args.root.resolve()): parser.error('refusing to write inside original sources or pinned evidence')
    print(json.dumps(build(args.root, args.output, args.source, args.core_suffix), sort_keys=True, indent=2))


if __name__ == '__main__':
    main()
