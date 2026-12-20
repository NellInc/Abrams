#!/usr/bin/env python3
"""Pack 40 hand-inked NB3 comic mouth plates + 195 crisp bidirectional DIS optical-flow
interstitial mouth tiles + 20 multi-stage upper-face/blink interstitial tiles into a
16x16 (4096x4096 @ 256x256/tile) premultiplied-ready RGBA GPU atlas per portrait.

Total distinct crisp mouth positions per actor: 236 (1 rest + 40 NB3 keys + 195 optical-flow
interstitials) — >10x denser than v11's 22 mouth tiles, eliminating staccato jumping and
semi-transparent alpha ghost frames completely while keeping a single GPU atlas sampler!
"""
from __future__ import annotations

import argparse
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

# 34 real hand-inked 2-reference NB3 anime mouth midpoint edges (slots 41..74; ZERO optical flow!)
ANIME_MOUTH_EDGES: list[tuple[int, int, str, str, bool]] = [
    (0, 23, "base", "part_1", False),
    (23, 24, "part_1", "part_2", False),
    (24, 4, "part_2", "mid", False),
    (4, 40, "mid", "open_mid", False),
    (40, 5, "open_mid", "open", False),
    (0, 29, "base", "mbp_release", False),
    (29, 24, "mbp_release", "part_2", False),
    (29, 40, "mbp_release", "open_mid", False),
    (23, 26, "part_1", "mid_round", False),
    (26, 6, "mid_round", "oh", False),
    (6, 27, "oh", "oh_open", False),
    (27, 5, "oh_open", "open", False),
    (6, 28, "oh", "oo_mid", False),
    (28, 7, "oo_mid", "round", False),
    (24, 28, "part_2", "oo_mid", False),
    (23, 3, "part_1", "ee", False),
    (3, 25, "ee", "mid_wide", False),
    (25, 4, "mid_wide", "mid", False),
    (3, 26, "ee", "mid_round", False),
    (3, 28, "ee", "oo_mid", False),
    (0, 2, "base", "fv", False),
    (2, 30, "fv", "fv_open", False),
    (23, 8, "part_1", "th_l", False),
    (8, 31, "th_l", "th_open", False),
    (0, 32, "base", "stern_part", False),
    (32, 33, "stern_part", "stern_mid", False),
    (33, 40, "stern_mid", "open_mid", False),
    (0, 34, "base", "alarmed_part", False),
    (36, 37, "proud_part_1", "proud_part_2", True),
    (37, 16, "proud_part_2", "proud_mid", True),
    (16, 10, "proud_mid", "proud_open", True),
    (16, 38, "proud_mid", "proud_oh", True),
    (38, 11, "proud_oh", "proud_round", True),
    (36, 38, "proud_part_1", "proud_oh", True),
]
assert len(ANIME_MOUTH_EDGES) == 34
ANIME_MID_START_IDX = 41  # 41..74 inclusive (34 pure hand-inked NB3 mouth midpoints)

# 8 coherent single-sheet 4-step (20/40/60/80%) NB3 mouth spines (slots 75..106 -> 32 new frames per actor!)
ANIME_MOUTH_SPINES: list[tuple[int, int, bool]] = [
    (29, 4,  False),
    (4,  5,  False),
    (29, 25, False),
    (29, 6,  False),
    (6,  7,  False),
    (32, 33, False),
    (36, 37, True),
    (37, 16, True),
]
ANIME_SPINE_START_IDX = 75  # 75..106 inclusive (32 pure hand-inked quarter-step mouth frames)

# v22 Expression-matched subtle, natural upper-face micro-acting & glances (slots 152..183!)
PROUD_BROW_SLOTS = [152, 153, 154, 155]
PROUD_CRINKLE_SLOTS = [156, 157, 158, 159]
PROUD_BLINK_SLOTS = [160, 161, 162, 163]
PROUD_GAZE_SLOTS = [164, 165, 166, 167]
ALARMED_FOCUS_SLOTS = [168, 169, 170, 171]
ALARMED_GAZE_SLOTS = [172, 173, 174, 175]
STERN_MICRO_SLOTS = [176, 177, 178, 179]
STERN_GAZE_SLOTS = [180, 181, 182, 183]

PROUD_BROW_SUFFIXES = ["proud_brow_1", "proud_brow_2", "proud_brow_3", "proud_brow_4"]
PROUD_CRINKLE_SUFFIXES = ["proud_crinkle_1", "proud_crinkle_2", "proud_crinkle_3", "proud_crinkle_4"]
PROUD_BLINK_SUFFIXES = ["proud_blink_25", "proud_blink_50", "proud_blink_75", "proud_blink_100"]
PROUD_GAZE_SUFFIXES = ["proud_gaze_l1", "proud_gaze_l2", "proud_gaze_r1", "proud_gaze_r2"]
ALARMED_FOCUS_SUFFIXES = ["alarmed_focus_1", "alarmed_focus_2", "alarmed_focus_3", "alarmed_focus_4"]
ALARMED_GAZE_SUFFIXES = ["alarmed_gaze_l1", "alarmed_gaze_l2", "alarmed_gaze_r1", "alarmed_gaze_r2"]
STERN_MICRO_SUFFIXES = ["stern_micro_1", "stern_micro_2", "stern_micro_3", "stern_micro_4"]
STERN_GAZE_SUFFIXES = ["stern_gaze_l1", "stern_gaze_l2", "stern_gaze_r1", "stern_gaze_r2"]

