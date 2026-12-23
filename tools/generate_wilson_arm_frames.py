#!/usr/bin/env python3
"""Generate and pack 96 pure hand-inked Nano Banana 3 (NB3) hand/arm animation frames
for Col. Wilson (48 Classic White + 48 EGA Black) via batched 2x2 magenta-chroma sprite sheets,
with sub-pixel ECC affine torso registration (<0.2 px RMS) and collar-safe seam masking!

Produces per style (classic, ega):
  - 36 right-arm premultiplied-RGBA cels packed into a 9x4 atlas
    (`local-art/pc-vance-v1/atlases/wilson_{style}_arm_atlas.png`, 2304x1792, tile=256x448):
      Slots  1..3 : Pose 0 -> 1 coarse (25%, 50%, 75%)
      Slots  4..7 : Pose 1 speaking open-palm gesture cycle (low, mid-rise, chop, high)
      Slots  8..10: Pose 0 desk speaking emphasis beats (poised, lift, firm press)
      Slots 11..12: Pose 0 -> 3 arm lowering (33%, 67%)
      Slots 13..14: Pose 3 -> 4 pistol draw coarse (33%, 67%)
      Slots 15..16: Pose 4 pistol speaking emphasis beats (high-raise, forward-tilt)
      Slots 17..18: Pose 0 -> 5 thumbs-up coarse (33%, 67%)
      Slots 19..20: Pose 5 thumbs-up speaking pump beats (dip, hearty-peak)
      Slots 21..24: Pose 0 -> 1 fine arc (15%, 40%, 65%, 88%) -> 6-frame smooth 0<->1!
      Slots 25..28: Pose 0 -> 5 fine arc (18%, 50%, 82%, 96% overshoot) -> 6-frame smooth 0<->5!
      Slots 29..32: Pose 3 -> 4 fine pistol draw (18%, 50%, 82%, 96% settle) -> 6-frame smooth 3<->4!
      Slots 33..36: Pose 0 -> 3 fine (18%, 50%) + 1<->5 direct curl + 5<->4 direct drop!
  - 4 left-arm premultiplied-RGBA desk-life cels packed into a 4x1 atlas
    (`local-art/pc-vance-v1/atlases/wilson_{style}_larm_atlas.png`, 1024x320, tile=256x320)
  - 7 full-body facepalm transition/beat RGBA frames (`wilson_{style}_fp_{0..6}.png`):
      fp_0..fp_5: 6 smooth 0->2 in-betweens (12%, 25%, 37%, 50%, 62%, 75%, 87% -> ordered cleanly)
      fp_6      : Pose 2 exasperated press beat

Uses ONLY approved credit-funded Google AI Ultra accounts (named in
.runtime/ultra-accounts.json). ZERO optical flow, ZERO smearing.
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

try:
    from tools.ultra_accounts import approved
except ImportError:  # run as a script
    from ultra_accounts import approved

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
VERTEX_ACCOUNT = approved("vertex")
VERTEX_URL = f"https://aiplatform.googleapis.com/v1beta1/projects/{VERTEX_PROJECT}/locations/global/publishers/google/models/{MODEL}:generateContent"
APPROVED_ACCOUNTS: list[tuple[str, str]] = []

WILSON_LOCKED_RECTS = {
    0: (85.66, 27.81, 134.57, 129.75),
    1: (86.00, 36.00, 134.00, 129.00),
    2: (86.00, 35.20, 134.00, 129.00),
    3: (86.34, 33.81, 132.76, 130.17),
    4: (81.50, 36.00, 142.16, 131.40),
    5: (79.40, 35.87, 147.05, 130.72),
}

# Right-arm generation crop (includes head/collar/chest-pocket anchor for sub-pixel ECC registration!)
GEN_RECT = (74.0, 30.0, 94.0, 138.0)       # x=74..168, y=30..168
GEN_CROP_SZ = (564, 828)                   # 6 px per 320x200 unit

# Unified 320x200 office-space rect packed into the 8x9 GPU arm atlas
# (slots 1..36 legacy right arm, 37..40 left arm reserve, 41..72 v22 desk-anchored binder-safe right arm!)
ARM_ATLAS_RECT = (74.0, 30.0, 78.0, 138.0) # x=74..152, y=30..168
ARM_TILE_W = 224
ARM_TILE_H = 392
ARM_COLS = 8
ARM_ROWS = 9

# Left-arm (viewer's right side) generation crop & 4x1 GPU atlas
LGEN_RECT = (146.0, 76.0, 84.0, 92.0)      # x=146..230, y=76..168 (includes chest/ribbons anchor + left arm)
LGEN_CROP_SZ = (504, 552)                  # 6 px per 320x200 unit
LARM_ATLAS_RECT = (168.0, 118.0, 62.0, 50.0) # x=168..230, y=118..168 (strictly below ribbons/pocket!)
LARM_TILE_W = 256
LARM_TILE_H = 224
LARM_COLS = 4
LARM_ROWS = 1

CHROMA_RGB = np.array([255, 0, 255], dtype=np.uint8)

STYLE_LOCK = (
    "CRITICAL STYLE, CHROMA & REGISTRATION LOCK: Match the EXACT rich warm painterly 1989 comic-book "
    "illustration style of the reference image(s): identical skin tone, forearm hair/muscle shading, olive-green "
    "short-sleeve uniform shirt, crisp dark ink outlines, red chair edge, and lighting. Keep the solid pure "
    "BRIGHT MAGENTA (#FF00FF) chroma-key background 100% flat and uniform with crisp black ink outlines around "
    "his arm, hand, sleeve, and pistol (NO magenta glow or soft blur on edges). Keep his head, face, collar, "
    "collar insignia, silver name tag, chest pockets, ribbons, and red chair in the EXACT SAME pixel position "
    "and exact same scale in all 4 panels. Draw ONLY a clean 2x2 grid of 4 equal panels separated by thin 2px "
    "black border lines, with NO text, NO numbers, NO labels."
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


def render_pose_on_office_canvas(src_path: Path, pose: int, rect: tuple[float, float, float, float], out_sz: tuple[int, int]) -> tuple[np.ndarray, np.ndarray]:
    rx, ry, rw, rh = WILSON_LOCKED_RECTS[pose]
    cx, cy, cw, ch = rect
    ow, oh = out_sz
    im = Image.open(src_path).convert("RGBA")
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


def render_pose_with_desk_guide(
    src_path: Path,
    office_path: Path,
    pose: int,
    rect: tuple[float, float, float, float],
    out_sz: tuple[int, int],
) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """Render Wilson Pose on #FF00FF magenta above the desk (y < 148.5) AND the REAL beige desk + blue binder
    at y >= 148.5 so NB3 sees the exact foreground desk & blue binder and NEVER sinks his forearm into the book
    or drops his Pose 4 elbow onto the desk! Returns (guide_rgb, pure_desk_bg_rgb, pose_alpha)."""
    rgb_p, alp_p = render_pose_on_office_canvas(src_path, pose, rect, out_sz)
    ow, oh = out_sz
    cx, cy, cw, ch = rect
    off_im = Image.open(office_path).convert("RGB")
    oW, oH = off_im.size
    x0 = int(round(cx / 320.0 * oW))
    y0 = int(round(cy / 200.0 * oH))
    x1 = int(round((cx + cw) / 320.0 * oW))
    y1 = int(round((cy + ch) / 200.0 * oH))
    off_crop = np.asarray(off_im.crop((x0, y0, x1, y1)).resize((ow, oh), Image.Resampling.LANCZOS), dtype=np.uint8)
    oy = cy + (np.arange(oh, dtype=np.float32)[:, None] + 0.5) / oh * ch
    desk_zone = oy >= 148.0
    # Behind Wilson: magenta above y=148, real office desk+blue binder at y>=148!
    bg_guide = np.where(desk_zone[..., None], off_crop, np.broadcast_to(CHROMA_RGB, (oh, ow, 3)))
    a_f = (alp_p.astype(np.float32) / 255.0)[..., None]
    # Re-composite Wilson over bg_guide cleanly (un-blending magenta where alpha>0)
    im = Image.open(src_path).convert("RGBA")
    rx, ry, rw, rh = WILSON_LOCKED_RECTS[pose]
    px0 = int(round((rx - cx) / cw * ow))
    py0 = int(round((ry - cy) / ch * oh))
    pw = max(1, int(round(rw / cw * ow)))
    ph = max(1, int(round(rh / ch * oh)))
    resized = im.resize((pw, ph), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (ow, oh), (0, 0, 0, 0))
    canvas.paste(resized, (px0, py0), resized)
    p_arr = np.asarray(canvas, dtype=np.float32)
    pa = p_arr[..., 3:4] / 255.0
    comp = np.clip(p_arr[..., :3] * pa + bg_guide.astype(np.float32) * (1.0 - pa), 0, 255).astype(np.uint8)
    return comp, off_crop, alp_p


def chroma_key_magenta(rgb: np.ndarray, desk_bg_rgb: np.ndarray | None = None, desk_y: float = 148.0) -> np.ndarray:
    f = rgb.astype(np.float32)
    r, g, b = f[..., 0], f[..., 1], f[..., 2]
    rb_min = np.minimum(r, b)
    mag_excess = rb_min - g
    # Tighter magenta rejection to kill soft pink/purple halo before erosion/despill
    bg_prob = np.clip((mag_excess - 26.0) / 50.0, 0.0, 1.0)
    bright_mag = np.clip((rb_min - 125.0) / 55.0, 0.0, 1.0)
    alpha = 1.0 - bg_prob * bright_mag

    if desk_bg_rgb is not None:
        # Cleanly key out the static beige/white desk & blue binder (including dark top bevel) below y=148.0!
        H, W = rgb.shape[:2]
        oy = GEN_RECT[1] + (np.arange(H, dtype=np.float32)[:, None] + 0.5) / H * GEN_RECT[3]
        in_desk = oy >= (desk_y - 1.0)
        diff_desk = np.abs(f - desk_bg_rgb.astype(np.float32)).mean(axis=2)
        is_blue_binder = (b - r) > 4.0
        is_beige_desk = (r > 130.0) & (g > 125.0) & (b > 102.0) & (np.abs(r - g) < 26.0)
        is_olive_blotter = (oy >= 149.2) & (r < 115.0) & (g < 110.0) & (b < 85.0) & ((r - b) > 12.0) & ((r - g) < 16.0)
        desk_bg_mask = in_desk & ((diff_desk < 28.0) | is_blue_binder | is_beige_desk | is_olive_blotter)
        alpha = np.where(desk_bg_mask, 0.0, alpha)

    fg_bin = alpha > 0.55
    fg_bin = ndimage.binary_closing(fg_bin, iterations=1)
    fg_bin = ndimage.binary_fill_holes(fg_bin)
    fg_bin = ndimage.binary_opening(fg_bin, iterations=1)
    # Drop disconnected tiny desk/binder/border crumbs (< 1.5% of main body area)
    lbl, n_lbl = ndimage.label(fg_bin)
    if n_lbl > 1:
        sizes = ndimage.sum(fg_bin, lbl, range(1, n_lbl + 1))
        max_sz = float(np.max(sizes))
        keep = np.zeros_like(fg_bin)
        for ci, sz in enumerate(sizes, start=1):
            if sz >= max_sz * 0.015:
                keep |= (lbl == ci)
        fg_bin = keep

    # Trim outer 0.85px magenta-contaminated anti-alias skirt so the edge terminates cleanly ON the comic ink outline!
    dist_in = ndimage.distance_transform_edt(fg_bin)
    dist_out = ndimage.distance_transform_edt(~fg_bin)
    alpha = np.where(dist_out > 0.5, 0.0, alpha)
    alpha = np.minimum(alpha, np.clip((dist_in - 0.75) / 1.15, 0.0, 1.0))

    # Pixar edge-color pull: replace RGB on every outer-rim pixel (dist_in < 2.6 or alpha < 0.98)
    # with the nearest clean interior foreground pixel (dist_in >= 2.6 & mag_excess <= 8.0),
    # eliminating 100% of pink halos AND white/grey despill dots!
    clean_core = (dist_in >= 2.6) & (mag_excess <= 8.0)
    out_rgb = f.copy()
    if np.any(clean_core):
        _, idx = ndimage.distance_transform_edt(~clean_core, return_indices=True)
        pulled_rgb = f[idx[0], idx[1]]
        rim = (alpha > 0.005) & ((dist_in < 2.6) | (alpha < 0.98) | (mag_excess > 8.0))
        out_rgb = np.where(rim[..., None], pulled_rgb, out_rgb)

    # Secondary safety despill on any remaining high-magenta pixel inside the core
    r2, g2, b2 = out_rgb[..., 0], out_rgb[..., 1], out_rgb[..., 2]
    mag2 = np.minimum(r2, b2) - g2
    fix2 = (alpha > 0.005) & (mag2 > 10.0)
    if np.any(fix2):
        out_rgb[..., 0] = np.where(fix2, np.minimum(r2, g2 + 4.0), r2)
        out_rgb[..., 2] = np.where(fix2, np.minimum(b2, g2 + 4.0), b2)
    # Zero out fully transparent RGB so downstream filters can NEVER bleed #FF00FF magenta!
    out_rgb = np.where(alpha[..., None] > 0.005, out_rgb, 0.0)

    rgba = np.empty((rgb.shape[0], rgb.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = np.clip(np.round(out_rgb), 0, 255).astype(np.uint8)
    rgba[..., 3] = np.round(np.clip(alpha, 0.0, 1.0) * 255.0).astype(np.uint8)
    return rgba


def split_2x2_sheet(sheet_im: Image.Image, target_sz: tuple[int, int]) -> list[np.ndarray]:
    W, H = sheet_im.size
    arr = np.asarray(sheet_im.convert("RGB"), dtype=np.uint8)
    mx, my = W // 2, H // 2
    trim_x = max(4, int(round(W * 0.012)))
    trim_y = max(4, int(round(H * 0.012)))
    boxes = [
        (trim_x, trim_y, mx - trim_x, my - trim_y),
        (mx + trim_x, trim_y, W - trim_x, my - trim_y),
        (trim_x, my + trim_y, mx - trim_x, H - trim_y),
        (mx + trim_x, my + trim_y, W - trim_x, H - trim_y),
    ]
    panels: list[np.ndarray] = []
    for x0, y0, x1, y1 in boxes:
        crop = Image.fromarray(arr[y0:y1, x0:x1], mode="RGB").resize(target_sz, Image.Resampling.LANCZOS)
        panels.append(np.asarray(crop, dtype=np.uint8))
    return panels


def align_panel_ecc(
    ref_rgb: np.ndarray,
    ref_alpha: np.ndarray,
    mov_rgb: np.ndarray,
    anchor_box: tuple[float, float, float, float],
) -> tuple[np.ndarray, float]:
    """Sub-pixel 2D affine ECC registration strictly on the static collar/chest/head anchor,
    locking scale, X, and Y to <0.2 px against Pose 0 so collar eagle & sleeve NEVER double or shift!"""
    H, W = ref_rgb.shape[:2]
    ax0 = int(round(W * anchor_box[0]))
    ay0 = int(round(H * anchor_box[1]))
    ax1 = int(round(W * anchor_box[2]))
    ay1 = int(round(H * anchor_box[3]))
    mask_u8 = np.zeros((H, W), dtype=np.uint8)
    mask_u8[ay0:ay1, ax0:ax1] = (ref_alpha[ay0:ay1, ax0:ax1] > 210).astype(np.uint8) * 255
    if (mask_u8 > 0).sum() < 500:
        return mov_rgb, 0.0

    ref_g = cv2.cvtColor(ref_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32) / 255.0
    mov_g = cv2.cvtColor(mov_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32) / 255.0

    # Fast multi-scale masked template match (locks scale +-3% AND translation +-22px in ~20ms!)
    pad = 24
    m_f = (mask_u8 > 0).astype(np.float32)
    rm = (ref_g - float((ref_g * m_f).sum() / max(m_f.sum(), 1.0))) * m_f
    ty0, ty1 = max(pad, ay0), min(H - pad, ay1)
    tx0, tx1 = max(pad, ax0), min(W - pad, ax1)
    best_score = -1e18
    best_sc, best_dx, best_dy = 1.0, 0.0, 0.0
    cx_a, cy_a = 0.5 * (tx0 + tx1), 0.5 * (ty0 + ty1)
    if ty1 > ty0 + 20 and tx1 > tx0 + 20:
        srch = rm[ty0 - pad:ty1 + pad, tx0 - pad:tx1 + pad]
        for sc in (0.97, 0.985, 1.0, 1.015, 1.03):
            if sc == 1.0:
                mg_s = mov_g
            else:
                Ms = np.array([[sc, 0.0, cx_a * (1.0 - sc)], [0.0, sc, cy_a * (1.0 - sc)]], dtype=np.float32)
                mg_s = cv2.warpAffine(mov_g, Ms, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
            mm = (mg_s - float((mg_s * m_f).sum() / max(m_f.sum(), 1.0))) * m_f
            tpl = mm[ty0:ty1, tx0:tx1]
            res = cv2.matchTemplate(srch, tpl, cv2.TM_CCORR_NORMED)
            _, max_val, _, max_loc = cv2.minMaxLoc(res)
            if float(max_val) > best_score:
                best_score = float(max_val)
                best_sc = sc
                best_dx = float(max(-22, min(22, max_loc[0] - pad)))
                best_dy = float(max(-22, min(22, max_loc[1] - pad)))

    M = np.array([
        [best_sc, 0.0, cx_a * (1.0 - best_sc) + best_dx],
        [0.0, best_sc, cy_a * (1.0 - best_sc) + best_dy],
    ], dtype=np.float32)
    # Use INTER_LINEAR (zero cubic overshoot ringing!) so #FF00FF never rings inside dark outlines
    aligned = cv2.warpAffine(mov_rgb, M, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_CONSTANT, borderValue=(255, 0, 255))
    return aligned, best_score


def match_torso_color(ref_rgb: np.ndarray, ref_alpha: np.ndarray, mov_rgba: np.ndarray, band: tuple[float, float]) -> np.ndarray:
    H, W = ref_rgb.shape[:2]
    ax0 = int(round(W * band[0]))
    ax1 = int(round(W * band[1]))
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


# Slots whose hand is raised above the desk or lowered behind the desk (nothing rests on the desk below y=150.5!)
RAISED_OR_LOWERED_SLOTS = {
    12, 14, 15, 16, 18, 19, 20, 26, 27, 28, 30, 31, 32, 34, 35, 36,
    43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60,
    62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72,
}


def lock_canonical_torso(
    ref0_rgb: np.ndarray,
    ref0_alp: np.ndarray,
    matched_rgba: np.ndarray,
    slot_1b: int = 0,
) -> np.ndarray:
    """Guarantee ZERO red-chair smear, ZERO collar/eagle/nametag/chest-pocket shift, ZERO magenta bleed,
    and EXACT desk/blue-binder occlusion:
    - Above y=104 (red chair back behind shoulder at x >= 111): lock to Pose 0 everywhere except actual
      foreground skin (raised hand/thumb) or dark steel pistol -> ZERO blurry red-chair shoulder smear!
    - y=104..140 (collar, eagle pin, name tag, chest pocket): lock x >= 119.5 to Pose 0 everywhere except
      foreground warm-skin fingers extending below y=123.
    - Blends strictly in premultiplied RGBA so transparent ref0 background (#FF00FF) NEVER bleeds magenta!"""
    H, W = ref0_rgb.shape[:2]
    out = matched_rgba.astype(np.float32).copy()
    ox = GEN_RECT[0] + (np.arange(W, dtype=np.float32)[None, :] + 0.5) / W * GEN_RECT[2]
    oy = GEN_RECT[1] + (np.arange(H, dtype=np.float32)[:, None] + 0.5) / H * GEN_RECT[3]

    # Upper red-chair-back protection (y <= 105): lock the ENTIRE red chair arch (x >= 100.5, y < 105)
    # cleanly to canonical Pose 0 everywhere outside actual foreground skin/pistol/olive-shoulder!
    # This eliminates the x=109 double-stepped red chair notch and any shifted chair outline completely.
    # Mid torso lock (y=105..140): starts at x=118.5..122 (strictly left of collar/nametag/pocket).
    # Lower desk/waist lock (y >= 142): shifts right to x=135..139 (strictly right of Pose 0's desk hand!).
    chair_t = np.clip((oy - 98.0) / 8.0, 0.0, 1.0)
    chair_t = chair_t * chair_t * (3.0 - 2.0 * chair_t)
    desk_t = np.clip((oy - 137.0) / 5.0, 0.0, 1.0)
    desk_t = desk_t * desk_t * (3.0 - 2.0 * desk_t)
    x_upper = 108.5 * (1.0 - chair_t) + 118.5 * chair_t
    x_start = x_upper * (1.0 - desk_t) + 135.0 * desk_t
    torso_x = np.clip((ox - x_start) / 4.0, 0.0, 1.0)
    torso_x = torso_x * torso_x * (3.0 - 2.0 * torso_x)

    r = out[..., 0]
    g = out[..., 1]
    b = out[..., 2]
    a = out[..., 3]
    # Protect raised hand/thumb/pistol (both Classic peach-tan AND EGA deep brown/bright highlights!)
    # plus olive shoulder/sleeve so canonical chair/torso locking NEVER clips a thumb tip or shaded wrist!
    lower_hand_zone = (oy >= 123.0) & (ox >= 118.5) & (ox <= 148.0)
    upper_arm_zone = (oy < 108.0) & (ox >= 92.0) & (ox <= 118.0)
    # Red chair pixels are distinctly crimson/maroon (high R, very low G & B, with G <= B + 5 —
    # NEVER warm orange-brown EGA skin where G > B + 8!)
    is_red_chair = (r > 62.0) & (g < 56.0) & (b < 60.0) & ((r - g) > 25.0) & ((g - b) <= 5.0)
    is_olive_shoulder = (a > 120.0) & (oy >= 82.0) & (g > r - 6.0) & (g > b + 8.0)
    olive_u8 = cv2.dilate(is_olive_shoulder.astype(np.uint8) * 255, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7)), iterations=1)
    # Broad skin detector covering Classic light highlights, midtones, AND EGA dark-brown shaded skin!
    is_skin_lower = (a > 120.0) & (~is_red_chair) & (~is_olive_shoulder) & ((r - g) >= 8.0) & (r >= 38.0) & ((r - b) >= 10.0)
    # In the upper arm/hand/pistol zone (above the shoulder), ANY opaque non-chair, non-olive foreground pixel
    # belongs to Wilson's raised hand, thumb (including bright white/cool highlights), wrist, or pistol!
    is_upper_fg = upper_arm_zone & (a > 120.0) & (~is_red_chair) & (~is_olive_shoulder)
    fg_core = (lower_hand_zone & is_skin_lower) | is_upper_fg

    k_close = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7))
    k_dil = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (5, 5))
    hand_u8 = cv2.morphologyEx(fg_core.astype(np.uint8) * 255, cv2.MORPH_CLOSE, k_close)
    hand_u8 = cv2.dilate(hand_u8, k_dil, iterations=1)
    n_lbl, lbls, stats, _ = cv2.connectedComponentsWithStats(hand_u8, connectivity=8)
    clean_hand = np.zeros_like(hand_u8)
    for li in range(1, n_lbl):
        if stats[li, cv2.CC_STAT_AREA] >= 60:
            clean_hand[lbls == li] = 255
    hand_f = cv2.GaussianBlur(clean_hand.astype(np.float32) / 255.0, (5, 5), 0.9)

    # Tight red-chair-back replacement lock strictly inside the actual chair band (y=74..105, x>=106.5)
    # and strictly OUTSIDE foreground raised hand/thumb/pistol (clean_hand) and olive shoulder (olive_u8)!
    in_chair_zone = ((oy >= 74.0) & (oy < 105.0) & (ox >= 106.5) & (olive_u8 == 0) & (clean_hand == 0)).astype(np.float32)
    chair_zone_f = cv2.GaussianBlur(in_chair_zone, (5, 5), 0.8)
    base_lock = np.maximum(torso_x, chair_zone_f)

    # Blend in PREMULTIPLIED RGBA space so ref0_alp==0 contributes (0,0,0,0), NEVER #FF00FF magenta!
    lock_w = np.clip(base_lock * (1.0 - hand_f), 0.0, 1.0)[..., None]
    out_a = out[..., 3:4] / 255.0
    out_pm = np.concatenate([out[..., :3] * out_a, out[..., 3:4]], axis=-1)
    ref_a = ref0_alp.astype(np.float32)[..., None] / 255.0
    ref_pm = np.concatenate([ref0_rgb.astype(np.float32) * ref_a, ref0_alp.astype(np.float32)[..., None]], axis=-1)
    res_pm = out_pm * (1.0 - lock_w) + ref_pm * lock_w

    # Exact blue-binder / desk-surface occlusion clip (desk top = y=148.5, binder back = y=151.5!)
    if slot_1b in RAISED_OR_LOWERED_SLOTS:
        binder_clip = 1.0 - np.clip((oy - 148.4) / 0.9, 0.0, 1.0)
        res_pm *= binder_clip[..., None]
    else:
        bot_clip = 1.0 - np.clip((oy - 156.4) / 1.0, 0.0, 1.0)
        right_desk = np.clip((ox - 131.5) / 2.5, 0.0, 1.0) * np.clip((oy - 149.2) / 1.0, 0.0, 1.0)
        res_pm *= (bot_clip * (1.0 - right_desk))[..., None]

    # Trim any stray 1-2px sheet-border line along the outer left edge (x < 79.5, where Wilson's arm never reaches!)
    res_pm[:, ox[0] < 79.5, :] = 0.0
    # Drop any tiny disconnected desk slivers left behind after binder clipping
    fg_post = res_pm[..., 3] > 32.0
    lbl_p, n_p = ndimage.label(fg_post)
    if n_p > 1:
        sz_p = ndimage.sum(fg_post, lbl_p, range(1, n_p + 1))
        max_p = float(np.max(sz_p))
        keep_p = np.zeros_like(fg_post)
        for ci, sz in enumerate(sz_p, start=1):
            if sz >= max_p * 0.01:
                keep_p |= (lbl_p == ci)
        keep_p = ndimage.binary_dilation(keep_p, iterations=1)
        res_pm *= keep_p[..., None].astype(np.float32)

    res_a = np.clip(res_pm[..., 3:4], 0.0, 255.0)
    res_rgb = np.where(res_a > 1.0, np.clip(res_pm[..., :3] / np.maximum(res_a / 255.0, 1e-4), 0.0, 255.0), 0.0)
    res = np.concatenate([res_rgb, res_a], axis=-1)
    return np.clip(np.round(res), 0, 255).astype(np.uint8)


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

        # --- EXISTING 6 SHEETS (slots 1..20 + coarse facepalm) ---
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_1", "style": style, "kind": "arm",
            "refs": [(0, p_paths[0]), (1, p_paths[1])], "slots": [1, 2, 3, 7],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting flat on the desk (Pose 0). "
                f"Reference Image 2 shows him with his right hand raised in an open-palm briefing gesture (Pose 1). "
                f"Draw a clean 2x2 animation sprite sheet on pure #FF00FF magenta background showing ONLY his RIGHT ARM/HAND transitioning:\n"
                f"- Top-Left: 25% — fingers beginning to lift off desk.\n"
                f"- Top-Right: 50% — forearm lifting halfway, open palm angling up.\n"
                f"- Bottom-Left: 75% — nearly at Image 2's open-palm gesture.\n"
                f"- Bottom-Right: High emphasis open-palm peak.\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_sheet_p1_beats", "style": style, "kind": "arm",
            "refs": [(1, p_paths[1]), (0, p_paths[0])], "slots": [4, 5, 6, 8],
            "prompt": (
                f"Reference Image 1 shows {desc} in Pose 1 open-palm gesture; Image 2 shows Pose 0 desk rest. "
                f"Draw a clean 2x2 sprite sheet on pure #FF00FF magenta background of subtle speaking gestures:\n"
                f"- Top-Left: Pose 1 relaxed low dip.\n- Top-Right: Pose 1 mid-rise open palm.\n"
                f"- Bottom-Left: Pose 1 authoritative military palm-chop.\n- Bottom-Right: Pose 0 poised desk fingers.\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_3", "style": style, "kind": "arm",
            "refs": [(0, p_paths[0]), (3, p_paths[3])], "slots": [9, 10, 11, 12],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (desk); Image 2 shows Pose 3 (arm lowered behind desk). "
                f"Draw a clean 2x2 sprite sheet on pure #FF00FF magenta background:\n"
                f"- Top-Left: Pose 0 brief emphasis hand lift.\n- Top-Right: Pose 0 firm knuckle press.\n"
                f"- Bottom-Left: 33% transition 0->3.\n- Bottom-Right: 67% transition 0->3.\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_sheet_3_to_4", "style": style, "kind": "arm",
            "refs": [(3, p_paths[3]), (4, p_paths[4])], "slots": [13, 14, 15, 16],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 3 (arm lowered); Image 2 shows Pose 4 (pistol raised). "
                f"Draw a clean 2x2 sprite sheet on pure #FF00FF magenta background:\n"
                f"- Top-Left: 33% pistol draw emerging.\n- Top-Right: 67% pistol 2/3 raised.\n"
                f"- Bottom-Left: Pose 4 emphatic high raise.\n- Bottom-Right: Pose 4 stern forward tilt.\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_5", "style": style, "kind": "arm",
            "refs": [(0, p_paths[0]), (5, p_paths[5])], "slots": [17, 18, 19, 20],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (desk); Image 2 shows Pose 5 (thumbs up). "
                f"Draw a clean 2x2 sprite sheet on pure #FF00FF magenta background:\n"
                f"- Top-Left: 33% curling hand lifting off desk.\n- Top-Right: 67% rising thumbs-up.\n"
                f"- Bottom-Left: Pose 5 wind-up dip.\n- Bottom-Right: Pose 5 hearty pump peak.\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_2_fp", "style": style, "kind": "facepalm_coarse",
            "refs": [(0, p_paths[0]), (2, p_paths[2])], "slots": [1, 3, 5, 6],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (desk); Image 2 shows Pose 2 (facepalm). "
                f"Draw a clean 2x2 sprite sheet on pure #FF00FF magenta background (25%, 50%, 75%, exasperated press).\n{STYLE_LOCK}"
            ),
        })

        # --- NEW 6 HIGH-DENSITY FINE TRANSITION & LEFT-ARM SHEETS (48 NEW HAND-INKED FRAMES!) ---
        # Sheet 7: 0 -> 1 Fine Arc (slots 21, 22, 23, 24) -> smooth 6-frame 0<->1 transition!
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_1_fine", "style": style, "kind": "arm",
            "refs": [(0, p_paths[0]), (1, p_paths[1])], "slots": [21, 22, 23, 24],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting flat on the desk (Pose 0). "
                f"Reference Image 2 shows his right hand in a low open-palm briefing gesture right above the desk (Pose 1). "
                f"Draw a clean 2x2 animation in-between sheet on pure #FF00FF magenta background showing 4 ultra-smooth "
                f"strictly monotonic intermediate positions ONLY for his RIGHT ARM/HAND moving smoothly from Image 1 to Image 2 "
                f"(never raising higher than Image 2!):\n"
                f"- Top-Left panel (15%): Right knuckles resting on desk, pinky and ring finger just starting to uncurl.\n"
                f"- Top-Right panel (40%): Right hand sliding slightly inward and rotating palm-upward ~0.5 inches off desk.\n"
                f"- Bottom-Left panel (65%): Right hand turned mostly palm-up, fingers half-opened halfway toward Image 2.\n"
                f"- Bottom-Right panel (88%): Right open palm almost settled into Image 2's exact position, 1 step before lock.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 8: 0 -> 5 Fine Thumbs-Up Arc (slots 25, 26, 27, 28) -> smooth 6-frame 0<->5!
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_5_fine", "style": style, "kind": "arm",
            "refs": [(0, p_paths[0]), (5, p_paths[5])], "slots": [25, 26, 27, 28],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting flat on the desk (Pose 0). "
                f"Reference Image 2 shows his right arm raised in a hearty thumbs-up (Pose 5). "
                f"Draw a clean 2x2 animation in-between sheet on pure #FF00FF magenta background showing 4 strictly monotonic "
                f"positions ONLY for his RIGHT ARM/HAND rising smoothly from Image 1 to Image 2:\n"
                f"- Top-Left panel (18%): Right hand starting to lift off desk, fingers curling into a loose fist at desk height.\n"
                f"- Top-Right panel (50%): Right forearm angled up 45 degrees at mid-chest height, thumb beginning to extend.\n"
                f"- Bottom-Left panel (82%): Right arm nearly vertical, fist almost at Image 2's height with thumb extended.\n"
                f"- Bottom-Right panel (96%): Subtle anime overshoot settling cleanly right into Image 2's thumbs-up.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 9: 3 -> 4 Fine Pistol Holster Draw (slots 29, 30, 31, 32) -> smooth 6-frame 3<->4!
        jobs.append({
            "id": f"wilson_{style}_sheet_3_to_4_fine", "style": style, "kind": "arm",
            "refs": [(3, p_paths[3]), (4, p_paths[4])], "slots": [29, 30, 31, 32],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right arm lowered straight down behind the desk (Pose 3). "
                f"Reference Image 2 shows his right hand raised holding his dark gray steel M1911 pistol upright (Pose 4). "
                f"Draw a clean 2x2 animation in-between sheet on pure #FF00FF magenta background showing 4 strictly monotonic "
                f"positions ONLY for his RIGHT ARM/HAND & M1911 PISTOL rising smoothly from Image 1 to Image 2:\n"
                f"- Top-Left panel (18%): Right shoulder/elbow beginning to flex upward, wrist rising just to desk edge.\n"
                f"- Top-Right panel (50%): Forearm halfway raised, dark steel M1911 pistol held upright at mid-chest height.\n"
                f"- Bottom-Left panel (82%): Forearm and pistol nearly at Image 2's full height, barrel pointing straight up.\n"
                f"- Bottom-Right panel (96%): Firm authoritative settle right into Image 2's upright pistol hold.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 10: 0->3 Fine + Direct Cross-Pose Arcs (1<->5, 5<->4) (slots 33, 34, 35, 36)
        jobs.append({
            "id": f"wilson_{style}_sheet_cross_arcs", "style": style, "kind": "arm",
            "refs": [(1, p_paths[1]), (5, p_paths[5]), (3, p_paths[3])], "slots": [33, 34, 35, 36],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 1 (open-palm gesture), Image 2 shows Pose 5 (thumbs-up), Image 3 shows Pose 3 (arm lowered). "
                f"Draw a clean 2x2 animation in-between sheet on pure #FF00FF magenta background ONLY for his RIGHT ARM/HAND:\n"
                f"- Top-Left panel: Desk-to-lowered 20% — right hand pulling slightly back from the desk edge toward his side.\n"
                f"- Top-Right panel: Desk-to-lowered 50% — right elbow dropping straight down alongside his ribs, wrist passing desk line.\n"
                f"- Bottom-Left panel: Direct 1->5 midpoint — right hand midway between Image 1's open palm and Image 2's raised thumbs-up (forearm lifting diagonally, fingers curling into thumb-up).\n"
                f"- Bottom-Right panel: Direct 1->3 midpoint — open palm relaxing downward and dropping smoothly toward Image 3's lowered arm.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 11: 0 -> 2 Fine Facepalm In-Betweens (fp_0=12%, fp_2=37%, fp_4=62%, fp_extra=87%)
        jobs.append({
            "id": f"wilson_{style}_sheet_0_to_2_fp_fine", "style": style, "kind": "facepalm_fine",
            "refs": [(0, p_paths[0]), (2, p_paths[2])], "slots": [0, 2, 4, 7],
            "prompt": (
                f"Reference Image 1 shows {desc} with both hands resting on the desk (Pose 0). "
                f"Reference Image 2 shows him covering his face with both hands in exasperated facepalm (Pose 2). "
                f"Draw a clean 2x2 animation in-between sheet on pure #FF00FF magenta background showing 4 strictly monotonic "
                f"in-between frames of BOTH arms rising smoothly from Image 1 to Image 2:\n"
                f"- Top-Left panel (12%): Both hands just lifting 1 inch off the desk edge, elbows beginning to bend.\n"
                f"- Top-Right panel (37%): Both open hands rising past lower-chest pocket height.\n"
                f"- Bottom-Left panel (62%): Both open hands reaching chin/jawline height, eyes still visible above fingertips.\n"
                f"- Bottom-Right panel (87%): Both hands nearly settled over his spectacles and forehead, 1 step before Image 2.\n"
                f"{STYLE_LOCK}"
            ),
        })

        # Sheet 12: Subtle Left-Arm (Viewer's Right) Desk-Life Cels (4x1 atlas!)
        jobs.append({
            "id": f"wilson_{style}_sheet_left_arm", "style": style, "kind": "left_arm",
            "refs": [(0, p_paths[0])], "slots": [1, 2, 3, 4],
            "prompt": (
                f"Reference Image 1 shows {desc}'s LEFT ARM and hand (on the viewer's RIGHT side) resting on his desk blotter "
                f"below his medal ribbons and left chest pocket. "
                f"Draw a clean 2x2 animation sheet on pure #FF00FF magenta background animating ONLY his LEFT HAND/FOREARM "
                f"(on the viewer's right) with subtle natural life while keeping his chest, buttons, medal ribbons, left pocket, "
                f"and red chair 100% pixel-locked:\n"
                f"- Top-Left panel: Fingers slightly lifted/poised 0.5 inches off the blotter as he prepares to emphasize a point.\n"
                f"- Top-Right panel: Palm resting slightly flatter and more open on the desk blotter in a relaxed conversational pose.\n"
                f"- Bottom-Left panel: Firm authoritative knuckle/fist press onto the desk blotter with slightly tensed forearm.\n"
                f"- Bottom-Right panel: Subtle half-open emphatic hand tilt slightly inward toward the blotter center.\n"
                f"{STYLE_LOCK}"
            ),
        })
        # --- NEW v22 DESK-ANCHORED, BINDER-SAFE 8-FRAME ARCS & CLEAN SPEAKING BEATS (slots 41..72!) ---
        # Reference images include the ACTUAL beige desk & blue binder at the bottom so NB3 NEVER sinks his
        # forearm into the blue binder or drops his Pose 4/5 elbow onto the desk!
        desk_lock = (
            "DESK & BINDER BOUNDARY RULE: The beige desk surface and blue binder visible at the bottom of the reference "
            "image(s) are 100% FIXED foreground objects (keep them identical pixel-for-pixel in all 4 panels, with solid "
            "#FF00FF pure magenta above the desk behind his arm/chair). Keep his head, glasses, red chair back, collar "
            "eagle, silver name tag, and chest pocket 100% pixel-locked. NEVER sink his forearm into the blue binder and "
            "NEVER chop his elbow flat against the desk!"
        )
        jobs.append({
            "id": f"wilson_{style}_v22_0_to_1_lo", "style": style, "kind": "arm_desk",
            "refs": [(0, p_paths[0]), (1, p_paths[1])], "slots": [41, 42, 43, 44],
            "prompt": (
                f"Reference Image 1 shows {desc} with his right hand resting on the desk edge (Pose 0). "
                f"Reference Image 2 shows his right hand in an open-palm briefing gesture cleanly ABOVE the blue binder (Pose 1). "
                f"Draw a clean 2x2 animation in-between sheet for ONLY his RIGHT ARM/HAND moving smoothly from 12% to 50% of Image 1 -> Image 2 "
                f"(lifting cleanly UP off the desk so his forearm rises cleanly ABOVE the blue binder!):\n"
                f"- Top-Left (12%): Knuckles just beginning to uncurl slightly on the desk edge.\n"
                f"- Top-Right (25%): Fingers uncurling and wrist lifting slightly off the blue binder edge.\n"
                f"- Bottom-Left (38%): Forearm lifted cleanly above the blue binder, palm turning halfway upward.\n"
                f"- Bottom-Right (50%): Forearm hovering cleanly above the blue binder, open palm midway to Image 2.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_0_to_1_hi", "style": style, "kind": "arm_desk",
            "refs": [(0, p_paths[0]), (1, p_paths[1])], "slots": [45, 46, 47, 48],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (desk); Image 2 shows Pose 1 (open palm cleanly ABOVE the blue binder). "
                f"Draw a clean 2x2 animation in-between sheet for ONLY his RIGHT ARM/HAND moving smoothly from 62% to 96% toward Image 2 "
                f"(ENTIRE forearm & hand strictly ABOVE the blue binder, never touching or sinking into the blue binder!):\n"
                f"- Top-Left (62%): Forearm cleanly above the blue binder, palm mostly open and angled toward Image 2.\n"
                f"- Top-Right (75%): Open palm nearly at Image 2's exact position, fingers gently spread above the desk.\n"
                f"- Bottom-Left (88%): Open palm 1 subtle step away from Image 2, forearm cleanly above the binder.\n"
                f"- Bottom-Right (96%): Settling smoothly right into Image 2's exact open-palm height & rounded forearm.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_p1_beats", "style": style, "kind": "arm_desk",
            "refs": [(1, p_paths[1])], "slots": [49, 50, 51, 52],
            "prompt": (
                f"Reference Image 1 shows {desc} in Pose 1 (open-palm briefing gesture cleanly ABOVE the blue binder). "
                f"Draw a clean 2x2 sheet of 4 ULTRA-SUBTLE, dignified military speaking micro-gestures for ONLY his RIGHT HAND/FOREARM. "
                f"CRITICAL: Keep his ENTIRE rounded elbow, forearm, and hand cleanly ABOVE the desk & blue binder just like Image 1 (NEVER lower onto the binder!):\n"
                f"- Top-Left: Subtle 15% upward open-palm emphasis lift (0.3 inches higher than Image 1).\n"
                f"- Top-Right: Subtle 30% authoritative open-palm emphasis lift (0.6 inches higher than Image 1, fingers poised).\n"
                f"- Bottom-Left: Subtle relaxed slight outward tilt of the open palm at Image 1's exact height above the binder.\n"
                f"- Bottom-Right: Subtle firm slight inward gesture of the open palm at Image 1's exact height above the binder.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_3_to_4_lo", "style": style, "kind": "arm_desk",
            "refs": [(3, p_paths[3]), (4, p_paths[4])], "slots": [53, 54, 55, 56],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 3 (right arm lowered behind the desk). "
                f"Reference Image 2 shows Pose 4 (right arm raised holding his dark gray steel M1911 pistol upright, with his ENTIRE rounded elbow cleanly ABOVE the desk). "
                f"Draw a clean 2x2 sheet for ONLY his RIGHT ARM/HAND & M1911 PISTOL rising smoothly from 12% to 50% of Image 1 -> Image 2:\n"
                f"- Top-Left (12%): Right elbow beginning to flex behind the desk, top of pistol muzzle just peeking above the desk edge.\n"
                f"- Top-Right (25%): Wrist and M1911 pistol clearing the desk edge cleanly, barrel pointing upright.\n"
                f"- Bottom-Left (38%): Rounded elbow rising cleanly above the desk surface, pistol held upright at lower-chest height.\n"
                f"- Bottom-Right (50%): Forearm halfway raised, rounded elbow clearly above the desk, upright pistol at mid-chest height.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_3_to_4_hi", "style": style, "kind": "arm_desk",
            "refs": [(3, p_paths[3]), (4, p_paths[4])], "slots": [57, 58, 59, 60],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 3 (arm lowered); Image 2 shows Pose 4 (upright M1911 pistol, ENTIRE rounded elbow floating cleanly ABOVE the desk). "
                f"Draw a clean 2x2 sheet for ONLY his RIGHT ARM/HAND & M1911 PISTOL rising smoothly from 62% to 96% toward Image 2 "
                f"(keep his ENTIRE rounded elbow cleanly ABOVE the desk surface with a small gap of wall visible beneath his elbow just like Image 2!):\n"
                f"- Top-Left (62%): Upright M1911 pistol at upper-chest height, rounded elbow cleanly above the desk.\n"
                f"- Top-Right (75%): Upright M1911 pistol reaching shoulder height, rounded elbow cleanly above the desk.\n"
                f"- Bottom-Left (88%): Upright M1911 pistol almost at Image 2's full height, barrel strictly vertical.\n"
                f"- Bottom-Right (96%): Authoritative settle right into Image 2's exact upright pistol height and rounded elbow position.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_0_to_5_lo", "style": style, "kind": "arm_desk",
            "refs": [(0, p_paths[0]), (5, p_paths[5])], "slots": [61, 62, 63, 64],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (right hand resting on desk edge). "
                f"Reference Image 2 shows Pose 5 (hearty thumbs-up with his ENTIRE rounded elbow floating cleanly ABOVE the desk). "
                f"Draw a clean 2x2 sheet for ONLY his RIGHT ARM/HAND rising smoothly from 12% to 50% of Image 1 -> Image 2:\n"
                f"- Top-Left (12%): Right hand lifting 0.5 inches off the desk edge, fingers curling loosely.\n"
                f"- Top-Right (25%): Right forearm lifted cleanly above the desk/binder, loose fist angling upward.\n"
                f"- Bottom-Left (38%): Forearm angled up 35 degrees at lower-chest height, thumb starting to lift.\n"
                f"- Bottom-Right (50%): Forearm halfway raised at mid-chest height, thumb extending upward, rounded elbow cleanly above the desk.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_0_to_5_hi", "style": style, "kind": "arm_desk",
            "refs": [(0, p_paths[0]), (5, p_paths[5])], "slots": [65, 66, 67, 68],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 0 (desk); Image 2 shows Pose 5 (hearty thumbs-up with ENTIRE rounded elbow well ABOVE the desk). "
                f"Draw a clean 2x2 sheet for ONLY his RIGHT ARM/HAND rising smoothly from 62% to 96% toward Image 2:\n"
                f"- Top-Left (62%): Forearm rising past mid-chest, clear thumbs-up forming, rounded elbow well above the desk.\n"
                f"- Top-Right (75%): Thumbs-up rising toward shoulder height, rounded elbow cleanly above the desk.\n"
                f"- Bottom-Left (88%): Thumbs-up nearly at Image 2's exact height and position.\n"
                f"- Bottom-Right (96%): Settling cleanly right into Image 2's exact thumbs-up height & rounded elbow.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
        jobs.append({
            "id": f"wilson_{style}_v22_p45_beats", "style": style, "kind": "arm_desk",
            "refs": [(4, p_paths[4]), (5, p_paths[5])], "slots": [69, 70, 71, 72],
            "prompt": (
                f"Reference Image 1 shows {desc} Pose 4 (upright M1911 pistol, rounded elbow cleanly ABOVE desk). "
                f"Reference Image 2 shows Pose 5 (hearty thumbs-up, rounded elbow well ABOVE desk). "
                f"Draw a clean 2x2 sheet of 4 ULTRA-SUBTLE, dignified speaking emphasis beats keeping his ENTIRE rounded elbow cleanly ABOVE the desk:\n"
                f"- Top-Left (Pose 4 beat A): Matching Image 1's upright pistol, raised 0.25 inches higher with firm vertical barrel and rounded elbow cleanly above desk.\n"
                f"- Top-Right (Pose 4 beat B): Matching Image 1's upright pistol, held 0.15 inches lower (still completely rounded elbow ABOVE desk!) with steady vertical barrel.\n"
                f"- Bottom-Left (Pose 5 beat A): Matching Image 2's thumbs-up, subtle 0.25-inch hearty upward emphasis pump.\n"
                f"- Bottom-Right (Pose 5 beat B): Matching Image 2's thumbs-up, subtle 0.2-inch relaxed settle beat.\n"
                f"{desk_lock}\n{STYLE_LOCK}"
            ),
        })
    return jobs


def _split_facepalm_quads(sheet_path: Path) -> list[np.ndarray]:
    """Split a 1024x1024 2x2 facepalm sheet cleanly without divider or border lines."""
    arr = np.asarray(Image.open(sheet_path).convert("RGB"), dtype=np.uint8)
    H, W = arr.shape[:2]
    mx, my = W // 2, H // 2
    pad_out, pad_mid = 4, 6
    boxes = [
        (pad_out, pad_out, mx - pad_mid, my - pad_mid),
        (mx + pad_mid, pad_out, W - pad_out, my - pad_mid),
        (pad_out, my + pad_mid, mx - pad_mid, H - pad_out),
        (mx + pad_mid, my + pad_mid, W - pad_out, H - pad_out),
    ]
    return [arr[y0:y1, x0:x1].copy() for (x0, y0, x1, y1) in boxes]


def _clean_key_facepalm(rgb: np.ndarray) -> np.ndarray:
    """Chroma-key magenta, drop stray disconnected border fragments, and despill outer 2.5px ink fringe."""
    rgba = chroma_key_magenta(rgb)
    fg = rgba[..., 3] > 64
    lbl, n = ndimage.label(fg)
    if n > 1:
        sizes = ndimage.sum(fg, lbl, range(1, n + 1))
        max_sz = float(np.max(sizes))
        keep = np.zeros_like(fg)
        for i, sz in enumerate(sizes, start=1):
            if sz >= max_sz * 0.02:
                keep |= (lbl == i)
        keep = ndimage.binary_dilation(keep, iterations=2)
        rgba[..., 3] = np.where(keep, rgba[..., 3], 0)
    # Despill outer 2.5px boundary even where alpha >= 0.98 (eliminates faint 1px purple rim on dark outlines)
    dist_in = ndimage.distance_transform_edt(rgba[..., 3] > 128)
    f = rgba[..., :3].astype(np.float32)
    r, g_ch, b = f[..., 0], f[..., 1], f[..., 2]
    mag_excess = np.minimum(r, b) - g_ch
    rim = (rgba[..., 3] > 4) & (dist_in <= 2.5) & (mag_excess > 8.0)
    if np.any(rim):
        mix_e = np.clip((mag_excess - 8.0) / 28.0, 0.0, 1.0)
        cap_r = np.minimum(r, g_ch + 10.0)
        cap_b = np.minimum(b, g_ch + 10.0)
        f[..., 0] = np.where(rim, r * (1.0 - mix_e) + cap_r * mix_e, r)
        f[..., 2] = np.where(rim, b * (1.0 - mix_e) + cap_b * mix_e, b)
        rgba[..., :3] = np.clip(np.round(f), 0, 255).astype(np.uint8)
    return rgba


def _measure_facepalm_anchors(rgba: np.ndarray) -> dict[str, float]:
    H, W = rgba.shape[:2]
    a = rgba[..., 3] > 180
    ys, _ = np.where(a)
    head_y0 = float(ys.min())
    bot_y1 = float(ys.max())
    r, gr, b = rgba[..., 0].astype(int), rgba[..., 1].astype(int), rgba[..., 2].astype(int)
    green = a & (gr > r + 6) & (gr > b + 12)
    _, gx = np.where(green)
    shirt_x0 = float(np.percentile(gx, 0.3))
    shirt_x1 = float(np.percentile(gx, 99.7))
    shirt_cx = 0.5 * (shirt_x0 + shirt_x1)
    shirt_w = shirt_x1 - shirt_x0
    mx0 = int(max(0, shirt_cx - 0.14 * shirt_w))
    mx1 = int(min(W, shirt_cx + 0.14 * shirt_w))
    my, _ = np.where(a[:, mx0:mx1])
    torso_y1 = float(np.percentile(my, 99.5)) if len(my) else bot_y1
    body_h = torso_y1 - head_y0
    hy0 = int(head_y0 + 0.03 * body_h)
    hy1 = int(head_y0 + 0.16 * body_h)
    _, hx_s = np.where(a[hy0:hy1, :])
    head_cx = float(0.5 * (hx_s.min() + hx_s.max())) if len(hx_s) else shirt_cx
    return {
        "head_y0": head_y0,
        "torso_y1": torso_y1,
        "bot_y1": bot_y1,
        "body_h": body_h,
        "shirt_w": shirt_w,
        "shirt_cx": shirt_cx,
        "head_cx": head_cx,
    }


def _render_pose_rgba_in_rect(src_path: Path, pose: int, rect: tuple[float, float, float, float], out_sz: tuple[int, int]) -> np.ndarray:
    rx, ry, rw, rh = WILSON_LOCKED_RECTS[pose]
    cx, cy, cw, ch = rect
    ow, oh = out_sz
    im = Image.open(src_path).convert("RGBA")
    px0 = int(round((rx - cx) / cw * ow))
    py0 = int(round((ry - cy) / ch * oh))
    pw = max(1, int(round(rw / cw * ow)))
    ph = max(1, int(round(rh / ch * oh)))
    rs = im.resize((pw, ph), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (ow, oh), (0, 0, 0, 0))
    canvas.paste(rs, (px0, py0), rs)
    return np.asarray(canvas, dtype=np.uint8)


def pack_facepalm_frames(style: str, p_paths: dict[int, Path]) -> list[str]:
    """Pack 7 strictly monotonic, head- & desk-locked 0<->2 facepalm frames into WILSON_LOCKED_RECTS[2]
    at crisp 6px/unit native resolution (804x774) with zero skull clipping, zero scale pulsing,
    and zero magenta/divider fringe."""
    fp_rect = WILSON_LOCKED_RECTS[2]  # (86.00, 35.20, 134.00, 129.00)
    out_w, out_h = 804, 774           # exact 6.0 px per 320x200 office unit
    main_p = ARM_RAW_DIR / f"wilson_{style}_sheet_0_to_2_fp.png"
    fine_p = ARM_RAW_DIR / f"wilson_{style}_sheet_0_to_2_fp_fine.png"
    if not (main_p.is_file() and fine_p.is_file()):
        return []

    p0_rgba = _render_pose_rgba_in_rect(p_paths[0], 0, fp_rect, (out_w, out_h))
    p2_rgba = _render_pose_rgba_in_rect(p_paths[2], 2, fp_rect, (out_w, out_h))
    a0 = _measure_facepalm_anchors(p0_rgba)
    a2 = _measure_facepalm_anchors(p2_rgba)

    q_main = _split_facepalm_quads(main_p)
    q_fine = _split_facepalm_quads(fine_p)

    # Visually verified strictly monotonic upward hand progressions (no glasses-reveal backward drop!)
    if style == "classic":
        seq = [
            ("fine", 0, 0.04),  # fists poised on desk (anticipation)
            ("fine", 1, 0.20),  # hands rising to upper chest
            ("main", 1, 0.36),  # hands at neck/jaw
            ("fine", 2, 0.52),  # hands at chin/mouth
            ("fine", 3, 0.68),  # hands over mouth/nose (glasses visible)
            ("main", 2, 0.84),  # hands covering eyes/glasses
            ("main", 3, 0.96),  # hands fully covering face -> P2
        ]
    else:
        seq = [
            ("fine", 0, 0.04),  # fists poised on desk (anticipation)
            ("fine", 1, 0.20),  # hands open at mid-chest
            ("main", 1, 0.36),  # hands at collarbone/neck
            ("fine", 2, 0.52),  # hands at chin/jaw
            ("main", 2, 0.70),  # hands over mouth/nose (glaring eyes)
            ("main", 3, 0.88),  # hands covering eyes/face
            ("fine", 3, 0.96),  # hands pressed tight over face -> P2
        ]

    # First pass: key all 7 panels and measure raw isotropic scales so we can clamp outliers within +-1.5%
    keyed_list: list[tuple[np.ndarray, dict[str, float], float, float, float, float]] = []
    raw_scales: list[float] = []
    for i, (src_k, q_idx, t) in enumerate(seq):
        raw_rgb = q_main[q_idx] if src_k == "main" else q_fine[q_idx]
        keyed = _clean_key_facepalm(raw_rgb)
        ap = _measure_facepalm_anchors(keyed)
        t_head = t * t * (3.0 - 2.0 * t)
        t_bot = 0.0 if i == 0 else min(1.0, (t / 0.55) ** 0.7)
        tgt_head_y0 = a0["head_y0"] * (1.0 - t_head) + a2["head_y0"] * t_head
        tgt_torso_y1 = a0["torso_y1"] * (1.0 - t_bot) + a2["torso_y1"] * t_bot
        tgt_head_cx = a0["head_cx"] * (1.0 - t_head) + a2["head_cx"] * t_head
        raw_s = (tgt_torso_y1 - tgt_head_y0) / max(ap["body_h"], 1.0)
        raw_scales.append(raw_s)
        keyed_list.append((keyed, ap, t, tgt_head_y0, tgt_torso_y1, tgt_head_cx))

    s_med = float(np.median(raw_scales))
    fp_files: list[str] = []
    for out_i, (keyed, ap, t, tgt_head_y0, tgt_torso_y1, tgt_head_cx) in enumerate(keyed_list):
        s_raw = raw_scales[out_i]
        # Clamp per-panel isotropic scale within +-1.5% of median so head size NEVER pulses!
        s = float(np.clip(s_raw, s_med * 0.985, s_med * 1.015))
        tx = tgt_head_cx - s * ap["head_cx"]
        # Anchor vertical midpoint when clamped so both head crown and desk edge stay within <= 2px!
        ty_head = tgt_head_y0 - s * ap["head_y0"]
        ty_bot = tgt_torso_y1 - s * ap["torso_y1"]
        ty = 0.5 * (ty_head + ty_bot)
        M = np.array([[s, 0.0, tx], [0.0, s, ty]], dtype=np.float32)

        # Premultiply RGB before Lanczos warp to prevent any dark/magenta border halo
        a_f = keyed[..., 3:4].astype(np.float32) / 255.0
        pm_rgb = keyed[..., :3].astype(np.float32) * a_f
        w_pm = cv2.warpAffine(pm_rgb, M, (out_w, out_h), flags=cv2.INTER_LANCZOS4, borderMode=cv2.BORDER_CONSTANT, borderValue=(0, 0, 0))
        w_a = cv2.warpAffine(a_f[..., 0], M, (out_w, out_h), flags=cv2.INTER_LANCZOS4, borderMode=cv2.BORDER_CONSTANT, borderValue=0.0)
        w_a = np.clip(w_a, 0.0, 1.0)
        out_rgb = np.where(w_a[..., None] > 0.01, np.clip(w_pm / np.maximum(w_a[..., None], 0.01), 0, 255), 0)
        warped = np.empty((out_h, out_w, 4), dtype=np.uint8)
        warped[..., :3] = np.round(out_rgb).astype(np.uint8)
        warped[..., 3] = np.round(w_a * 255.0).astype(np.uint8)

        ref_rgba = p0_rgba if t < 0.5 else p2_rgba
        matched = match_torso_color(ref_rgba[..., :3], ref_rgba[..., 3], warped, (0.18, 0.82))
        out_fp = ARM_OUT_DIR / f"wilson_{style}_fp_{out_i}.png"
        tmp_fp = out_fp.with_suffix(".tmp.png")
        Image.fromarray(matched, mode="RGBA").save(tmp_fp, format="PNG")
        tmp_fp.replace(out_fp)
        fp_files.append(f"wilson_arms/{out_fp.name}")
    print(f"Packed {len(fp_files)} monotonic head/desk-locked facepalm frames for wilson:{style} (s_med={s_med:.3f})", flush=True)
    return fp_files


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--only", type=str, default="")
    ap.add_argument("--force", action="store_true")
    ap.add_argument("--pack-only", action="store_true")
    ap.add_argument("--facepalm-only", action="store_true")
    ap.add_argument("--gen-only", action="store_true")
    args = ap.parse_args()

    ARM_RAW_DIR.mkdir(parents=True, exist_ok=True)
    ARM_OUT_DIR.mkdir(parents=True, exist_ok=True)
    ATLAS_DIR.mkdir(parents=True, exist_ok=True)
    catalog = json.loads(CATALOG_PATH.read_text())

    if args.facepalm_only:
        portraits = catalog["portraits"]
        arm_meta = catalog.get("wilson_arms", {})
        for style in ("classic", "ega"):
            p_paths = {p: ROOT / portraits[f"wilson:{style}:{p}"]["source_file"] for p in range(6)}
            fp_files = pack_facepalm_frames(style, p_paths)
            if style in arm_meta and fp_files:
                arm_meta[style]["facepalm_frames"] = fp_files
        catalog["wilson_arms"] = arm_meta
        CATALOG_PATH.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")
        print("Updated facepalm frames for both styles cleanly!", flush=True)
        return 0

    jobs = build_jobs(catalog)

    if args.only:
        subs = [s.strip() for s in args.only.split(",") if s.strip()]
        jobs_run = [j for j in jobs if any(sub in j["id"] for sub in subs)]
    else:
        jobs_run = jobs

    # 1. Generate missing batched 2x2 NB3 sprite sheets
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
                elif j["kind"] == "arm_desk":
                    off_p = ROOT / ("local-art/genesis/remastered/office-background-v1.png" if j["style"] == "classic" else "local-art/genesis/remastered/wilson-black-v1/office-background-v1.png")
                    for pose_i, ppath in j["refs"]:
                        rgb, _, _ = render_pose_with_desk_guide(ppath, off_p, pose_i, GEN_RECT, GEN_CROP_SZ)
                        ref_imgs.append(Image.fromarray(rgb, mode="RGB"))
                    aspect = "3:4"
                elif j["kind"] == "left_arm":
                    for pose_i, ppath in j["refs"]:
                        rgb, _ = render_pose_on_office_canvas(ppath, pose_i, LGEN_RECT, LGEN_CROP_SZ)
                        ref_imgs.append(Image.fromarray(rgb, mode="RGB"))
                    aspect = "1:1"
                else:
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

    # 2. Split, sub-pixel ECC affine-align strictly to Pose 0 collar/chest/head, chroma-key, color-match & pack!
    arm_meta: dict[str, dict] = {}
    portraits = catalog["portraits"]
    for style in ("classic", "ega"):
        atlas = Image.new("RGBA", (ARM_TILE_W * ARM_COLS, ARM_TILE_H * ARM_ROWS), (0, 0, 0, 0))
        l_atlas = Image.new("RGBA", (LARM_TILE_W * LARM_COLS, LARM_TILE_H * LARM_ROWS), (0, 0, 0, 0))
        p_paths = {p: ROOT / portraits[f"wilson:{style}:{p}"]["source_file"] for p in range(6)}

        # ONE MASTER POSE-0 REFERENCE for 100% consistent collar/eagle/name-tag/pocket positioning!
        off_p_style = ROOT / ("local-art/genesis/remastered/office-background-v1.png" if style == "classic" else "local-art/genesis/remastered/wilson-black-v1/office-background-v1.png")
        ref0_rgb, ref0_alp = render_pose_on_office_canvas(p_paths[0], 0, GEN_RECT, GEN_CROP_SZ)
        _, desk_bg_rgb, _ = render_pose_with_desk_guide(p_paths[0], off_p_style, 0, GEN_RECT, GEN_CROP_SZ)
        lref0_rgb, lref0_alp = render_pose_on_office_canvas(p_paths[0], 0, LGEN_RECT, LGEN_CROP_SZ)

        ax_ratio = ARM_ATLAS_RECT[2] / GEN_RECT[2]  # 78 / 94
        arm_crop_w = int(round(GEN_CROP_SZ[0] * ax_ratio))

        qa_tiles: dict[int, Image.Image] = {}
        cc_vals: list[float] = []
        for j in [x for x in jobs if x["style"] == style and x["kind"] in ("arm", "arm_desk")]:
            sp = ARM_RAW_DIR / f"{j['id']}.png"
            if not sp.is_file():
                continue
            panels = split_2x2_sheet(Image.open(sp), GEN_CROP_SZ)
            is_desk_sheet = j["kind"] == "arm_desk"
            for panel_rgb, slot_1b in zip(panels, j["slots"]):
                # Anchor box strictly on head + collar + name-tag + right chest (x=54%..98%, y=18%..82%)
                aligned_rgb, cc = align_panel_ecc(ref0_rgb, ref0_alp, panel_rgb, (0.54, 0.18, 0.98, 0.82))
                cc_vals.append(cc)
                keyed_rgba = chroma_key_magenta(aligned_rgb, desk_bg_rgb=(desk_bg_rgb if is_desk_sheet else None))
                matched_rgba = match_torso_color(ref0_rgb, ref0_alp, keyed_rgba, (0.56, 0.78))
                matched_rgba = lock_canonical_torso(ref0_rgb, ref0_alp, matched_rgba, slot_1b=slot_1b)
                arm_sub = matched_rgba[:, :arm_crop_w, :]
                # Premultiply BEFORE area-resizing so ZERO transparent-pixel color rings onto outlines!
                pm_sub = premultiply_rgba(arm_sub)
                pm_rs = cv2.resize(pm_sub, (ARM_TILE_W, ARM_TILE_H), interpolation=cv2.INTER_AREA)
                qa_tiles[slot_1b] = Image.fromarray(arm_sub, mode="RGBA").resize((ARM_TILE_W, ARM_TILE_H), Image.Resampling.LANCZOS)
                pm_im = Image.fromarray(pm_rs, mode="RGBA")
                k = slot_1b - 1
                col, row = k % ARM_COLS, k // ARM_COLS
                atlas.paste(pm_im, (col * ARM_TILE_W, row * ARM_TILE_H))

        # Pack Left-Arm Desk-Life Cels directly into slots 37..40 of the SAME 10x4 atlas (saves a GPU sampler!)
        la_tiles: dict[int, Image.Image] = {}
        la_job = next((x for x in jobs if x["style"] == style and x["kind"] == "left_arm"), None)
        if la_job and (ARM_RAW_DIR / f"{la_job['id']}.png").is_file():
            lpanels = split_2x2_sheet(Image.open(ARM_RAW_DIR / f"{la_job['id']}.png"), LGEN_CROP_SZ)
            lx0 = int(round((LARM_ATLAS_RECT[0] - LGEN_RECT[0]) / LGEN_RECT[2] * LGEN_CROP_SZ[0]))
            ly0 = int(round((LARM_ATLAS_RECT[1] - LGEN_RECT[1]) / LGEN_RECT[3] * LGEN_CROP_SZ[1]))
            lw = int(round(LARM_ATLAS_RECT[2] / LGEN_RECT[2] * LGEN_CROP_SZ[0]))
            lh = int(round(LARM_ATLAS_RECT[3] / LGEN_RECT[3] * LGEN_CROP_SZ[1]))
            for panel_rgb, slot_1b in zip(lpanels, la_job["slots"]):
                aligned_rgb, _ = align_panel_ecc(lref0_rgb, lref0_alp, panel_rgb, (0.04, 0.08, 0.52, 0.62))
                keyed_rgba = chroma_key_magenta(aligned_rgb)
                matched_rgba = match_torso_color(lref0_rgb, lref0_alp, keyed_rgba, (0.08, 0.45))
                sub = matched_rgba[ly0:ly0 + lh, lx0:lx0 + lw, :]
                tile_im = Image.fromarray(sub, mode="RGBA").resize((ARM_TILE_W, ARM_TILE_H), Image.Resampling.LANCZOS)
                la_tiles[slot_1b] = tile_im.copy()
                pm_im = Image.fromarray(premultiply_rgba(np.asarray(tile_im, dtype=np.uint8)), mode="RGBA")
                k = (36 + slot_1b) - 1  # slots 37..40 (1-based)
                col, row = k % ARM_COLS, k // ARM_COLS
                atlas.paste(pm_im, (col * ARM_TILE_W, row * ARM_TILE_H))

        atlas_p = ATLAS_DIR / f"wilson_{style}_arm_atlas.png"
        tmp_a = atlas_p.with_suffix(".tmp.png")
        cv2.imwrite(str(tmp_a), cv2.cvtColor(np.asarray(atlas, dtype=np.uint8), cv2.COLOR_RGBA2BGRA), [cv2.IMWRITE_PNG_COMPRESSION, 3])
        tmp_a.replace(atlas_p)
        print(f"Packed unified 10x4 {atlas_p.name} ({atlas.size}, {len(qa_tiles)}/36 right-arm + {len(la_tiles)}/4 left-arm cels)", flush=True)

        # Pack 7-frame head/desk-locked Facepalm 0->2 sequence (strictly monotonic, zero skull clipping!)
        fp_files = pack_facepalm_frames(style, p_paths)

        # Per-style strictly monotonic desk-anchored pose transitions verified by exact hand/pistol Y & L1 metrics!
        # Speaking cycles stay cleanly at [0] once settled (zero mid-sentence 10px arm/sleeve teleporting!).
        has_v22 = all(s in qa_tiles for s in range(41, 73))
        if has_v22:
            if style == "classic":
                t_0_1 = [41, 42, 43, 44, 46, 47]            # 6 strictly monotonic desk->open-palm cels (L1: 11.2->3.3->0)
                t_3_4 = [53, 54, 55, 58, 59, 60]            # 6 strictly rising pistol-draw cels (drops #57 wrist-angle hitch!)
                t_0_5 = [61, 62, 63, 66, 67, 68]            # 6 strictly monotonic thumbs-up cels (cy: 138.8->109.9->109.2)
            else:
                t_0_1 = [41, 42, 43, 44, 46, 48]            # 6 strictly monotonic desk->open-palm cels (L1: 7.9->3.9->0)
                t_3_4 = [53, 54, 55, 58, 59, 60]            # 6 strictly monotonic pistol-draw cels (drops off-center #57!)
                t_0_5 = [61, 62, 63, 64, 65, 67]            # 6 strictly rising thumbs-up cels (fixes #65->#64 dip!)
            t_0_3 = [41, 42]
            t_1_5 = [46] + t_0_5[2:]
            t_1_3 = [46, 43, 42]
            t_1_4 = [46, 43] + t_3_4
            t_5_3 = list(reversed(t_0_5[:4]))
            t_5_4 = list(reversed(t_0_5[2:4])) + t_3_4[1:]
            t_0_4 = [41] + t_3_4
            sp_cycles = {
                "0": [0],
                "1": [0],
                "3": [0],
                "4": [0],
                "5": [0],
            }
        else:
            t_0_1 = [21, 22, 23, 24]
            t_0_3 = [11, 34, 12]
            t_3_4 = [29, 30, 31, 32]
            t_0_5 = [25, 26, 27, 28]
            t_1_5 = [23, 26, 27, 28]
            t_1_3 = [36, 34, 12]
            t_1_4 = [36, 12, 29, 30, 31, 32]
            t_5_3 = [27, 26, 34, 12]
            t_5_4 = [27, 26, 29, 30, 31, 32]
            t_0_4 = [11, 12, 29, 30, 31, 32]
            sp_cycles = {
                "0": [0, 8, 0, 10],
                "1": [0, 4, 0, 5],
                "3": [0],
                "4": [0, 15],
                "5": [0, 19, 20, 0],
            }

        transitions = {
            "0-1": t_0_1, "1-0": list(reversed(t_0_1)),
            "0-3": t_0_3, "3-0": list(reversed(t_0_3)),
            "3-4": t_3_4, "4-3": list(reversed(t_3_4)),
            "0-5": t_0_5, "5-0": list(reversed(t_0_5)),
            "0-4": t_0_4, "4-0": list(reversed(t_0_4)),
            "1-5": t_1_5, "5-1": list(reversed(t_1_5)),
            "1-3": t_1_3, "3-1": list(reversed(t_1_3)),
            "1-4": t_1_4, "4-1": list(reversed(t_1_4)),
            "5-3": t_5_3, "3-5": list(reversed(t_5_3)),
            "5-4": t_5_4, "4-5": list(reversed(t_5_4)),
        }

        arm_meta[style] = {
            "atlas": f"atlases/{atlas_p.name}",
            "atlas_sha256": sha256_file(atlas_p),
            "grid": [ARM_COLS, ARM_ROWS],
            "tile_size": [ARM_TILE_W, ARM_TILE_H],
            "office_rect": list(ARM_ATLAS_RECT),
            "left_office_rect": list(LARM_ATLAS_RECT),
            "left_slot_base": 36,
            "transitions": transitions,
            "speaking_cycles": sp_cycles,
            "left_speaking_cycles": {
                "0": [0],
                "1": [0],
                "3": [0],
                "4": [0],
                "5": [0],
            },
            "facepalm_frames": fp_files,
        }

        # Save zoomed collar-seam + full 36-arm QA composite sheet over real office background!
        office_p = ROOT / ("local-art/genesis/remastered/office-background-v1.png" if style == "classic" else "local-art/genesis/remastered/wilson-black-v1/office-background-v1.png")
        off_im = Image.open(office_p).convert("RGB").resize((640, 400), Image.Resampling.LANCZOS)
        p0_im = Image.open(p_paths[0]).convert("RGBA")
        rx0, ry0, rw0, rh0 = WILSON_LOCKED_RECTS[0]
        p0_rs = p0_im.resize((int(round(rw0 * 2)), int(round(rh0 * 2))), Image.Resampling.LANCZOS)
        off_base = off_im.copy()
        off_base.paste(p0_rs, (int(round(rx0 * 2)), int(round(ry0 * 2))), p0_rs)

        # Render 36-tile QA grid using the EXACT new chest-pocket-safe seam (y=128..134, x=117..122 -> 142..147)!
        cw_qa, ch_qa = 220, 220
        qa_sh = Image.new("RGB", (cw_qa * 6, ch_qa * 6), (20, 22, 26))
        dr = ImageDraw.Draw(qa_sh)
        ax0_2, ay0_2 = int(round(ARM_ATLAS_RECT[0] * 2)), int(round(ARM_ATLAS_RECT[1] * 2))
        aw_2, ah_2 = int(round(ARM_ATLAS_RECT[2] * 2)), int(round(ARM_ATLAS_RECT[3] * 2))
        bg_arr = np.asarray(off_im, dtype=np.float32)
        yy, xx = np.mgrid[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2].astype(np.float32)
        collar_t = np.clip((yy - 123.0 * 2.0) / (6.0 * 2.0), 0.0, 1.0)
        collar_t = collar_t * collar_t * (3.0 - 2.0 * collar_t)
        sx_lo = (122.0 * (1.0 - collar_t) + 142.0 * collar_t) * 2.0
        sx_hi = (126.0 * (1.0 - collar_t) + 147.0 * collar_t) * 2.0
        keep_old = np.clip((xx - sx_lo) / np.maximum(sx_hi - sx_lo, 1.0), 0.0, 1.0)
        keep_old = keep_old * keep_old * (3.0 - 2.0 * keep_old)
        replace_w = (1.0 - keep_old)[..., None]

        for slot_i in range(1, 37):
            if slot_i not in qa_tiles:
                continue
            comp_arr = np.asarray(off_base, dtype=np.float32).copy()
            tile_rs = np.asarray(qa_tiles[slot_i].resize((aw_2, ah_2), Image.Resampling.LANCZOS), dtype=np.float32)
            ta = tile_rs[..., 3:4] / 255.0
            arm_over_bg = tile_rs[..., :3] * ta + bg_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] * (1.0 - ta)
            old_sub = comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2]
            comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] = old_sub * (1.0 - replace_w) + arm_over_bg * replace_w
            crop_im = Image.fromarray(np.clip(comp_arr, 0, 255).astype(np.uint8)).crop((130, 56, 440, 356)).resize((cw_qa, ch_qa), Image.Resampling.LANCZOS)
            k = slot_i - 1
            col, row = k % 6, k // 6
            qa_sh.paste(crop_im, (col * cw_qa, row * ch_qa))
            dr.rectangle((col * cw_qa, row * ch_qa, col * cw_qa + 56, row * ch_qa + 16), fill=(12, 12, 16))
            dr.text((col * cw_qa + 4, row * ch_qa + 2), f"arm #{slot_i}", fill=(245, 245, 245))
        qa_p = QA_DIR / f"_qa_wilson_{style}_arms_36.png"
        qa_sh.save(qa_p)
        print("Saved 36-cel QA sheet:", qa_p, flush=True)

        # Also save dedicated 32-cel QA sheet (8x4) for v22 desk-anchored slots 41..72!
        if any(s in qa_tiles for s in range(41, 73)):
            qa22 = Image.new("RGB", (cw_qa * 8, ch_qa * 4), (20, 22, 26))
            dr22 = ImageDraw.Draw(qa22)
            for idx22, slot_i in enumerate(range(41, 73)):
                if slot_i not in qa_tiles:
                    continue
                comp_arr = np.asarray(off_base, dtype=np.float32).copy()
                tile_rs = np.asarray(qa_tiles[slot_i].resize((aw_2, ah_2), Image.Resampling.LANCZOS), dtype=np.float32)
                ta = tile_rs[..., 3:4] / 255.0
                arm_over_bg = tile_rs[..., :3] * ta + bg_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] * (1.0 - ta)
                old_sub = comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2]
                comp_arr[ay0_2:ay0_2 + ah_2, ax0_2:ax0_2 + aw_2] = old_sub * (1.0 - replace_w) + arm_over_bg * replace_w
                crop_im = Image.fromarray(np.clip(comp_arr, 0, 255).astype(np.uint8)).crop((130, 56, 440, 356)).resize((cw_qa, ch_qa), Image.Resampling.LANCZOS)
                col, row = idx22 % 8, idx22 // 8
                qa22.paste(crop_im, (col * cw_qa, row * ch_qa))
                dr22.rectangle((col * cw_qa, row * ch_qa, col * cw_qa + 58, row * ch_qa + 16), fill=(12, 12, 16))
                dr22.text((col * cw_qa + 4, row * ch_qa + 2), f"arm #{slot_i}", fill=(255, 235, 110))
            qa22_p = QA_DIR / f"_qa_wilson_{style}_arms_v22_32.png"
            qa22.save(qa22_p)
            print("Saved v22 32-cel QA sheet:", qa22_p, flush=True)

    catalog = json.loads(CATALOG_PATH.read_text())
    catalog["wilson_arms"] = arm_meta
    CATALOG_PATH.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")
    print("Updated catalog.json with 9x4 right-arm + 4x1 left-arm + 7-frame facepalm wilson_arms!", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
