#!/usr/bin/env python3
"""Generate complete Col. Wilson Classic (White) and EGA (Black) voice banks via Gemini 3.1 Flash TTS.

Reads godot/data/pc_wilson_voice_script.json and writes verified mono 16-bit 24 kHz WAVs
plus a SHA-256 manifest under local-audio/pc-wilson-voices-v1/ (gitignored local audio).
Credentials are read from macOS Keychain at request time; never written to disk or logs.
"""
from __future__ import annotations

import argparse
import base64
import concurrent.futures
import hashlib
import io
import json
import math
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.source_guard import inside_source
from tools.ultra_accounts import approved

SCRIPT_PATH = ROOT / "godot/data/pc_wilson_voice_script.json"
DEFAULT_OUT = ROOT / "local-audio/pc-wilson-voices-v1"
MODEL = "gemini-3.1-flash-tts-preview"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"


def keychain_secret(service: str, account: str) -> str:
    res = subprocess.run(
        ["security", "find-generic-password", "-s", service, "-a", account, "-w"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        timeout=10,
    )
    if res.returncode or not res.stdout.strip():
        raise RuntimeError(f"Keychain credential unavailable for {service}/{account}")
    return res.stdout.strip()


def validate_pcm_to_wav(pcm: bytes, rate: int = 24000) -> tuple[bytes, dict]:
    if not pcm or len(pcm) % 2:
        raise ValueError("Incomplete PCM payload")
    frames = len(pcm) // 2
    dur = frames / rate
    if not 0.18 <= dur <= 35.0:
        raise ValueError(f"Implausible duration: {dur:.2f}s")
    vals = struct.unpack(f"<{frames}h", pcm)
    peak = max(abs(x) for x in vals)
    if peak == 0:
        raise ValueError("Silent PCM payload")
    rms = math.sqrt(sum(x * x for x in vals) / frames) / 32768.0
    rms_db = 20.0 * math.log10(max(rms, 1e-12))
    if rms_db < -48.0:
        raise ValueError(f"Near-silent PCM payload ({rms_db:.1f} dBFS)")
    # Gently prevent full-scale digital clipping if peak == 32768
    if peak >= 32767:
        scale = 31000.0 / float(peak)
        vals = tuple(max(-32767, min(32767, int(round(x * scale)))) for x in vals)
        pcm = struct.pack(f"<{frames}h", *vals)
        peak = max(abs(x) for x in vals)
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        w.writeframes(pcm)
    raw = buf.getvalue()
    return raw, {
        "sample_rate": rate,
        "channels": 1,
        "bits_per_sample": 16,
        "sample_frames": frames,
        "duration_seconds": round(dur, 4),
        "peak_dbfs": round(20.0 * math.log10(max(peak / 32768.0, 1e-12)), 2),
        "rms_dbfs": round(rms_db, 2),
        "sha256": hashlib.sha256(raw).hexdigest(),
    }


def synthesize_one(api_key: str, voice_name: str, style: str, direction: str, spoken_text: str, pace_fn=None) -> tuple[bytes, dict]:
    prompt = f'Read only this transcript verbatim. {style} {direction} Transcript: "{spoken_text}"'
    body = {
        "contents": [{"parts": [{"text": prompt}]}],
        "generationConfig": {
            "responseModalities": ["AUDIO"],
            "speechConfig": {
                "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice_name}}
            },
        },
    }
    payload = json.dumps(body).encode("utf-8")
    last_err = None
    for attempt in range(8):
        if pace_fn is not None:
            pace_fn()
        req = urllib.request.Request(
            API_URL,
            data=payload,
            headers={"Content-Type": "application/json", "x-goog-api-key": api_key},
        )
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                data = json.load(resp)
            cands = data.get("candidates", [])
            if not cands or cands[0].get("finishReason") != "STOP":
                raise ValueError(f"Incomplete candidate: {cands[0].get('finishReason') if cands else 'none'}")
            parts = [p["inlineData"] for p in cands[0].get("content", {}).get("parts", []) if "inlineData" in p]
            if len(parts) != 1:
                raise ValueError(f"Expected 1 audio part, got {len(parts)}")
            pcm = base64.b64decode(parts[0]["data"], validate=True)
            return validate_pcm_to_wav(pcm, 24000)
        except urllib.error.HTTPError as e:
            msg = ""
            try:
                msg = e.read(1200).decode("utf-8", "replace")
            except OSError:
                pass
            last_err = RuntimeError(f"HTTP {e.code}: {msg}")
            if e.code in (400, 401, 402, 403):
                raise last_err
            if e.code == 429:
                time.sleep(min(45.0, 8.0 * (attempt + 1)))
            else:
                time.sleep(min(20.0, 2.0 * (2 ** attempt)))
        except Exception as e:
            last_err = e
            time.sleep(min(15.0, 1.8 * (2 ** attempt)))
    raise RuntimeError(f"Failed after 8 attempts: {last_err}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--styles", nargs="+", choices=("classic", "ega"), default=["classic", "ega"])
    parser.add_argument("--workers", type=int, default=3)
    parser.add_argument("--rpm", type=float, default=18.0)
    parser.add_argument("--keychain-service", default="aifables-gemini-ultra")
    parser.add_argument("--keychain-account", default=approved("api"))
    parser.add_argument("--limit", type=int, default=0)
    args = parser.parse_args()
    if inside_source(args.output, ROOT):
        parser.error("output must be outside original sources")

    script_bytes = SCRIPT_PATH.read_bytes()
    script = json.loads(script_bytes.decode("utf-8"))
    api_key = keychain_secret(args.keychain_service, args.keychain_account)

    args.output.mkdir(parents=True, exist_ok=True)
    for st in args.styles:
        (args.output / st).mkdir(parents=True, exist_ok=True)

    manifest_path = args.output / "manifest.json"
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text())
    else:
        manifest = {
            "schema": 1,
            "kind": "colonel wilson dual-voice narration bank",
            "model": MODEL,
            "script_sha256": hashlib.sha256(script_bytes).hexdigest(),
            "voices": script["voices"],
            "banks": {"classic": {}, "ega": {}},
        }
    manifest["script_sha256"] = hashlib.sha256(script_bytes).hexdigest()
    manifest["voices"] = script["voices"]
    manifest.setdefault("banks", {}).setdefault("classic", {})
    manifest.setdefault("banks", {}).setdefault("ega", {})

    cues = list(script["cues"].items())
    if args.limit > 0:
        cues = cues[: args.limit]

    jobs = []
    for style in args.styles:
        vcfg = script["voices"][style]
        for cue_id, cue in cues:
            wav_path = args.output / style / f"{cue_id}.wav"
            existing = manifest["banks"][style].get(cue_id)
            if wav_path.is_file() and existing and existing.get("sha256") == hashlib.sha256(wav_path.read_bytes()).hexdigest():
                continue
            jobs.append((style, vcfg["voice"], vcfg["style"], cue_id, cue))

    total = len(jobs)
    print(f"Wilson TTS: {total} clips to generate across {args.styles} (workers={args.workers})", flush=True)
    if total == 0:
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
        return 0

    lock = threading.Lock()
    pace_lock = threading.Lock()
    min_interval = 60.0 / max(args.rpm, 1.0)
    next_slot = [time.monotonic()]

    def pace_fn():
        with pace_lock:
            now = time.monotonic()
            wait = next_slot[0] - now
            next_slot[0] = max(now, next_slot[0]) + min_interval
        if wait > 0.0:
            time.sleep(wait)

    done = 0
    errors = []

    def run_job(job):
        nonlocal done
        style, voice_name, base_style, cue_id, cue = job
        raw, metrics = synthesize_one(api_key, voice_name, base_style, cue["direction"], cue["spoken_text"], pace_fn=pace_fn)
        wav_path = args.output / style / f"{cue_id}.wav"
        tmp_path = wav_path.with_suffix(".wav.tmp")
        tmp_path.write_bytes(raw)
        tmp_path.replace(wav_path)
        entry = {
            "file": f"{style}/{cue_id}.wav",
            "voice": voice_name,
            "emotion": cue["emotion"],
            "spoken_text": cue["spoken_text"],
            "match_texts": cue["match_texts"],
            **metrics,
        }
        with lock:
            manifest["banks"][style][cue_id] = entry
            done += 1
            if done % 10 == 0 or done == total:
                tmp_m = manifest_path.with_suffix(".json.tmp")
                tmp_m.write_text(json.dumps(manifest, indent=2) + "\n")
                tmp_m.replace(manifest_path)
                print(f"  [{done}/{total}] {style}/{cue_id} ({metrics['duration_seconds']:.2f}s, {metrics['rms_dbfs']:.1f} dBFS)", flush=True)

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as ex:
        futs = [ex.submit(run_job, j) for j in jobs]
        for f, j in zip(futs, jobs):
            try:
                f.result()
            except Exception as e:
                errors.append((j[0], j[3], str(e)))
                print(f"  ERROR {j[0]}/{j[3]}: {e}", flush=True)

    tmp_m = manifest_path.with_suffix(".json.tmp")
    tmp_m.write_text(json.dumps(manifest, indent=2) + "\n")
    tmp_m.replace(manifest_path)
    print(f"Finished: {done}/{total} generated, {len(errors)} errors.", flush=True)
    return 1 if errors else 0


if __name__ == "__main__":
    raise SystemExit(main())
