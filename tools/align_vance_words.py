#!/usr/bin/env python3
"""Extract exact word-level acoustic timestamps for all 864 VANCE voiced cues via local whisper-cli.

Writes compact `words: [[t0, t1, word], ...]` arrays into local-art/pc-vance-v1/speech_timings.json
using batched whisper-cli invocations over temp symlinks (zero files written inside audio dirs).
"""
from __future__ import annotations

import argparse
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

from tools.source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_TIMINGS = ROOT / "local-art/pc-vance-v1/speech_timings.json"
DEFAULT_MODEL = Path.home() / ".cache/whisper-models/ggml-base.en.bin"


def resolve_wav_for_cue(cue_id: str) -> Path | None:
    if cue_id.startswith("wilson_classic_"):
        wid = cue_id.removeprefix("wilson_classic_")
        p = ROOT / f"local-audio/pc-wilson-voices-v1/classic/wilson_{wid}.wav"
        return p if p.is_file() else None
    if cue_id.startswith("wilson_ega_"):
        wid = cue_id.removeprefix("wilson_ega_")
        p = ROOT / f"local-audio/pc-wilson-voices-v1/ega/wilson_{wid}.wav"
        return p if p.is_file() else None
    p = ROOT / f"godot/assets/audio/voice_{cue_id}.wav"
    return p if p.is_file() else None


def parse_whisper_words(json_path: Path, duration: float) -> list[list]:
    if not json_path.is_file():
        return []
    data = json.loads(json_path.read_text(encoding="utf-8"))
    words: list[list] = []
    cur_text = ""
    cur_t0 = 0.0
    cur_t1 = 0.0

    def flush():
        nonlocal cur_text, cur_t0, cur_t1
        cleaned = re.sub(r"[^A-Za-z0-9'\-]", "", cur_text).strip("-'")
        if cleaned:
            t0 = max(0.0, min(duration, cur_t0))
            t1 = max(t0 + 0.045, min(duration, cur_t1))
            if words and t0 < words[-1][1]:
                t0 = words[-1][1]
                t1 = max(t0 + 0.035, t1)
            words.append([round(t0, 3), round(t1, 3), cleaned])
        cur_text = ""

    for seg in data.get("transcription", []):
        for tok in seg.get("tokens", []):
            raw = str(tok.get("text", ""))
            if not raw or raw.startswith("[") or raw.startswith("<|"):
                continue
            off = tok.get("offsets") or {}
            t0 = float(off.get("from", 0)) * 0.001
            t1 = float(off.get("to", 0)) * 0.001
            stripped = raw.strip()
            if not stripped:
                continue
            # Punctuation-only token ends current word
            if re.fullmatch(r"[\.,!?;:\-\(\)\"]+", stripped):
                flush()
                continue
            if raw[0].isspace() or not cur_text:
                flush()
                cur_text = stripped
                cur_t0 = t0
                cur_t1 = max(t0 + 0.03, t1)
            else:
                cur_text += stripped
                cur_t1 = max(cur_t1, t1)
    flush()
    return words


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timings", default=str(DEFAULT_TIMINGS))
    parser.add_argument("--model", default=str(DEFAULT_MODEL))
    parser.add_argument("--batch-size", type=int, default=48)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--only", nargs="*", default=[])
    args = parser.parse_args()

    timings_path = Path(args.timings)
    if inside_source(timings_path, ROOT):
        parser.error("timings path must be outside original sources")
    if not timings_path.is_file():
        raise FileNotFoundError(timings_path)
    if not Path(args.model).is_file():
        raise FileNotFoundError(args.model)

    data = json.loads(timings_path.read_text(encoding="utf-8"))
    cues: dict[str, dict] = data.get("cues", {})

    items: list[tuple[str, Path, float]] = []
    for cid, info in sorted(cues.items()):
        if args.only and not any(tok in cid for tok in args.only):
            continue
        wp = resolve_wav_for_cue(cid)
        if wp is not None:
            items.append((cid, wp, float(info.get("duration", 0.0))))

    print(f"Aligning {len(items)} WAVs with whisper-cli ({Path(args.model).name}, workers={args.workers})...", flush=True)
    tmp_dir = Path(tempfile.mkdtemp(prefix="abrams_vance_align_"))
    try:
        batches = [items[i : i + args.batch_size] for i in range(0, len(items), args.batch_size)]
        aligned_count = 0

        def run_batch(b_idx: int, batch: list[tuple[str, Path, float]]) -> dict[str, list[list]]:
            b_dir = tmp_dir / f"b{b_idx:03d}"
            b_dir.mkdir(parents=True, exist_ok=True)
            links: list[tuple[str, Path, float]] = []
            cmd = [
                "whisper-cli",
                "-m", str(args.model),
                "-ojf", "-np", "-nt",
                "-t", "4",
            ]
            for cid, wp, dur in batch:
                lnk = b_dir / f"{cid}.wav"
                os.symlink(wp, lnk)
                links.append((cid, lnk, dur))
                cmd += ["-f", str(lnk)]
            res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, timeout=300)
            if res.returncode != 0:
                raise RuntimeError(f"whisper-cli batch {b_idx} failed: {res.stderr[-400:]}")
            out: dict[str, list[list]] = {}
            for cid, lnk, dur in links:
                jpath = Path(str(lnk) + ".json")
                out[cid] = parse_whisper_words(jpath, dur)
            return out

        with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
            futs = [ex.submit(run_batch, idx, b) for idx, b in enumerate(batches)]
            for idx, f in enumerate(futs, start=1):
                res_map = f.result()
                for cid, wlist in res_map.items():
                    if wlist:
                        cues[cid]["words"] = wlist
                        aligned_count += 1
                print(f"  batch {idx}/{len(batches)} done ({aligned_count} aligned)", flush=True)

        data["engine"] = "vance_comic_nb3_v9_word_aligned"
        timings_path.write_text(json.dumps(data, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
        print(f"VANCE_WORDS_ALIGNED: {aligned_count}/{len(items)} cues -> {timings_path}", flush=True)
    finally:
        shutil.rmtree(tmp_dir, ignore_errors=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
