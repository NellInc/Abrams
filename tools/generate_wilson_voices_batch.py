#!/usr/bin/env python3
"""Generate remaining Col. Wilson Classic (White) & EGA (Black) WAVs via Gemini 3.1 Flash TTS Batch API.

Submits resumable inline batches of ~40 lines each to
POST /v1beta/models/gemini-3.1-flash-tts-preview:batchGenerateContent
(separate quota from the 100 RPD online tier, 50% lower cost), polls until complete,
validates every mono 16-bit 24 kHz WAV, and updates local-audio/pc-wilson-voices-v1/manifest.json.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.source_guard import inside_source
from tools.generate_wilson_voices import (
    DEFAULT_OUT,
    MODEL,
    SCRIPT_PATH,
    keychain_secret,
    validate_pcm_to_wav,
)
from tools.ultra_accounts import approved

BATCH_CREATE_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:batchGenerateContent"
BASE_URL = "https://generativelanguage.googleapis.com/v1beta"


def api_json(url: str, api_key: str, body: dict | None = None, timeout: int = 120) -> dict:
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"x-goog-api-key": api_key}
    if data is not None:
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.load(resp)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--chunk-size", type=int, default=40)
    parser.add_argument("--poll-seconds", type=int, default=12)
    parser.add_argument("--keychain-service", default="aifables-gemini-ultra")
    parser.add_argument("--keychain-account", default=approved("api"))
    args = parser.parse_args()
    if inside_source(args.output, ROOT):
        parser.error("output must be outside original sources")

    api_key = keychain_secret(args.keychain_service, args.keychain_account)
    script_bytes = SCRIPT_PATH.read_bytes()
    script = json.loads(script_bytes.decode("utf-8"))

    args.output.mkdir(parents=True, exist_ok=True)
    for st in ("classic", "ega"):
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

    # Reconcile any WAV already saved on disk that wasn't flushed into manifest yet
    for style in ("classic", "ega"):
        vcfg = script["voices"][style]
        for cue_id, cue in script["cues"].items():
            wp = args.output / style / f"{cue_id}.wav"
            if wp.is_file() and cue_id not in manifest["banks"][style]:
                raw = wp.read_bytes()
                import wave, struct, math
                with wave.open(str(wp), "rb") as w:
                    ch, sw, sr, nf, _, _ = w.getparams()
                    pcm = w.readframes(nf)
                _, metrics = validate_pcm_to_wav(pcm, sr)
                metrics["sha256"] = hashlib.sha256(raw).hexdigest()
                manifest["banks"][style][cue_id] = {
                    "file": f"{style}/{cue_id}.wav",
                    "voice": vcfg["voice"],
                    "emotion": cue["emotion"],
                    "spoken_text": cue["spoken_text"],
                    "match_texts": cue["match_texts"],
                    **metrics,
                }

    # Build missing items list
    missing = []
    for style in ("classic", "ega"):
        vcfg = script["voices"][style]
        for cue_id, cue in script["cues"].items():
            wp = args.output / style / f"{cue_id}.wav"
            ex = manifest["banks"][style].get(cue_id)
            if wp.is_file() and ex and ex.get("sha256") == hashlib.sha256(wp.read_bytes()).hexdigest():
                continue
            missing.append((style, vcfg["voice"], vcfg["style"], cue_id, cue))

    print(f"Wilson Batch TTS: {len(missing)} clips remaining (classic={len(manifest['banks']['classic'])}/203, ega={len(manifest['banks']['ega'])}/203)", flush=True)
    if not missing:
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
        return 0

    # Load or submit batch jobs
    jobs_path = args.output / "batch_jobs.json"
    active_batches: list[dict] = json.loads(jobs_path.read_text()) if jobs_path.exists() else []
    covered_keys = {k for b in active_batches if b.get("status") != "failed" for k in b.get("keys", [])}
    to_submit = [m for m in missing if f"{m[0]}:{m[3]}" not in covered_keys]

    for i in range(0, len(to_submit), args.chunk_size):
        chunk = to_submit[i : i + args.chunk_size]
        reqs = []
        keys = []
        for style, voice_name, base_style, cue_id, cue in chunk:
            key = f"{style}:{cue_id}"
            keys.append(key)
            prompt = f'Read only this transcript verbatim. {base_style} {cue["direction"]} Transcript: "{cue["spoken_text"]}"'
            reqs.append({
                "request": {
                    "contents": [{"parts": [{"text": prompt}]}],
                    "generationConfig": {
                        "responseModalities": ["AUDIO"],
                        "speechConfig": {
                            "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice_name}}
                        },
                    },
                },
                "metadata": {"key": key},
            })
        body = {
            "batch": {
                "display_name": f"abrams_wilson_{len(active_batches)+1:02d}",
                "input_config": {"requests": {"requests": reqs}},
            }
        }
        res = api_json(BATCH_CREATE_URL, api_key, body=body, timeout=120)
        bname = res["name"]
        active_batches.append({"name": bname, "keys": keys, "status": "submitted"})
        jobs_path.write_text(json.dumps(active_batches, indent=2) + "\n")
        print(f"  Submitted {bname} ({len(chunk)} clips)", flush=True)

    # Poll all pending batches until complete
    while True:
        pending = [b for b in active_batches if b.get("status") not in ("harvested", "failed")]
        if not pending:
            break
        for b in pending:
            bname = b["name"]
            info = api_json(f"{BASE_URL}/{bname}", api_key, timeout=180)
            st = (info.get("metadata") or {}).get("state", "UNKNOWN")
            if info.get("done"):
                if "error" in info:
                    b["status"] = "failed"
                    b["error"] = info["error"]
                    print(f"  FAILED {bname}: {info['error']}", flush=True)
                else:
                    resp = info.get("response") or {}
                    items = (resp.get("inlinedResponses") or {}).get("inlinedResponses") or []
                    ok_n = 0
                    err_n = 0
                    for idx_item, ir in enumerate(items):
                        meta_key = (ir.get("metadata") or {}).get("key") or (b["keys"][idx_item] if idx_item < len(b["keys"]) else "")
                        if not meta_key or ":" not in meta_key or "response" not in ir:
                            err_n += 1
                            continue
                        style, cue_id = meta_key.split(":", 1)
                        try:
                            cands = ir["response"].get("candidates") or []
                            parts = [p["inlineData"] for p in cands[0]["content"]["parts"] if "inlineData" in p]
                            pcm = base64.b64decode(parts[0]["data"], validate=True)
                            raw, metrics = validate_pcm_to_wav(pcm, 24000)
                            wp = args.output / style / f"{cue_id}.wav"
                            tmp = wp.with_suffix(".wav.tmp")
                            tmp.write_bytes(raw)
                            tmp.replace(wp)
                            cue = script["cues"][cue_id]
                            vcfg = script["voices"][style]
                            manifest["banks"][style][cue_id] = {
                                "file": f"{style}/{cue_id}.wav",
                                "voice": vcfg["voice"],
                                "emotion": cue["emotion"],
                                "spoken_text": cue["spoken_text"],
                                "match_texts": cue["match_texts"],
                                **metrics,
                            }
                            ok_n += 1
                        except Exception as ex:
                            err_n += 1
                            print(f"    item err {meta_key}: {ex}", flush=True)
                    b["status"] = "harvested"
                    b["ok"] = ok_n
                    b["errors"] = err_n
                    tmp_m = manifest_path.with_suffix(".json.tmp")
                    tmp_m.write_text(json.dumps(manifest, indent=2) + "\n")
                    tmp_m.replace(manifest_path)
                    print(f"  HARVESTED {bname}: {ok_n} ok, {err_n} err (classic={len(manifest['banks']['classic'])}/203, ega={len(manifest['banks']['ega'])}/203)", flush=True)
                jobs_path.write_text(json.dumps(active_batches, indent=2) + "\n")
            else:
                stats = (info.get("metadata") or {}).get("batchStats") or {}
                print(f"  {bname}: {st} stats={stats}", flush=True)
        if any(b.get("status") not in ("harvested", "failed") for b in active_batches):
            time.sleep(args.poll_seconds)

    tmp_m = manifest_path.with_suffix(".json.tmp")
    tmp_m.write_text(json.dumps(manifest, indent=2) + "\n")
    tmp_m.replace(manifest_path)
    c_cnt = len(manifest["banks"]["classic"])
    e_cnt = len(manifest["banks"]["ega"])
    print(f"WILSON_BATCH_COMPLETE: classic={c_cnt}/203, ega={e_cnt}/203", flush=True)
    return 0 if (c_cnt == 203 and e_cnt == 203) else 1


if __name__ == "__main__":
    raise SystemExit(main())
