#!/usr/bin/env python3
"""Stage the pinned Pyodide runtime and authored Python observer for local Web QA.

The resulting directory contains code only. Original game data is supplied by
each visitor and never copied into this package.
"""
from pathlib import Path
import io
import os
import shutil
import sys
import tempfile
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_remaster_assets import generated_lock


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
        return getattr(_cc_shutil, 'copyfile')(src, dst, follow_symlinks=follow_symlinks)

    def make(name):
        def copier(src, dst, *, follow_symlinks=True):
            target = os.path.join(dst, os.path.basename(src)) if os.path.isdir(dst) else dst
            if clone(name, src, target, follow_symlinks):
                return target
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
PYODIDE = ROOT / '.runtime/pyodide/node_modules/pyodide'
OUTPUT = ROOT / 'web-prototype/.generated'
NAMES = (
    'pyodide.mjs', 'pyodide.asm.js', 'pyodide.asm.wasm', 'python_stdlib.zip',
    'pyodide-lock.json',
    'pillow-11.3.0-cp313-cp313-pyemscripten_2025_0_wasm32.whl',
)


ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)


def _add_zip_bytes(archive: zipfile.ZipFile, arcname: str, data: bytes) -> None:
    info = zipfile.ZipInfo(arcname, date_time=ZIP_EPOCH)
    info.create_system = 3
    info.external_attr = 0o644 << 16
    info.compress_type = zipfile.ZIP_DEFLATED
    archive.writestr(info, data)


def _regular_dir(rel: str) -> Path:
    cur = ROOT
    if cur.is_symlink() or not cur.is_dir():
        raise SystemExit(f'Missing regular observer directory: {cur}')
    for part in Path(rel).parts:
        if part in ('', '.', '..'):
            raise SystemExit(f'Unsafe observer directory path: {rel}')
        cur = cur / part
        if cur.is_symlink() or not cur.is_dir():
            raise SystemExit(f'Missing or linked observer directory: {cur}')
    return cur


def _regular_bytes(path: Path) -> bytes:
    if path.is_symlink() or not path.is_file():
        raise SystemExit(f'Missing regular observer input: {path}')
    return path.read_bytes()


def write_source_archive(stream) -> None:
    """Write python-source.zip: the observer and the desktop tools it reuses."""
    tools_dir = _regular_dir('tools')
    data_dir = _regular_dir('godot/data')
    web_dir = _regular_dir('web-prototype')
    tool_files = sorted(tools_dir.glob('*.py'))
    data_files = sorted(data_dir.glob('*.json'))
    if not tool_files or not data_files:
        raise SystemExit('Missing observer Python tools or Godot data files')
    with zipfile.ZipFile(stream, 'w', zipfile.ZIP_DEFLATED) as archive:
        if not any(source.name == '__init__.py' for source in tool_files):
            _add_zip_bytes(archive, 'tools/__init__.py', b'')
        for source in tool_files:
            _add_zip_bytes(archive, 'tools/' + source.name, _regular_bytes(source))
        for source in data_files:
            _add_zip_bytes(archive, 'godot/data/' + source.name, _regular_bytes(source))
        _add_zip_bytes(archive, 'browser_observer.py', _regular_bytes(web_dir / 'browser_observer.py'))


def main():
    if sys.argv[1:] == ['--source-zip-stdout']:
        # Integration tests consume the working-tree observer without
        # replacing the generated site input.
        buffer = io.BytesIO()
        write_source_archive(buffer)
        sys.stdout.buffer.write(buffer.getvalue())
        return
    if sys.argv[1:]:
        raise SystemExit('usage: build_observer.py [--source-zip-stdout]')
    with generated_lock(OUTPUT, exclusive=True):
        if (PYODIDE.is_symlink() or not PYODIDE.is_dir() or
                not all((PYODIDE / name).is_file() and not (PYODIDE / name).is_symlink() for name in NAMES)):
            raise SystemExit('Install pinned Pyodide 0.29.5 and Pillow into .runtime/pyodide first')
        target = OUTPUT / 'pyodide'
        if target.is_symlink() or (target.exists() and not target.is_dir()):
            raise SystemExit('Refusing a linked or non-directory pyodide target')
        target.mkdir(parents=True, exist_ok=True)
        for dest in (*(target / name for name in NAMES), OUTPUT / 'python-source.zip'):
            if dest.is_symlink() or (dest.exists() and not dest.is_file()):
                raise SystemExit(f'Refusing a linked or non-file observer destination: {dest}')
        temporary = Path(tempfile.mkdtemp(prefix='.abrams-observer-', dir=OUTPUT))
        candidate = temporary / 'candidate'
        backup = temporary / 'previous'
        candidate.mkdir()
        backup.mkdir()
        retain = False
        try:
            plan = []
            for name in NAMES:
                src = PYODIDE / name
                if src.is_symlink() or not src.is_file():
                    raise SystemExit('Install pinned Pyodide 0.29.5 and Pillow into .runtime/pyodide first')
                cand = candidate / 'pyodide' / name
                cand.parent.mkdir(parents=True, exist_ok=True)
                _cc_copy2(src, cand)
                cand.chmod(0o644)
                plan.append((cand, backup / 'pyodide' / name, target / name))
            source_cand = candidate / 'python-source.zip'
            with source_cand.open('wb') as stream:
                write_source_archive(stream)
            source_cand.chmod(0o644)
            plan.append((source_cand, backup / 'python-source.zip', OUTPUT / 'python-source.zip'))
            for _, _, dest in plan:
                if dest.is_symlink() or (dest.exists() and not dest.is_file()):
                    raise SystemExit(f'Refusing a linked or non-file observer destination: {dest}')
            moved = []
            installed = []
            try:
                for _, saved, dest in plan:
                    if dest.exists():
                        saved.parent.mkdir(parents=True, exist_ok=True)
                        os.replace(dest, saved)
                        moved.append((saved, dest))
                for cand, _, dest in plan:
                    os.replace(cand, dest)
                    installed.append(dest)
            except BaseException as error:
                failures = []
                for dest in reversed(installed):
                    try:
                        dest.unlink(missing_ok=True)
                    except BaseException as failure:
                        failures.append(f'{dest}: {failure}')
                for saved, dest in reversed(moved):
                    try:
                        if dest.exists() or dest.is_symlink():
                            raise RuntimeError('Recovery destination is occupied')
                        os.replace(saved, dest)
                    except BaseException as failure:
                        failures.append(f'{dest}: {failure}')
                if failures:
                    retain = True
                    raise RuntimeError(
                        f'Observer replacement failed; recovery retained at {temporary}: {failures}'
                    ) from error
                raise
        finally:
            if not retain:
                shutil.rmtree(temporary)
    print('Staged self-hosted Pyodide and observer source without original game files')


if __name__ == '__main__':
    main()
