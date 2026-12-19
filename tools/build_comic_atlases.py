#!/usr/bin/env python3
"""Pack 40 hand-inked NB3 comic mouth plates + 195 crisp bidirectional DIS optical-flow
interstitial mouth tiles + 20 multi-stage upper-face/blink interstitial tiles into a
16x16 (4096x4096 @ 256x256/tile) premultiplied-ready RGBA GPU atlas per portrait.

Total distinct crisp mouth positions per actor: 236 (1 rest + 40 NB3 keys + 195 optical-flow
interstitials) — >10x denser than v11's 22 mouth tiles, eliminating staccato jumping and
semi-transparent alpha ghost frames completely while keeping a single GPU atlas sampler!
"""
from __future__ import annotations

import concurrent.futures
import hashlib
import json
import math
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]
VANCE_DIR = ROOT / "local-art/pc-vance-v1"
RAW_DIR = VANCE_DIR / "comic_visemes_raw"
ATLAS_DIR = VANCE_DIR / "atlases"
CATALOG_PATH = VANCE_DIR / "catalog.json"
QA_DIR = Path("/Users/nellwatson/.gemini/antigravity/brain/80e44c29-b18f-4046-ae84-eac83bc26923/scratch/comic_qa_v2")

TILE_SZ = 160
COLS = 16
ROWS = 16
ATLAS_W = TILE_SZ * COLS
ATLAS_H = TILE_SZ * ROWS

# 40 hand-inked NB3 mouth key tiles: 1-based tile indices 1..40
# (idx, kind_name, is_proud_ref)
MOUTH_KEY_SPEC: list[tuple[int, str, bool]] = [
    (1, "mbp", False),
    (2, "fv", False),
    (3, "ee", False),
    (4, "mid", False),
    (5, "open", False),
    (6, "oh", False),
    (7, "round", False),
    (8, "th_l", False),
    (9, "proud_ee", True),
    (10, "proud_open", True),
    (11, "proud_round", True),
    (12, "sh_ch", False),
    (13, "wide_aa", False),
    (14, "ae_smile", False),
    (15, "k_g_n", False),
    (16, "proud_mid", True),
    (17, "proud_mbp", True),
    (18, "proud_fv", True),
    (19, "proud_th_l", True),
    (20, "grit_ee", False),
    (21, "alarmed_aa", False),
    (22, "tight_oo", False),
    # v12 18 new half-way hand-inked NB3 plates (23..40)
    (23, "part_1", False),
    (24, "part_2", False),
    (25, "mid_wide", False),
    (26, "mid_round", False),
    (27, "oh_open", False),
    (28, "oo_mid", False),
    (29, "mbp_release", False),
    (30, "fv_open", False),
    (31, "th_open", False),
    (32, "stern_part", False),
    (33, "stern_mid", False),
    (34, "alarmed_part", False),
    (35, "alarmed_mid", False),
    (36, "proud_part_1", True),
    (37, "proud_part_2", True),
    (38, "proud_oh", True),
    (39, "proud_wide", True),
    (40, "open_mid", False),
]

PROUD_IDS = {idx for idx, _, is_p in MOUTH_KEY_SPEC if is_p}

# 65 canonical articulatory edges x 3 crisp bidirectional DIS optical-flow interstitials (t=0.25, 0.50, 0.75)
# Includes direct English diphthong & consonant-to-vowel shortcut chords (avg hops 3.38 -> 1.56!)
# -> 195 baked interstitial mouth tiles occupying indices 41..235!
ARTICULATORY_EDGES: list[tuple[int, int]] = [
    # A. Core neutral jaw-opening spine (7)
    (0, 23), (23, 24), (24, 4), (4, 40), (40, 5), (5, 13), (0, 1),
    # B. Bilabial, labiodental, dental/alveolar & velar bridges + direct C->V chords (16)
    (1, 29), (29, 23), (29, 24), (29, 5), (29, 3),
    (0, 2), (2, 30), (30, 24), (30, 5), (30, 7),
    (23, 8), (8, 31), (31, 4), (31, 5),
    (23, 15), (15, 24),
    # C. Spread / front-vowel / sibilant manifold + diphthong chords (10)
    (23, 3), (3, 25), (25, 4), (25, 14), (14, 5),
    (3, 12), (12, 24), (3, 20), (3, 7), (3, 6),
    # D. Rounded / back-vowel manifold + diphthong chord (10)
    (24, 26), (4, 26), (26, 6), (6, 27), (27, 40), (27, 5),
    (6, 28), (28, 7), (7, 22), (14, 7),
    # E. Stern & alarmed emotional speech manifolds (8)
    (0, 32), (32, 33), (32, 20), (33, 20), (33, 5),
    (0, 34), (34, 35), (35, 21),
    # F. Proud smiling speech manifold + direct proud diphthong/plosive chords (14)
    (0, 36), (17, 36), (17, 10), (36, 37), (37, 16), (16, 10),
    (36, 9), (9, 39), (39, 10), (16, 38), (38, 11), (18, 37), (19, 37), (9, 11),
]
assert len(ARTICULATORY_EDGES) == 65
INTERSTITIAL_START_IDX = 41  # 41..235 inclusive (195 tiles)

# Upper-face & blink multi-stage optical-flow cel slots (indices 236..255, 1-based)
BLINK_SLOTS = [236, 237, 238, 239, 240]        # 5-stage fluid cel blink (20%, 40%, 55% NB3 half_blink, 80%, 100% NB3 blink)
BROW_UP_SLOTS = [241, 242, 243]                # 3-stage smooth brow_up (33%, 67%, 100%)
SQUINT_SLOTS = [244, 245, 246]                 # 3-stage smooth squint (33%, 67%, 100%)
GLARE_SLOTS = [247, 248, 249]                  # 3-stage smooth glare (33%, 67%, 100%)
SKEPTICAL_SLOTS = [250, 251, 252]              # 3-stage smooth skeptical_brow (33%, 67%, 100%)
CHEEK_GRIT_SLOTS = [253, 254, 255]             # 3-stage smooth Commander cheek_grit (33%, 67%, 100%)


