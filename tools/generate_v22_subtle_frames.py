#!/usr/bin/env python3
"""Generate v22 dense pure hand-inked Nano Banana 3 (NB3) facial animation frames via batched 2x2 sheets:
  1. Expression-matched subtle, natural upper-face micro-acting & glances (18 sheets = 72 frames):
     - Wilson Classic & EGA (`proud` plate): subtle warm brow lift (1..4), subtle Duchenne eye-crinkle (1..4),
       4-stage `proud`-matched blink (25/50/75/100), subtle warm eye micro-glances (l1/l2/r1/r2)
     - Wilson Classic & EGA (`stern` plate): subtle focused brow micro-knit (1..4), subtle stern glances (l1/l2/r1/r2)
     - Gunner & Loader (`alarmed` plate): subtle natural tactical focus brows (1..4, ZERO bug-eyes!),
       subtle tactical eye scanning glances (l1/l2/r1/r2)
     - Commander (`proud` plate): subtle warm forehead/brow-above-sunglasses micro-lift (1..4)
     - Driver (`stern` plate): subtle calm-to-focused brow micro-stages above sunglasses (1..4)
  2. Coherent single-sheet 4-step (20%, 40%, 60%, 80%) mouth in-between spines (48 sheets = 192 frames):
     - 8 hottest speaking arcs x 6 actors -> 6 strictly monotonic hand-inked frames per arc (0/20/40/60/80/100%)!

Uses ONLY Nell's approved credit-funded Google AI Ultra accounts (named in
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

import numpy as np
from PIL import Image, ImageDraw

try:
    from tools.ultra_accounts import approved
except ImportError:  # run as a script
    from ultra_accounts import approved

ROOT = Path(__file__).resolve().parents[1]
VANCE_DIR = ROOT / "local-art/pc-vance-v1"
RAW_DIR = VANCE_DIR / "comic_visemes_raw"
SHEET_DIR = VANCE_DIR / "v22_sheets_raw"
CATALOG_PATH = VANCE_DIR / "catalog.json"
QA_DIR = Path("/Users/nellwatson/.gemini/antigravity/brain/80e44c29-b18f-4046-ae84-eac83bc26923/scratch")

MODEL = "gemini-nano-banana-3"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
VERTEX_PROJECT = "entropy-487717"
VERTEX_ACCOUNT = approved("vertex")
VERTEX_URL = f"https://aiplatform.googleapis.com/v1beta1/projects/{VERTEX_PROJECT}/locations/global/publishers/google/models/{MODEL}:generateContent"
APPROVED_ACCOUNTS: list[tuple[str, str]] = []

STYLE_LOCK_2X2 = (
    "CRITICAL STYLE & REGISTRATION LOCK: Match the EXACT rich warm painterly 1989 comic-book illustration style "
    "of the reference image(s): identical skin warmth, modeled volumetric shading, fine painted brush texture, "
    "crisp dark ink outlines, exact camera framing, head position, ears, hairline, helmet/cap, spectacles/sunglasses, "
    "mustache, collar, uniform, boom microphone, and background pixel-for-pixel. NEVER output flat solid-color "
    "cartoon fills, pale washed-out skin, or altered eye iris colors. ZERO blur, ZERO smearing, ZERO double-image ghosting. "
    "Draw ONLY a clean 2x2 grid of 4 equal square panels separated by thin 2px black border lines, with NO text, NO numbers, NO labels."
)

# 8 hottest mouth speaking arcs (all 4 steps 20/40/60/80% drawn in ONE coherent 2x2 NB3 sheet!)
MOUTH_SPINE_EDGES: list[tuple[int, int, str, str, bool, str]] = [
    (29, 4,  "mbp_release",  "mid",          False, "closed lips gently opening to a natural conversational mid-vowel"),
    (4,  5,  "mid",          "open",         False, "conversational mid-vowel opening smoothly to a clear open AH vowel"),
    (29, 25, "mbp_release",  "mid_wide",     False, "closed lips parting smoothly into a relaxed spread EE/IH/S vowel"),
    (29, 6,  "mbp_release",  "oh",           False, "closed lips parting and rounding smoothly into a warm OH vowel"),
    (6,  7,  "oh",           "round",        False, "rounded OH lips puckering smoothly into a tight OO/UW vowel"),
    (32, 33, "stern_part",   "stern_mid",    False, "stern barely-parted lips opening firmly into a stern conversational mid-vowel"),
    (36, 37, "proud_part_1", "proud_part_2", True,  "warm closed smile parting gently into a relaxed warm conversational smile"),
    (37, 16, "proud_part_2", "proud_mid",    True,  "relaxed warm smile opening smoothly into a warm speaking smile"),
]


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
        if not self._backends:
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


def encode_img_b64(im: Image.Image) -> str:
    buf = io.BytesIO()
    im.convert("RGB").save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def call_nb3_sheet(key_pool: KeyPool, ref_imgs: list[Image.Image], prompt: str, max_retries: int = 8) -> Image.Image:
    parts: list[dict] = [{"inlineData": {"mimeType": "image/png", "data": encode_img_b64(im)}} for im in ref_imgs]
    parts.append({"text": prompt})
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
            if e.code in (402, 429, 500, 502, 503, 504):
                if e.code == 402:
                    with key_pool._lock:
                        key_pool._backends = [x for x in key_pool._backends if x is not b]
                    if not key_pool._backends:
                        raise last_err
                    continue
                time.sleep(8.0 * (attempt + 1))
                continue
            raise last_err
        except Exception as e:
            last_err = e
            time.sleep(2.0 * (attempt + 1))
    raise RuntimeError(f"NB3 sheet call failed: {last_err}")


def split_2x2_sheet(sheet_im: Image.Image, target_sz: tuple[int, int]) -> list[Image.Image]:
    W, H = sheet_im.size
    arr = np.asarray(sheet_im.convert("RGB"), dtype=np.uint8)
    mx, my = W // 2, H // 2
    tx = max(4, int(round(W * 0.014)))
    ty = max(4, int(round(H * 0.014)))
    boxes = [
        (tx, ty, mx - tx, my - ty),
        (mx + tx, ty, W - tx, my - ty),
        (tx, my + ty, mx - tx, H - ty),
        (mx + tx, my + ty, W - tx, H - ty),
    ]
    return [
        Image.fromarray(arr[y0:y1, x0:x1], mode="RGB").resize(target_sz, Image.Resampling.LANCZOS)
        for (x0, y0, x1, y1) in boxes
    ]


def get_wilson_head_crop(style: str, expr_slot: str, catalog: dict) -> tuple[Image.Image, tuple[int, int]]:
    """Return Wilson Pose 0's exact head-crop matching comic_visemes_raw/wilson_{style}_*.png."""
    p0_entry = catalog["portraits"][f"wilson:{style}:0"]
    # Measure exact crop_box matching build_comic_atlases.py
    sample_p = RAW_DIR / f"wilson_{style}_mid.png"
    target_sz = Image.open(sample_p).size
    if expr_slot == "":
        src_p = ROOT / p0_entry["source_file"]
    else:
        rel = (p0_entry.get("expressions") or {}).get(expr_slot, "")
        src_p = (VANCE_DIR / rel) if rel else (ROOT / p0_entry["source_file"])
    im = Image.open(src_p).convert("RGBA")
    bg = Image.new("RGBA", im.size, (132, 134, 132, 255))
    bg.paste(im, (0, 0), im)
    rgb = bg.convert("RGB")
    W, H = rgb.size
    # Exact wilson_head_crop_box from build_comic_atlases.py:
    # head crop spans x=[0.18*W..0.82*W], y=[0.0..0.64*H] (let's read directly from _crops if present!)
    crop_ref = RAW_DIR / "_crops" / f"wilson_{style}_base.png"
    if expr_slot == "proud" and (RAW_DIR / "_crops" / f"wilson_{style}_proud.png").is_file():
        return Image.open(RAW_DIR / "_crops" / f"wilson_{style}_proud.png").convert("RGB"), target_sz
    # Compute exact crop box matching build_comic_atlases.wilson_head_crop_box
    er = p0_entry["eye_rect"]
    mr = p0_entry["mouth_rect"]
    cx = 0.5 * (er[0] + er[2] * 0.5 + mr[0] + mr[2] * 0.5) * W
    top_y = max(0.0, (er[1] - 0.16) * H)
    bot_y = min(float(H), (mr[1] + mr[3] + 0.10) * H)
    side = max(bot_y - top_y, er[2] * W * 1.95)
    y0 = int(round(max(0.0, top_y)))
    y1 = int(round(min(float(H), y0 + side)))
    x0 = int(round(max(0.0, cx - (y1 - y0) * 0.5)))
    x1 = int(round(min(float(W), x0 + (y1 - y0))))
    return rgb.crop((x0, y0, x1, y1)).resize(target_sz, Image.Resampling.LANCZOS), target_sz


