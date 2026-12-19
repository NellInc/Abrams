#!/usr/bin/env python3
"""Generate and pack 48 pure hand-inked Nano Banana 3 (NB3) hand/arm animation frames
for Col. Wilson (24 Classic White + 24 EGA Black) via batched 2x2 sprite sheets (only 12 API calls!).

Produces per style (classic, ega):
  - 20 right-arm premultiplied-RGBA cels packed into a 5x4 atlas
    (`local-art/pc-vance-v1/atlases/wilson_{style}_arm_atlas.png`, 1280x2048, tile=256x512):
      Slots  1..3 : Pose 0 -> Pose 1 transition (25%, 50%, 75%)
      Slots  4..7 : Pose 1 speaking open-palm gesture cycle (low, rise, chop, high)
      Slots  8..10: Pose 0 desk speaking emphasis beats (finger-lift, hand-raise, firm-press)
      Slots 11..12: Pose 0 -> Pose 3 arm lowering (33%, 67%)
      Slots 13..14: Pose 3 -> Pose 4 pistol draw rising (33%, 67%)
      Slots 15..16: Pose 4 pistol speaking emphasis beats (high-raise, forward-tilt)
      Slots 17..18: Pose 0 -> Pose 5 thumbs-up rising (33%, 67%)
      Slots 19..20: Pose 5 thumbs-up speaking pump beats (dip, hearty-peak)
  - 4 full-body facepalm transition/beat RGBA frames (`wilson_{style}_fp_{0..3}.png`):
      fp_0..fp_2: Pose 0 -> Pose 2 facepalm transition (25%, 50%, 75%)
      fp_3      : Pose 2 exasperated brow-press beat

Uses ONLY approved credit-funded Google AI Ultra accounts (account-1@example.invalid +
account-3@example.invalid / entropy-487717). ZERO optical flow, ZERO smearing.
"""
from __future__ import annotations

import argparse
import base64
import concurrent.futures
import hashlib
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
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]
VANCE_DIR = ROOT / "local-art/pc-vance-v1"
ARM_RAW_DIR = VANCE_DIR / "wilson_arms_raw"
ARM_OUT_DIR = VANCE_DIR / "wilson_arms"
ATLAS_DIR = VANCE_DIR / "atlases"
CATALOG_PATH = VANCE_DIR / "catalog.json"
QA_DIR = Path("/Users/nellwatson/.gemini/antigravity/brain/80e44c29-b18f-4046-ae84-eac83bc26923/scratch")

MODEL = "gemini-nano-banana-3"
API_URL = f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:generateContent"
VERTEX_PROJECT = "entropy-487717"
VERTEX_ACCOUNT = "account-3@example.invalid"
VERTEX_URL = f"https://aiplatform.googleapis.com/v1beta1/projects/{VERTEX_PROJECT}/locations/global/publishers/google/models/{MODEL}:generateContent"
APPROVED_ACCOUNTS = [("aifables-gemini-ultra", "account-1@example.invalid")]

# Exact locked 320x200 office rects matching pc_frontend_art.gd WILSON_LOCKED_RECTS
WILSON_LOCKED_RECTS = {
    0: (85.66, 27.81, 134.57, 129.75),
    1: (86.00, 36.00, 134.00, 129.00),
    2: (86.00, 35.20, 134.00, 129.00),
    3: (86.34, 33.81, 132.76, 130.17),
    4: (81.50, 36.00, 142.16, 131.40),
    5: (79.40, 35.87, 147.05, 130.72),
}

# Unified 320x200 office-space crop for NB3 generation (includes head/chest anchor for registration!)
GEN_RECT = (74.0, 30.0, 94.0, 138.0)       # x=74..168, y=30..168 -> aspect ~0.68
GEN_CROP_SZ = (564, 828)                   # 6 px per 320x200 unit

# Unified 320x200 office-space rect packed into the 5x4 GPU arm atlas (x=74..152 covers raised pistol,
# thumbs-up, AND open-palm gesturing fingertips reaching across his right chest pocket!)
ARM_ATLAS_RECT = (74.0, 30.0, 78.0, 138.0) # x=74..152, y=30..168
ARM_TILE_W = 288
ARM_TILE_H = 512
ARM_COLS = 5
ARM_ROWS = 4

# Chroma background color (#FF00FF pure magenta — absent from Wilson's olive/skin/red/steel palette!)
CHROMA_RGB = np.array([255, 0, 255], dtype=np.uint8)

