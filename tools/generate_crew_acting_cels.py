#!/usr/bin/env python3
"""Generate batched 2x2 Nano Banana 3 (NB3) crew expression-matched blink/upper-face sheets
AND pure hand-inked crew head-nod / alert-glance / impact-brace action cels (7 calls = 28 frames!).

Outputs into `local-art/pc-vance-v1/comic_visemes_raw/` (for atlas packing) and
`local-art/pc-vance-v1/crew_actions/` (for full-portrait hand-inked nod/brace cels):
  1. Expression-matched upper-face (12 frames from 3 sheets):
     - `crew_gunner_alarmed_blink_33/67/100` + `crew_gunner_alarmed_tense` (from `crew_gunner_alarmed.png`)
     - `crew_loader_alarmed_blink_33/67/100` + `crew_loader_alarmed_tense` (from `crew_loader_alarmed.png`)
     - `crew_driver_stern_brow_33/67/100` + `crew_driver_stern_calm` (from `crew_driver_stern.png`)
  2. Hand-inked 1989 anime crew action cels (16 frames from 4 sheets, 1 per crewman):
     - `crew_{actor}_nod.png`     : subtle chin-down emphatic military nod (true 3D helmet/cap foreshortening)
     - `crew_{actor}_alert.png`   : crisp alert chin-lift / vigilant check
     - `crew_{actor}_brace_50.png`: 50% recoil / incoming-shell impact brace
     - `crew_{actor}_brace_100.png`: 100% braced wince on cannon recoil / shell hit

Uses ONLY approved credit-funded Google AI Ultra accounts (named in
.runtime/ultra-accounts.json). ZERO optical flow, ZERO smearing.
"""
from __future__ import annotations

import argparse
import base64
import concurrent.futures
import io
import json
import subprocess
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

try:
    from tools.ultra_accounts import approved
except ImportError:  # run as a script
    from ultra_accounts import approved

ROOT = Path(__file__).resolve().parents[1]
VANCE_DIR = ROOT / "local-art/pc-vance-v1"
RAW_DIR = VANCE_DIR / "comic_visemes_raw"
SHEET_DIR = VANCE_DIR / "crew_actions_raw"
OUT_DIR = VANCE_DIR / "crew_actions"
CATALOG_PATH = VANCE_DIR / "catalog.json"
QA_DIR = Path("/Users/nellwatson/.gemini/antigravity/brain/80e44c29-b18f-4046-ae84-eac83bc26923/scratch")

MODEL = "gemini-nano-banana-3"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
VERTEX_PROJECT = "entropy-487717"
VERTEX_ACCOUNT = approved("vertex")
VERTEX_URL = f"https://aiplatform.googleapis.com/v1beta1/projects/{VERTEX_PROJECT}/locations/global/publishers/google/models/{MODEL}:generateContent"
APPROVED_ACCOUNTS = [("aifables-gemini-ultra", approved("api"))]

STYLE_LOCK = (
    "CRITICAL STYLE & REGISTRATION LOCK: Match the EXACT rich warm painterly 1989 comic-book illustration "
    "style of Reference Image 1: identical skin warmth, volumetric shading, crisp dark ink outlines, exact "
    "helmet/cap, sunglasses, uniform collar, boom microphone, and solid royal-blue (#2645FF) background. "
    "NEVER output flat solid-color cartoon fills, pale washed-out skin, or altered iris colors. "
    "Draw ONLY a clean 2x2 grid of 4 equal square panels separated by thin 2px black border lines, with NO text, NO numbers, NO labels."
)


def keychain_secret(service: str, account: str) -> str:
    res = subprocess.run(
        ["security", "find-generic-password", "-s", service, "-a", account, "-w"],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=10,
    )
    if res.returncode or not res.stdout.strip():
        raise RuntimeError(f"Keychain credential unavailable for {service}/{account}")
    return res.stdout.strip()


