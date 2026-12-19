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
import wave
from pathlib import Path

import numpy as np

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


def compute_spectral_features(wav_path: Path, hop_hz: float = 25.0) -> tuple[list[int], list[int]]:
    """Compute compact 25Hz sibilant burst (sib: 0..100) and formant brightness (tilt: 0..100) arrays."""
    with wave.open(str(wav_path), "rb") as wf:
        sr = wf.getframerate()
        ch = wf.getnchannels()
        sw = wf.getsampwidth()
        nframes = wf.getnframes()
        raw = wf.readframes(nframes)
    if nframes == 0 or sr <= 0:
        return [], []
    if sw == 2:
        x = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    elif sw == 4:
        x = np.frombuffer(raw, dtype=np.int32).astype(np.float32) / 2147483648.0
    elif sw == 1:
        x = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) - 128.0) / 128.0
    else:
        return [], []
    if ch > 1:
        x = x.reshape(-1, ch).mean(axis=1)

    hop = max(1, int(round(sr / hop_hz)))
    win_len = max(256, min(2048, int(round(sr * 0.056))))
    n_hops = max(1, int(np.ceil(len(x) / hop)))
    win = np.hanning(win_len).astype(np.float32)
    freqs = np.fft.rfftfreq(win_len, d=1.0 / sr)
    m_low = (freqs >= 140.0) & (freqs < 720.0)
    m_mid = (freqs >= 720.0) & (freqs < 2800.0)
    m_sib = (freqs >= 3200.0) & (freqs <= min(9000.0, sr * 0.48))
    m_all = (freqs >= 140.0) & (freqs <= min(9000.0, sr * 0.48))

    # Peak RMS for clean noise-floor gating
    rms_vals = np.zeros(n_hops, dtype=np.float32)
    raw_sib = np.zeros(n_hops, dtype=np.float32)
    raw_tilt = np.zeros(n_hops, dtype=np.float32)
    half = win_len // 2
    for i in range(n_hops):
        ctr = int(round((i + 0.5) * hop))
        s0 = ctr - half
        s1 = s0 + win_len
        seg = np.zeros(win_len, dtype=np.float32)
        src0 = max(0, s0)
        src1 = min(len(x), s1)
        if src1 > src0:
            seg[src0 - s0 : src1 - s0] = x[src0:src1]
        rms_vals[i] = float(np.sqrt(np.mean(seg * seg) + 1e-12))
        spec = np.abs(np.fft.rfft(seg * win)) ** 2
        e_all = float(spec[m_all].sum()) + 1e-12
        e_low = float(spec[m_low].sum())
        e_mid = float(spec[m_mid].sum())
        e_sib = float(spec[m_sib].sum())
        raw_sib[i] = e_sib / e_all
        raw_tilt[i] = e_mid / (e_low + e_mid + 1e-12)

    peak_rms = max(float(np.percentile(rms_vals, 96)), 1e-4)
    norm_rms = np.clip(rms_vals / peak_rms, 0.0, 1.0)
    gate = np.clip((norm_rms - 0.06) / 0.14, 0.0, 1.0)
    # Scale sibilant ratio (typical English S/SH/F/V has 0.18..0.75 HF share; vowels < 0.08)
    sib_out = np.round(np.clip((raw_sib - 0.05) / 0.42, 0.0, 1.0) * gate * 100.0).astype(int).tolist()
    # Formant brightness tilt: 0 = dark rounded OO/OW, 50 = neutral, 100 = bright open/spread AA/AE/EE
    tilt_out = np.round(np.clip(raw_tilt, 0.0, 1.0) * gate * 100.0 + (1.0 - gate) * 50.0).astype(int).tolist()
    return sib_out, tilt_out


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--timings", default=str(DEFAULT_TIMINGS))
    parser.add_argument("--model", default=str(DEFAULT_MODEL))
    parser.add_argument("--batch-size", type=int, default=48)
    parser.add_argument("--workers", type=int, default=2)
    parser.add_argument("--only", nargs="*", default=[])
    parser.add_argument("--spectral-only", action="store_true", help="Only compute 25Hz sib/tilt spectral arrays without rerunning whisper-cli")
    args = parser.parse_args()

    timings_path = Path(args.timings)
    if inside_source(timings_path, ROOT):
        parser.error("timings path must be outside original sources")
    if not timings_path.is_file():
        raise FileNotFoundError(timings_path)
    if not args.spectral_only and not Path(args.model).is_file():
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

    if not args.spectral_only:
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
        finally:
            shutil.rmtree(tmp_dir, ignore_errors=True)

    print(f"Extracting 25Hz spectral sibilant + formant-tilt arrays for {len(items)} WAVs...", flush=True)
    spec_count = 0
    for cid, wp, _ in items:
        sib, tilt = compute_spectral_features(wp)
        if sib:
            cues[cid]["sib"] = sib
            cues[cid]["tilt"] = tilt
            spec_count += 1

    data["engine"] = "vance_comic_nb3_v12_spectral_aligned"
    timings_path.write_text(json.dumps(data, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
    print(f"VANCE_SPECTRAL_ALIGNED: {spec_count}/{len(items)} cues -> {timings_path}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
