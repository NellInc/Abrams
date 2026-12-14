"""Shared --output guard for the promo writers (run as plain scripts from tools/promo)."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.source_guard import inside_source  # noqa: E402


def guarded_output(parser, path):
    """Resolved output path, or parser.error (exit 2) when it lies inside GAME/ or GENESIS/."""
    if not __debug__:
        parser.error('Promo acceptance checks require Python without -O or -OO')
    path = Path(path).resolve()
    if inside_source(path, ROOT):
        parser.error('output must be outside original sources')
    return path


def output_file(root, name):
    """Check the actual leaf, including linked intermediate directories."""
    root = Path(root).resolve()
    target = root / name
    if (target.is_symlink() or not target.resolve().is_relative_to(root)
            or inside_source(target, ROOT) or target.is_dir()):
        raise ValueError(f'Unsafe promo output: {name}')
    return target