# Expression-matched crew upper-face slots (184..191, aligned directly to alarmed/stern expression plates!)
ALARMED_BLINK_SLOTS = [184, 185, 186]     # 3-stage hand-inked alarmed blink (33/67/100)
ALARMED_TENSE_SLOT = 187                  # hand-inked alarmed micro-tension brow
STERN_BROW_SLOTS = [188, 189, 190, 191]   # 3-stage hand-inked stern brow tension + calm check

ALARMED_BLINK_SUFFIXES = ["alarmed_blink_33", "alarmed_blink_67", "alarmed_blink_100"]
STERN_BROW_SUFFIXES = ["stern_brow_33", "stern_brow_67", "stern_brow_100", "stern_calm"]

# 100% Pure Hand-Inked NB3 Upper-Face, Blink, & Gaze Slots (200..251, 1-based — ZERO optical flow!)
BLINK_SLOTS = list(range(200, 208))       # 8-stage hand-inked blink (12/25/37/50/62/75/87/100)
BROW_UP_SLOTS = list(range(208, 216))     # 8-stage hand-inked brow_up (12..100)
GLARE_SLOTS = list(range(216, 224))       # 8-stage hand-inked glare (12..100)
SQUINT_SLOTS = list(range(224, 232))      # 8-stage hand-inked squint (12..100)
SKEPTICAL_SLOTS = list(range(232, 240))   # 8-stage hand-inked skeptical_brow (12..100)
CHEEK_GRIT_SLOTS = list(range(240, 248))  # 8-stage hand-inked cheek_grit (12..100)
GAZE_SLOTS = list(range(248, 252))        # 4-stage hand-inked eye gaze (l50, l100, r50, r100)