def build_jobs(catalog: dict) -> list[dict]:
    jobs: list[dict] = []

    # --- PART 1: EXPRESSION-MATCHED SUBTLE, NATURAL UPPER-FACE MICRO-ACTING (18 sheets = 72 frames) ---
    # 1A. Col. Wilson Classic & EGA (`proud` and `stern` plates -> 6 sheets x 2 = 12 sheets = 48 frames!)
    for style in ("classic", "ega"):
        desc = (
            "Col. Wilson (bald white late-50s U.S. Army Colonel wearing clear glasses, dark mustache)"
            if style == "classic"
            else "Col. Wilson (bald Black late-50s U.S. Army Colonel wearing clear glasses, dark mustache)"
        )
        proud_im, tsz = get_wilson_head_crop(style, "proud", catalog)
        stern_im, _ = get_wilson_head_crop(style, "stern", catalog)
        prefix = f"wilson_{style}"

        jobs.append({
            "id": f"{prefix}_v22_proud_brow", "refs": [proud_im], "target_sz": tsz,
            "outs": [f"{prefix}_proud_brow_1", f"{prefix}_proud_brow_2", f"{prefix}_proud_brow_3", f"{prefix}_proud_brow_4"],
            "prompt": (
                f"Reference Image 1 shows {desc} with a warm proud expression. "
                f"Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL warm conversational eyebrow lift "
                f"(keep mouth, mustache, jaw, nose, ears, head pose, and glasses frames 100% pixel-locked to Image 1!):\n"
                f"- Top-Left (25%): Barely perceptible warm 1px eyebrow lift and soft forehead relaxation.\n"
                f"- Top-Right (50%): Gentle, natural conversational eyebrow lift (+2px) as he emphasizes a warm point.\n"
                f"- Bottom-Left (75%): Warm approving raised brows (+3px) with natural relaxed eyes.\n"
                f"- Bottom-Right (100%): Expressive warm proud eyebrow lift (+4px max — natural and dignified, NEVER startled or bug-eyed!).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_proud_crinkle", "refs": [proud_im], "target_sz": tsz,
            "outs": [f"{prefix}_proud_crinkle_1", f"{prefix}_proud_crinkle_2", f"{prefix}_proud_crinkle_3", f"{prefix}_proud_crinkle_4"],
            "prompt": (
                f"Reference Image 1 shows {desc} with a warm proud smile. "
                f"Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL Duchenne eye-crinkle smile "
                f"(lower eyelids gently lifting with warm crow's-feet smile lines, keeping mouth, mustache, nose, head, and glasses frames 100% locked):\n"
                f"- Top-Left (25%): Subtle 10% warm lower-eyelid lift, eyes gleaming kindly.\n"
                f"- Top-Right (50%): Gentle 20% warm eye-crinkle smile, eyes slightly softer.\n"
                f"- Bottom-Left (75%): Warm 30% approving Duchenne smile-squint with natural crow's-feet.\n"
                f"- Bottom-Right (100%): Hearty warm 40% smiling eye-crinkle (eyes clearly open and warm, NEVER closed or grimacing!).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_proud_blink", "refs": [proud_im], "target_sz": tsz,
            "outs": [f"{prefix}_proud_blink_25", f"{prefix}_proud_blink_50", f"{prefix}_proud_blink_75", f"{prefix}_proud_blink_100"],
            "prompt": (
                f"Reference Image 1 shows {desc} with a warm proud smile behind clear glasses. "
                f"Draw a clean 2x2 blink sequence matching his EXACT warm proud eyebrows, smiling cheeks, and glasses frames:\n"
                f"- Top-Left (25%): Upper eyelids beginning to lower 25% naturally.\n"
                f"- Top-Right (50%): Upper eyelids halfway closed (50%), pupils half-covered.\n"
                f"- Bottom-Left (75%): Eyelids 75% closed, narrow relaxed warm slit.\n"
                f"- Bottom-Right (100%): Eyelids softly and fully closed in a natural relaxed smiling blink.\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_proud_gaze", "refs": [proud_im], "target_sz": tsz,
            "outs": [f"{prefix}_proud_gaze_l1", f"{prefix}_proud_gaze_l2", f"{prefix}_proud_gaze_r1", f"{prefix}_proud_gaze_r2"],
            "prompt": (
                f"Reference Image 1 shows {desc} smiling warmly behind clear glasses. "
                f"Draw a clean 2x2 sheet moving ONLY his dark brown pupils/irises subtly inside his eyes "
                f"(keep eyebrows, eyelids, glasses frames, mustache, mouth, and head 100% pixel-locked to Image 1!):\n"
                f"- Top-Left: Subtle natural glance slightly to the viewer's LEFT (20% iris shift).\n"
                f"- Top-Right: Thoughtful glance moderately to the viewer's LEFT (45% iris shift).\n"
                f"- Bottom-Left: Subtle natural glance slightly to the viewer's RIGHT (20% iris shift).\n"
                f"- Bottom-Right: Thoughtful glance moderately to the viewer's RIGHT (45% iris shift).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_stern_micro", "refs": [stern_im], "target_sz": tsz,
            "outs": [f"{prefix}_stern_micro_1", f"{prefix}_stern_micro_2", f"{prefix}_stern_micro_3", f"{prefix}_stern_micro_4"],
            "prompt": (
                f"Reference Image 1 shows {desc} with a stern military expression behind clear glasses. "
                f"Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL authoritative brow & focused-eye tightening "
                f"(keep mouth, mustache, nose, ears, head pose, and glasses frames 100% pixel-locked to Image 1!):\n"
                f"- Top-Left (25%): Subtle 10% inner-brow focus and gentle lower-eyelid tension.\n"
                f"- Top-Right (50%): Calm authoritative 20% brow knit and sharp focused gaze.\n"
                f"- Bottom-Left (75%): Firm 30% commanding brow furrow and steady narrowed eyes.\n"
                f"- Bottom-Right (100%): Serious 40% focused military scowl (dignified and natural, NEVER grotesque or angry caricature!).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_stern_gaze", "refs": [stern_im], "target_sz": tsz,
            "outs": [f"{prefix}_stern_gaze_l1", f"{prefix}_stern_gaze_l2", f"{prefix}_stern_gaze_r1", f"{prefix}_stern_gaze_r2"],
            "prompt": (
                f"Reference Image 1 shows {desc} with a stern military expression behind clear glasses. "
                f"Draw a clean 2x2 sheet moving ONLY his dark brown pupils/irises subtly inside his eyes "
                f"(keep eyebrows, eyelids, glasses frames, mustache, mouth, and head 100% pixel-locked to Image 1!):\n"
                f"- Top-Left: Subtle natural glance slightly to the viewer's LEFT (20% iris shift).\n"
                f"- Top-Right: Measuring glance moderately to the viewer's LEFT (45% iris shift).\n"
                f"- Bottom-Left: Subtle natural glance slightly to the viewer's RIGHT (20% iris shift).\n"
                f"- Bottom-Right: Measuring glance moderately to the viewer's RIGHT (45% iris shift).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })

    # 1B. Tank Crew subtle expression-matched upper face (6 sheets = 24 frames!)
    for actor, role_desc in [
        ("gunner", "M1 Abrams Gunner in ribbed leather CVC tanker helmet with boom mic"),
        ("loader", "M1 Abrams Loader in matte olive-gray CVC tanker helmet"),
    ]:
        al_p = VANCE_DIR / f"expressions/crew_{actor}_alarmed.png"
        al_im = Image.open(al_p).convert("RGB")
        tsz = Image.open(ROOT / catalog["portraits"][f"crew:{actor}"]["source_file"]).size
        prefix = f"crew_{actor}"
        jobs.append({
            "id": f"{prefix}_v22_alarmed_focus", "refs": [al_im], "target_sz": tsz,
            "outs": [f"{prefix}_alarmed_focus_1", f"{prefix}_alarmed_focus_2", f"{prefix}_alarmed_focus_3", f"{prefix}_alarmed_focus_4"],
            "prompt": (
                f"Reference Image 1 shows the {role_desc} in an urgent combat expression. "
                f"Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL calm-under-fire tactical eye focus "
                f"(slightly lowering the upper eyelids and knitting the brows gently for sharp combat concentration — "
                f"NEVER widening eyes or bug-eyed panic! Keep helmet, boom mic, nose, mouth, jaw, and blue background 100% pixel-locked!):\n"
                f"- Top-Left (25%): Subtle 10% focused lower-eyelid tension and gentle brow set.\n"
                f"- Top-Right (50%): Sharp 20% tactical concentration, brows gently drawn together.\n"
                f"- Bottom-Left (75%): Steady 30% determined combat focus, eyelids calmly narrowed slightly.\n"
                f"- Bottom-Right (100%): Gritty 40% focused tank-crew resolve (grounded, natural, heroic — zero grimacing!).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })
        jobs.append({
            "id": f"{prefix}_v22_alarmed_gaze", "refs": [al_im], "target_sz": tsz,
            "outs": [f"{prefix}_alarmed_gaze_l1", f"{prefix}_alarmed_gaze_l2", f"{prefix}_alarmed_gaze_r1", f"{prefix}_alarmed_gaze_r2"],
            "prompt": (
                f"Reference Image 1 shows the {role_desc}. "
                f"Draw a clean 2x2 sheet moving ONLY his dark brown irises/pupils subtly inside his eyes as he checks instruments "
                f"(keep eyebrows, eyelids, helmet, nose, mouth, and blue background 100% pixel-locked to Image 1!):\n"
                f"- Top-Left: Subtle tactical glance slightly toward viewer's LEFT (20% iris shift).\n"
                f"- Top-Right: Tactical glance moderately toward viewer's LEFT (45% iris shift).\n"
                f"- Bottom-Left: Subtle tactical glance slightly toward viewer's RIGHT (20% iris shift).\n"
                f"- Bottom-Right: Tactical glance moderately toward viewer's RIGHT (45% iris shift).\n"
                f"{STYLE_LOCK_2X2}"
            ),
        })

    # Commander (`proud`) subtle brow-above-sunglasses micro-lift (1 sheet = 4 frames)
    cmd_im = Image.open(VANCE_DIR / "expressions/crew_commander_proud.png").convert("RGB")
    cmd_sz = Image.open(ROOT / catalog["portraits"]["crew:commander"]["source_file"]).size
    jobs.append({
        "id": "crew_commander_v22_proud_brow", "refs": [cmd_im], "target_sz": cmd_sz,
        "outs": ["crew_commander_proud_brow_1", "crew_commander_proud_brow_2", "crew_commander_proud_brow_3", "crew_commander_proud_brow_4"],
        "prompt": (
            "Reference Image 1 shows the M1 Abrams Tank Commander in olive garrison cap and dark aviator sunglasses with a proud smile. "
            "Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL warm conversational forehead/eyebrow lift visible just above his sunglasses "
            "(keep cap, dark opaque sunglasses, nose, mustache, mouth, uniform, and blue background 100% pixel-locked!):\n"
            "- Top-Left (25%): Subtle 1px warm brow lift above the sunglasses rim.\n"
            "- Top-Right (50%): Gentle 2px conversational brow lift and relaxed upper cheek.\n"
            "- Bottom-Left (75%): Warm 3px approving brow lift above sunglasses.\n"
            "- Bottom-Right (100%): Confident 4px expressive brow lift above sunglasses (natural and dignified!).\n"
            f"{STYLE_LOCK_2X2}"
        ),
    })

    # Driver (`stern`) subtle brow micro-stages above sunglasses (1 sheet = 4 frames)
    drv_im = Image.open(VANCE_DIR / "expressions/crew_driver_stern.png").convert("RGB")
    drv_sz = Image.open(ROOT / catalog["portraits"]["crew:driver"]["source_file"]).size
    jobs.append({
        "id": "crew_driver_v22_stern_micro", "refs": [drv_im], "target_sz": drv_sz,
        "outs": ["crew_driver_stern_micro_1", "crew_driver_stern_micro_2", "crew_driver_stern_micro_3", "crew_driver_stern_micro_4"],
        "prompt": (
            "Reference Image 1 shows the M1 Abrams Driver in tanker helmet, boom mic, and aviator sunglasses with a stern expression. "
            "Draw a clean 2x2 progression showing ONLY an ULTRA-SUBTLE, NATURAL conversational brow-above-sunglasses micro-movement "
            "(keep helmet, boom mic, sunglasses, nose, mouth, uniform, and blue background 100% pixel-locked!):\n"
            "- Top-Left (25%): Subtle relaxed brow lift (+1px) easing tension slightly.\n"
            "- Top-Right (50%): Gentle focused brow knit (-1px) as he concentrates on driving.\n"
            "- Bottom-Left (75%): Firm steady brow knit (-2px) with subtle forehead crease.\n"
            "- Bottom-Right (100%): Determined brow focus (-3px, natural and grounded, never exaggerated!).\n"
            f"{STYLE_LOCK_2X2}"
        ),
    })

    # --- PART 2: COHERENT SINGLE-SHEET 4-STEP (20/40/60/80%) MOUTH IN-BETWEEN SPINES (48 sheets = 192 frames) ---
    actors = [
        ("crew_commander", "M1 Abrams Tank Commander (olive cap, sunglasses, mustache)"),
        ("crew_gunner",    "M1 Abrams Gunner (ribbed CVC tanker helmet)"),
        ("crew_driver",    "M1 Abrams Driver (CVC helmet, aviator sunglasses, boom mic)"),
        ("crew_loader",    "M1 Abrams Loader (matte olive CVC helmet)"),
        ("wilson_classic", "Col. Wilson (bald white late-50s U.S. Army Colonel, clear glasses, mustache)"),
        ("wilson_ega",     "Col. Wilson (bald Black late-50s U.S. Army Colonel, clear glasses, mustache)"),
    ]
    for prefix, desc in actors:
        for a_id, b_id, a_name, b_name, is_p, edge_desc in MOUTH_SPINE_EDGES:
            pa = RAW_DIR / f"{prefix}_{a_name}.png"
            pb = RAW_DIR / f"{prefix}_{b_name}.png"
            if not pa.is_file() or not pb.is_file():
                continue
            im_a = Image.open(pa).convert("RGB")
            im_b = Image.open(pb).convert("RGB")
            tsz = im_a.size
            outs = [
                f"{prefix}_q_{a_id}_{b_id}_20",
                f"{prefix}_q_{a_id}_{b_id}_40",
                f"{prefix}_q_{a_id}_{b_id}_60",
                f"{prefix}_q_{a_id}_{b_id}_80",
            ]
            jobs.append({
                "id": f"{prefix}_v22_q_{a_id}_{b_id}",
                "refs": [im_a, im_b],
                "target_sz": tsz,
                "outs": outs,
                "prompt": (
                    f"Reference Image 1 is the START frame (0%) and Reference Image 2 is the END frame (100%) for {desc}. "
                    f"Draw a clean 2x2 animation in-between sheet showing ONLY his mouth/lips transitioning strictly monotonically "
                    f"from Image 1 to Image 2 ({edge_desc}). Keep his upper face, eyes, eyebrows, glasses, nose, mustache width, "
                    f"cheeks, helmet/cap, boom mic, collar, and background 100% pixel-locked:\n"
                    f"- Top-Left panel (20%): 20% of the way from Image 1 toward Image 2.\n"
                    f"- Top-Right panel (40%): 40% of the way from Image 1 toward Image 2.\n"
                    f"- Bottom-Left panel (60%): 60% of the way from Image 1 toward Image 2.\n"
                    f"- Bottom-Right panel (80%): 80% of the way from Image 1 toward Image 2.\n"
                    f"{STYLE_LOCK_2X2}"
                ),
            })

    return jobs


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--only", type=str, default="")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    SHEET_DIR.mkdir(parents=True, exist_ok=True)
    catalog = json.loads(CATALOG_PATH.read_text())
    jobs = build_jobs(catalog)
    if args.only:
        subs = [s.strip() for s in args.only.split(",") if s.strip()]
        jobs = [j for j in jobs if any(sub in j["id"] for sub in subs)]

    todo = [
        j for j in jobs
        if args.force or not all((RAW_DIR / f"{o}.png").is_file() for o in j["outs"])
    ]
    print(f"[v22_subtle] total_sheets={len(jobs)} todo={len(todo)} (x4 = {len(todo)*4} frames)", flush=True)
    if not todo:
        return 0

    pool = KeyPool()
    done = 0
    failed = 0

    def _run(j: dict) -> str:
        sp = SHEET_DIR / f"{j['id']}.png"
        if args.force or not sp.is_file():
            sheet = call_nb3_sheet(pool, j["refs"], j["prompt"])
            tmp = sp.with_suffix(".tmp.png")
            sheet.save(tmp, format="PNG")
            tmp.replace(sp)
            if len(pool._backends) == 1:
                time.sleep(5.0)
        else:
            sheet = Image.open(sp).convert("RGB")
        panels = split_2x2_sheet(sheet, j["target_sz"])
        for p_im, out_name in zip(panels, j["outs"]):
            op = RAW_DIR / f"{out_name}.png"
            tmp_o = op.with_suffix(".tmp.png")
            p_im.save(tmp_o, format="PNG")
            tmp_o.replace(op)
        return j["id"]

    with concurrent.futures.ThreadPoolExecutor(max_workers=min(args.workers, len(todo))) as ex:
        futs = {ex.submit(_run, j): j["id"] for j in todo}
        for fut in concurrent.futures.as_completed(futs):
            jid = futs[fut]
            try:
                fut.result()
                done += 1
                if done % 6 == 0 or done == len(todo):
                    print(f"  [v22_subtle] {done}/{len(todo)} sheets complete ({done*4} frames)", flush=True)
            except Exception as e:
                failed += 1
                print(f"  FAIL [v22_subtle] {jid}: {e}", flush=True)

    if failed > 0:
        print(f"ERROR: {failed} sheets failed.", flush=True)
        return 1
    print(f"DONE: generated {done} sheets ({done*4} hand-inked NB3 frames)!", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