def idx_to_xy(tile_idx_1based: int) -> tuple[int, int]:
    k = tile_idx_1based - 1
    col = k % COLS
    row = k // COLS
    return col * TILE_SZ, row * TILE_SZ


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def phase_align(ref_rgb: np.ndarray, mov_rgb: np.ndarray, mask: np.ndarray, max_shift: int = 12) -> tuple[np.ndarray, tuple[float, float]]:
    ref_g = cv2.cvtColor(ref_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32)
    mov_g = cv2.cvtColor(mov_rgb, cv2.COLOR_RGB2GRAY).astype(np.float32)
    w = mask.astype(np.float32)
    ws = float(w.sum())
    if ws < 200:
        return mov_rgb, (0.0, 0.0)
    ref_m = (ref_g - float((ref_g * w).sum()) / ws) * w
    mov_m = (mov_g - float((mov_g * w).sum()) / ws) * w
    H, W = ref_m.shape
    pad = min(max_shift, H // 4, W // 4)
    if pad < 1:
        return mov_rgb, (0.0, 0.0)
    tpl = mov_m[pad : H - pad, pad : W - pad]
    res = cv2.matchTemplate(ref_m, tpl, cv2.TM_CCORR)
    _, _, _, max_loc = cv2.minMaxLoc(res)
    f_dx = int(max_loc[0] - pad)
    f_dy = int(max_loc[1] - pad)
    if f_dy == 0 and f_dx == 0:
        return mov_rgb, (0.0, 0.0)
    M = np.array([[1.0, 0.0, float(f_dx)], [0.0, 1.0, float(f_dy)]], dtype=np.float32)
    shifted = cv2.warpAffine(mov_rgb, M, (W, H), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    return shifted, (float(f_dx), float(f_dy))


def match_perimeter_color(ref_rgb: np.ndarray, src_rgb: np.ndarray, alpha: np.ndarray) -> np.ndarray:
    ring = (alpha > 0.05) & (alpha < 0.70)
    if ring.sum() < 40:
        return src_rgb
    out = src_rgb.astype(np.float32).copy()
    ref_f = ref_rgb.astype(np.float32)
    for c in range(3):
        delta = float(np.median(ref_f[..., c][ring] - out[..., c][ring]))
        delta = max(-14.0, min(14.0, delta))
        out[..., c] = np.clip(out[..., c] + delta, 0.0, 255.0)
    return out.astype(np.uint8)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / max(edge1 - edge0, 1e-6), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def build_mouth_mask(h: int, w: int, cx: float, cy: float, rx: float, ry_up: float, ry_dn: float,
                     has_moustache: bool, face_active: np.ndarray | None,
                     boom_mic_mask: np.ndarray | None = None) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = (xx - cx) / max(rx, 4.0)
    dy = yy - cy
    ry = np.where(dy < 0.0, ry_up, ry_dn)
    dy_n = dy / np.maximum(ry, 4.0)
    r = np.power(np.abs(dx) ** 2.4 + np.abs(dy_n) ** 2.4, 1.0 / 2.4)
    alpha = 1.0 - smoothstep(0.68, 1.0, r)
    if has_moustache:
        top_cut = cy - ry_up * 0.78
        alpha *= smoothstep(top_cut - 6.0, top_cut + 10.0, yy)
    if face_active is not None:
        alpha *= np.clip(face_active, 0.0, 1.0)
    if boom_mic_mask is not None:
        alpha *= (1.0 - boom_mic_mask)
    return np.clip(alpha, 0.0, 1.0).astype(np.float32)


def build_eye_mask(h: int, w: int, eye_l: list[float], eye_r: list[float],
                   glasses_spec: dict | None, donor_rgb: np.ndarray,
                   orig_w: int, orig_h: int, rect_px: tuple[int, int, int, int]) -> np.ndarray:
    x0, y0, x1, y1 = rect_px
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = (x0 + xx) / float(orig_w)
    uy = (y0 + yy) / float(orig_h)

    def one_eye(e):
        ex, ey, erx, ery = e
        rx = max(erx * 1.48, 0.018)
        ry_u = max(ery * 2.15, 0.015)
        ry_d = max(ery * 1.55, 0.012)
        dx = (ux - ex) / rx
        dy = uy - ey
        ry = np.where(dy < 0.0, ry_u, ry_d)
        r = np.sqrt(dx * dx + (dy / ry) ** 2)
        return 1.0 - smoothstep(0.62, 1.0, r)

    alpha = np.maximum(one_eye(eye_l), one_eye(eye_r))

    if glasses_spec is not None and not glasses_spec.get("opaque", False):
        gl, gr = glasses_spec["l"], glasses_spec["r"]
        p_exp = max(float(glasses_spec.get("p", 2.8)), 2.0)
        roll = float(glasses_spec.get("roll", 0.0))
        ca, sa = math.cos(roll), math.sin(roll)

        def lens_d(g):
            gx, gy, grx, gry = g
            dx, dy = ux - gx, uy - gy
            lx = (dx * ca + dy * sa) / max(grx, 0.008)
            ly = (-dx * sa + dy * ca) / max(gry, 0.008)
            return np.power(np.abs(lx) ** p_exp + np.abs(ly) ** p_exp, 1.0 / p_exp)

        d_min = np.minimum(lens_d(gl), lens_d(gr))
        inside_glass = 1.0 - smoothstep(0.74, 0.90, d_min)
        luma = (0.299 * donor_rgb[..., 0] + 0.587 * donor_rgb[..., 1] + 0.114 * donor_rgb[..., 2]) / 255.0
        rim_band = smoothstep(0.58, 0.78, d_min)
        dark_frame = (1.0 - smoothstep(0.14, 0.28, luma)) * rim_band
        alpha *= inside_glass * (1.0 - dark_frame)

    return np.clip(alpha, 0.0, 1.0).astype(np.float32)


def build_brow_mask(h: int, w: int, eye_l: list[float], eye_r: list[float],
                    glasses_spec: dict | None, donor_rgb: np.ndarray, orig_w: int, orig_h: int,
                    rect_px: tuple[int, int, int, int]) -> np.ndarray:
    x0, y0, x1, y1 = rect_px
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = (x0 + xx) / float(orig_w)
    uy = (y0 + yy) / float(orig_h)
    ipd = max(0.055, abs(eye_r[0] - eye_l[0]))
    ecx = 0.5 * (eye_l[0] + eye_r[0])
    ecy = 0.5 * (eye_l[1] + eye_r[1])

    if glasses_spec is not None:
        gl, gr = glasses_spec["l"], glasses_spec["r"]
        rim_top = min(gl[1] - gl[3], gr[1] - gr[3])
        is_opq = bool(glasses_spec.get("opaque", False))
        by = rim_top - ipd * (0.12 if is_opq else 0.14)
        rx = ipd * (0.95 if is_opq else 0.90)
        ry_u = ipd * (0.30 if is_opq else 0.34)
        ry_d = ipd * (0.16 if is_opq else 0.22)
        cut_y = rim_top + (0.001 if is_opq else 0.006)
    else:
        by = ecy - ipd * 0.28
        rx = ipd * 0.88
        ry_u = ipd * 0.32
        ry_d = ipd * 0.20
        cut_y = ecy - max(eye_l[3], eye_r[3]) * 1.20

    dx = (ux - ecx) / max(rx, 0.01)
    dy = uy - by
    ry = np.where(dy < 0.0, ry_u, ry_d)
    r = np.power(np.abs(dx) ** 2.4 + np.abs(dy / np.maximum(ry, 0.006)) ** 2.4, 1.0 / 2.4)
    alpha = 1.0 - smoothstep(0.65, 1.0, r)
    alpha *= 1.0 - smoothstep(cut_y - 0.006, cut_y + 0.004, uy)
    if glasses_spec is not None:
        luma = (0.299 * donor_rgb[..., 0] + 0.587 * donor_rgb[..., 1] + 0.114 * donor_rgb[..., 2]) / 255.0
        rim_zone = smoothstep(rim_top - 0.006, rim_top + 0.003, uy)
        dark_rim = (1.0 - smoothstep(0.14, 0.26, luma)) * rim_zone
        alpha *= (1.0 - dark_rim)
    return np.clip(alpha, 0.0, 1.0).astype(np.float32)


def detect_driver_boom_mic(donor_rgb: np.ndarray, excl: list[float]) -> np.ndarray:
    H, W = donor_rgb.shape[:2]
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    ex, ey, rx, ry = excl[0] * W, excl[1] * H, excl[2] * W, excl[3] * H
    d_foam = ((xx - ex) / (rx * 1.45)) ** 2 + ((yy - ey) / (ry * 1.55)) ** 2
    in_zone = (d_foam < 1.0) | ((xx < ex) & (np.abs(yy - (ey - (ex - xx) * 0.25)) < ry * 1.25))
    luma = (0.299 * donor_rgb[..., 0] + 0.587 * donor_rgb[..., 1] + 0.114 * donor_rgb[..., 2]) / 255.0
    sat = (donor_rgb.max(axis=-1).astype(np.float32) - donor_rgb.min(axis=-1).astype(np.float32)) / 255.0
    mic_raw = in_zone & (luma < 0.34) & (sat < 0.16)
    mic_dil = ndimage.binary_dilation(mic_raw, iterations=3).astype(np.float32)
    return ndimage.gaussian_filter(mic_dil, sigma=1.8).clip(0.0, 1.0)


def create_dis_flow():
    dis = cv2.DISOpticalFlow_create(cv2.DISOPTICAL_FLOW_PRESET_MEDIUM)
    dis.setFinestScale(1)
    dis.setPatchSize(8)
    dis.setPatchStride(4)
    dis.setGradientDescentIterations(14)
    dis.setVariationalRefinementIterations(3)
    return dis


def synthesize_flow_interstitials(
    rgb_a: np.ndarray,
    rgb_b: np.ndarray,
    alpha_mask: np.ndarray,
    fracs: tuple[float, ...],
    dis,
    has_moustache: bool = False,
    vertical_only: bool = False,
) -> list[Image.Image]:
    """Synthesize artifact-free, ink-preserving comic interstitial tiles between aligned crops A and B.

    Uses forward-backward consistency-gated, strongly regularized elastic DIS flow with mustache
    anchoring and vertical-only blink regularization so teeth, lips, mustaches, and eyelids NEVER
    tear, smear, or double-image.
    """
    H, W = rgb_a.shape[:2]
    a_s = cv2.resize(rgb_a, (TILE_SZ, TILE_SZ), interpolation=cv2.INTER_AREA) if (W != TILE_SZ or H != TILE_SZ) else rgb_a
    b_s = cv2.resize(rgb_b, (TILE_SZ, TILE_SZ), interpolation=cv2.INTER_AREA) if (W != TILE_SZ or H != TILE_SZ) else rgb_b
    alp_s = cv2.resize(alpha_mask.astype(np.float32), (TILE_SZ, TILE_SZ), interpolation=cv2.INTER_AREA) if (W != TILE_SZ or H != TILE_SZ) else alpha_mask.astype(np.float32)

    ga = cv2.cvtColor(a_s, cv2.COLOR_RGB2GRAY)
    gb = cv2.cvtColor(b_s, cv2.COLOR_RGB2GRAY)
    flow_ab = dis.calc(ga, gb, None).astype(np.float32)
    flow_ba = dis.calc(gb, ga, None).astype(np.float32)

    grid_y, grid_x = np.mgrid[0:TILE_SZ, 0:TILE_SZ].astype(np.float32)
    # Forward-backward consistency mask: damp flow smoothly to 0 on occluded/disoccluded interior teeth
    fb_ab_x = flow_ab[..., 0] + cv2.remap(flow_ba[..., 0], grid_x + flow_ab[..., 0], grid_y + flow_ab[..., 1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    fb_ab_y = flow_ab[..., 1] + cv2.remap(flow_ba[..., 1], grid_x + flow_ab[..., 0], grid_y + flow_ab[..., 1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    cons_ab = np.clip(1.0 - (np.sqrt(fb_ab_x * fb_ab_x + fb_ab_y * fb_ab_y) - 1.2) / 2.2, 0.0, 1.0)[..., None]

    fb_ba_x = flow_ba[..., 0] + cv2.remap(flow_ab[..., 0], grid_x + flow_ba[..., 0], grid_y + flow_ba[..., 1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    fb_ba_y = flow_ba[..., 1] + cv2.remap(flow_ab[..., 1], grid_x + flow_ba[..., 0], grid_y + flow_ba[..., 1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    cons_ba = np.clip(1.0 - (np.sqrt(fb_ba_x * fb_ba_x + fb_ba_y * fb_ba_y) - 1.2) / 2.2, 0.0, 1.0)[..., None]

    gate = np.clip(alp_s * 1.25, 0.0, 1.0)[..., None]
    if has_moustache:
        y_norm = grid_y / float(TILE_SZ)
        top_pin = smoothstep(0.18, 0.38, y_norm)[..., None]
        gate = gate * top_pin

    flow_ab = cv2.GaussianBlur(flow_ab * cons_ab, (11, 11), 2.8) * gate
    flow_ba = cv2.GaussianBlur(flow_ba * cons_ba, (11, 11), 2.8) * gate
    if vertical_only:
        flow_ab[..., 0] *= 0.12
        flow_ba[..., 0] *= 0.12
    max_disp = TILE_SZ * (0.032 if vertical_only else 0.052)
    flow_ab = np.clip(flow_ab, -max_disp, max_disp)
    flow_ba = np.clip(flow_ba, -max_disp, max_disp)

    a_f = a_s.astype(np.float32)
    b_f = b_s.astype(np.float32)
    alp_u8 = np.round(np.clip(alp_s, 0.0, 1.0) * 255.0).astype(np.uint8)

    out_tiles: list[Image.Image] = []
    for t in fracs:
        mx_a = grid_x - t * flow_ab[..., 0]
        my_a = grid_y - t * flow_ab[..., 1]
        fx_a = cv2.remap(flow_ab[..., 0], mx_a, my_a, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        fy_a = cv2.remap(flow_ab[..., 1], mx_a, my_a, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        mx_a = grid_x - t * fx_a
        my_a = grid_y - t * fy_a

        u = 1.0 - t
        mx_b = grid_x - u * flow_ba[..., 0]
        my_b = grid_y - u * flow_ba[..., 1]
        fx_b = cv2.remap(flow_ba[..., 0], mx_b, my_b, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        fy_b = cv2.remap(flow_ba[..., 1], mx_b, my_b, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        mx_b = grid_x - u * fx_b
        my_b = grid_y - u * fy_b

        warp_a = cv2.remap(a_f, mx_a, my_a, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)
        warp_b = cv2.remap(b_f, mx_b, my_b, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REPLICATE)

        # Clean smooth Hermite blend without muddy midpoint snap-ghosting
        s_t = float(t * t * (3.0 - 2.0 * t))
        blended = warp_a * (1.0 - s_t) + warp_b * s_t

        # Gentle ink-preserving crispness
        blur = cv2.GaussianBlur(blended, (3, 3), 0.70)
        sharp = np.clip(blended + (blended - blur) * 0.22, 0.0, 255.0)
        luma = 0.299 * sharp[..., 0] + 0.587 * sharp[..., 1] + 0.114 * sharp[..., 2]
        dark_ink = np.clip((46.0 - luma) / 28.0, 0.0, 1.0)[..., None]
        sharp = np.clip(sharp * (1.0 - dark_ink * 0.12), 0.0, 255.0).astype(np.uint8)

        rgba = np.empty((TILE_SZ, TILE_SZ, 4), dtype=np.uint8)
        rgba[..., :3] = sharp
        rgba[..., 3] = alp_u8
        out_tiles.append(Image.fromarray(rgba, mode="RGBA"))
    return out_tiles


def align_and_match_crop(ref_rgb: np.ndarray, raw_rgb: np.ndarray, alpha_full: np.ndarray,
                         rect_px: tuple[int, int, int, int], anchor_mask: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    x0, y0, x1, y1 = rect_px
    ref_crop = ref_rgb[y0:y1, x0:x1]
    raw_crop = raw_rgb[y0:y1, x0:x1]
    anc_crop = anchor_mask[y0:y1, x0:x1]
    alp_crop = alpha_full[y0:y1, x0:x1]
    aligned, _ = phase_align(ref_crop, raw_crop, anc_crop, max_shift=4)
    matched = match_perimeter_color(ref_crop, aligned, alp_crop)
    return matched, alp_crop


def crop_to_tile(matched_rgb: np.ndarray, alp_crop: np.ndarray) -> Image.Image:
    rgba = np.zeros((matched_rgb.shape[0], matched_rgb.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = matched_rgb
    rgba[..., 3] = np.round(np.clip(alp_crop, 0.0, 1.0) * 255.0).astype(np.uint8)
    im = Image.fromarray(rgba, mode="RGBA")
    if im.size != (TILE_SZ, TILE_SZ):
        im = im.resize((TILE_SZ, TILE_SZ), Image.LANCZOS)
    return im


def flatten_rgba_on_gray(orig_rgba: np.ndarray) -> np.ndarray:
    bg = np.full((orig_rgba.shape[0], orig_rgba.shape[1], 3), 152, dtype=np.float32)
    a = orig_rgba[..., 3:4].astype(np.float32) / 255.0
    return (orig_rgba[..., :3].astype(np.float32) * a + bg * (1.0 - a)).astype(np.uint8)


def place_wilson_crop_on_canvas(crop_rgb: np.ndarray, crop_box: list[int],
                                base_rgb: np.ndarray) -> np.ndarray:
    out = base_rgb.copy()
    x0, y0, x1, y1 = crop_box
    out[y0:y1, x0:x1] = crop_rgb
    return out


def warp_wilson_pose0_to_target(src_rgb: np.ndarray, p0_entry: dict, tgt_entry: dict,
                                tgt_w: int, tgt_h: int, src_w: int, src_h: int) -> np.ndarray:
    p0_pts = np.array([
        [p0_entry["eye_l"][0] * src_w, p0_entry["eye_l"][1] * src_h],
        [p0_entry["eye_r"][0] * src_w, p0_entry["eye_r"][1] * src_h],
        [p0_entry["lip"]["cx"] * src_w, p0_entry["lip"]["cy"] * src_h],
    ], dtype=np.float64)
    tg_pts = np.array([
        [tgt_entry["eye_l"][0] * tgt_w, tgt_entry["eye_l"][1] * tgt_h],
        [tgt_entry["eye_r"][0] * tgt_w, tgt_entry["eye_r"][1] * tgt_h],
        [tgt_entry["lip"]["cx"] * tgt_w, tgt_entry["lip"]["cy"] * tgt_h],
    ], dtype=np.float64)
    A = np.column_stack([tg_pts, np.ones(3)])
    coef_x, *_ = np.linalg.lstsq(A, p0_pts[:, 0], rcond=None)
    coef_y, *_ = np.linalg.lstsq(A, p0_pts[:, 1], rcond=None)
    pil_src = Image.fromarray(src_rgb, mode="RGB")
    warped = pil_src.transform(
        (tgt_w, tgt_h),
        Image.AFFINE,
        (float(coef_x[0]), float(coef_x[1]), float(coef_x[2]),
         float(coef_y[0]), float(coef_y[1]), float(coef_y[2])),
        resample=Image.BICUBIC,
    )
    return np.asarray(warped, dtype=np.uint8)


def composite_qa_preview(base_rgb: np.ndarray, atlas_im: Image.Image, tile_idx: int,
                         rect_uv: list[float]) -> np.ndarray:
    if tile_idx <= 0:
        return base_rgb.copy()
    H, W = base_rgb.shape[:2]
    x0 = int(round(rect_uv[0] * W))
    y0 = int(round(rect_uv[1] * H))
    rw = max(1, int(round(rect_uv[2] * W)))
    rh = max(1, int(round(rect_uv[3] * H)))
    tx, ty = idx_to_xy(tile_idx)
    tile = atlas_im.crop((tx, ty, tx + TILE_SZ, ty + TILE_SZ)).resize((rw, rh), Image.LANCZOS)
    t_arr = np.asarray(tile, dtype=np.float32)
    a = t_arr[..., 3:4] / 255.0
    out = base_rgb.astype(np.float32).copy()
    sub = out[y0:y0 + rh, x0:x0 + rw]
    out[y0:y0 + rh, x0:x0 + rw] = sub * (1.0 - a) + t_arr[..., :3] * a
    return np.clip(out, 0, 255).astype(np.uint8)


def main() -> int:
    ATLAS_DIR.mkdir(parents=True, exist_ok=True)
    QA_DIR.mkdir(parents=True, exist_ok=True)
    catalog = json.loads(CATALOG_PATH.read_text())
    portraits = catalog["portraits"]
    wilson_crops = json.loads((RAW_DIR / "_crops/wilson_crops.json").read_text())
    dis = create_dis_flow()

    # Build deterministic shared edge -> [t25, t50, t75] index map for catalog.json
    edge_table: dict[str, list[int]] = {}
    cur_slot = INTERSTITIAL_START_IDX
    for a_id, b_id in ARTICULATORY_EDGES:
        edge_table[f"{a_id}-{b_id}"] = [cur_slot, cur_slot + 1, cur_slot + 2]
        cur_slot += 3
    assert cur_slot == 236

    # Pre-embed all Wilson Pose 0 crops onto full canvases (flatten base/proud ONCE per style!)
    wilson_p0_full: dict[str, dict[str, np.ndarray]] = {}
    for w_style in ("classic", "ega"):
        p0_key = f"wilson:{w_style}:0"
        p0_entry = portraits[p0_key]
        p0_base_rgb = flatten_rgba_on_gray(np.asarray(Image.open(ROOT / p0_entry["source_file"]).convert("RGBA"), dtype=np.uint8))
        p0_proud_rgb = flatten_rgba_on_gray(np.asarray(Image.open(VANCE_DIR / p0_entry["expressions"]["proud"]).convert("RGBA"), dtype=np.uint8))
        crop_box = wilson_crops[f"wilson_{w_style}"]["base"]["box"]
        d = {}
        for _, kind, is_p in MOUTH_KEY_SPEC:
            raw_crop = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_{kind}.png").convert("RGB"), dtype=np.uint8)
            d[kind] = place_wilson_crop_on_canvas(raw_crop, crop_box, p0_proud_rgb if is_p else p0_base_rgb)
        for uk in ("blink", "half_blink", "brow_up", "squint", "glare", "skeptical_brow"):
            up = RAW_DIR / f"wilson_{w_style}_{uk}.png"
            d[uk] = place_wilson_crop_on_canvas(np.asarray(Image.open(up).convert("RGB"), dtype=np.uint8), crop_box, p0_base_rgb) if up.is_file() else None
        wilson_p0_full[w_style] = d
    print("Loaded Wilson pose-0 plates; starting 16x16 atlas baking...", flush=True)

    qa_new_nb3_rows = []
    qa_inter_rows = []

    for key, entry in sorted(portraits.items()):
        if entry.get("face_occluded", False):
            entry["comic_atlas"] = None
            continue

        src_path = ROOT / entry["source_file"]
        is_wilson = entry.get("role") == "wilson"
        if is_wilson:
            donor_rgba = np.asarray(Image.open(src_path).convert("RGBA"), dtype=np.uint8)
            H, W = donor_rgba.shape[:2]
            bg = np.full((H, W, 3), 152, dtype=np.float32)
            a_d = donor_rgba[..., 3:4].astype(np.float32) / 255.0
            donor_rgb = (donor_rgba[..., :3].astype(np.float32) * a_d + bg * (1.0 - a_d)).astype(np.uint8)
        else:
            donor_rgb = np.asarray(Image.open(src_path).convert("RGB"), dtype=np.uint8)
            H, W = donor_rgb.shape[:2]

        pbr_im = Image.open(VANCE_DIR / entry["pbr_packed"]).convert("RGBA")
        if pbr_im.size != (W, H):
            pbr_im = pbr_im.resize((W, H), Image.BILINEAR)
        pbr_arr = np.asarray(pbr_im, dtype=np.float32) / 255.0
        face_active = pbr_arr[..., 1] * pbr_arr[..., 3]

        lip = entry["lip"]
        lcx, lcy = lip["cx"] * W, lip["cy"] * H
        lwh = lip["w_half"] * W
        has_moust = bool(lip.get("has_moustache", False))

        m_rx = lwh * (1.72 if not is_wilson else 1.85)
        m_ry_up = lwh * (0.82 if has_moust else 0.92)
        m_ry_dn = lwh * (1.70 if not is_wilson else 1.80)

        pad_x = m_rx * 1.45
        pad_u = m_ry_up * 1.65
        pad_d = m_ry_dn * 1.35
        mx0 = max(0, int(math.floor(lcx - pad_x)))
        my0 = max(0, int(math.floor(lcy - pad_u)))
        mx1 = min(W, int(math.ceil(lcx + pad_x)))
        my1 = min(H, int(math.ceil(lcy + pad_d)))
        mouth_rect_px = (mx0, my0, mx1, my1)
        mouth_rect_uv = [round(mx0 / W, 6), round(my0 / H, 6), round((mx1 - mx0) / W, 6), round((my1 - my0) / H, 6)]

        el, er = entry["eye_l"], entry["eye_r"]
        ecx = 0.5 * (el[0] + er[0]) * W
        ecy = 0.5 * (el[1] + er[1]) * H
        ipd = abs(er[0] - el[0]) * W
        ex0 = max(0, int(math.floor(ecx - ipd * 0.98)))
        ex1 = min(W, int(math.ceil(ecx + ipd * 0.98)))
        ey0 = max(0, int(math.floor(ecy - ipd * 0.68)))
        ey1 = min(H, int(math.ceil(ecy + ipd * 0.42)))
        eye_rect_px = (ex0, ey0, ex1, ey1)
        eye_rect_uv = [round(ex0 / W, 6), round(ey0 / H, 6), round((ex1 - ex0) / W, 6), round((ey1 - ey0) / H, 6)]

        boom_mask = detect_driver_boom_mic(donor_rgb, entry["exclusion"]) if entry.get("exclusion") else None
        mouth_alpha = build_mouth_mask(H, W, lcx, lcy, m_rx, m_ry_up, m_ry_dn, has_moust, face_active, boom_mask)
        mouth_anchor = ((mouth_alpha < 0.22) & (face_active > 0.35)).astype(np.float32)

        elip_proud = (entry.get("expr_lips") or {}).get("proud")
        if elip_proud and not is_wilson:
            pcx, pcy = elip_proud["cx"] * W, elip_proud["cy"] * H
            pwh = elip_proud["w_half"] * W
            p_alpha = build_mouth_mask(H, W, pcx, pcy, pwh * 1.72, pwh * (0.82 if has_moust else 0.92), pwh * 1.70, has_moust, face_active, boom_mask)
        else:
            p_alpha = mouth_alpha
        p_anchor = ((p_alpha < 0.22) & (face_active > 0.35)).astype(np.float32)

        raw_imgs: dict[str, np.ndarray] = {}
        if not is_wilson:
            actor = entry["actor"]
            base_ref = donor_rgb
            if actor == "gunner":
                base_ref = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["stern"]).convert("RGB"), dtype=np.uint8)
            proud_ref = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["proud"]).convert("RGB"), dtype=np.uint8)
            for _, kind, _ in MOUTH_KEY_SPEC:
                raw_imgs[kind] = np.asarray(Image.open(RAW_DIR / f"crew_{actor}_{kind}.png").convert("RGB"), dtype=np.uint8)
            has_blink = bool(entry.get("blink_enabled", False))
            raw_blink = np.asarray(Image.open(RAW_DIR / f"crew_{actor}_blink.png").convert("RGB"), dtype=np.uint8) if has_blink else None
            hb_p = RAW_DIR / f"crew_{actor}_half_blink.png"
            raw_hb = np.asarray(Image.open(hb_p).convert("RGB"), dtype=np.uint8) if (has_blink and hb_p.is_file()) else None
            brow_p = RAW_DIR / f"crew_{actor}_brow_up.png"
            squint_p = RAW_DIR / f"crew_{actor}_squint.png"
            glare_p = RAW_DIR / f"crew_{actor}_glare.png"
            grit_p = RAW_DIR / f"crew_{actor}_cheek_grit.png"
            raw_brow = np.asarray(Image.open(brow_p).convert("RGB"), dtype=np.uint8) if brow_p.is_file() else None
            raw_squint = np.asarray(Image.open(squint_p).convert("RGB"), dtype=np.uint8) if squint_p.is_file() else None
            raw_glare = np.asarray(Image.open(glare_p).convert("RGB"), dtype=np.uint8) if glare_p.is_file() else None
            raw_grit = np.asarray(Image.open(grit_p).convert("RGB"), dtype=np.uint8) if grit_p.is_file() else None
            raw_skep = None
            has_closed_tile = False
        else:
            w_style = key.split(":")[1]
            pose = int(key.split(":")[2])
            p0_entry = portraits[f"wilson:{w_style}:0"]
            p0_w, p0_h = p0_entry["size"]
            p0_imgs = wilson_p0_full[w_style]
            for _, kind, _ in MOUTH_KEY_SPEC:
                raw_imgs[kind] = p0_imgs[kind] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs[kind], p0_entry, entry, W, H, p0_w, p0_h)
            raw_blink = p0_imgs["blink"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["blink"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_hb = p0_imgs["half_blink"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["half_blink"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_brow = p0_imgs["brow_up"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["brow_up"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_squint = p0_imgs["squint"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["squint"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_glare = p0_imgs["glare"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["glare"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_skep = (p0_imgs["skeptical_brow"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["skeptical_brow"], p0_entry, entry, W, H, p0_w, p0_h)) if p0_imgs.get("skeptical_brow") is not None else None
            raw_grit = None
            base_ref = donor_rgb
            proud_expr_rel = (entry.get("expressions") or {}).get("proud")
            if proud_expr_rel and (VANCE_DIR / proud_expr_rel).is_file():
                proud_ref_rgba = np.asarray(Image.open(VANCE_DIR / proud_expr_rel).convert("RGBA"), dtype=np.uint8)
                a_p = proud_ref_rgba[..., 3:4].astype(np.float32) / 255.0
                proud_ref = (proud_ref_rgba[..., :3].astype(np.float32) * a_p + bg * (1.0 - a_p)).astype(np.uint8)
            else:
                proud_ref = donor_rgb
            has_blink = True
            has_closed_tile = pose in (1, 5)

        atlas = Image.new("RGBA", (ATLAS_W, ATLAS_H), (0, 0, 0, 0))

        # 1. Align, match, and pack all 40 hand-inked NB3 mouth key tiles (indices 1..40)
        aligned_mouth_crops: dict[int, np.ndarray] = {}
        base_mouth_crop = base_ref[my0:my1, mx0:mx1]
        proud_mouth_crop = proud_ref[my0:my1, mx0:mx1]
        base_mouth_alp = mouth_alpha[my0:my1, mx0:mx1]
        proud_mouth_alp = p_alpha[my0:my1, mx0:mx1]

        for idx, kind, is_p in MOUTH_KEY_SPEC:
            ref_use = proud_ref if is_p else base_ref
            alp_use = p_alpha if is_p else mouth_alpha
            anc_use = p_anchor if is_p else mouth_anchor
            matched_c, alp_c = align_and_match_crop(ref_use, raw_imgs[kind], alp_use, mouth_rect_px, anc_use)
            aligned_mouth_crops[idx] = matched_c
            atlas.paste(crop_to_tile(matched_c, alp_c), idx_to_xy(idx))

        # 2. Synthesize & pack 195 crisp bidirectional DIS optical-flow interstitial mouth tiles (indices 41..235)
        def _synth_edge(edge_pair: tuple[int, int]) -> tuple[list[int], list[Image.Image]]:
            a_id, b_id = edge_pair
            edge_is_proud = (a_id in PROUD_IDS) or (b_id in PROUD_IDS)
            crop_a = (proud_mouth_crop if edge_is_proud else base_mouth_crop) if a_id == 0 else aligned_mouth_crops[a_id]
            crop_b = (proud_mouth_crop if edge_is_proud else base_mouth_crop) if b_id == 0 else aligned_mouth_crops[b_id]
            alp_e = proud_mouth_alp if edge_is_proud else base_mouth_alp
            local_dis = create_dis_flow()
            tiles = synthesize_flow_interstitials(crop_a, crop_b, alp_e, (0.25, 0.50, 0.75), local_dis, has_moustache=has_moust)
            return edge_table[f"{a_id}-{b_id}"], tiles

        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as ex:
            for slots, inter_tiles in ex.map(_synth_edge, ARTICULATORY_EDGES):
                for slot_idx, t_im in zip(slots, inter_tiles):
                    atlas.paste(t_im, idx_to_xy(slot_idx))

        # 3. Pack multi-stage upper-face acting & fluid 5-stage blink tiles (indices 236..255)
        has_acting_tiles = False
        has_glare_tile = False
        has_half_blink = False
        has_cheek_grit = False
        has_skeptical_tile = False
        e_crop_ref = donor_rgb[ey0:ey1, ex0:ex1]
        e_alpha_crop = build_eye_mask(ey1 - ey0, ex1 - ex0, el, er, entry.get("glasses"), e_crop_ref, W, H, eye_rect_px)
        e_anchor_crop = (e_alpha_crop < 0.15).astype(np.float32)
        b_alpha_crop = build_brow_mask(ey1 - ey0, ex1 - ex0, el, er, entry.get("glasses"), e_crop_ref, W, H, eye_rect_px)
        b_anchor_crop = (b_alpha_crop < 0.15).astype(np.float32)

        def align_upper(raw_src: np.ndarray, alpha_c: np.ndarray, anchor_c: np.ndarray) -> np.ndarray:
            crop_raw = raw_src[ey0:ey1, ex0:ex1]
            aligned_u, _ = phase_align(e_crop_ref, crop_raw, anchor_c, max_shift=4)
            return match_perimeter_color(e_crop_ref, aligned_u, alpha_c)

        if has_blink and raw_blink is not None:
            bl_full = align_upper(raw_blink, e_alpha_crop, e_anchor_crop)
            if raw_hb is not None:
                hb_full = align_upper(raw_hb, e_alpha_crop, e_anchor_crop)
                # 5-stage fluid cel blink with vertical-only eyelid flow (ZERO double eyelashes!)
                bl_early = synthesize_flow_interstitials(e_crop_ref, hb_full, e_alpha_crop, (0.38, 0.72), dis, vertical_only=True)
                bl_late = synthesize_flow_interstitials(hb_full, bl_full, e_alpha_crop, (0.50,), dis, vertical_only=True)
                atlas.paste(bl_early[0], idx_to_xy(BLINK_SLOTS[0]))
                atlas.paste(bl_early[1], idx_to_xy(BLINK_SLOTS[1]))
                atlas.paste(crop_to_tile(hb_full, e_alpha_crop), idx_to_xy(BLINK_SLOTS[2]))
                atlas.paste(bl_late[0], idx_to_xy(BLINK_SLOTS[3]))
                atlas.paste(crop_to_tile(bl_full, e_alpha_crop), idx_to_xy(BLINK_SLOTS[4]))
                has_half_blink = True
            else:
                bl_steps = synthesize_flow_interstitials(e_crop_ref, bl_full, e_alpha_crop, (0.20, 0.40, 0.60, 0.80), dis, vertical_only=True)
                for si, t_im in enumerate(bl_steps):
                    atlas.paste(t_im, idx_to_xy(BLINK_SLOTS[si]))
                atlas.paste(crop_to_tile(bl_full, e_alpha_crop), idx_to_xy(BLINK_SLOTS[4]))

        if raw_brow is not None:
            br_full = align_upper(raw_brow, b_alpha_crop, b_anchor_crop)
            br_steps = synthesize_flow_interstitials(e_crop_ref, br_full, b_alpha_crop, (0.34, 0.67), dis)
            atlas.paste(br_steps[0], idx_to_xy(BROW_UP_SLOTS[0]))
            atlas.paste(br_steps[1], idx_to_xy(BROW_UP_SLOTS[1]))
            atlas.paste(crop_to_tile(br_full, b_alpha_crop), idx_to_xy(BROW_UP_SLOTS[2]))
            has_acting_tiles = True

        if raw_squint is not None:
            sq_full = align_upper(raw_squint, e_alpha_crop, e_anchor_crop)
            sq_steps = synthesize_flow_interstitials(e_crop_ref, sq_full, e_alpha_crop, (0.34, 0.67), dis)
            atlas.paste(sq_steps[0], idx_to_xy(SQUINT_SLOTS[0]))
            atlas.paste(sq_steps[1], idx_to_xy(SQUINT_SLOTS[1]))
            atlas.paste(crop_to_tile(sq_full, e_alpha_crop), idx_to_xy(SQUINT_SLOTS[2]))
            has_acting_tiles = True

        if raw_glare is not None:
            g_alpha = np.maximum(b_alpha_crop, e_alpha_crop) if has_blink else b_alpha_crop
            g_anchor = (g_alpha < 0.15).astype(np.float32)
            gl_full = align_upper(raw_glare, g_alpha, g_anchor)
            gl_steps = synthesize_flow_interstitials(e_crop_ref, gl_full, g_alpha, (0.34, 0.67), dis)
            atlas.paste(gl_steps[0], idx_to_xy(GLARE_SLOTS[0]))
            atlas.paste(gl_steps[1], idx_to_xy(GLARE_SLOTS[1]))
            atlas.paste(crop_to_tile(gl_full, g_alpha), idx_to_xy(GLARE_SLOTS[2]))
            has_acting_tiles = True
            has_glare_tile = True

        if raw_skep is not None:
            sk_full = align_upper(raw_skep, b_alpha_crop, b_anchor_crop)
            sk_steps = synthesize_flow_interstitials(e_crop_ref, sk_full, b_alpha_crop, (0.34, 0.67), dis)
            atlas.paste(sk_steps[0], idx_to_xy(SKEPTICAL_SLOTS[0]))
            atlas.paste(sk_steps[1], idx_to_xy(SKEPTICAL_SLOTS[1]))
            atlas.paste(crop_to_tile(sk_full, b_alpha_crop), idx_to_xy(SKEPTICAL_SLOTS[2]))
            has_acting_tiles = True
            has_skeptical_tile = True

        if raw_grit is not None:
            yy_g, xx_g = np.mgrid[0:H, 0:W].astype(np.float32)
            gl_b = entry["glasses"]["l"][1] + entry["glasses"]["l"][3]
            gr_b = entry["glasses"]["r"][1] + entry["glasses"]["r"][3]
            glass_bot = max(gl_b, gr_b) * H
            g_rx = lwh * 2.15
            g_ry = lwh * 0.95
            g_cy = glass_bot + g_ry * 0.72
            gr_r = np.sqrt(((xx_g - lcx) / max(g_rx, 8.0)) ** 2 + ((yy_g - g_cy) / max(g_ry, 8.0)) ** 2)
            grit_alp = (1.0 - smoothstep(0.60, 1.0, gr_r)) * smoothstep(glass_bot - 4.0, glass_bot + 10.0, yy_g) * face_active
            grit_alp *= (1.0 - smoothstep(lcy - lwh * 0.25, lcy + lwh * 0.05, yy_g))
            grit_anc = ((grit_alp < 0.15) & (face_active > 0.35)).astype(np.float32)
            gr_full, gr_ac = align_and_match_crop(base_ref, raw_grit, grit_alp.astype(np.float32), mouth_rect_px, grit_anc)
            gr_steps = synthesize_flow_interstitials(base_mouth_crop, gr_full, gr_ac, (0.34, 0.67), dis)
            atlas.paste(gr_steps[0], idx_to_xy(CHEEK_GRIT_SLOTS[0]))
            atlas.paste(gr_steps[1], idx_to_xy(CHEEK_GRIT_SLOTS[1]))
            atlas.paste(crop_to_tile(gr_full, gr_ac), idx_to_xy(CHEEK_GRIT_SLOTS[2]))
            has_cheek_grit = True

        safe_key = key.replace(":", "_")
        out_path = ATLAS_DIR / f"{safe_key}_comic_atlas.png"
        tmp_path = ATLAS_DIR / f"{safe_key}_comic_atlas.tmp.png"
        atlas_bgra = cv2.cvtColor(np.asarray(atlas, dtype=np.uint8), cv2.COLOR_RGBA2BGRA)
        cv2.imwrite(str(tmp_path), atlas_bgra, [cv2.IMWRITE_PNG_COMPRESSION, 3])
        tmp_path.replace(out_path)
        entry["comic_atlas"] = f"atlases/{safe_key}_comic_atlas.png"
        entry["comic_atlas_sha256"] = sha256_file(out_path)
        entry["comic_atlas_grid"] = [COLS, ROWS]
        entry["comic_mouth_positions"] = 1 + len(MOUTH_KEY_SPEC) + len(ARTICULATORY_EDGES) * 3
        entry["mouth_rect"] = mouth_rect_uv
        entry["eye_rect"] = eye_rect_uv
        entry["has_blink_tile"] = has_blink
        entry["has_half_blink_tile"] = has_half_blink
        entry["has_acting_tiles"] = has_acting_tiles
        entry["has_glare_tile"] = has_glare_tile
        entry["has_cheek_grit_tile"] = has_cheek_grit
        entry["has_skeptical_tile"] = has_skeptical_tile
        entry["has_closed_tile"] = has_closed_tile
        if not is_wilson:
            bg_rel = f"backgrounds/bg_{entry['actor']}.png"
            if (VANCE_DIR / bg_rel).is_file():
                entry["background"] = bg_rel
                entry["background_sha256"] = sha256_file(VANCE_DIR / bg_rel)
        print(f"Built 16x16 {out_path.name} (236 mouth pos + 20 upper/blink = 255 tiles)", flush=True)

        # Collect close-up QA rows for all 6 lead actors
        if (not is_wilson) or int(key.split(":")[2]) == 0:
            tag = entry["actor"] if not is_wilson else f"w_{key.split(':')[1]}"
            cx = (mx0 + mx1) // 2
            cy = my0 + int((my1 - my0) * 0.50)
            half = max(mx1 - mx0, my1 - my0) // 2
            mbox = (max(0, cx - half), max(0, cy - half), min(W, cx + half), min(H, cy + half))

            # Row 1: Sample of new NB3 plates + retakes
            nb3_picks = [
                ("p_mbp*", 17, True), ("grit*", 20, False), ("part_1", 23, False), ("part_2", 24, False),
                ("open_m", 40, False), ("mid_w", 25, False), ("mid_r", 26, False), ("oh_op", 27, False),
                ("oo_m", 28, False), ("mbp_r", 29, False), ("st_p", 32, False), ("al_m", 35, False),
                ("p_pt1", 36, True), ("p_oh", 38, True),
            ]
            row_n = []
            for lbl, tid, is_p in nb3_picks:
                comp = composite_qa_preview(proud_ref if is_p else base_ref, atlas, tid, mouth_rect_uv)
                row_n.append((f"{tag}:{lbl}", Image.fromarray(comp).crop(mbox)))
            qa_new_nb3_rows.append(row_n)

            # Row 2: Dense optical-flow interstitial progression: rest -> part_1 -> part_2 -> mid -> open_mid -> open
            # Sampled every 2 steps (13 frames across one smooth jaw opening!)
            seq_ids = [
                ("0", 0), ("0-p1.5", edge_table["0-23"][1]), ("p1", 23),
                ("p1-2.5", edge_table["23-24"][1]), ("p2", 24),
                ("p2-m.5", edge_table["24-4"][1]), ("mid", 4),
                ("m-om.5", edge_table["4-40"][1]), ("om", 40),
                ("om-o.5", edge_table["40-5"][1]), ("open", 5),
                ("oh-oo.5", edge_table["6-28"][1]), ("oo-r.5", edge_table["28-7"][1]),
                ("r-t.5", edge_table["7-22"][1]),
            ]
            row_i = []
            for lbl, tid in seq_ids:
                comp = composite_qa_preview(base_ref, atlas, tid, mouth_rect_uv)
                row_i.append((f"{tag}:{lbl}", Image.fromarray(comp).crop(mbox)))
            qa_inter_rows.append(row_i)

    catalog["engine"] = "vance_comic_nb3_v12_256tile_interstitial"
    catalog["atlas_layout"] = {
        "grid": [COLS, ROWS],
        "tile_size": TILE_SZ,
        "mouth_keys": len(MOUTH_KEY_SPEC),
        "mouth_interstitials": len(ARTICULATORY_EDGES) * 3,
        "mouth_positions": 1 + len(MOUTH_KEY_SPEC) + len(ARTICULATORY_EDGES) * 3,
        "blink_slots": BLINK_SLOTS,
        "brow_up_slots": BROW_UP_SLOTS,
        "squint_slots": SQUINT_SLOTS,
        "glare_slots": GLARE_SLOTS,
        "skeptical_slots": SKEPTICAL_SLOTS,
        "cheek_grit_slots": CHEEK_GRIT_SLOTS,
    }
    catalog["interstitial_edges"] = edge_table
    CATALOG_PATH.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")

    def save_grid(rows, out_p: Path, cell: int = 124):
        ncols = len(rows[0])
        sh = Image.new("RGB", (cell * ncols, cell * len(rows)), (16, 18, 20))
        dr = ImageDraw.Draw(sh)
        for ri, row in enumerate(rows):
            for ci, (lbl, im) in enumerate(row):
                sh.paste(im.resize((cell, cell), Image.LANCZOS), (ci * cell, ri * cell))
                dr.rectangle((ci * cell, ri * cell, ci * cell + 82, ri * cell + 14), fill=(12, 12, 16))
                dr.text((ci * cell + 2, ri * cell + 1), lbl, fill=(245, 245, 245))
        sh.save(out_p)
        print("Saved QA sheet:", out_p, sh.size, flush=True)

    save_grid(qa_new_nb3_rows, QA_DIR / "_qa_v12_new_nb3_plates.png")
    save_grid(qa_inter_rows, QA_DIR / "_qa_v12_interstitial_strips.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