STYLE_LOCK = (
    "CRITICAL STYLE, CHROMA & REGISTRATION LOCK: Match the EXACT rich warm painterly 1989 comic-book "
    "illustration style of the reference image(s): identical skin tone, forearm hair/muscle shading, olive-green "
    "short-sleeve uniform shirt, crisp dark ink outlines, red chair edge, and lighting. Keep the solid pure "
    "BRIGHT MAGENTA (#FF00FF) chroma-key background 100% flat and uniform with crisp black ink outlines around "
    "his arm, hand, sleeve, and pistol (NO magenta glow or soft blur on edges). Keep his head, face, collar, "
    "silver name tag, chest pocket, and red chair in the EXACT SAME pixel position in all 4 panels. "
    "Draw ONLY a clean 2x2 grid of 4 equal panels separated by thin 2px black border lines, with NO text, NO numbers, NO labels."
)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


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


def encode_img_b64(im: Image.Image) -> str:
    buf = io.BytesIO()
    im.convert("RGB").save(buf, format="PNG")
    return base64.b64encode(buf.getvalue()).decode("ascii")


def call_nb3_sheet(key_pool: KeyPool, ref_imgs: list[Image.Image], prompt: str, aspect: str = "3:4", max_retries: int = 5) -> Image.Image:
    parts: list[dict] = [{"inlineData": {"mimeType": "image/png", "data": encode_img_b64(im)}} for im in ref_imgs]
    parts.append({"text": prompt})
    body = json.dumps({
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": {
            "responseModalities": ["IMAGE"],
            "imageConfig": {"aspectRatio": aspect},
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
    raise RuntimeError(f"NB3 sheet call failed: {last_err}")


def render_pose_on_office_canvas(src_path: Path, pose: int, rect: tuple[float, float, float, float], out_sz: tuple[int, int]) -> tuple[np.ndarray, np.ndarray]:
    """Composite a Wilson RGBA pose into unified 320x200 space cropped to `rect`, returning (rgb_on_magenta, alpha_u8)."""
    rx, ry, rw, rh = WILSON_LOCKED_RECTS[pose]
    cx, cy, cw, ch = rect
    ow, oh = out_sz
    im = Image.open(src_path).convert("RGBA")
    # Compute pixel placement of pose inside crop rect
    px0 = int(round((rx - cx) / cw * ow))
    py0 = int(round((ry - cy) / ch * oh))
    pw = max(1, int(round(rw / cw * ow)))
    ph = max(1, int(round(rh / ch * oh)))
    resized = im.resize((pw, ph), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (ow, oh), (0, 0, 0, 0))
    canvas.paste(resized, (px0, py0), resized)
    arr = np.asarray(canvas, dtype=np.uint8)
    a = arr[..., 3:4].astype(np.float32) / 255.0
    bg = np.broadcast_to(CHROMA_RGB.astype(np.float32), (oh, ow, 3))
    rgb = np.clip(arr[..., :3].astype(np.float32) * a + bg * (1.0 - a), 0, 255).astype(np.uint8)
    return rgb, arr[..., 3]


def chroma_key_magenta(rgb: np.ndarray) -> np.ndarray:
    """Cleanly key pure magenta (#FF00FF) chroma background to RGBA with crisp edge despill."""
    f = rgb.astype(np.float32)
    r, g, b = f[..., 0], f[..., 1], f[..., 2]
    # Magenta excess: both R and B high while G is much lower than min(R, B)
    rb_min = np.minimum(r, b)
    mag_excess = rb_min - g
    # Soft matte: mag_excess > 62 is pure background, < 24 is solid foreground
    bg_prob = np.clip((mag_excess - 22.0) / 48.0, 0.0, 1.0)
    # Also require bright-ish R & B so dark red chair or dark brown skin never keys!
    bright_mag = np.clip((rb_min - 115.0) / 55.0, 0.0, 1.0)
    alpha = 1.0 - bg_prob * bright_mag

    # Remove tiny isolated specks in background and fill tiny interior pinholes
    fg_bin = alpha > 0.5
    fg_bin = ndimage.binary_closing(fg_bin, iterations=1)
    fg_bin = ndimage.binary_opening(fg_bin, iterations=1)
    # Keep smooth AA only near boundary
    dist_out = ndimage.distance_transform_edt(~fg_bin)
    alpha = np.where(dist_out > 2.2, 0.0, alpha)

    # Despill magenta fringe on semi-transparent edge pixels
    out_rgb = f.copy()
    edge = (alpha > 0.02) & (alpha < 0.98) & (mag_excess > 12.0)
    if np.any(edge):
        # Clamp R and B toward G on pink fringe pixels
        cap = np.minimum(r, g + 16.0)
        cap_b = np.minimum(b, g + 16.0)
        mix_e = np.clip((mag_excess - 12.0) / 36.0, 0.0, 1.0)
        out_rgb[..., 0] = np.where(edge, r * (1.0 - mix_e) + cap * mix_e, r)
        out_rgb[..., 2] = np.where(edge, b * (1.0 - mix_e) + cap_b * mix_e, b)

    rgba = np.empty((rgb.shape[0], rgb.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(out_rgb, 0, 255).astype(np.uint8)
    rgba[..., 3] = np.round(np.clip(alpha, 0.0, 1.0) * 255.0).astype(np.uint8)
    return rgba


def split_2x2_sheet(sheet_im: Image.Image, target_sz: tuple[int, int]) -> list[np.ndarray]:
    """Split a generated 2x2 grid into 4 clean RGB panels, trimming any thin divider borders."""
    W, H = sheet_im.size
    arr = np.asarray(sheet_im.convert("RGB"), dtype=np.uint8)
    # Detect dark divider lines near center if present, otherwise exact half split + 1.5% trim
    mx, my = W // 2, H // 2
    trim_x = max(4, int(round(W * 0.012)))
    trim_y = max(4, int(round(H * 0.012)))
    boxes = [
        (trim_x, trim_y, mx - trim_x, my - trim_y),          # Top-Left
        (mx + trim_x, trim_y, W - trim_x, my - trim_y),      # Top-Right
        (trim_x, my + trim_y, mx - trim_x, H - trim_y),      # Bottom-Left
        (mx + trim_x, my + trim_y, W - trim_x, H - trim_y),  # Bottom-Right
    ]
    panels: list[np.ndarray] = []
    for x0, y0, x1, y1 in boxes:
        crop = Image.fromarray(arr[y0:y1, x0:x1], mode="RGB").resize(target_sz, Image.Resampling.LANCZOS)
        panels.append(np.asarray(crop, dtype=np.uint8))
    return panels


def align_panel_to_torso(ref_rgb: np.ndarray, ref_alpha: np.ndarray, mov_rgb: np.ndarray) -> np.ndarray:
    """Sub-pixel register a generated arm panel onto ref using the static right-side torso/head anchor."""
    H, W = ref_rgb.shape[:2]
    # Anchor zone: right 38% of GEN_RECT (x=132..168 -> his head, collar, chest pocket, silver tag)
    ax0 = int(round(W * 0.62))
    mask = np.zeros((H, W), dtype=np.float32)
    mask[:, ax0:] = (ref_alpha[:, ax0:] > 200).astype(np.float32)
    if mask.sum() < 400:
        return mov_rgb
    ref_g = cv2.cvtColor(ref_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32)
    mov_g = cv2.cvtColor(mov_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32)
    # Zero-mean masked template match with +-22px search range
    pad = 22
    rm = (ref_g - float((ref_g * mask).sum() / mask.sum())) * mask
    mm = (mov_g - float((mov_g * mask).sum() / mask.sum())) * mask
    tpl = mm[pad:H - pad, ax0:W - pad]
    search = rm[:, ax0 - pad:W]
    if tpl.shape[0] <= 0 or tpl.shape[1] <= 0 or search.shape[0] < tpl.shape[0] or search.shape[1] < tpl.shape[1]:
        return mov_rgb
    res = cv2.matchTemplate(search, tpl, cv2.TM_CCORR)
    _, _, _, max_loc = cv2.minMaxLoc(res)
    dx = int(max_loc[0] - pad)
    dy = int(max_loc[1] - pad)
    dx = max(-20, min(20, dx))
    dy = max(-20, min(20, dy))
    if dx == 0 and dy == 0:
        return mov_rgb
    M = np.array([[1.0, 0.0, float(dx)], [0.0, 1.0, float(dy)]], dtype=np.float32)
    return cv2.warpAffine(mov_rgb, M, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(255, 0, 255))


def match_torso_color(ref_rgb: np.ndarray, ref_alpha: np.ndarray, mov_rgba: np.ndarray) -> np.ndarray:
    """Match olive uniform / warm skin brightness in the static overlap band so seam is invisible."""
    H, W = ref_rgb.shape[:2]
    ax0 = int(round(W * 0.56))
    ax1 = int(round(W * 0.72))
    ring = (ref_alpha[:, ax0:ax1] > 220) & (mov_rgba[:, ax0:ax1, 3] > 220)
    if ring.sum() < 150:
        return mov_rgba
    out = mov_rgba.astype(np.float32).copy()
    ref_s = ref_rgb[:, ax0:ax1].astype(np.float32)
    mov_s = out[:, ax0:ax1, :3]
    for c in range(3):
        delta = float(np.median(ref_s[..., c][ring] - mov_s[..., c][ring]))
        delta = max(-14.0, min(14.0, delta))
        out[..., c] = np.clip(out[..., c] + delta, 0.0, 255.0)
    return out.astype(np.uint8)


def premultiply_rgba(rgba: np.ndarray) -> np.ndarray:
    out = rgba.copy()
    a = out[..., 3:4].astype(np.float32) / 255.0
    out[..., :3] = np.round(out[..., :3].astype(np.float32) * a).astype(np.uint8)
    return out


def build_jobs(catalog: dict) -> list[dict]:
    jobs: list[dict] = []
    portraits = catalog["portraits"]
    for style in ("classic", "ega"):
        desc = (
            "Col. Wilson (bald white late-50s U.S. Army Colonel, warm tanned forearm skin)"
            if style == "classic"
            else "Col. Wilson (bald Black late-50s U.S. Army Colonel, rich deep brown forearm skin)"
        )
        p_paths = {p: ROOT / portraits[f"wilson:{style}:{p}"]["source_file"] for p in range(6)}

        # Sheet 1: Pose 0 -> Pose 1 (3 steps: 25%, 50%, 75%) + Pose 1 high emphasis peak -> slots 1,2,3,7
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_1",
            "style": style,
            "kind": "arm",
            "refs": [(0, p_paths[0]), (1, p_paths[1])],
            "align_ref_pose": 1,
            "slots": [1, 2, 3, 7],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting flat on the desk (Pose 0). "
                f"Reference Image 2 shows the exact same Colonel with his right hand raised in an open-palm briefing gesture (Pose 1). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) showing his RIGHT ARM/HAND "
                f"smoothly transitioning from Image 1 to Image 2, while his head, collar, olive chest, and red chair stay 100% locked:\n"
                f"- Top-Left panel: 25% — right fingers beginning to lift off the desk edge, wrist turning slightly.\n"
                f"- Top-Right panel: 50% — right forearm lifting halfway up, open hand angling upward.\n"
                f"- Bottom-Left panel: 75% — almost at Image 2's open-palm gesture, slightly lower.\n"
                f"- Bottom-Right panel: Expressive high emphasis beat — open gesturing palm raised 1 inch higher than Image 2 with fingers spread naturally.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 2: Pose 1 speaking beats (low, mid-rise, forward-chop) + Pose 0 beat 1 -> slots 4,5,6,8
        jobs.append({
            "id": f"wilson_{style}_sheet_p1_beats",
            "style": style,
            "kind": "arm",
            "refs": [(1, p_paths[1]), (0, p_paths[0])],
            "align_ref_pose": 1,
            "slots": [4, 5, 6, 8],
            "prompt": (
                f"Reference Image 1 shows {desc} in his open-palm briefing hand gesture (Pose 1). "
                f"Reference Image 2 shows him with his hand resting on the desk (Pose 0). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) of natural subtle speaking hand gestures "
                f"for his RIGHT ARM/HAND while his head, collar, chest, and chair stay 100% pixel-locked:\n"
                f"- Top-Left panel: Pose 1 relaxed dip — open palm dipped slightly lower (~1 inch down) before a vocal beat.\n"
                f"- Top-Right panel: Pose 1 mid-rise — forearm lifting slightly, palm turning openly toward the viewer.\n"
                f"- Bottom-Left panel: Pose 1 authoritative chop beat — fingers held together in a crisp military palm-edge emphasis gesture.\n"
                f"- Bottom-Right panel: Pose 0 subtle desk beat — right forearm on desk like Image 2, but fingers slightly lifted/poised off the desk.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 3: Pose 0 desk speaking beats (9, 10) + Pose 0 -> Pose 3 arm lowering (11, 12)
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_3",
            "style": style,
            "kind": "arm",
            "refs": [(0, p_paths[0]), (3, p_paths[3])],
            "align_ref_pose": 0,
            "slots": [9, 10, 11, 12],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting on the desk (Pose 0). "
                f"Reference Image 2 shows his right arm lowered straight down behind the desk (Pose 3). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) animating ONLY his RIGHT ARM/HAND "
                f"while head, collar, chest, and chair stay 100% locked:\n"
                f"- Top-Left panel: Pose 0 emphasis lift — right hand lifted slightly above the desk in a firm brief emphasizing gesture.\n"
                f"- Top-Right panel: Pose 0 firm knuckle press — right fist/knuckles pressing firmly down on the desk edge with tense forearm.\n"
                f"- Bottom-Left panel: 33% transition from Image 1 toward Image 2 — right hand pulling back off the desk, elbow starting to drop.\n"
                f"- Bottom-Right panel: 67% transition from Image 1 toward Image 2 — right forearm dropping downward past the desk edge.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 4: Pose 3 -> Pose 4 pistol draw (13, 14) + Pose 4 pistol speaking beats (15, 16)
        jobs.append({
            "id": f"wilson_{style}_sheet_3_to_4",
            "style": style,
            "kind": "arm",
            "refs": [(3, p_paths[3]), (4, p_paths[4])],
            "align_ref_pose": 4,
            "slots": [13, 14, 15, 16],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right arm lowered behind the desk (Pose 3). "
                f"Reference Image 2 shows his right hand raised holding his dark gray steel M1911 pistol upright (Pose 4). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) animating ONLY his RIGHT ARM/HAND & PISTOL "
                f"while head, collar, chest, and chair stay 100% locked:\n"
                f"- Top-Left panel: 33% pistol draw — right forearm rising from desk edge, top of the dark steel pistol barrel emerging into view.\n"
                f"- Top-Right panel: 67% pistol draw — right hand gripping the M1911 pistol 2/3 of the way up toward shoulder height.\n"
                f"- Bottom-Left panel: Pose 4 emphatic raise — pistol raised ~1 inch higher than Image 2 with firm tense forearm.\n"
                f"- Bottom-Right panel: Pose 4 stern tilt — pistol angled slightly inward/forward in an authoritative warning beat.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 5: Pose 0 -> Pose 5 thumbs-up (17, 18) + Pose 5 speaking pump beats (19, 20)
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_5",
            "style": style,
            "kind": "arm",
            "refs": [(0, p_paths[0]), (5, p_paths[5])],
            "align_ref_pose": 5,
            "slots": [17, 18, 19, 20],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting on the desk (Pose 0). "
                f"Reference Image 2 shows his right arm raised in a hearty thumbs-up (Pose 5). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) animating ONLY his RIGHT ARM/HAND "
                f"while head, collar, chest, and chair stay 100% locked:\n"
                f"- Top-Left panel: 33% transition — right hand lifting off desk, fingers curling into a loose fist.\n"
                f"- Top-Right panel: 67% transition — right forearm raised 2/3 up, thumb starting to extend upward.\n"
                f"- Bottom-Left panel: Pose 5 wind-up dip — thumbs-up dipped ~1 inch lower before an enthusiastic pump.\n"
                f"- Bottom-Right panel: Pose 5 hearty pump peak — thumbs-up lifted ~1 inch higher in proud approval.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 6: Full-body Pose 0 -> Pose 2 facepalm transition (fp_0, fp_1, fp_2) + exasperated beat (fp_3)
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_2_fp",
            "style": style,
            "kind": "facepalm",
            "refs": [(0, p_paths[0]), (2, p_paths[2])],
            "align_ref_pose": 2,
            "slots": [0, 1, 2, 3],
            "prompt": (
                f"Reference Image 1 shows {desc} with both hands resting on the desk (Pose 0). "
                f"Reference Image 2 shows him covering his face with both hands in exasperated facepalm (Pose 2). "
                f"Draw a clean 2x2 animation sprite sheet (4 equal quadrants on pure #FF00FF magenta background) of BOTH arms rising smoothly "
                f"from Image 1 to Image 2 while torso and red chair stay 100% locked:\n"
                f"- Top-Left panel: 25% — both hands lifting off desk, elbows flexing upward, face still visible.\n"
                f"- Top-Right panel: 50% — both open hands rising to chest/chin height heading toward his face.\n"
                f"- Bottom-Left panel: 75% — both hands nearly covering his glasses/eyes, head starting to bow slightly.\n"
                f"- Bottom-Right panel: Pose 2 exasperated press — palms pressed slightly tighter over eyes/forehead.\n"
                f"{STYLE_LOCK}"
            ),
        })
    return jobs


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--only", type=str, default="")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--pack-only", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    args = ap.parse_args()

    ARM_RAW_DIR.mkdir(parents=True, exist_ok=True)
    ARM_OUT_DIR.mkdir(parents=True, exist_ok=True)
    ATLAS_DIR.mkdir(parents=True, exist_ok=True)
    catalog = json.loads(CATALOG_PATH.read_text())
    jobs = build_jobs(catalog)

    if args.only:
        subs = [s.strip() for s in args.only.split(",") if s.strip()]
        jobs_run = [j for j in jobs if any(sub in j["id"] for sub in subs)]
    else:
        jobs_run = jobs

    # 1. Generate batched 2x2 NB3 sprite sheets
    if not args.pack_only:
        todo = [j for j in jobs_run if args.force or not (ARM_RAW_DIR / f"{j['id']}.png").is_file()]
        print(f"[wilson_arms] sheets total={len(jobs_run)} todo={len(todo)}", flush=True)
        if todo:
            pool = KeyPool()
            def _gen(j: dict) -> str:
                out_p = ARM_RAW_DIR / f"{j['id']}.png"
                ref_imgs: list[Image.Image] = []
                if j["kind"] == "arm":
                    for pose_i, ppath in j["refs"]:
                        rgb, _ = render_pose_on_office_canvas(ppath, pose_i, GEN_RECT, GEN_CROP_SZ)
                        ref_imgs.append(Image.fromarray(rgb, mode="RGB"))
                    aspect = "3:4"
                else:
                    # Full body crop for facepalm (pose 0 & pose 2 both 1293x1217 -> ~1:1)
                    fp_rect = (82.0, 28.0, 142.0, 138.0)
                    for pose_i, ppath in j["refs"]:
                        rgb, _ = render_pose_on_office_canvas(ppath, pose_i, fp_rect, (640, 622))
                        ref_imgs.append(Image.fromarray(rgb, mode="RGB"))
                    aspect = "1:1"
                sheet = call_nb3_sheet(pool, ref_imgs, j["prompt"], aspect=aspect)
                tmp = out_p.with_suffix(".tmp.png")
                sheet.save(tmp, format="PNG")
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
                        print(f"  [wilson_arms] {done}/{len(todo)} generated: {jid}", flush=True)
                    except Exception as e:
                        failed += 1
                        print(f"  FAIL [wilson_arms] {jid}: {e}", flush=True)
            if failed > 0:
                print(f"ERROR: {failed} sheets failed.", flush=True)
                return 1
        if args.gen_only:
            print("gen-only complete!", flush=True)
            return 0

    # 2. Split, sub-pixel torso-align, chroma-key, color-match, premultiply & pack into 5x4 GPU arm atlases + QA sheets!
    arm_meta: dict[str, dict] = {}
    portraits = catalog["portraits"]
    for style in ("classic", "ega"):
        atlas = Image.new("RGBA", (ARM_TILE_W * ARM_COLS, ARM_TILE_H * ARM_ROWS), (0, 0, 0, 0))
        p_paths = {p: ROOT / portraits[f"wilson:{style}:{p}"]["source_file"] for p in range(6)}
        ref_cache: dict[int, tuple[np.ndarray, np.ndarray]] = {}
        for p in (0, 1, 3, 4, 5):
            ref_cache[p] = render_pose_on_office_canvas(p_paths[p], p, GEN_RECT, GEN_CROP_SZ)

        # Arm atlas crop window inside GEN_CROP_SZ
        ax_ratio = ARM_ATLAS_RECT[2] / GEN_RECT[2]  # 64 / 94
        arm_crop_w = int(round(GEN_CROP_SZ[0] * ax_ratio))

        qa_tiles: dict[int, Image.Image] = {}
        for j in [x for x in jobs if x["style"] == style and x["kind"] == "arm"]:
            sp = ARM_RAW_DIR / f"{j['id']}.png"
            if not sp.is_file():
                continue
            panels = split_2x2_sheet(Image.open(sp), GEN_CROP_SZ)
            ref_rgb, ref_alp = ref_cache[j["align_ref_pose"]]
            for panel_rgb, slot_1b in zip(panels, j["slots"]):
                aligned_rgb = align_panel_to_torso(ref_rgb, ref_alp, panel_rgb)
                keyed_rgba = chroma_key_magenta(aligned_rgb)
                matched_rgba = match_torso_color(ref_rgb, ref_alp, keyed_rgba)
                # Crop to ARM_ATLAS_RECT (left arm_crop_w pixels) and premultiply alpha for GPU shader!
                arm_sub = matched_rgba[:, :arm_crop_w, :]
                tile_im = Image.fromarray(arm_sub, mode="RGBA").resize((ARM_TILE_W, ARM_TILE_H), Image.Resampling.LANCZOS)
                qa_tiles[slot_1b] = tile_im.copy()
                pm_im = Image.fromarray(premultiply_rgba(np.asarray(tile_im, dtype=np.uint8)), mode="RGBA")
                k = slot_1b - 1
                col, row = k % ARM_COLS, k // ARM_COLS
                atlas.paste(pm_im, (col * ARM_TILE_W, row * ARM_TILE_H))

        atlas_p = ATLAS_DIR / f"wilson_{style}_arm_atlas.png"
        tmp_a = atlas_p.with_suffix(".tmp.png")
        atlas_bgra = cv2.cvtColor(np.asarray(atlas, dtype=np.uint8), cv2.COLOR_RGBA2BGRA)
        cv2.imwrite(str(tmp_a), atlas_bgra, [cv2.IMWRITE_PNG_COMPRESSION, 3])
        tmp_a.replace(atlas_p)
        print(f"Packed {atlas_p.name} ({atlas.size}, {len(qa_tiles)}/20 premultiplied RGBA arm cels)", flush=True)

        # Pack facepalm 0->2 transition RGBA frames
        fp_files: list[str] = []
        fp_job = next((x for x in jobs if x["style"] == style and x["kind"] == "facepalm"), None)
        if fp_job and (ARM_RAW_DIR / f"{fp_job['id']}.png").is_file():
            fp_rect = (82.0, 28.0, 142.0, 138.0)
            fp_panels = split_2x2_sheet(Image.open(ARM_RAW_DIR / f"{fp_job['id']}.png"), (640, 622))
            p2_ref_rgb, p2_ref_alp = render_pose_on_office_canvas(p_paths[2], 2, fp_rect, (640, 622))
            # Extract exact pose-2 rect (86, 35.2, 134, 129) inside fp_rect so it aligns 1:1 with WILSON_LOCKED_RECTS[2]
            rx2, ry2, rw2, rh2 = WILSON_LOCKED_RECTS[2]
            x0 = int(round((rx2 - fp_rect[0]) / fp_rect[2] * 640))
            y0 = int(round((ry2 - fp_rect[1]) / fp_rect[3] * 622))
            cw2 = int(round(rw2 / fp_rect[2] * 640))
            ch2 = int(round(rh2 / fp_rect[3] * 622))
            for idx_fp, p_rgb in enumerate(fp_panels):
                keyed = chroma_key_magenta(p_rgb)
                sub = keyed[y0:y0 + ch2, x0:x0 + cw2]
                # Straight RGBA saved on disk (Godot prepare_portrait / premultiply_alpha handles premul, or save premul directly!)
                out_fp = ARM_OUT_DIR / f"wilson_{style}_fp_{idx_fp}.png"
                Image.fromarray(sub, mode="RGBA").save(out_fp)
                fp_files.append(f"wilson_arms/{out_fp.name}")

        arm_meta[style] = {
            "atlas": f"atlases/{atlas_p.name}",
            "atlas_sha256": sha256_file(atlas_p),
            "grid": [ARM_COLS, ARM_ROWS],
            "tile_size": [ARM_TILE_W, ARM_TILE_H],
            "office_rect": list(ARM_ATLAS_RECT),
            "transitions": {
                "0-1": [1, 2, 3],
                "1-0": [3, 2, 1],
                "0-3": [11, 12],
                "3-0": [12, 11],
                "3-4": [13, 14],
                "4-3": [14, 13],
                "0-4": [11, 12, 13, 14],
                "4-0": [14, 13, 12, 11],
                "0-5": [17, 18],
                "5-0": [18, 17],
                "1-5": [2, 17, 18],
                "5-1": [18, 17, 2],
                "1-4": [2, 12, 13, 14],
                "4-1": [14, 13, 12, 2],
                "5-4": [17, 12, 13, 14],
                "4-5": [14, 13, 12, 17],
            },
            "speaking_cycles": {
                "0": [0, 8, 9, 8, 0, 10],
                "1": [0, 5, 7, 5, 0, 4, 6],
                "4": [0, 15, 0, 16],
                "5": [0, 19, 0, 20],
            },
            "facepalm_frames": fp_files,
        }

        # Save visual QA sheet over real office background for instant inspection!
        office_p = ROOT / ("local-art/genesis/remastered/office-background-v1.png" if style == "classic" else "local-art/genesis/remastered/wilson-black-v1/office-background-v1.png")
        off_im = Image.open(office_p).convert("RGB").resize((640, 400), Image.Resampling.LANCZOS)
        p0_im = Image.open(p_paths[0]).convert("RGBA")
        rx0, ry0, rw0, rh0 = WILSON_LOCKED_RECTS[0]
        off_base = off_im.copy()
        off_base.paste(p0_im.resize((int(round(rw0 * 2)), int(round(rh0 * 2))), Image.Resampling.LANCZOS), (int(round(rx0 * 2)), int(round(ry0 * 2))), p0_im.resize((int(round(rw0 * 2)), int(round(rh0 * 2))), Image.Resampling.LANCZOS))
        # Build 5x4 QA composite grid showing every arm cel composited seamlessly on Wilson behind his desk!
        cw_qa, ch_qa = 260, 260
        qa_sh = Image.new("RGB", (cw_qa * 5, ch_qa * 4), (20, 22, 26))
        dr = ImageDraw.Draw(qa_sh)
        ax0_2, ay0_2 = int(round(ARM_ATLAS_RECT[0] * 2)), int(round(ARM_ATLAS_RECT[1] * 2))
        aw_2, ah_2 = int(round(ARM_ATLAS_RECT[2] * 2)), int(round(ARM_ATLAS_RECT[3] * 2))
        # Crop office around Wilson (x=120..480, y=40..360)
        for slot_i in range(1, 21):
            if slot_i not in qa_tiles:
                continue
            comp_arr = np.asarray(off_base, dtype=np.float32).copy()
            bg_arr = np.asarray(off_im, dtype=np.float32)
            # Clear Wilson's old right arm cleanly to the office wall left of seam!
            seam_x_px = int(round(133.0 * 2))
            tile_rs = np.asarray(qa_tiles[slot_i].resize((aw_2, ah_2), Image.Resampling.LANCZOS), dtype=np.float32)
            yy, xx = np.mgrid[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2].astype(np.float32)
            # 2-zone seam: narrower above collar (y<92*2 -> x=126..131*2, leaves head/glasses 100% untouched),
            # wider below collar (y>=92*2 -> x=147..151.5*2, lets gesturing fingers sweep cleanly across his chest!)
            collar_t = np.clip((yy - 88.0 * 2.0) / (8.0 * 2.0), 0.0, 1.0)
            collar_t = collar_t * collar_t * (3.0 - 2.0 * collar_t)
            sx_lo = (126.0 * (1.0 - collar_t) + 146.5 * collar_t) * 2.0
            sx_hi = (131.0 * (1.0 - collar_t) + 151.5 * collar_t) * 2.0
            keep_old = np.clip((xx - sx_lo) / np.maximum(sx_hi - sx_lo, 1.0), 0.0, 1.0)
            keep_old = keep_old * keep_old * (3.0 - 2.0 * keep_old)
            replace_w = 1.0 - keep_old
            ta = tile_rs[..., 3:4] / 255.0
            arm_over_bg = tile_rs[..., :3] * ta + bg_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] * (1.0 - ta)
            old_sub = comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2]
            comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] = old_sub * (1.0 - replace_w[..., None]) + arm_over_bg * replace_w[..., None]
            crop_im = Image.fromarray(np.clip(comp_arr, 0, 255).astype(np.uint8)).crop((130, 44, 460, 354)).resize((cw_qa, ch_qa), Image.Resampling.LANCZOS)
            k = slot_i - 1
            col, row = k % 5, k // 5
            qa_sh.paste(crop_im, (col * cw_qa, row * ch_qa))
            dr.rectangle((col * cw_qa, row * ch_qa, col * cw_qa + 54, row * ch_qa + 16), fill=(12, 12, 16))
            dr.text((col * cw_qa + 4, row * ch_qa + 2), f"arm #{slot_i}", fill=(245, 245, 245))
        qa_p = QA_DIR / f"_qa_wilson_{style}_arms_20.png"
        qa_sh.save(qa_p)
        print("Saved QA sheet:", qa_p, flush=True)

    # Reload catalog fresh so we never overwrite concurrent atlas updates!
    catalog = json.loads(CATALOG_PATH.read_text())
    catalog["wilson_arms"] = arm_meta
    CATALOG_PATH.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")
    print("Updated catalog.json with wilson_arms!", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
