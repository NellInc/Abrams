#!/usr/bin/env python3
"""Copy fingerprinted user-supplied PC originals and recreate the pinned local ZIP.

No game download. Original input is read-only. Existing targets are never changed.
"""
from __future__ import annotations
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import tempfile
import zipfile
try:
    from tools.source_guard import inside_source
except ModuleNotFoundError as error:
    if error.name != 'tools': raise
    from source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
CONTENT_SHA = 'c1821239d91a23883a44c4484ca13091479bf0c75347f01b8cb7b3a089565d05'
CONFIG = '[dosbox]\nmachine=ega\nmemsize=16\n[cpu]\ncore=normal\ncputype=386\ncycles=fixed 3000\n[autoexec]\n@echo off\nc:\nABRAMS.COM EGA\n'


def prepare(source, destination, records):
    if inside_source(destination, ROOT):
        raise ValueError('Kit destination must be outside original source directories')
    src = source.resolve()
    if (src == (destination / 'GAME').resolve()
            or destination.resolve().is_relative_to(src)
            or inside_source(destination, src.parent, (src.name,), check_pinned=False)
            or inside_source(src, destination, ('GAME',), check_pinned=False)):
        raise ValueError('Use a separate original source directory')
    target = destination / 'GAME'
    archive = destination / '.runtime/pc-core/abrams-ref.zip'
    if not archive.resolve().is_relative_to(destination.resolve()):
        raise ValueError('Runtime destination must remain inside the kit')
    if target.exists() or target.is_symlink() or archive.exists() or archive.is_symlink():
        raise ValueError('GAME or content ZIP already exists; existing files are preserved')
    payload = {}
    for record in records:
        name = record['name']
        if not isinstance(name, str) or not name or '\\' in name or Path(name).name != name or name in {'.', '..'} or name in payload or name == 'dosbox.conf':
            raise ValueError('Unsafe original filename')
        path = source / name
        if path.is_symlink() or not path.is_file():
            raise ValueError('Original inputs must be regular files')
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != record['sha256']:
            raise ValueError(f'Unsupported or modified original: {name}')
        payload[name] = data
    # Validate the complete reconstruction before creating any destination files.
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, 'w', compression=zipfile.ZIP_STORED) as out:
        for name, data in [*payload.items(), ('dosbox.conf', CONFIG.encode())]:
            info = zipfile.ZipInfo(name, (2026, 9, 26, 22, 55, 24))
            info.create_system = 3
            info.external_attr = 0o600 << 16
            out.writestr(info, data)
    reconstructed = buffer.getvalue()
    actual = hashlib.sha256(reconstructed).hexdigest()
    if actual != CONTENT_SHA:
        raise ValueError('ZIP reconstruction did not match the pinned input; do not launch')
    destination.mkdir(parents=True, exist_ok=True)
    archive.parent.mkdir(parents=True, exist_ok=True)
    staging_game = None
    tmp_archive = None
    promoted_game = False
    try:
        staging_game = Path(tempfile.mkdtemp(prefix='.game-stage-', dir=destination))
        for name, data in payload.items():
            with (staging_game / name).open('xb') as output:
                output.write(data)
                output.flush()
                os.fsync(output.fileno())
        fd, tmp_name = tempfile.mkstemp(prefix='.abrams-ref-', suffix='.zip', dir=archive.parent)
        tmp_archive = Path(tmp_name)
        try:
            stream = os.fdopen(fd, 'wb')
        except BaseException:
            os.close(fd)
            raise
        with stream as output:
            output.write(reconstructed)
            output.flush()
            os.fsync(output.fileno())
        if target.exists() or target.is_symlink() or archive.exists() or archive.is_symlink():
            raise ValueError('GAME or content ZIP already exists; existing files are preserved')
        staging_game.rename(target)
        promoted_game = True
        tmp_archive.replace(archive)
    except BaseException:
        if tmp_archive is not None:
            tmp_archive.unlink(missing_ok=True)
        if staging_game is not None and staging_game.exists():
            shutil.rmtree(staging_game, ignore_errors=True)
        if promoted_game and target.exists():
            shutil.rmtree(target, ignore_errors=True)
        raise
    return actual


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--game', type=Path, required=True, help='directory of separately supplied original PC files')
    parser.add_argument('--destination', type=Path, required=True, help='source-kit directory with no existing GAME or content ZIP')
    args = parser.parse_args()
    records = json.loads((ROOT / 'tools/package/game-inputs.json').read_text())['files']
    print(prepare(args.game, args.destination, records))


if __name__ == '__main__':
    main()
