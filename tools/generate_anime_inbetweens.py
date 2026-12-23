#!/usr/bin/env python3
"""Generate dense 100% hand-inked Nano Banana 3 anime in-between frames via 2-reference
binary subdivision (ZERO optical flow, ZERO smearing, ZERO crossfading).

Generates 363 real hand-inked NB3 frames across all 6 actors (commander, gunner, driver,
loader, wilson_classic, wilson_ega) using ONLY Nell's approved credit-funded Google AI Ultra
accounts (named in .runtime/ultra-accounts.json):

  - Upper Face (159 frames):
      * 8-stage hand-inked blinks (12/25/37/50/62/75/87/100) for clear-eyed actors
      * 8-stage hand-inked brow_up (12..100) for brow-visible actors
      * 8-stage hand-inked glare (12..100) for brow-visible actors
      * 8-stage hand-inked squint (12..100) for clear-eyed actors
      * 8-stage hand-inked skeptical_brow (12..100) for Wilson Classic & EGA
      * 8-stage hand-inked cheek_grit (12..100) for Commander
      * 4-stage hand-inked eye gaze (left_50, left_100, right_50, right_100) for clear-eyed actors
  - Mouth (204 frames):
      * 34 hand-inked 50% midpoint cels per actor across every clean anime articulation edge

Binary subdivision runs in 3 strict waves so child levels (25/75, then 12/37/62/87) always
use their freshly drawn parent hand-inked cels as references, guaranteeing monotonic ordering.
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

from PIL import Image

try:
    from tools.ultra_accounts import approved
except ImportError:  # run as a script
    from ultra_accounts import approved

ROOT = Path(__file__).resolve().parents[1]
RAW_DIR = ROOT / "local-art/pc-vance-v1/comic_visemes_raw"
CROP_DIR = RAW_DIR / "_crops"
MODEL = "gemini-nano-banana-3"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
VERTEX_PROJECT = "entropy-487717"
VERTEX_ACCOUNT = approved("vertex")
VERTEX_URL = f"https://aiplatform.googleapis.com/v1beta1/projects/{VERTEX_PROJECT}/locations/global/publishers/google/models/{MODEL}:generateContent"

# Approved credit-funded Google AI Ultra accounts ONLY (never paid accounts!)
APPROVED_ACCOUNTS = [
    ("aifables-gemini-ultra", approved("api")),
]

# 34 clean anime mouth edges per actor (indices matching build_comic_atlases.py MOUTH_KEY_SPEC)
ANIME_MOUTH_EDGES: list[tuple[int, int, str, str, bool]] = [
    # (a_id, b_id, a_name, b_name, is_proud)
    # Neutral jaw-opening spine (8)
    (0, 23, "base", "part_1", False),
    (23, 24, "part_1", "part_2", False),
    (24, 4, "part_2", "mid", False),
    (4, 40, "mid", "open_mid", False),
    (40, 5, "open_mid", "open", False),
    (0, 29, "base", "mbp_release", False),
    (29, 24, "mbp_release", "part_2", False),
    (29, 40, "mbp_release", "open_mid", False),
    # Rounded OH / OO spine (7)
    (23, 26, "part_1", "mid_round", False),
    (26, 6, "mid_round", "oh", False),
    (6, 27, "oh", "oh_open", False),
    (27, 5, "oh_open", "open", False),
    (6, 28, "oh", "oo_mid", False),
    (28, 7, "oo_mid", "round", False),
    (24, 28, "part_2", "oo_mid", False),
    # Spread EE / F-V / TH-L spine (9)
    (23, 3, "part_1", "ee", False),
    (3, 25, "ee", "mid_wide", False),
    (25, 4, "mid_wide", "mid", False),
    (3, 26, "ee", "mid_round", False),
    (3, 28, "ee", "oo_mid", False),
    (0, 2, "base", "fv", False),
    (2, 30, "fv", "fv_open", False),
    (23, 8, "part_1", "th_l", False),
    (8, 31, "th_l", "th_open", False),
    # Stern & Alarmed emotional spines (4)
    (0, 32, "base", "stern_part", False),
    (32, 33, "stern_part", "stern_mid", False),
    (33, 40, "stern_mid", "open_mid", False),
    (0, 34, "base", "alarmed_part", False),
    # Proud warm smiling spine (6)
    (36, 37, "proud_part_1", "proud_part_2", True),
    (37, 16, "proud_part_2", "proud_mid", True),
    (16, 10, "proud_mid", "proud_open", True),
    (16, 38, "proud_mid", "proud_oh", True),
    (38, 11, "proud_oh", "proud_round", True),
    (36, 38, "proud_part_1", "proud_oh", True),
]
assert len(ANIME_MOUTH_EDGES) == 34

STYLE_LOCK = (
    "CRITICAL STYLE & SHADING LOCK: Match the EXACT rich warm painterly 1989 comic-book illustration rendering of "
    "Image 1 and Image 2: identical skin warmth, modeled volumetric shading, fine painted brush texture, crisp dark "
    "ink outlines, exact camera framing, head position, ears, hairline, helmet/cap, sunglasses/spectacles frames, "
    "collar, uniform, boom microphone, and background pixel-for-pixel. NEVER output flat solid-color cartoon fills, "
    "pale washed-out skin, brightened highlights, or altered eye iris colors. ZERO blur, ZERO optical-flow smearing, "
    "ZERO double-image ghosting, ZERO photorealistic 3D teeth. Every line and skin shadow must match the exact dark "
    "warm comic illustration palette of Image 1 and Image 2."
)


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


class KeyPool:
    """Thread-safe round-robin pool across approved credit-funded Google AI Ultra accounts
    (API-key AI Studio + Vertex AI OAuth on entropy-487717)."""

    def __init__(self) -> None:
        self._backends: list[dict] = []
        for svc, acct in APPROVED_ACCOUNTS:
            try:
                key = keychain_secret(svc, acct)
                self._backends.append({"kind": "aistudio", "acct": acct, "url": API_URL, "key": key})
            except RuntimeError:
                pass
        try:
            g_acct = subprocess.check_output(["gcloud", "config", "get-value", "account"], stderr=subprocess.DEVNULL, text=True, timeout=10).strip()
            g_proj = subprocess.check_output(["gcloud", "config", "get-value", "project"], stderr=subprocess.DEVNULL, text=True, timeout=10).strip()
            if g_acct == VERTEX_ACCOUNT and g_proj == VERTEX_PROJECT:
                tok = subprocess.check_output(["gcloud", "auth", "print-access-token"], stderr=subprocess.DEVNULL, text=True, timeout=10).strip()
                if tok:
                    self._backends.append({"kind": "vertex", "acct": g_acct, "url": VERTEX_URL, "token": tok, "project": g_proj})
        except Exception:
            pass
        if not self._backends:
            raise RuntimeError("No approved Google AI Ultra credentials available!")
        self._lock = threading.Lock()
        self._idx = 0
        print(f"Loaded {len(self._backends)} approved credit-funded Ultra backends: {[(b['kind'], b['acct']) for b in self._backends]}", flush=True)

    def next_backend(self) -> dict:
        with self._lock:
            b = self._backends[self._idx % len(self._backends)]
            self._idx += 1
            return b


def encode_png_b64(path: Path) -> str:
    im = Image.open(path).convert("RGB")
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def call_nb3_inbetween(
    key_pool: KeyPool,
    img_paths: list[Path],
    prompt: str,
    target_size: tuple[int, int],
    max_retries: int = 5,
) -> Image.Image:
    parts: list[dict] = []
    for p in img_paths:
        parts.append({"inlineData": {"mimeType": "image/png", "data": encode_png_b64(p)}})
    parts.append({"text": prompt})
    body = json.dumps({
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": {"responseModalities": ["IMAGE"]},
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
            with urllib.request.urlopen(req, timeout=110) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            for cand in data.get("candidates", []):
                for part in cand.get("content", {}).get("parts", []):
                    if "inlineData" in part:
                        raw = base64.b64decode(part["inlineData"]["data"])
                        im = Image.open(io.BytesIO(raw)).convert("RGB")
                        if im.size != target_size:
                            im = im.resize(target_size, Image.Resampling.LANCZOS)
                        return im
            last_err = RuntimeError(f"No image part returned ({b['acct']})")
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
    raise RuntimeError(f"NB3 call failed after {max_retries} attempts: {last_err}")


def actor_specs() -> list[dict]:
    return [
        {
            "actor": "crew_commander",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/commander-v1.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_commander_proud.png",
            "blink_src": None,
            "moust": True,
            "has_blink": False,
            "has_brow": False,
            "has_glare": False,
            "has_squint": False,
            "has_skep": False,
            "has_grit": True,
            "has_gaze": False,
            "note": "He wears an olive peaked officer cap, opaque black sunglasses, and a thick dark moustache. Keep cap, sunglasses, moustache shape, and blue background 100% pixel-identical.",
        },
        {
            "actor": "crew_gunner",
            "base": ROOT / "local-art/pc-vance-v1/expressions/crew_gunner_stern.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_gunner_proud.png",
            "blink_src": ROOT / "local-art/genesis/remastered/crew-v1/gunner-v2.png",
            "moust": False,
            "has_blink": True,
            "has_brow": True,
            "has_glare": True,
            "has_squint": True,
            "has_skep": False,
            "has_grit": False,
            "has_gaze": True,
            "note": "He wears a dark olive CVC tank helmet with ear cups and boom mic along his cheek. Keep helmet, nose, uniform, and blue background 100% pixel-identical.",
        },
        {
            "actor": "crew_driver",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/driver-v2.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_driver_proud.png",
            "blink_src": None,
            "moust": False,
            "has_blink": False,
            "has_brow": True,
            "has_glare": True,
            "has_squint": False,
            "has_skep": False,
            "has_grit": False,
            "has_gaze": False,
            "note": "He wears a dark olive CVC tank helmet, dark aviator sunglasses, and a black foam boom microphone near the left corner of his mouth. Keep helmet, aviator sunglasses, boom microphone, and blue background 100% pixel-identical.",
        },
        {
            "actor": "crew_loader",
            "base": ROOT / "local-art/genesis/remastered/crew-v1/loader-v1.png",
            "proud": ROOT / "local-art/pc-vance-v1/expressions/crew_loader_proud.png",
            "blink_src": ROOT / "local-art/genesis/remastered/crew-v1/loader-v1.png",
            "moust": False,
            "has_blink": True,
            "has_brow": True,
            "has_glare": True,
            "has_squint": True,
            "has_skep": False,
            "has_grit": False,
            "has_gaze": True,
            "note": "He wears a dark olive CVC tank helmet. Keep helmet, nose, chin cleft, uniform, and blue background 100% pixel-identical.",
        },
        {
            "actor": "wilson_classic",
            "base": CROP_DIR / "wilson_classic_base_crop.png",
            "proud": CROP_DIR / "wilson_classic_proud_crop.png",
            "blink_src": CROP_DIR / "wilson_classic_base_crop.png",
            "moust": True,
            "has_blink": True,
            "has_brow": True,
            "has_glare": True,
            "has_squint": True,
            "has_skep": True,
            "has_grit": False,
            "has_gaze": True,
            "note": "He is a bald white late-50s U.S. Army Colonel with clear rectangular black-rimmed glasses and a thick salt-and-pepper moustache. Keep bald head outline, ears, black spectacle frames, glass highlights, moustache fullness, collar, and neutral gray background 100% pixel-identical.",
        },
        {
            "actor": "wilson_ega",
            "base": CROP_DIR / "wilson_ega_base_crop.png",
            "proud": CROP_DIR / "wilson_ega_proud_crop.png",
            "blink_src": CROP_DIR / "wilson_ega_base_crop.png",
            "moust": True,
            "has_blink": True,
            "has_brow": True,
            "has_glare": True,
            "has_squint": True,
            "has_skep": True,
            "has_grit": False,
            "has_gaze": True,
            "note": "He is a bald Black late-50s U.S. Army Colonel with clear rectangular black-rimmed glasses and a thick salt-and-pepper moustache. Keep bald head outline, ears, black spectacle frames, glass highlights, moustache fullness, collar, and neutral gray background 100% pixel-identical.",
        },
    ]


def plate_path(spec: dict, name: str) -> Path:
    if name == "base":
        return spec["base"]
    if name == "proud":
        return spec["proud"]
    if name == "blink_src":
        return spec["blink_src"]
    return RAW_DIR / f"{spec['actor']}_{name}.png"


def make_mid_prompt(region: str, desc_a: str, desc_b: str, note: str, under_moust: bool = False) -> str:
    m_rule = " CRITICAL: keep his FULL thick dark moustache 100% intact and unshifted above the mouth — zero thinning or vertical drift." if under_moust else ""
    return (
        f"Image 1 is Keyframe A ({desc_a}). Image 2 is Keyframe B ({desc_b}). "
        f"Draw the EXACT 50% midpoint hand-inked animation in-between frame strictly halfway between Image 1 and Image 2! "
        f"Animate ONLY {region} exactly 50% of the way from Image 1's pose toward Image 2's pose.{m_rule} "
        f"Keep EVERY other feature (eyes/mouth outside the target region, nose, jawline, ears, helmet/cap, glasses frames, uniform, background) "
        f"100% pixel-locked to Image 1 and Image 2. {note} {STYLE_LOCK}"
    )


def build_waves() -> list[tuple[str, list[dict]]]:
    """Return 3 dependency-ordered waves of NB3 jobs so binary subdivision is strictly monotonic."""
    specs = actor_specs()
    mouth_w1: list[dict] = []  # 34 hand-inked 50% mouth midpoints x 6 actors = 204 frames
    upper_w1: list[dict] = []  # upper-face 50% midpoints + gaze 100%
    upper_w2: list[dict] = []  # upper-face 25% & 75% + gaze 50%
    upper_w3: list[dict] = []  # upper-face 12%, 37%, 62%, 87%

    for s in specs:
        actor = s["actor"]
        note = s["note"]
        moust = s["moust"]
        where_mouth = "the mouth and lower chin strictly below his moustache" if moust else "the mouth and lower jaw"

        # 1. All 34 mouth edge 50% hand-inked midpoints
        for a_id, b_id, a_name, b_name, is_p in ANIME_MOUTH_EDGES:
            out_id = f"{actor}_ib_{a_id}_{b_id}"
            mouth_w1.append({
                "id": out_id,
                "refs": [plate_path(s, a_name), plate_path(s, b_name)],
                "size_ref": s["base"],
                "prompt": make_mid_prompt(
                    where_mouth,
                    f"mouth shape '{a_name}'",
                    f"mouth shape '{b_name}'",
                    note,
                    under_moust=moust,
                ),
            })

        # 2. 8-Stage Hand-Inked Blink (50% = existing half_blink, 100% = existing blink)
        if s["has_blink"]:
            r_0 = plate_path(s, "blink_src")
            r_50 = plate_path(s, "half_blink")
            r_100 = plate_path(s, "blink")
            r_25 = RAW_DIR / f"{actor}_blink_25.png"
            r_75 = RAW_DIR / f"{actor}_blink_75.png"
            eye_reg = "ONLY the upper and lower eyelids (behind the clear spectacle lenses)" if "wilson" in actor else "ONLY the upper and lower eyelids"
            upper_w2.append({
                "id": f"{actor}_blink_25", "refs": [r_0, r_50], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "open eyes (0% closed)", "half-closed eyes (50% closed)", note),
            })
            upper_w2.append({
                "id": f"{actor}_blink_75", "refs": [r_50, r_100], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "half-closed eyes (50% closed)", "fully closed blink (100% closed)", note),
            })
            upper_w3.append({
                "id": f"{actor}_blink_12", "refs": [r_0, r_25], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "open eyes (0% closed)", "quarter-closed eyelids (25% closed)", note),
            })
            upper_w3.append({
                "id": f"{actor}_blink_37", "refs": [r_25, r_50], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "quarter-closed eyelids (25% closed)", "half-closed eyelids (50% closed)", note),
            })
            upper_w3.append({
                "id": f"{actor}_blink_62", "refs": [r_50, r_75], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "half-closed eyelids (50% closed)", "three-quarter closed eyelids (75% closed)", note),
            })
            upper_w3.append({
                "id": f"{actor}_blink_87", "refs": [r_75, r_100], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_reg, "three-quarter closed eyelids (75% closed)", "fully closed blink (100% closed)", note),
            })

        # 3. 8-Stage Hand-Inked Upper-Face Acting Channels (12, 25, 37, 50, 62, 75, 87 -> existing 100)
        upper_channels = []
        if s["has_brow"]:
            reg = "ONLY the eyebrows and forehead expression lines above the glasses" if ("wilson" in actor or actor == "crew_driver") else "ONLY the eyebrows and forehead expression lines"
            upper_channels.append(("brow_up", "base", "brow_up", reg, "neutral eyebrows", "raised eyebrows"))
        if s["has_glare"]:
            reg = "ONLY the eyebrows, brow furrow, and eyes" if s["has_blink"] else "ONLY the eyebrows and brow furrow above the sunglasses"
            upper_channels.append(("glare", "base", "glare", reg, "neutral expression", "stern furrowed glare"))
        if s["has_squint"]:
            reg = "ONLY the lower eyelids and outer eye-corner expression crinkles"
            upper_channels.append(("squint", "base", "squint", reg, "relaxed neutral eyes", "warm crinkled squint"))
        if s["has_skep"]:
            reg = "ONLY the eyebrows and forehead above the spectacles"
            upper_channels.append(("skep", "base", "skeptical_brow", reg, "neutral level eyebrows", "asymmetric skeptical raised brow"))
        if s["has_grit"]:
            reg = "ONLY the mid-face cheeks and nose-bridge grit lines directly below the sunglasses (keep mouth and moustache pixel-identical)"
            upper_channels.append(("grit", "base", "cheek_grit", reg, "relaxed cheeks", "tensed commanding cheek grit"))

        for ch, src0, src100, reg, d0, d100 in upper_channels:
            r_0 = plate_path(s, src0)
            r_100 = plate_path(s, src100)
            r_50 = RAW_DIR / f"{actor}_{ch}_50.png"
            r_25 = RAW_DIR / f"{actor}_{ch}_25.png"
            r_75 = RAW_DIR / f"{actor}_{ch}_75.png"
            upper_w1.append({
                "id": f"{actor}_{ch}_50", "refs": [r_0, r_100], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, d0, d100, note),
            })
            upper_w2.append({
                "id": f"{actor}_{ch}_25", "refs": [r_0, r_50], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, d0, f"50% {d100}", note),
            })
            upper_w2.append({
                "id": f"{actor}_{ch}_75", "refs": [r_50, r_100], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, f"50% {d100}", d100, note),
            })
            upper_w3.append({
                "id": f"{actor}_{ch}_12", "refs": [r_0, r_25], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, d0, f"25% {d100}", note),
            })
            upper_w3.append({
                "id": f"{actor}_{ch}_37", "refs": [r_25, r_50], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, f"25% {d100}", f"50% {d100}", note),
            })
            upper_w3.append({
                "id": f"{actor}_{ch}_62", "refs": [r_50, r_75], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, f"50% {d100}", f"75% {d100}", note),
            })
            upper_w3.append({
                "id": f"{actor}_{ch}_87", "refs": [r_75, r_100], "size_ref": s["base"],
                "prompt": make_mid_prompt(reg, f"75% {d100}", d100, note),
            })

        # 4. Crisp Hand-Inked Eye Gaze Plates (gaze_l_50, gaze_l_100, gaze_r_50, gaze_r_100)
        if s["has_gaze"]:
            r_0 = plate_path(s, "blink_src")
            r_l100 = RAW_DIR / f"{actor}_gaze_l_100.png"
            r_r100 = RAW_DIR / f"{actor}_gaze_r_100.png"
            eye_in = "ONLY the dark brown irises and pupils inside his eyes (behind the clear spectacle lenses; keep his exact dark brown iris color, NEVER blue or light eyes)" if "wilson" in actor else "ONLY the dark brown irises and pupils inside his eyes (keep exact dark brown iris color)"
            upper_w1.append({
                "id": f"{actor}_gaze_l_100", "refs": [r_0], "size_ref": s["base"],
                "prompt": (
                    f"Edit {eye_in} in this comic-book portrait so both eyes glance calmly and subtly toward the viewer's LEFT: "
                    f"shift only the crisp hand-inked dark pupils and irises slightly left inside the existing eye whites, keeping eyelids, "
                    f"eyebrows, nose, mouth, glasses frames, helmet/cap, and background 100% pixel-identical. {note} {STYLE_LOCK}"
                ),
            })
            upper_w1.append({
                "id": f"{actor}_gaze_r_100", "refs": [r_0], "size_ref": s["base"],
                "prompt": (
                    f"Edit {eye_in} in this comic-book portrait so both eyes glance calmly and subtly toward the viewer's RIGHT: "
                    f"shift only the crisp hand-inked dark pupils and irises slightly right inside the existing eye whites, keeping eyelids, "
                    f"eyebrows, nose, mouth, glasses frames, helmet/cap, and background 100% pixel-identical. {note} {STYLE_LOCK}"
                ),
            })
            upper_w2.append({
                "id": f"{actor}_gaze_l_50", "refs": [r_0, r_l100], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_in, "straight-ahead eye gaze", "leftward eye glance", note),
            })
            upper_w2.append({
                "id": f"{actor}_gaze_r_50", "refs": [r_0, r_r100], "size_ref": s["base"],
                "prompt": make_mid_prompt(eye_in, "straight-ahead eye gaze", "rightward eye glance", note),
            })

    return [("upper_w1", upper_w1), ("upper_w2", upper_w2), ("upper_w3", upper_w3), ("mouth_w1", mouth_w1)]


def run_wave(name: str, jobs: list[dict], key_pool: KeyPool, workers: int, force: bool = False) -> tuple[int, int]:
    todo = []
    skipped = 0
    for j in jobs:
        out_p = RAW_DIR / f"{j['id']}.png"
        if out_p.is_file() and not force:
            skipped += 1
        else:
            todo.append(j)
    print(f"[{name}] total={len(jobs)} todo={len(todo)} already_done={skipped}", flush=True)
    if not todo:
        return 0, 0

    done = 0
    failed = 0
    lock = threading.Lock()

    def _run_one(j: dict) -> None:
        nonlocal done, failed
        out_p = RAW_DIR / f"{j['id']}.png"
        for rp in j["refs"]:
            if not rp.is_file():
                raise FileNotFoundError(f"Missing ref for {j['id']}: {rp}")
        target_sz = Image.open(j["size_ref"]).size
        im = call_nb3_inbetween(key_pool, j["refs"], j["prompt"], target_sz)
        tmp_p = out_p.with_suffix(".tmp.png")
        im.save(tmp_p, format="PNG")
        tmp_p.replace(out_p)
        with lock:
            done += 1
            if done % 10 == 0 or done == len(todo):
                print(f"  [{name}] {done}/{len(todo)} complete (latest: {j['id']})", flush=True)

    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        futs = {ex.submit(_run_one, j): j["id"] for j in todo}
        for fut in concurrent.futures.as_completed(futs):
            jid = futs[fut]
            try:
                fut.result()
            except Exception as e:
                with lock:
                    failed += 1
                print(f"  FAIL [{name}] {jid}: {e}", flush=True)
    return done, failed


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--smoke", action="store_true", help="Generate only 2 test frames (1 brow_up_50 + 1 mouth midpoint) to verify both Ultra accounts and quality.")
    ap.add_argument("--workers", type=int, default=8)
    ap.add_argument("--only", type=str, default="", help="Comma-separated substring filter on job IDs.")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    waves = build_waves()
    total_all = sum(len(w) for _, w in waves)
    print(f"Planned {total_all} total NB3 anime in-between frames across 3 binary-subdivision waves.", flush=True)

    if args.smoke:
        smoke_ids = {"crew_gunner_brow_up_50", "crew_gunner_ib_24_4"}
        waves = [("smoke", [j for _, w in waves for j in w if j["id"] in smoke_ids])]
    elif args.only:
        subs = [s.strip() for s in args.only.split(",") if s.strip()]
        waves = [(n, [j for j in w if any(sub in j["id"] for sub in subs)]) for n, w in waves]

    pool = KeyPool()
    tot_done = 0
    tot_fail = 0
    for wname, wjobs in waves:
        if not wjobs:
            continue
        d, f = run_wave(wname, wjobs, pool, workers=min(args.workers, max(1, len(wjobs))), force=args.force)
        tot_done += d
        tot_fail += f
        if f > 0 and not args.smoke:
            print(f"WARNING: {f} failures in {wname}; continuing resumably.", flush=True)

    print(f"DONE: generated={tot_done} failed={tot_fail}", flush=True)
    return 0 if tot_fail == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