class KeyPool:
    def __init__(self) -> None:
        self._backends: list[dict] = []
        for svc, acct in APPROVED_ACCOUNTS:
            try:
                key = keychain_secret(svc, acct)
                self._backends.append({"kind": "aistudio", "acct": acct, "url": API_URL, "key": key})
            except RuntimeError:
                pass
        try:
            g_acct = subprocess.check_output(["gcloud", "config", "get-value", "account"], stderr=subprocess.DEVNULL, text=True, timeout=15).strip()
            g_proj = subprocess.check_output(["gcloud", "config", "get-value", "project"], stderr=subprocess.DEVNULL, text=True, timeout=15).strip()
            if g_acct == VERTEX_ACCOUNT and g_proj == VERTEX_PROJECT:
                tok = subprocess.check_output(["gcloud", "auth", "print-access-token"], stderr=subprocess.DEVNULL, text=True, timeout=20).strip()
                if tok:
                    self._backends.append({"kind": "vertex", "acct": g_acct, "url": VERTEX_URL, "token": tok, "project": g_proj})
        except Exception:
            pass
        if not self._backends:
            raise RuntimeError("No approved Google AI Ultra credentials available!")
        self._lock = threading.Lock()
        self._idx = 0
        print(f"Loaded {len(self._backends)} approved Ultra backends: {[(b['kind'], b['acct']) for b in self._backends]}", flush=True)

    def next_backend(self) -> dict:
        with self._lock:
            b = self._backends[self._idx % len(self._backends)]
            self._idx += 1
            return b


