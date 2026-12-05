#!/usr/bin/env python3
"""Build the locally patched DOSBox Pure core for a browser feasibility test.

The generated files remain under .runtime and contain no original game data.
Run after sourcing .runtime/emsdk/emsdk_env.sh.
"""
from __future__ import annotations

from contextlib import contextmanager
from pathlib import Path, PurePosixPath
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / ".runtime/dosbox-pure-source"
OUTPUT = ROOT / ".runtime/web-core"
SERVE = ROOT / "web-prototype/.generated"
UPSTREAM = "73e03aa145e0549ed4d5a20f8e65532714da33f5"
# tools/pc_trace_windows.py FULL_RAM_SCHEMAS / WINDOW_BUNDLE_SCHEMAS, repeated
# here because the published source archive carries no tools/ tree.
EVENT_SCHEMA_KEYS = ("text_event_schema", "message_event_schema", "strut_event_schema")
FULL_RAM_SCHEMAS, WINDOW_BUNDLE_SCHEMAS = (2, 1, 1), (3, 2, 2)
WINDOW_MARKER = re.compile(r"^#define ABRAMS_TRACE_SIM_RAM_WINDOWS 1$", re.M)


@contextmanager
def _generated_lock(out: Path, exclusive: bool = True):
    """Hold the shared .generated lock (works both in-repo and from a standalone source archive)."""
    try:
        from build_remaster_assets import generated_lock
    except ModuleNotFoundError:
        import fcntl
        if out.is_symlink() or (out.exists() and not out.is_dir()):
            raise SystemExit("Refusing a linked or non-directory generated target")
        out.mkdir(parents=True, exist_ok=True)
        descriptor = os.open(out / ".abrams-build.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        try:
            try:
                fcntl.flock(descriptor, (fcntl.LOCK_EX if exclusive else fcntl.LOCK_SH) | fcntl.LOCK_NB)
            except BlockingIOError:
                raise SystemExit("Generated build is in use by another builder or packager")
            yield
        finally:
            os.close(descriptor)
    else:
        with generated_lock(out, exclusive=exclusive):
            yield


def _stage_bytes(directory: Path, prefix: str, data: bytes) -> Path:
    fd, raw = tempfile.mkstemp(prefix=prefix, dir=directory)
    try:
        try:
            os.fchmod(fd, 0o644)
        except BaseException:
            os.close(fd)
            raise
        with os.fdopen(fd, "wb") as stream:
            stream.write(data)
        return Path(raw)
    except BaseException:
        Path(raw).unlink(missing_ok=True)
        raise


def _has_symlink_component(root: Path, rel: Path) -> bool:
    current = root
    for part in rel.parts:
        current = current / part
        if current.is_symlink():
            return True
    return False


ADDED_HEADERS = (
    "src/cpu/abrams_trace.h",
    "src/cpu/abrams_vga_ownership.h",
    "src/cpu/abrams_plate_ownership.h",
    "src/cpu/abrams_observer_checkpoint.h",
    "src/dos/abrams_state_overlay.h",
)


def _select_cpp_sources(source: Path, rel_names: list[str] | set[str]) -> list[Path]:
    def matches(rel: str, pattern: str) -> bool:
        parts = PurePosixPath(rel).parts
        if pattern == "*.cpp":
            return len(parts) == 1 and parts[0].endswith(".cpp")
        pat_parts = PurePosixPath(pattern).parts
        return len(parts) == len(pat_parts) and parts[0] == "src" and parts[-1].endswith(".cpp")

    selected: list[Path] = []
    for pattern in ("*.cpp", "src/*.cpp", "src/*/*.cpp", "src/*/*/*.cpp"):
        selected.extend(source / rel for rel in sorted(n for n in rel_names if matches(n, pattern)))
    return selected


def _snapshot_hashes(paths: list[Path]) -> dict[Path, str]:
    result: dict[Path, str] = {}
    for path in paths:
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f"Web core source missing or symlinked: {path}")
        result[path] = hashlib.sha256(path.read_bytes()).hexdigest()
    return result