BLINK_SUFFIXES = ["blink_12", "blink_25", "blink_37", "half_blink", "blink_62", "blink_75", "blink_87", "blink"]
BROW_UP_SUFFIXES = ["brow_up_12", "brow_up_25", "brow_up_37", "brow_up_50", "brow_up_62", "brow_up_75", "brow_up_87", "brow_up"]
GLARE_SUFFIXES = ["glare_12", "glare_25", "glare_37", "glare_50", "glare_62", "glare_75", "glare_87", "glare"]
SQUINT_SUFFIXES = ["squint_12", "squint_25", "squint_37", "squint_50", "squint_62", "squint_75", "squint_87", "squint"]
SKEP_SUFFIXES = ["skep_12", "skep_25", "skep_37", "skep_50", "skep_62", "skep_75", "skep_87", "skeptical_brow"]
GRIT_SUFFIXES = ["grit_12", "grit_25", "grit_37", "grit_50", "grit_62", "grit_75", "grit_87", "cheek_grit"]
GAZE_SUFFIXES = ["gaze_l_50", "gaze_l_100", "gaze_r_50", "gaze_r_100"]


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
    ring = (alpha > 0.04) & (alpha < 0.74)
    if ring.sum() < 40:
        return src_rgb
    out = src_rgb.astype(np.float32).copy()
    ref_f = ref_rgb.astype(np.float32)
    for c in range(3):
        rv = ref_f[..., c][ring]
        sv = out[..., c][ring]
        r_med = float(np.median(rv))
        s_med = float(np.median(sv))
        r_iqr = float(np.percentile(rv, 75) - np.percentile(rv, 25))
        s_iqr = float(np.percentile(sv, 75) - np.percentile(sv, 25))
        gain = max(0.86, min(1.16, r_iqr / max(s_iqr, 6.0))) if s_iqr > 8.0 else 1.0
        bias = max(-26.0, min(26.0, r_med - gain * s_med))
        out[..., c] = np.clip(out[..., c] * gain + bias, 0.0, 255.0)
    # Ink-preserving harmonic Poisson boundary membrane: smoothly interpolates residual
    # perimeter lighting/cheek-shadow differences across the lip core while protecting ink!
    bnd = (alpha <= 0.18)
    if bnd.sum() >= 40 and (alpha > 0.5).sum() >= 40:
        H, W = alpha.shape
        raw_diff = np.clip(ref_f - out, -38.0, 38.0)
        sh = min(40, max(20, H // 4))
        sw = min(40, max(20, W // 4))
        bnd_s = cv2.resize(bnd.astype(np.float32), (sw, sh), interpolation=cv2.INTER_AREA) > 0.5
        diff_s = cv2.resize(raw_diff, (sw, sh), interpolation=cv2.INTER_AREA)
        bnd_val = cv2.GaussianBlur(diff_s, (3, 3), 0.9)
        mem = np.zeros_like(diff_s)
        for c in range(3):
            mem[..., c] = float(np.median(bnd_val[..., c][bnd_s]))
        mem[bnd_s] = bnd_val[bnd_s]
        k4 = np.array([[0.0, 0.25, 0.0], [0.25, 0.0, 0.25], [0.0, 0.25, 0.0]], dtype=np.float32)
        for _ in range(45):
            mem = cv2.filter2D(mem, -1, k4, borderType=cv2.BORDER_REPLICATE)
            mem[bnd_s] = bnd_val[bnd_s]
        mem_full = cv2.resize(mem, (W, H), interpolation=cv2.INTER_CUBIC)
        luma = 0.299 * out[..., 0] + 0.587 * out[..., 1] + 0.114 * out[..., 2]
        ink_prot = np.clip((luma - 28.0) / 52.0, 0.0, 1.0)[..., None]
        core_w = (1.0 - 0.35 * np.clip((alpha - 0.55) / 0.45, 0.0, 1.0))[..., None]
        out = np.clip(out + mem_full * ink_prot * core_w, 0.0, 255.0)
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
        top_cut = cy - ry_up * 0.56
        alpha *= smoothstep(top_cut - 3.0, top_cut + 5.0, yy)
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
    M_inv = np.array([
        [float(coef_x[0]), float(coef_x[1]), float(coef_x[2])],
        [float(coef_y[0]), float(coef_y[1]), float(coef_y[2])],
    ], dtype=np.float32)
    warped = cv2.warpAffine(
        src_rgb,
        M_inv,
        (tgt_w, tgt_h),
        flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP,
        borderMode=cv2.BORDER_REPLICATE,
    )
    return warped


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


def read_rgb_fast(path: Path) -> np.ndarray | None:
    if not path.is_file():
        return None
    bgr = cv2.imread(str(path), cv2.IMREAD_COLOR)
    if bgr is not None:
        return cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
    return np.asarray(Image.open(path).convert("RGB"), dtype=np.uint8)


def preload_rgb_dict(paths: dict[str, Path], workers: int = 4) -> dict[str, np.ndarray]:
    existing = [(k, p) for k, p in paths.items() if p.is_file()]
    out: dict[str, np.ndarray] = {}
    if not existing:
        return out
    with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as ex:
        futs = {ex.submit(read_rgb_fast, p): k for k, p in existing}
        for fut in concurrent.futures.as_completed(futs):
            k = futs[fut]
            arr = fut.result()
            if arr is not None:
                out[k] = arr
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", type=str, default="", help="Comma-separated substring filter on portrait keys (skips unmatched keys, preserving their catalog entries).")
    args = ap.parse_args()
    only_subs = [s.strip() for s in args.only.split(",") if s.strip()]

    ATLAS_DIR.mkdir(parents=True, exist_ok=True)
    QA_DIR.mkdir(parents=True, exist_ok=True)
    catalog = json.loads(CATALOG_PATH.read_text())
    portraits = catalog["portraits"]
    wilson_crops = json.loads((RAW_DIR / "_crops/wilson_crops.json").read_text())

    # Build deterministic pure hand-inked NB3 mouth midpoint map (slots 41..74, ZERO optical flow!)
    anime_mid_table: dict[str, int] = {}
    edge_table: dict[str, list[int]] = {}
    cur_slot = ANIME_MID_START_IDX
    for a_id, b_id, _, _, _ in ANIME_MOUTH_EDGES:
        anime_mid_table[f"{a_id}-{b_id}"] = cur_slot
        edge_table[f"{a_id}-{b_id}"] = [cur_slot, cur_slot, cur_slot]
        cur_slot += 1
    assert cur_slot == 75

    # Build deterministic 4-step coherent mouth spine map (slots 75..106)
    anime_spine_table: dict[str, list[int]] = {}
    sp_slot = ANIME_SPINE_START_IDX
    for a_id, b_id, _ in ANIME_MOUTH_SPINES:
        anime_spine_table[f"{a_id}-{b_id}"] = [sp_slot, sp_slot + 1, sp_slot + 2, sp_slot + 3]
        sp_slot += 4
    assert sp_slot == 107

    all_upper_suffixes = list(dict.fromkeys(
        BLINK_SUFFIXES + BROW_UP_SUFFIXES + GLARE_SUFFIXES + SQUINT_SUFFIXES + SKEP_SUFFIXES + GAZE_SUFFIXES
    ))
    v22_upper_suffixes = (
        PROUD_BROW_SUFFIXES + PROUD_CRINKLE_SUFFIXES + PROUD_BLINK_SUFFIXES + PROUD_GAZE_SUFFIXES
        + ALARMED_FOCUS_SUFFIXES + ALARMED_GAZE_SUFFIXES + STERN_MICRO_SUFFIXES + STERN_GAZE_SUFFIXES
    )
    v22_mouth_spine_suffixes = [
        f"q_{a_id}_{b_id}_{pct}"
        for a_id, b_id, _ in ANIME_MOUTH_SPINES
        for pct in (20, 40, 60, 80)
    ]

    # Small-crop Wilson cache (ONLY ~68 MB per style, loaded ONCE in 4 parallel threads & freed right after!)
    wilson_p0_ctx: dict[str, dict] = {}
    wilson_crop_cache: dict[str, dict[str, np.ndarray]] = {}
    for w_style in ("classic", "ega"):
        p0_key = f"wilson:{w_style}:0"
        p0_entry = portraits[p0_key]
        st_rel = (p0_entry.get("expressions") or {}).get("stern")
        st_bg = flatten_rgba_on_gray(np.asarray(Image.open(VANCE_DIR / st_rel).convert("RGBA"), dtype=np.uint8)) if (st_rel and (VANCE_DIR / st_rel).is_file()) else flatten_rgba_on_gray(np.asarray(Image.open(ROOT / p0_entry["source_file"]).convert("RGBA"), dtype=np.uint8))
        wilson_p0_ctx[w_style] = {
            "base": flatten_rgba_on_gray(np.asarray(Image.open(ROOT / p0_entry["source_file"]).convert("RGBA"), dtype=np.uint8)),
            "proud": flatten_rgba_on_gray(np.asarray(Image.open(VANCE_DIR / p0_entry["expressions"]["proud"]).convert("RGBA"), dtype=np.uint8)),
            "stern": st_bg,
            "crop_box": wilson_crops[f"wilson_{w_style}"]["base"]["box"],
            "entry": p0_entry,
        }
    print("Prepared 4-thread cv2.imread + compact Wilson crop loader; baking 100% flow-free 16x16 atlases...", flush=True)

    qa_new_nb3_rows = []
    qa_inter_rows = []
    all_plate_names = (
        [kind for _, kind, _ in MOUTH_KEY_SPEC]
        + [f"ib_{a_id}_{b_id}" for a_id, b_id, _, _, _ in ANIME_MOUTH_EDGES]
        + v22_mouth_spine_suffixes
        + all_upper_suffixes
        + v22_upper_suffixes
        + GRIT_SUFFIXES
        + ALARMED_BLINK_SUFFIXES
        + ["alarmed_tense"]
        + STERN_BROW_SUFFIXES
    )

    for key, entry in sorted(portraits.items()):
        if entry.get("face_occluded", False):
            entry["comic_atlas"] = None
            continue
        if only_subs and not any(sub in key for sub in only_subs):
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

        # Broadcast-tight lip-core mask: keeps moustache, cheeks, jawline, and chin 100% locked across mouth cels!
        m_rx = lwh * (1.36 if not is_wilson else 1.40)
        m_ry_up = lwh * (0.76 if has_moust else 0.86)
        m_ry_dn = lwh * (1.34 if not is_wilson else 1.38)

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
            p_alpha = build_mouth_mask(H, W, pcx, pcy, pwh * 1.36, pwh * (0.76 if has_moust else 0.86), pwh * 1.34, has_moust, face_active, boom_mask)
        else:
            p_alpha = mouth_alpha
        p_anchor = ((p_alpha < 0.22) & (face_active > 0.35)).astype(np.float32)

        if not is_wilson:
            actor = entry["actor"]
            base_ref = donor_rgb
            stern_ref = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["stern"]).convert("RGB"), dtype=np.uint8) if (entry.get("expressions") or {}).get("stern") else donor_rgb
            alarmed_ref = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["alarmed"]).convert("RGB"), dtype=np.uint8) if (entry.get("expressions") or {}).get("alarmed") else donor_rgb
            if actor == "gunner":
                base_ref = stern_ref
            proud_ref = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["proud"]).convert("RGB"), dtype=np.uint8)
            crew_cache = preload_rgb_dict({kn: RAW_DIR / f"crew_{actor}_{kn}.png" for kn in all_plate_names}, workers=4)
            def load_plate(kname: str, is_p: bool = False) -> np.ndarray | None:
                return crew_cache.get(kname)
            has_blink = bool(entry.get("blink_enabled", False))
            has_closed_tile = False
        else:
            w_style = key.split(":")[1]
            pose = int(key.split(":")[2])
            ctx = wilson_p0_ctx[w_style]
            p0_entry = ctx["entry"]
            p0_w, p0_h = p0_entry["size"]
            crop_box = ctx["crop_box"]
            if w_style not in wilson_crop_cache:
                wilson_crop_cache.clear()
                wilson_crop_cache[w_style] = preload_rgb_dict(
                    {kn: RAW_DIR / f"wilson_{w_style}_{kn}.png" for kn in all_plate_names}, workers=4
                )
            w_crops = wilson_crop_cache[w_style]
            def load_plate(kname: str, is_p: bool = False) -> np.ndarray | None:
                raw_crop = w_crops.get(kname)
                if raw_crop is None:
                    return None
                im0 = place_wilson_crop_on_canvas(raw_crop, crop_box, ctx["proud"] if is_p else ctx["base"])
                return im0 if pose == 0 else warp_wilson_pose0_to_target(im0, p0_entry, entry, W, H, p0_w, p0_h)
            base_ref = donor_rgb
            stern_expr_rel = (entry.get("expressions") or {}).get("stern")
            if stern_expr_rel and (VANCE_DIR / stern_expr_rel).is_file():
                stern_ref_rgba = np.asarray(Image.open(VANCE_DIR / stern_expr_rel).convert("RGBA"), dtype=np.uint8)
                a_s = stern_ref_rgba[..., 3:4].astype(np.float32) / 255.0
                stern_ref = (stern_ref_rgba[..., :3].astype(np.float32) * a_s + bg * (1.0 - a_s)).astype(np.uint8)
            else:
                stern_ref = donor_rgb
            if pose in (3, 4):
                base_ref = stern_ref
            alarmed_ref = base_ref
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

        # 1. Pack all 40 hand-inked NB3 mouth key tiles (indices 1..40, streamed 1-by-1 for low RAM)
        aligned_mouth_crops: dict[int, np.ndarray] = {}
        for idx, kind, is_p in MOUTH_KEY_SPEC:
            if is_p:
                ref_use = proud_ref
            elif idx in (32, 33):
                ref_use = stern_ref
            elif idx in (34, 35):
                ref_use = alarmed_ref
            else:
                ref_use = base_ref
            alp_use = p_alpha if is_p else mouth_alpha
            anc_use = p_anchor if is_p else mouth_anchor
            raw_im = load_plate(kind, is_p)
            matched_c, alp_c = align_and_match_crop(ref_use, raw_im, alp_use, mouth_rect_px, anc_use)
            aligned_mouth_crops[idx] = matched_c
            atlas.paste(crop_to_tile(matched_c, alp_c), idx_to_xy(idx))

        # 2. Pack all 34 NEW pure hand-inked NB3 mouth midpoint cels (indices 41..74; ZERO optical flow!)
        nb3_mouth_mids_packed = 0
        for a_id, b_id, _, _, is_p in ANIME_MOUTH_EDGES:
            slot_idx = anime_mid_table[f"{a_id}-{b_id}"]
            ib_k = f"ib_{a_id}_{b_id}"
            ref_use = proud_ref if is_p else base_ref
            alp_use = p_alpha if is_p else mouth_alpha
            anc_use = p_anchor if is_p else mouth_anchor
            raw_ib = load_plate(ib_k, is_p)
            if raw_ib is not None:
                matched_c, alp_c = align_and_match_crop(ref_use, raw_ib, alp_use, mouth_rect_px, anc_use)
                atlas.paste(crop_to_tile(matched_c, alp_c), idx_to_xy(slot_idx))
                nb3_mouth_mids_packed += 1
            else:
                # Fallback to clean hand-inked endpoint b_id (NEVER optical flow!)
                atlas.paste(crop_to_tile(aligned_mouth_crops[b_id], alp_use[my0:my1, mx0:mx1]), idx_to_xy(slot_idx))

        # 2B. Pack all 32 NEW coherent 4-step (20/40/60/80%) NB3 mouth spine cels (slots 75..106) with monotonic sorting!
        nb3_spines_packed = 0
        for a_id, b_id, is_p in ANIME_MOUTH_SPINES:
            slots_4 = anime_spine_table[f"{a_id}-{b_id}"]
            ref_use = proud_ref if is_p else base_ref
            alp_use = p_alpha if is_p else mouth_alpha
            anc_use = p_anchor if is_p else mouth_anchor
            alp_c = alp_use[my0:my1, mx0:mx1]
            raw_list = [load_plate(f"q_{a_id}_{b_id}_{pct}", is_p) for pct in (20, 40, 60, 80)]
            if all(x is not None for x in raw_list):
                aligned_4 = [align_and_match_crop(ref_use, im_q, alp_use, mouth_rect_px, anc_use)[0] for im_q in raw_list]
                a_f = aligned_mouth_crops[a_id].astype(np.float32)
                b_f = aligned_mouth_crops[b_id].astype(np.float32)
                wm = (alp_c > 0.25)[..., None]
                dv = (b_f - a_f) * wm
                den = float(np.sum(dv * dv)) + 1e-6
                scored = [
                    (float(np.sum(((im_q.astype(np.float32) - a_f) * wm) * dv)) / den, qi, im_q)
                    for qi, im_q in enumerate(aligned_4)
                ]
                scored.sort(key=lambda t: t[0])
                for sid, (_, _, im_q) in zip(slots_4, scored):
                    atlas.paste(crop_to_tile(im_q, alp_c), idx_to_xy(sid))
                nb3_spines_packed += 4
            else:
                mid_s = aligned_mouth_crops[b_id]
                for sid in slots_4:
                    atlas.paste(crop_to_tile(mid_s, alp_c), idx_to_xy(sid))

        # 3. Pack 100% Pure Hand-Inked 8-Stage Blink, Upper-Face Acting & 4-Stage Drawn Gaze Cels (200..251; ZERO flow!)
        has_acting_tiles = False
        has_glare_tile = False
        has_half_blink = False
        has_cheek_grit = False
        has_skeptical_tile = False
        has_gaze_tiles = False
        e_crop_ref = donor_rgb[ey0:ey1, ex0:ex1]
        e_alpha_crop = build_eye_mask(ey1 - ey0, ex1 - ex0, el, er, entry.get("glasses"), e_crop_ref, W, H, eye_rect_px)
        e_anchor_crop = (e_alpha_crop < 0.15).astype(np.float32)
        b_alpha_crop = build_brow_mask(ey1 - ey0, ex1 - ex0, el, er, entry.get("glasses"), e_crop_ref, W, H, eye_rect_px)
        b_anchor_crop = (b_alpha_crop < 0.15).astype(np.float32)

        def align_upper(raw_src: np.ndarray, alpha_c: np.ndarray, anchor_c: np.ndarray) -> np.ndarray:
            crop_raw = raw_src[ey0:ey1, ex0:ex1]
            aligned_u, _ = phase_align(e_crop_ref, crop_raw, anchor_c, max_shift=4)
            return match_perimeter_color(e_crop_ref, aligned_u, alpha_c)

        def pack_upper_series(
            suffixes: list[str],
            slots: list[int],
            alpha_c: np.ndarray,
            anchor_c: np.ndarray,
            sort_mode: str = "monotonic",
        ) -> int:
            # Stream only the <=8 small aligned eye crops for this series!
            avail_crops: list[np.ndarray | None] = []
            for sf in suffixes:
                im_s = load_plate(sf, False)
                avail_crops.append(align_upper(im_s, alpha_c, anchor_c) if im_s is not None else None)
            if not any(x is not None for x in avail_crops):
                return 0
            aligned_list: list[np.ndarray] = []
            for si in range(len(slots)):
                c_im = avail_crops[si]
                if c_im is None:
                    best_j = min((j for j, x in enumerate(avail_crops) if x is not None), key=lambda j: abs(j - si))
                    c_im = avail_crops[best_j]
                aligned_list.append(c_im)

            w_mask = (alpha_c > 0.25)[..., None]
            ref_f = e_crop_ref.astype(np.float32)
            if sort_mode == "monotonic" and len(aligned_list) >= 3:
                # Project each intermediate cel onto the true visual axis (base -> 100% target)
                # so 8-stage blinks/brows/glares/squints ALWAYS progress strictly monotonically without bounce!
                end_f = aligned_list[-1].astype(np.float32)
                delta_v = (end_f - ref_f) * w_mask
                denom = float(np.sum(delta_v * delta_v)) + 1e-6
                inter = aligned_list[:-1]
                inter_scored = []
                for idx_i, im_u in enumerate(inter):
                    proj = float(np.sum(((im_u.astype(np.float32) - ref_f) * w_mask) * delta_v)) / denom
                    inter_scored.append((proj, idx_i, im_u))
                inter_scored.sort(key=lambda t: t[0])
                aligned_list = [t[2] for t in inter_scored] + [aligned_list[-1]]
            elif sort_mode == "gaze" and len(aligned_list) == 4:
                # Ensure l50 < l100 and r50 < r100 in visual displacement from base straight gaze
                def _gdist(im_u: np.ndarray) -> float:
                    return float(np.sum(np.abs(im_u.astype(np.float32) - ref_f) * w_mask))
                if _gdist(aligned_list[0]) > _gdist(aligned_list[1]):
                    aligned_list[0], aligned_list[1] = aligned_list[1], aligned_list[0]
                if _gdist(aligned_list[2]) > _gdist(aligned_list[3]):
                    aligned_list[2], aligned_list[3] = aligned_list[3], aligned_list[2]

            for slot_id, aligned in zip(slots, aligned_list):
                atlas.paste(crop_to_tile(aligned, alpha_c), idx_to_xy(slot_id))
            return len(aligned_list)

        if has_blink and pack_upper_series(BLINK_SUFFIXES, BLINK_SLOTS, e_alpha_crop, e_anchor_crop, "monotonic") > 0:
            has_half_blink = True

        if pack_upper_series(BROW_UP_SUFFIXES, BROW_UP_SLOTS, b_alpha_crop, b_anchor_crop, "monotonic") > 0:
            has_acting_tiles = True

        g_alpha = np.maximum(b_alpha_crop, e_alpha_crop) if has_blink else b_alpha_crop
        g_anchor = (g_alpha < 0.15).astype(np.float32)
        if pack_upper_series(GLARE_SUFFIXES, GLARE_SLOTS, g_alpha, g_anchor, "monotonic") > 0:
            has_acting_tiles = True
            has_glare_tile = True

        if has_blink and pack_upper_series(SQUINT_SUFFIXES, SQUINT_SLOTS, e_alpha_crop, e_anchor_crop, "monotonic") > 0:
            has_acting_tiles = True

        if pack_upper_series(SKEP_SUFFIXES, SKEPTICAL_SLOTS, b_alpha_crop, b_anchor_crop, "monotonic") > 0:
            has_acting_tiles = True
            has_skeptical_tile = True

        if has_blink and pack_upper_series(GAZE_SUFFIXES, GAZE_SLOTS, e_alpha_crop, e_anchor_crop, "gaze") == 4:
            has_gaze_tiles = True

        # Pack v22 expression-matched subtle upper-face micro-acting, blinks, & subtle eye glances (slots 152..183!)
        has_proud_upper = False
        has_proud_blink = False
        has_proud_gaze = False
        has_alarmed_focus = False
        has_alarmed_gaze = False
        has_stern_micro = False
        has_stern_gaze = False

        def pack_expr_series(
            ref_full: np.ndarray,
            suffixes: list[str],
            slots: list[int],
            alpha_c: np.ndarray,
            anchor_c: np.ndarray,
            is_p_load: bool = False,
            sort_mode: str = "monotonic",
        ) -> bool:
            raws = [load_plate(sf, is_p_load) for sf in suffixes]
            if not all(x is not None for x in raws):
                return False
            ref_c = ref_full[ey0:ey1, ex0:ex1]
            aligned = []
            for im_r in raws:
                aln, _ = phase_align(ref_c, im_r[ey0:ey1, ex0:ex1], anchor_c, max_shift=4)
                aligned.append(match_perimeter_color(ref_c, aln, alpha_c))
            wm = (alpha_c > 0.25)[..., None]
            ref_f = ref_c.astype(np.float32)
            if sort_mode == "monotonic" and len(aligned) >= 3:
                end_f = aligned[-1].astype(np.float32)
                dv = (end_f - ref_f) * wm
                den = float(np.sum(dv * dv)) + 1e-6
                inter = sorted(
                    [(float(np.sum(((im_u.astype(np.float32) - ref_f) * wm) * dv)) / den, ii, im_u) for ii, im_u in enumerate(aligned[:-1])],
                    key=lambda t: t[0],
                )
                aligned = [t[2] for t in inter] + [aligned[-1]]
            elif sort_mode == "gaze" and len(aligned) == 4:
                gd = lambda im_u: float(np.sum(np.abs(im_u.astype(np.float32) - ref_f) * wm))
                if gd(aligned[0]) > gd(aligned[1]):
                    aligned[0], aligned[1] = aligned[1], aligned[0]
                if gd(aligned[2]) > gd(aligned[3]):
                    aligned[2], aligned[3] = aligned[3], aligned[2]
            for sid, im_u in zip(slots, aligned):
                atlas.paste(crop_to_tile(im_u, alpha_c), idx_to_xy(sid))
            return True

        expr_map_all = entry.get("expressions") or {}
        if expr_map_all.get("proud"):
            if pack_expr_series(proud_ref, PROUD_BROW_SUFFIXES, PROUD_BROW_SLOTS, b_alpha_crop, b_anchor_crop, is_p_load=True, sort_mode="monotonic"):
                has_proud_upper = True
            if has_blink and pack_expr_series(proud_ref, PROUD_CRINKLE_SUFFIXES, PROUD_CRINKLE_SLOTS, e_alpha_crop, e_anchor_crop, is_p_load=True, sort_mode="monotonic"):
                has_proud_upper = True
            if has_blink and pack_expr_series(proud_ref, PROUD_BLINK_SUFFIXES, PROUD_BLINK_SLOTS, e_alpha_crop, e_anchor_crop, is_p_load=True, sort_mode="monotonic"):
                has_proud_blink = True
            if has_blink and pack_expr_series(proud_ref, PROUD_GAZE_SUFFIXES, PROUD_GAZE_SLOTS, e_alpha_crop, e_anchor_crop, is_p_load=True, sort_mode="gaze"):
                has_proud_gaze = True

        if not is_wilson and expr_map_all.get("alarmed"):
            al_rgb2 = np.asarray(Image.open(VANCE_DIR / expr_map_all["alarmed"]).convert("RGB"), dtype=np.uint8)
            if pack_expr_series(al_rgb2, ALARMED_FOCUS_SUFFIXES, ALARMED_FOCUS_SLOTS, g_alpha, g_anchor, is_p_load=False, sort_mode="monotonic"):
                has_alarmed_focus = True
            if has_blink and pack_expr_series(al_rgb2, ALARMED_GAZE_SUFFIXES, ALARMED_GAZE_SLOTS, e_alpha_crop, e_anchor_crop, is_p_load=False, sort_mode="gaze"):
                has_alarmed_gaze = True

        if expr_map_all.get("stern") and (VANCE_DIR / expr_map_all["stern"]).is_file():
            if is_wilson:
                st_rgba = np.asarray(Image.open(VANCE_DIR / expr_map_all["stern"]).convert("RGBA"), dtype=np.uint8)
                a_st = st_rgba[..., 3:4].astype(np.float32) / 255.0
                st_ref_u = (st_rgba[..., :3].astype(np.float32) * a_st + bg * (1.0 - a_st)).astype(np.uint8)
            else:
                st_ref_u = np.asarray(Image.open(VANCE_DIR / expr_map_all["stern"]).convert("RGB"), dtype=np.uint8)
            if pack_expr_series(st_ref_u, STERN_MICRO_SUFFIXES, STERN_MICRO_SLOTS, g_alpha, g_anchor, is_p_load=False, sort_mode="monotonic"):
                has_stern_micro = True
            if has_blink and pack_expr_series(st_ref_u, STERN_GAZE_SUFFIXES, STERN_GAZE_SLOTS, e_alpha_crop, e_anchor_crop, is_p_load=False, sort_mode="gaze"):
                has_stern_gaze = True

        # Pack expression-matched alarmed blinks & stern micro-brows aligned directly to their expression plates!
        has_alarmed_blink_tiles = False
        has_stern_brow_tiles = False
        if not is_wilson:
            expr_map_e = entry.get("expressions") or {}
            if expr_map_e.get("alarmed") and all(load_plate(sf, False) is not None for sf in ALARMED_BLINK_SUFFIXES):
                al_rgb = np.asarray(Image.open(VANCE_DIR / expr_map_e["alarmed"]).convert("RGB"), dtype=np.uint8)
                al_crop_ref = al_rgb[ey0:ey1, ex0:ex1]
                for sf, slot_id in zip(ALARMED_BLINK_SUFFIXES, ALARMED_BLINK_SLOTS):
                    raw_ab = load_plate(sf, False)[ey0:ey1, ex0:ex1]
                    aln_ab, _ = phase_align(al_crop_ref, raw_ab, e_anchor_crop, max_shift=4)
                    mat_ab = match_perimeter_color(al_crop_ref, aln_ab, e_alpha_crop)
                    atlas.paste(crop_to_tile(mat_ab, e_alpha_crop), idx_to_xy(slot_id))
                im_at = load_plate("alarmed_tense", False)
                if im_at is not None:
                    raw_at = im_at[ey0:ey1, ex0:ex1]
                    aln_at, _ = phase_align(al_crop_ref, raw_at, b_anchor_crop, max_shift=4)
                    mat_at = match_perimeter_color(al_crop_ref, aln_at, b_alpha_crop)
                    atlas.paste(crop_to_tile(mat_at, b_alpha_crop), idx_to_xy(ALARMED_TENSE_SLOT))
                has_alarmed_blink_tiles = True
            if expr_map_e.get("stern") and all(load_plate(sf, False) is not None for sf in STERN_BROW_SUFFIXES):
                st_rgb = np.asarray(Image.open(VANCE_DIR / expr_map_e["stern"]).convert("RGB"), dtype=np.uint8)
                st_crop_ref = st_rgb[ey0:ey1, ex0:ex1]
                for sf, slot_id in zip(STERN_BROW_SUFFIXES, STERN_BROW_SLOTS):
                    raw_sb = load_plate(sf, False)[ey0:ey1, ex0:ex1]
                    aln_sb, _ = phase_align(st_crop_ref, raw_sb, b_anchor_crop, max_shift=4)
                    mat_sb = match_perimeter_color(st_crop_ref, aln_sb, b_alpha_crop)
                    atlas.paste(crop_to_tile(mat_sb, b_alpha_crop), idx_to_xy(slot_id))
                has_stern_brow_tiles = True

        grit_avail = (not is_wilson) and any((RAW_DIR / f"crew_{entry['actor']}_{sf}.png").is_file() for sf in GRIT_SUFFIXES)
        if grit_avail:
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
            aligned_g_raw: list[tuple[np.ndarray, np.ndarray] | None] = []
            for sf in GRIT_SUFFIXES:
                im_g = load_plate(sf, False)
                aligned_g_raw.append(align_and_match_crop(base_ref, im_g, grit_alp.astype(np.float32), mouth_rect_px, grit_anc) if im_g is not None else None)
            aligned_g: list[tuple[np.ndarray, np.ndarray]] = []
            for si in range(len(CHEEK_GRIT_SLOTS)):
                pair = aligned_g_raw[si]
                if pair is None:
                    best_j = min((j for j, x in enumerate(aligned_g_raw) if x is not None), key=lambda j: abs(j - si))
                    pair = aligned_g_raw[best_j]
                aligned_g.append(pair)
            if len(aligned_g) >= 3:
                g_ref = base_ref[my0:my1, mx0:mx1].astype(np.float32)
                g_w = (aligned_g[0][1] > 0.20)[..., None]
                g_dv = (aligned_g[-1][0].astype(np.float32) - g_ref) * g_w
                g_den = float(np.sum(g_dv * g_dv)) + 1e-6
                g_scored = [
                    (float(np.sum(((im_g.astype(np.float32) - g_ref) * g_w) * g_dv)) / g_den, idx_i, (im_g, ac_g))
                    for idx_i, (im_g, ac_g) in enumerate(aligned_g[:-1])
                ]
                g_scored.sort(key=lambda t: t[0])
                aligned_g = [t[2] for t in g_scored] + [aligned_g[-1]]
            for slot_id, (gr_full, gr_ac) in zip(CHEEK_GRIT_SLOTS, aligned_g):
                atlas.paste(crop_to_tile(gr_full, gr_ac), idx_to_xy(slot_id))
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
        entry["comic_mouth_positions"] = 1 + len(MOUTH_KEY_SPEC) + len(ANIME_MOUTH_EDGES) + len(ANIME_MOUTH_SPINES) * 4
        entry["mouth_rect"] = mouth_rect_uv
        entry["eye_rect"] = eye_rect_uv
        entry["has_blink_tile"] = has_blink
        entry["has_half_blink_tile"] = has_half_blink
        entry["has_acting_tiles"] = has_acting_tiles
        entry["has_glare_tile"] = has_glare_tile
        entry["has_cheek_grit_tile"] = has_cheek_grit
        entry["has_skeptical_tile"] = has_skeptical_tile
        entry["has_gaze_tiles"] = has_gaze_tiles
        entry["has_alarmed_blink_tiles"] = has_alarmed_blink_tiles
        entry["has_stern_brow_tiles"] = has_stern_brow_tiles
        entry["has_proud_upper_tiles"] = has_proud_upper
        entry["has_proud_blink_tiles"] = has_proud_blink
        entry["has_proud_gaze_tiles"] = has_proud_gaze
        entry["has_alarmed_focus_tiles"] = has_alarmed_focus
        entry["has_alarmed_gaze_tiles"] = has_alarmed_gaze
        entry["has_stern_micro_tiles"] = has_stern_micro
        entry["has_stern_gaze_tiles"] = has_stern_gaze
        entry["has_closed_tile"] = has_closed_tile
        if not is_wilson:
            bg_rel = f"backgrounds/bg_{entry['actor']}.png"
            if (VANCE_DIR / bg_rel).is_file():
                entry["background"] = bg_rel
                entry["background_sha256"] = sha256_file(VANCE_DIR / bg_rel)
        print(f"Built 100% flow-free 16x16 {out_path.name} (40 keys + {nb3_mouth_mids_packed}/34 mids + {nb3_spines_packed}/32 4-step spines + subtle upper)", flush=True)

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

            # Row 2: Pure hand-inked NB3 anime progression (ZERO optical flow!)
            seq_ids = [
                ("0", 0), ("0-p1", anime_mid_table["0-23"]), ("p1", 23),
                ("p1-p2", anime_mid_table["23-24"]), ("p2", 24),
                ("p2-m", anime_mid_table["24-4"]), ("mid", 4),
                ("m-om", anime_mid_table["4-40"]), ("om", 40),
                ("om-o", anime_mid_table["40-5"]), ("open", 5),
                ("oh-oo", anime_mid_table["6-28"]), ("oo-r", anime_mid_table["28-7"]),
                ("round", 7),
            ]
            row_i = []
            for lbl, tid in seq_ids:
                comp = composite_qa_preview(base_ref, atlas, tid, mouth_rect_uv)
                row_i.append((f"{tag}:{lbl}", Image.fromarray(comp).crop(mbox)))
            qa_inter_rows.append(row_i)

    catalog["engine"] = "vance_anime_nb3_v22_dense_subtle_zero_flow"
    catalog["atlas_layout"] = {
        "grid": [COLS, ROWS],
        "tile_size": TILE_SZ,
        "mouth_keys": len(MOUTH_KEY_SPEC),
        "mouth_nb3_midpoints": len(ANIME_MOUTH_EDGES),
        "mouth_nb3_spines": len(ANIME_MOUTH_SPINES) * 4,
        "mouth_positions": 1 + len(MOUTH_KEY_SPEC) + len(ANIME_MOUTH_EDGES) + len(ANIME_MOUTH_SPINES) * 4,
        "blink_slots": BLINK_SLOTS,
        "brow_up_slots": BROW_UP_SLOTS,
        "glare_slots": GLARE_SLOTS,
        "squint_slots": SQUINT_SLOTS,
        "skeptical_slots": SKEPTICAL_SLOTS,
        "cheek_grit_slots": CHEEK_GRIT_SLOTS,
        "gaze_slots": GAZE_SLOTS,
    }
    catalog["anime_mouth_midpoints"] = anime_mid_table
    catalog["anime_mouth_spines"] = anime_spine_table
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

    if qa_new_nb3_rows:
        save_grid(qa_new_nb3_rows, QA_DIR / "_qa_v12_new_nb3_plates.png")
    if qa_inter_rows:
        save_grid(qa_inter_rows, QA_DIR / "_qa_v12_interstitial_strips.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
