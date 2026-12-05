#!/usr/bin/env python3
"""Package the exact modified DOSBox Pure source used by the Web core."""
from __future__ import annotations

import gzip
import hashlib
import json
import io
import os
from pathlib import Path
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_remaster_assets import generated_lock
from tools.standalone.source_bundle import collect

OUTPUT = ROOT / 'web-prototype/.generated/web-core-corresponding-source.tar.gz'


def main() -> None:
    with generated_lock(OUTPUT.parent, exclusive=True):
        suffix = '.dll' if sys.platform == 'win32' else '.dylib' if sys.platform == 'darwin' else '.so'
        files, _ = collect(ROOT, suffix=suffix)
        for name in ('core_frontend.cpp', 'claim_core.h', 'build_core.py'):
            path = ROOT / 'web-prototype' / name
            if not path.is_file() or path.is_symlink():
                raise SystemExit(f'Missing regular Web core source: {name}')
            files['web-prototype/' + name] = (path.read_bytes(), 0o644)
        inputs = ROOT / 'tools/package/game-inputs.json'
        if not inputs.is_file() or inputs.is_symlink():
            raise SystemExit('Missing regular game-inputs.json')
        files['tools/package/game-inputs.json'] = (inputs.read_bytes(), 0o644)
        core = ROOT / 'web-prototype/.generated/core.wasm'
        if not core.is_file() or core.is_symlink():
            raise SystemExit('Build the Web core before its source archive')
        core_js = ROOT / 'web-prototype/.generated/core.js'
        if not core_js.is_file() or core_js.is_symlink():
            raise SystemExit('Build the Web core before its source archive')
        wasm_sha = hashlib.sha256(core.read_bytes()).hexdigest()
        core_js_sha = hashlib.sha256(core_js.read_bytes()).hexdigest()
        # Fail closed: the archive describes the core it ships beside, or nothing.
        info_path = ROOT / 'web-prototype/.generated/build-info.json'
        if not info_path.is_file() or info_path.is_symlink():
            raise SystemExit('Missing regular build-info.json; rebuild the Web core first')
        info = json.loads(info_path.read_text())
        if info.get('wasm_sha256') != wasm_sha:
            raise SystemExit('core.wasm does not match build-info.json; rebuild the Web core first')
        if info.get('core_js_sha256') != core_js_sha:
            raise SystemExit('core.js does not match build-info.json; rebuild the Web core first')
        from build_core import frontend_sources_digest
        if info.get('frontend_sources_sha256') != frontend_sources_digest():
            raise SystemExit('Web core sources changed since core.wasm was built; rebuild the Web core first')
        files['WEB-BUILD.md'] = (f'''# Abrams Web core corresponding source

The `source/` tree is the pinned DOSBox Pure source, including every modified
upstream file and all five added observer headers. `web-prototype/` contains
the Web frontend, claim header and Emscripten build script. The original PC
game and Genesis ROM are not included or needed to compile this core.

Distributed core.wasm SHA-256: {wasm_sha}
Pinned upstream commit: 73e03aa145e0549ed4d5a20f8e65532714da33f5

To rebuild, place `source/` at `.runtime/dosbox-pure-source/`, put
`SOURCE-FILES.json` at `.runtime/pc-core/SOURCE-FILES.json`, and place the files
in `web-prototype/` and `tools/package/` at the matching paths in this
project. Install Emscripten 6.0.10, activate its environment, then run
`python3 web-prototype/build_core.py --source-archive`. The published source
inventory is checked before compilation. No native core or original game
is needed. The emitted JavaScript and WebAssembly live under
`web-prototype/.generated/`.

This source is GPL-2.0-or-later. Preserve upstream and component notices.
See `source/LICENSE` and `LICENSES/GPL-2.0.txt` in the site package.
'''.encode(), 0o644)
        # Stage and replace atomically under generated_lock so concurrent packagers never read partial bytes.
        fd, raw = tempfile.mkstemp(prefix='.tmp-web-core-source-', dir=OUTPUT.parent)
        tmp = Path(raw)
        opened = False
        try:
            os.fchmod(fd, 0o644)
            opened = True
            with os.fdopen(fd, 'wb') as stream:
                with gzip.GzipFile(filename='', mode='wb', fileobj=stream, mtime=0) as compressed:
                    with tarfile.open(fileobj=compressed, mode='w', format=tarfile.USTAR_FORMAT) as archive:
                        for name, (data, mode) in sorted(files.items()):
                            info = tarfile.TarInfo('abrams-web-core-source/' + name)
                            info.size = len(data)
                            info.mode = mode
                            info.mtime = info.uid = info.gid = 0
                            archive.addfile(info, io.BytesIO(data))
            os.replace(tmp, OUTPUT)
        except BaseException:
            if not opened:
                os.close(fd)
            tmp.unlink(missing_ok=True)
            raise
    print(f'Packaged {len(files)} Web core source files ({OUTPUT.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