def main() -> None:
    global SOURCE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source-archive', action='store_true',
                        help='Rebuild from the published SOURCE-FILES.json inventory without a Git checkout')
    # The native builder may patch a separate checkout (its receipt's build
    # tree); the pins below still require byte-identical reviewed sources.
    parser.add_argument('--source', type=Path, default=SOURCE,
                        help='Pinned DOSBox Pure checkout (default: .runtime/dosbox-pure-source)')
    args = parser.parse_args()
    if args.source.is_symlink():
        raise SystemExit("Refusing a symlinked DOSBox Pure source checkout")
    SOURCE = args.source.resolve()
    compiler = shutil.which("em++")
    if not compiler:
        raise SystemExit("Emscripten is not active; source .runtime/emsdk/emsdk_env.sh")
    with _generated_lock(SERVE, exclusive=True):
        if args.source_archive:
            inventory = json.loads((ROOT / '.runtime/pc-core/SOURCE-FILES.json').read_text())
            rows = inventory.get('files')
            if inventory.get('schema') != 1 or inventory.get('upstream_commit') != UPSTREAM or not isinstance(rows, list) or not rows:
                raise SystemExit('The published Web source inventory is not the pinned core')
            expected_rel: set[str] = set()
            for row in rows:
                raw_path = row.get('path', '')
                name = raw_path.removeprefix('source/')
                rel = Path(name)
                path = SOURCE / rel
                if (raw_path != 'source/' + name or not name or rel.is_absolute()
                        or any(part in ('', '.', '..') for part in rel.parts)
                        or _has_symlink_component(SOURCE, rel)
                        or not path.resolve().is_relative_to(SOURCE)
                        or not path.is_file()
                        or path.stat().st_size != row['size']
                        or hashlib.sha256(path.read_bytes()).hexdigest() != row['sha256']):
                    raise SystemExit(f'The published Web source differs from its inventory: {name}')
                expected_rel.add(rel.as_posix())
            for dirpath, dirnames, filenames in os.walk(SOURCE, followlinks=False):
                base = Path(dirpath)
                for name in list(dirnames) + list(filenames):
                    entry = base / name
                    if entry.is_symlink():
                        raise SystemExit(f'Unexpected symlink in published Web source: {entry.relative_to(SOURCE).as_posix()}')
                for name in filenames:
                    rel_posix = (base / name).relative_to(SOURCE).as_posix()
                    if rel_posix not in expected_rel:
                        raise SystemExit(f'Unlisted file in published Web source: {rel_posix}')
            source_rel_names: list[str] | set[str] = expected_rel
        else:
            revision = subprocess.check_output(
                ["git", "-C", str(SOURCE), "rev-parse", "HEAD"], text=True
            ).strip()
            if revision != UPSTREAM:
                raise SystemExit("DOSBox Pure source revision differs from the pinned core")
            if not (SOURCE / "src/cpu/abrams_trace.h").is_file():
                raise SystemExit("The reviewed tracing patch is not present")
            receipt = json.loads((ROOT / ".runtime/pc-core/abrams-trace.json").read_text())
            if receipt.get("commit") != UPSTREAM:
                raise SystemExit("The native tracing receipt has the wrong source revision")
            added_headers = {
                "src/cpu/abrams_trace.h": receipt["trace_header_sha256"],
                "src/cpu/abrams_vga_ownership.h": receipt["ownership_header_sha256"],
                "src/cpu/abrams_plate_ownership.h": receipt["plate_ownership_header_sha256"],
                "src/cpu/abrams_observer_checkpoint.h": receipt["observer_checkpoint_header_sha256"],
                "src/dos/abrams_state_overlay.h": receipt["state_overlay_header_sha256"],
            }
            patched_tracked = {
                "src/cpu/core_normal.cpp": receipt["patched_core_normal_sha256"],
                **{name: pair["patched"] for name, pair in receipt["video_patch_hashes"].items()},
            }
            status = subprocess.check_output(
                ["git", "-C", str(SOURCE), "status", "--porcelain", "--untracked-files=all"], text=True
            )
            allowed_status = ({" M " + name for name in patched_tracked}
                              | {"?? " + name for name in added_headers})
            unexpected = [line for line in status.splitlines() if line not in allowed_status]
            if unexpected:
                raise SystemExit(
                    "DOSBox Pure checkout has unpinned or untracked changes: " + ", ".join(unexpected[:5])
                )
            pins = {**patched_tracked, **added_headers}
            for name, expected in pins.items():
                if hashlib.sha256((SOURCE / name).read_bytes()).hexdigest() != expected:
                    raise SystemExit(f"The local DOSBox Pure source differs from the native pin: {name}")
            source_rel_names = [
                n for n in subprocess.check_output(
                    ["git", "-C", str(SOURCE), "ls-tree", "-rz", "--name-only", UPSTREAM], text=True
                ).split("\0") if n
            ]

        # SIM events 26/28/29 are full RAM or AWB1 window bundles, as the pinned
        # tracing header declares. claim_core.h and the browser observer accept
        # only that format; build-info.json carries it to the observer.
        bundles = bool(WINDOW_MARKER.search((SOURCE / "src/cpu/abrams_trace.h").read_text()))
        schemas = WINDOW_BUNDLE_SCHEMAS if bundles else FULL_RAM_SCHEMAS
        if not args.source_archive and tuple(receipt.get(key) for key in EVENT_SCHEMA_KEYS) != schemas:
            raise SystemExit("The native tracing receipt and header disagree on SIM event formats")

        files = _select_cpp_sources(SOURCE, source_rel_names)
        watched_sources = [*files, *(SOURCE / name for name in ADDED_HEADERS)]
        exported = [
            "retro_set_environment", "retro_set_video_refresh", "retro_set_audio_sample",
            "retro_set_audio_sample_batch", "retro_set_input_poll", "retro_set_input_state",
            "retro_init", "retro_deinit", "retro_load_game", "retro_unload_game",
            "retro_run", "retro_get_system_av_info", "retro_serialize_size",
            "retro_serialize", "retro_unserialize", "abrams_web_start",
            "abrams_web_step", "abrams_web_key", "abrams_web_video",
            "abrams_web_video_width", "abrams_web_video_height", "abrams_web_video_pitch",
            "abrams_web_trace_frontend", "abrams_web_trace_sim", "abrams_web_trace_stop", "abrams_web_trace_events",
            "abrams_web_trace_size", "abrams_web_trace_count", "abrams_web_trace_overflow",
            "abrams_web_set_claim_catalog", "abrams_web_claim_fault",
            "abrams_web_claim_receipts", "abrams_web_claim_receipts_size",
            "abrams_web_paired_ram", "abrams_web_paired_ram_size", "abrams_web_state_size",
            "abrams_web_save_state", "abrams_web_flush_overlay",
            "abrams_web_restore_state", "abrams_web_ram_now", "malloc", "free",
            # Desktop observer.bin parity: EGA ownership and plate provenance in checkpoints.
            "abrams_observer_checkpoint_abi", "abrams_observer_checkpoint_size",
            "abrams_observer_checkpoint_save", "abrams_observer_checkpoint_load",
        ]
        command = [
            compiler, "-O2", "-pthread", "-DDISABLE_DYNAREC=1", "-D__LIBRETRO__",
            "-D_FILE_OFFSET_BITS=64", f"-DABRAMS_TRACE_WINDOW_BUNDLES={int(bundles)}",
            "-std=gnu++11", "-fexceptions",
            "-Wno-address-of-packed-member", "-Wno-format", "-Wno-switch",
            f"-I{SOURCE / 'include'}", f"-I{SOURCE}", "--no-entry", "-sMODULARIZE=1",
            "-sEXPORT_ES6=1", "-sENVIRONMENT=web,worker,node", "-sPTHREAD_POOL_SIZE=2",
            "-sALLOW_MEMORY_GROWTH=1", "-sINITIAL_MEMORY=268435456",
            "-sMAXIMUM_MEMORY=536870912", "-sALLOW_TABLE_GROWTH=1",
            "-sFORCE_FILESYSTEM=1", "-sASSERTIONS=1",
            "-sEXPORTED_FUNCTIONS=" + ",".join("_" + name for name in exported),
            "-sEXPORTED_RUNTIME_METHODS=FS,HEAPU8,addFunction,removeFunction,ccall,cwrap,getValue,setValue",
            *(str(path) for path in files), str(ROOT / "web-prototype/core_frontend.cpp"),
            "-o", str(OUTPUT / "core.js"),
        ]
        OUTPUT.mkdir(parents=True, exist_ok=True)
        before_digest = frontend_sources_digest()
        before_sources = _snapshot_hashes(watched_sources)
        log_path = OUTPUT / "build.log"
        with log_path.open("w") as log:
            result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
        if result.returncode:
            print("\n".join(log_path.read_text(errors="replace").splitlines()[-70:]))
            raise SystemExit(result.returncode)
        if frontend_sources_digest() != before_digest or _snapshot_hashes(watched_sources) != before_sources:
            raise SystemExit("Web core sources changed during compilation; rerun build_core.py")
        staged: list[tuple[Path, Path]] = []
        try:
            core_js_bytes = (OUTPUT / "core.js").read_bytes()
            core_wasm_bytes = (OUTPUT / "core.wasm").read_bytes()
            inputs_bytes = (ROOT / "tools/package/game-inputs.json").read_bytes()
            info_bytes = (json.dumps({
                "schema": 1,
                "source_revision": UPSTREAM,
                "wasm_sha256": hashlib.sha256(core_wasm_bytes).hexdigest(),
                "core_js_sha256": hashlib.sha256(core_js_bytes).hexdigest(),
                # The corresponding-source archive refuses a core built from other sources.
                "frontend_sources_sha256": before_digest,
                **dict(zip(EVENT_SCHEMA_KEYS, schemas)),
            }, indent=2) + "\n").encode("utf-8")
            for name, payload in (
                ("core.js", core_js_bytes),
                ("core.wasm", core_wasm_bytes),
                ("game-inputs.json", inputs_bytes),
                ("build-info.json", info_bytes),
            ):
                staged.append((_stage_bytes(SERVE, f".tmp-{name}-", payload), SERVE / name))
            for temp, dest in staged:
                os.replace(temp, dest)
        except BaseException:
            for temp, _ in staged:
                temp.unlink(missing_ok=True)
            raise
    print(f"Built {OUTPUT / 'core.js'} from {len(files)} C++ files")


def frontend_sources_digest() -> str:
    """One digest over the Web frontend sources this script compiles."""
    digest = hashlib.sha256()
    for name in ("web-prototype/core_frontend.cpp", "web-prototype/claim_core.h", "web-prototype/build_core.py",
                 "tools/package/game-inputs.json",
                 ".runtime/pc-core/SOURCE-FILES.json", ".runtime/pc-core/abrams-trace.json"):
        path = ROOT / name
        digest.update(name.encode() + b"\0" + (path.read_bytes() if path.is_file() else b"") + b"\0")
    return digest.hexdigest()


if __name__ == "__main__":
    main()
