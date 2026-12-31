#!/usr/bin/env python3
"""Make the browser's copy of Colonel Wilson's voices: Ogg Vorbis, a sixth of the size of the recordings.

Every file is decoded again and compared with its recording: the same length to the sample, no shift, and the
sound and level a sound copy has (over all 406 lines the least alike reaches 0.96, and none is 0.4 dB off).
The recordings are only read. Needs the soundfile package (libsndfile), which nothing else here uses.

  python3 -m tools.build_wilson_web_voices [--quality 0.5] [--output local-audio/pc-wilson-voices-web-v1]
"""
from __future__ import annotations

import argparse
import hashlib
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import soundfile

from tools.source_guard import inside_source

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "local-audio/pc-wilson-voices-v1"
OUTPUT = ROOT / "local-audio/pc-wilson-voices-web-v1"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def difference(sound: np.ndarray, copy: np.ndarray, reach: int = 480) -> dict:
    """How far a copy lies from its recording: shift in samples (either way, up to `reach`), likeness and level in dB."""
    if len(sound) != len(copy):
        raise ValueError(f"{len(copy)} samples instead of {len(sound)}")
    size = 1 << (len(sound) + reach).bit_length()
    match = np.fft.irfft(np.fft.rfft(copy, size) * np.conj(np.fft.rfft(sound, size)), size)
    match = np.concatenate([match[-reach:], match[:reach + 1]])
    power = float(np.sqrt((sound ** 2).sum() * (copy ** 2).sum()))
    return {"shift": int(match.argmax()) - reach, "likeness": float(match.max()) / power,
            "level": 10 * float(np.log10((copy ** 2).sum() / (sound ** 2).sum()))}


def convert(entry: dict, output: Path, quality: float) -> dict:
    recording = SOURCE / entry["file"]
    if sha256(recording) != entry["sha256"]:
        raise ValueError(f"{entry['file']} is not the recording its manifest names")
    sound, rate = soundfile.read(recording)
    target = output / Path(entry["file"]).with_suffix(".ogg")
    target.parent.mkdir(parents=True, exist_ok=True)
    soundfile.write(target, sound, rate, format="OGG", subtype="VORBIS", compression_level=1.0 - quality)
    off = difference(sound, soundfile.read(target)[0])
    if off["shift"] or off["likeness"] < 0.95 or abs(off["level"]) > 0.5:
        raise ValueError(f"{target.name} differs from its recording: {off}")
    return {**entry, "file": target.relative_to(output).as_posix(), "source_sha256": entry["sha256"], "sha256": sha256(target)}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--quality", type=float, default=0.5)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    if inside_source(args.output) or args.output.resolve() == SOURCE:
        raise SystemExit("Choose an output folder of its own")
    manifest = json.loads((SOURCE / "manifest.json").read_text())
    entries = [(style, cue, entry) for style, bank in manifest["banks"].items() for cue, entry in bank.items()]
    with ThreadPoolExecutor(4) as pool:
        for (style, cue, _), row in zip(entries, pool.map(lambda e: convert(e[2], args.output, args.quality), entries)):
            manifest["banks"][style][cue] = row
    manifest["copy_of"] = {"manifest_sha256": sha256(SOURCE / "manifest.json"), "format": "Ogg Vorbis", "quality": args.quality}
    (args.output / "manifest.json").write_text(json.dumps(manifest, indent=1, ensure_ascii=False) + "\n")
    size = sum(path.stat().st_size for path in args.output.rglob("*.ogg"))
    print(f"{len(entries)} lines, {size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