def encode_img_b64(path: Path) -> str:
    im = Image.open(path).convert("RGB")
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def call_nb3_sheet(key_pool: KeyPool, ref_path: Path, prompt: str, max_retries: int = 5) -> Image.Image:
    parts = [
        {"inlineData": {"mimeType": "image/png", "data": encode_img_b64(ref_path)}},
        {"text": prompt},
    ]
    body = json.dumps({
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": {
            "responseModalities": ["IMAGE"],
            "imageConfig": {"aspectRatio": "1:1"},
        },
    }).encode("utf-8")

    last_err: Exception | None = None
    for attempt in range(max_retries):
        b = key_pool.next_backend()
        hdrs = {"Content-Type": "application/json"}
        if b["kind"] == "vertex":
            hdrs["Authorization"] = f"Bearer {b['token']}"
            hdrs["x-goog-user-project"] = b["project"]
        else:
            hdrs["x-goog-api-key"] = b["key"]
        req = urllib.request.Request(b["url"], data=body, headers=hdrs, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            for cand in data.get("candidates", []):
                for part in cand.get("content", {}).get("parts", []):
                    if "inlineData" in part:
                        raw = base64.b64decode(part["inlineData"]["data"])
                        return Image.open(io.BytesIO(raw)).convert("RGB")
            last_err = RuntimeError(f"No image returned ({b['acct']})")
        except urllib.error.HTTPError as e:
            err_txt = e.read().decode("utf-8", errors="ignore")[:240]
            last_err = RuntimeError(f"HTTP {e.code} ({b['kind']}:{b['acct']}): {err_txt}")
            if e.code in (429, 500, 502, 503, 504):
                time.sleep(2.5 * (attempt + 1))
                continue
            raise last_err
        except Exception as e:
            last_err = e
            time.sleep(2.0 * (attempt + 1))
    raise RuntimeError(f"NB3 crew sheet failed: {last_err}")


def split_2x2(im: Image.Image, target_sz: tuple[int, int]) -> list[Image.Image]:
    W, H = im.size
    mx, my = W // 2, H // 2
    tx, ty = max(4, int(round(W * 0.012))), max(4, int(round(H * 0.012)))
    boxes = [
        (tx, ty, mx - tx, my - ty),
        (mx + tx, ty, W - tx, my - ty),
        (tx, my + ty, mx - tx, H - ty),
        (mx + tx, my + ty, W - tx, H - ty),
    ]
    return [im.crop(b).resize(target_sz, Image.Resampling.LANCZOS) for b in boxes]


def build_jobs() -> list[dict]:
    expr = VANCE_DIR / "expressions"
    crew = ROOT / "local-art/genesis/remastered/crew-v1"
    return [
        # 1. Expression-matched Alarmed Gunner blinks + tense worry
        {
            "id": "crew_gunner_alarmed_upper",
            "kind": "upper",
            "ref": expr / "crew_gunner_alarmed.png",
            "out_names": [
                "crew_gunner_alarmed_blink_33",
                "crew_gunner_alarmed_blink_67",
                "crew_gunner_alarmed_blink_100",
                "crew_gunner_alarmed_tense",
            ],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Gunner in his ALARMED expression (worried arched brows, concerned eyes, CVC helmet, blue background). "
                "Draw a 2x2 grid of 4 pixel-locked animation frames preserving his EXACT alarmed eyebrows, nose, mouth, helmet, uniform, and background:\n"
                "- Top-Left: Alarmed blink 33% — ONLY upper eyelids lowering one-third down while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Top-Right: Alarmed blink 67% — ONLY upper eyelids two-thirds closed while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Bottom-Left: Alarmed blink 100% — ONLY eyelids cleanly shut while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Bottom-Right: Alarmed micro-tension — eyes wide and focused with slightly tighter worried inner-brow furrow.\n"
                f"{STYLE_LOCK}"
            ),
        },
        # 2. Expression-matched Alarmed Loader blinks + tense worry
        {
            "id": "crew_loader_alarmed_upper",
            "kind": "upper",
            "ref": expr / "crew_loader_alarmed.png",
            "out_names": [
                "crew_loader_alarmed_blink_33",
                "crew_loader_alarmed_blink_67",
                "crew_loader_alarmed_blink_100",
                "crew_loader_alarmed_tense",
            ],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Loader in his ALARMED expression (wide worried eyes, raised worried brows, CVC helmet, blue background). "
                "Draw a 2x2 grid of 4 pixel-locked animation frames preserving his EXACT alarmed eyebrows, nose, mouth, helmet, uniform, and background:\n"
                "- Top-Left: Alarmed blink 33% — ONLY upper eyelids lowering one-third down while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Top-Right: Alarmed blink 67% — ONLY upper eyelids two-thirds closed while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Bottom-Left: Alarmed blink 100% — ONLY eyelids cleanly shut while worried alarmed eyebrows stay identical to Image 1.\n"
                "- Bottom-Right: Alarmed urgent tension — eyes wide with slightly deeper worried forehead lines.\n"
                f"{STYLE_LOCK}"
            ),
        },
        # 3. Expression-matched Stern Driver micro-brows above aviators
        {
            "id": "crew_driver_stern_upper",
            "kind": "upper",
            "ref": expr / "crew_driver_stern.png",
            "out_names": [
                "crew_driver_stern_brow_33",
                "crew_driver_stern_brow_67",
                "crew_driver_stern_brow_100",
                "crew_driver_stern_calm",
            ],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Driver in his STERN expression (CVC helmet, dark aviator sunglasses, boom mic, blue background). "
                "Draw a 2x2 grid of 4 pixel-locked animation frames animating ONLY the eyebrows and forehead directly above his aviator frames "
                "(keep helmet, aviator sunglasses, boom mic, mouth, uniform, and blue background 100% pixel-identical):\n"
                "- Top-Left: Subtle 33% brow furrow intensification above the aviators.\n"
                "- Top-Right: 67% brow furrow intensification above the aviators.\n"
                "- Bottom-Left: 100% determined stern brow focus above the aviators.\n"
                "- Bottom-Right: Slightly lifted focused eyebrow check above the aviators.\n"
                f"{STYLE_LOCK}"
            ),
        },
        # 4-7. Hand-inked 1989 anime crew action cels (nod, alert, recoil/impact brace 50% & 100%)
        {
            "id": "crew_commander_action_cels",
            "kind": "action",
            "actor": "commander",
            "ref": crew / "commander-v1.png",
            "out_names": ["nod", "alert", "brace_50", "brace_100"],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Tank Commander (olive officer peaked cap, opaque black sunglasses, dark moustache, blue background). "
                "Draw a 2x2 grid of 4 crisp hand-inked 1989 anime action cels keeping his collar/shoulders anchored and exact identity/palette/blue background:\n"
                "- Top-Left: Subtle commanding chin-down nod (cap brim tilts slightly forward ~4 degrees, chin tucked slightly).\n"
                "- Top-Right: Subtle alert chin-lift (head tilted up slightly ~3 degrees, resolute command posture).\n"
                "- Bottom-Left: Impact brace 50% — shoulders tensing slightly, jaw tightening under moustache as the tank fires/absorbs a hit.\n"
                "- Bottom-Right: Impact brace 100% — firm combat wince/clench, cap dipping slightly forward, jaw clenched tight under moustache.\n"
                f"{STYLE_LOCK}"
            ),
        },
        {
            "id": "crew_gunner_action_cels",
            "kind": "action",
            "actor": "gunner",
            "ref": expr / "crew_gunner_stern.png",
            "out_names": ["nod", "alert", "brace_50", "brace_100"],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Gunner (dark olive CVC helmet with earcups and boom mic, stern focused eyes, blue background). "
                "Draw a 2x2 grid of 4 crisp hand-inked 1989 anime action cels keeping his collar/shoulders anchored and exact identity/palette/blue background:\n"
                "- Top-Left: Subtle confident chin-down nod (helmet and chin tilted slightly down ~4 degrees).\n"
                "- Top-Right: Crisp vigilant check (head turned ~4 degrees toward his gun sight, sharp focused eyes).\n"
                "- Bottom-Left: 120mm cannon recoil brace 50% — eyelids narrowing half-way, brows tensing, helmet dipping slightly into recoil.\n"
                "- Bottom-Right: 120mm cannon recoil brace 100% — crisp braced wince, eyes tightly squinted/shut, jaw set firm against concussion.\n"
                f"{STYLE_LOCK}"
            ),
        },
        {
            "id": "crew_driver_action_cels",
            "kind": "action",
            "actor": "driver",
            "ref": crew / "driver-v2.png",
            "out_names": ["nod", "alert", "brace_50", "brace_100"],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Driver (dark olive CVC helmet, dark aviator sunglasses, boom mic, blue background). "
                "Draw a 2x2 grid of 4 crisp hand-inked 1989 anime action cels keeping his collar/shoulders anchored and exact identity/palette/blue background:\n"
                "- Top-Left: Subtle firm chin-down nod (helmet and aviators tilted slightly forward ~4 degrees).\n"
                "- Top-Right: Alert forward lean (chin slightly forward checking road/periscope through aviators).\n"
                "- Bottom-Left: Impact brace 50% — brows furrowing above aviators, jaw tightening, helmet bracing slightly.\n"
                "- Bottom-Right: Impact brace 100% — hard terrain/hit brace, helmet ducked slightly, jaw firmly clenched behind boom mic.\n"
                f"{STYLE_LOCK}"
            ),
        },
        {
            "id": "crew_loader_action_cels",
            "kind": "action",
            "actor": "loader",
            "ref": expr / "crew_loader_alarmed.png",
            "out_names": ["nod", "alert", "brace_50", "brace_100"],
            "prompt": (
                "Reference Image 1 is our M1 Abrams Loader (dark olive CVC helmet, alarmed wide eyes, blue background). "
                "Draw a 2x2 grid of 4 crisp hand-inked 1989 anime action cels keeping his collar/shoulders anchored and exact identity/palette/blue background:\n"
                "- Top-Left: Urgent chin-down nod acknowledging orders (helmet tilted slightly forward ~4 degrees).\n"
                "- Top-Right: Quick alert check (eyes glancing slightly right toward ammo rack, head angled ~3 degrees).\n"
                "- Bottom-Left: Incoming-hit brace 50% — eyelids half-squeezed in flinch, shoulders hunching slightly, helmet ducking.\n"
                "- Bottom-Right: Incoming-hit brace 100% — full braced combat flinch, eyes tightly squeezed shut, teeth clenched, helmet ducked slightly.\n"
                f"{STYLE_LOCK}"
            ),
        },
    ]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--pack-only", action="store_true")
    args = ap.parse_args()

    SHEET_DIR.mkdir(parents=True, exist_ok=True)
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    jobs = build_jobs()

    if not args.pack_only:
        todo = [j for j in jobs if args.force or not (SHEET_DIR / f"{j['id']}.png").is_file()]
        print(f"[crew_acting] sheets total={len(jobs)} todo={len(todo)}", flush=True)
        if todo:
            pool = KeyPool()
            def _gen(j: dict) -> str:
                out_p = SHEET_DIR / f"{j['id']}.png"
                im = call_nb3_sheet(pool, j["ref"], j["prompt"])
                tmp = out_p.with_suffix(".tmp.png")
                im.save(tmp, format="PNG")
                tmp.replace(out_p)
                return j["id"]

            done = 0
            failed = 0
            with concurrent.futures.ThreadPoolExecutor(max_workers=min(args.workers, len(todo))) as ex:
                futs = {ex.submit(_gen, j): j["id"] for j in todo}
                for fut in concurrent.futures.as_completed(futs):
                    jid = futs[fut]
                    try:
                        fut.result()
                        done += 1
                        print(f"  [crew_acting] {done}/{len(todo)} generated: {jid}", flush=True)
                    except Exception as e:
                        failed += 1
                        print(f"  FAIL [crew_acting] {jid}: {e}", flush=True)
            if failed > 0:
                return 1

    # Split sheets cleanly, align upper-face plates to ref, and save action cels + QA sheet!
    qa_rows: list[tuple[str, list[Image.Image]]] = []
    action_meta: dict[str, dict[str, str]] = {}
    for j in jobs:
        sp = SHEET_DIR / f"{j['id']}.png"
        if not sp.is_file():
            continue
        ref_im = Image.open(j["ref"]).convert("RGB")
        panels = split_2x2(Image.open(sp).convert("RGB"), ref_im.size)
        qa_rows.append((j["id"], panels))
        if j["kind"] == "upper":
            for p_im, name in zip(panels, j["out_names"]):
                out_p = RAW_DIR / f"{name}.png"
                p_im.save(out_p, format="PNG")
            print(f"Split upper-face sheet: {j['id']} -> {j['out_names']}", flush=True)
        else:
            actor = j["actor"]
            act_map: dict[str, str] = {}
            for p_im, name in zip(panels, j["out_names"]):
                out_p = OUT_DIR / f"crew_{actor}_{name}.png"
                p_im.save(out_p, format="PNG")
                act_map[name] = f"crew_actions/{out_p.name}"
            action_meta[f"crew:{actor}"] = act_map
            print(f"Split crew action sheet: {j['id']} -> {list(act_map.keys())}", flush=True)

    # Save visual QA sheet of all 7 sheets (28 frames)
    cell = 180
    sh = Image.new("RGB", (cell * 4, len(qa_rows) * (cell + 16)), (18, 20, 24))
    dr = ImageDraw.Draw(sh)
    for ri, (lbl, panels) in enumerate(qa_rows):
        y0 = ri * (cell + 16)
        dr.text((6, y0 + 2), lbl, fill=(240, 244, 240))
        for ci, pim in enumerate(panels):
            sh.paste(pim.resize((cell, cell), Image.Resampling.LANCZOS), (ci * cell, y0 + 16))
    qa_p = QA_DIR / "_qa_v20_crew_acting_28.png"
    sh.save(qa_p)
    print("Saved crew acting QA sheet:", qa_p, flush=True)

    # Record crew_actions in catalog.json
    cat = json.loads(CATALOG_PATH.read_text())
    for pk, amap in action_meta.items():
        if pk in cat["portraits"]:
            cat["portraits"][pk]["actions"] = amap
    CATALOG_PATH.write_text(json.dumps(cat, indent=2, sort_keys=True) + "\n")
    print("Updated catalog.json with crew action cels!", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
