"""Shared guard: does a path lie inside the original-source directories?

Tools that write output use this before any mkdir or write, so generated files
never land beside the original game files. The same check refuses an existing
gate input pinned in tests/gate_fixtures.json: regenerating one in place would
silently change what the gate proves. Standard library only.
"""
from __future__ import annotations
import json
import os
from pathlib import Path
import stat
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ORIGINAL_SOURCES = ('GAME', 'GENESIS')
GATE_MANIFEST = 'tests/gate_fixtures.json'


def inside_source(path, root=ROOT, names=ORIGINAL_SOURCES, check_pinned=True):
    """True if path is, or is under, root/<name> for any name, or an existing pinned gate input.

    Path.resolve() keeps case on case-insensitive APFS/NTFS ('game/x' is GAME/x),
    and os.path.normcase is a no-op on macOS, so check twice: a casefolded first
    component below root (also covers parts that do not exist yet), OR
    os.path.samefile between each existing ancestor and each existing root/<name>
    (covers miscased roots, symlinked source trees and '..').
    """
    path, root = Path(path).resolve(), Path(root).resolve()
    folded = {n.casefold() for n in names}
    if path != root and path.is_relative_to(root) and path.relative_to(root).parts[0].casefold() in folded:
        return True
    if root.exists() and any(
        os.path.samefile(a, root) and path.relative_to(a).parts[0].casefold() in folded
        for a in path.parents if a.exists()
    ):
        return True
    sources = [root / name for name in names if (root / name).exists()]
    if any(os.path.samefile(a, source) for a in (path, *path.parents) if a.exists() for source in sources):
        return True
    if not check_pinned:
        return False
    pinned = pinned_evidence(path, root)
    if pinned:
        # Callers report a generic refusal; say which gate input it protects.
        print(f'refusing to write into pinned gate input {pinned}: move it aside, regenerate, '
              f'then re-pin with python3 -m tests.gate_fixtures --write', file=sys.stderr)
        return True
    return False


def pinned_evidence(path, root=ROOT):
    """The existing gate input (tests/gate_fixtures.json, both sets) that path is or lies under, else None.

    A fixture that is absent may be recreated: the gate then reports it changed
    until it is deliberately re-pinned. Case and symlink aliases match as above.
    """
    path, root = Path(path).resolve(), Path(root).resolve()
    try:
        # Builtin open, not Path.open: callers' tests patch Path I/O to prove nothing is written.
        with open(root / GATE_MANIFEST, encoding='utf-8') as handle:
            manifest = json.load(handle)
        names = sorted({*manifest.get('fixtures', {}), *manifest.get('live', {})})
    except (OSError, ValueError, AttributeError, TypeError):
        return None  # The gate itself reports an unreadable manifest.
    relative = path.relative_to(root).parts if path.is_relative_to(root) else None
    for name in names:
        fixture = root / name
        if not fixture.exists():
            continue
        parts = Path(name).parts
        if relative is not None and len(relative) >= len(parts) and \
                [p.casefold() for p in relative[:len(parts)]] == [p.casefold() for p in parts]:
            return name
        if any(os.path.samefile(a, fixture) for a in (path, *path.parents) if a.exists()):
            return name
    return None


def guard_output_leaf(path):
    """Check the file type at an already source-checked destination."""
    try:
        info = os.lstat(path)
    except FileNotFoundError:
        return
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError(f'Refusing linked or non-regular output: {path}')


def guard_output_files(paths, root=ROOT):
    """Preflight a batch of file leaves before generating any of them.

    Resolving the parent alone misses a linked output or a single pinned
    child. Hard links can also truncate an original through an unrelated name.
    """
    for path in map(Path, paths):
        if inside_source(path, root):
            raise ValueError(f'Refusing output inside original sources or pinned evidence: {path}')
        guard_output_leaf(path)


def write_metadata(path, text, root=ROOT):
    """Publish UTF-8 metadata only after a complete same-directory write."""
    path = Path(path)
    guard_output_files([path], root)
    try:
        mode = path.lstat().st_mode & 0o777
    except FileNotFoundError:
        mode = None
    if mode is not None and (not mode & 0o222 or not os.access(path, os.W_OK)):
        raise PermissionError(f'Read-only metadata: {path}')
    stage = tempfile.NamedTemporaryFile(dir=path.parent, prefix='.metadata-', delete=False)
    try:
        with stage:
            stage.write(text.encode('utf-8'))
            stage.flush()
            if mode is not None:
                os.chmod(stage.name, mode)
            os.fsync(stage.fileno())
        os.replace(stage.name, path)
    finally:
        Path(stage.name).unlink(missing_ok=True)


def recorded(path, root=ROOT):
    """A receipt-safe spelling of path: repo-relative, else the bare file name.

    Receipts identify inputs by sha256; the path is only a hint, so it must not
    depend on where the checkout lives or leak the user's home directory.
    """
    path, root = Path(path).resolve(), Path(root).resolve()
    return path.relative_to(root).as_posix() if path.is_relative_to(root) else path.name


if __name__ == '__main__':
    if sys.argv[1:2] == ['--output-files']:
        if len(sys.argv) < 3:
            sys.exit('Missing output files')
        try:
            guard_output_files(sys.argv[2:])
        except (OSError, ValueError) as error:
            sys.exit(str(error))
        sys.exit(0)
    for output in sys.argv[1:]:
        if inside_source(output):
            sys.exit(f'Refusing output inside original sources or pinned evidence: {output}')
