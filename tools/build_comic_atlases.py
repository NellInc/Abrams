#!/usr/bin/env python3
"""Pack complete 11-viseme + blink hand-inked Nano Banana 3 comic sprites into per-portrait GPU atlases.

Layout (4 cols x 3 rows = 12 tiles of 512x512 -> 2048x1536 premultiplied-ready RGBA):
  Row 0 (Core closed/narrow/mid):
    (0,0) idx=1  mbp          (M/B/P bilabial seal; also crisp closed mouth for painted-open poses)
    (1,0) idx=2  fv           (F/V upper comic teeth on lower lip)
    (2,0) idx=3  ee           (EE/IH/S/Z/T/D wide parting)
    (3,0) idx=4  mid          (EH/AE/UH/ER relaxed mid-open)
  Row 1 (Open/rounded/lingual):
    (0,1) idx=5  open         (AA/AO/AW/AY wide open vowel)
    (1,1) idx=6  oh           (OH/OW tall rounded oval)
    (2,1) idx=7  round        (OO/UW/W/R tight pursed round)
    (3,1) idx=8  th_l         (TH/L tongue tip behind upper teeth)
  Row 2 (Proud smiling speech + eyes blink):
    (0,2) idx=9  proud_ee     (smiling narrow EE/S/T)
    (1,2) idx=10 proud_open   (smiling wide open AA/AH)
    (2,2) idx=11 proud_round  (smiling rounded OH/OO/W)
    (3,2) idx=12 eyes_blink   (hand-inked closed eyelids; behind Wilson's spectacles)
"""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = Path(__file__).resolve().parents[1]
VANCE_DIR = ROOT / "local-art/pc-vance-v1"
RAW_DIR = VANCE_DIR / "comic_visemes_raw"
ATLAS_DIR = VANCE_DIR / "atlases"
CATALOG_PATH = VANCE_DIR / "catalog.json"
QA_DIR = Path("/Users/nellwatson/.gemini/antigravity/brain/80e44c29-b18f-4046-ae84-eac83bc26923/scratch/comic_qa_v2")

TILE_SZ = 512
COLS = 6
ROWS = 5
ATLAS_W = TILE_SZ * COLS
ATLAS_H = TILE_SZ * ROWS

# (kind_name, col, row, is_proud_ref)
# 22 hand-inked mouth viseme tiles (idx 1..22, col = (idx-1)%6, row = (idx-1)//6)
# + 7 upper-face / acting / blink tiles on row 3 cols 4..5 and row 4 cols 0..4
MOUTH_TILE_SPEC = [
    ("mbp", 0, 0, False),
    ("fv", 1, 0, False),
    ("ee", 2, 0, False),
    ("mid", 3, 0, False),
    ("open", 4, 0, False),
    ("oh", 5, 0, False),
    ("round", 0, 1, False),
    ("th_l", 1, 1, False),
    ("proud_ee", 2, 1, True),
    ("proud_open", 3, 1, True),
    ("proud_round", 4, 1, True),
    ("sh_ch", 5, 1, False),
    ("wide_aa", 0, 2, False),
    ("ae_smile", 1, 2, False),
    ("k_g_n", 2, 2, False),
    ("proud_mid", 3, 2, True),
    ("proud_mbp", 4, 2, True),
    ("proud_fv", 5, 2, True),
    ("proud_th_l", 0, 3, True),
    ("grit_ee", 1, 3, False),
    ("alarmed_aa", 2, 3, False),
    ("tight_oo", 3, 3, False),
]
HALF_BLINK_COL, HALF_BLINK_ROW = 4, 3
SKEPTICAL_COL, SKEPTICAL_ROW = 5, 3
BROW_UP_COL, BROW_UP_ROW = 0, 4
SQUINT_COL, SQUINT_ROW = 1, 4
GLARE_COL, GLARE_ROW = 2, 4
BLINK_COL, BLINK_ROW = 3, 4
CHEEK_GRIT_COL, CHEEK_GRIT_ROW = 4, 4


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def phase_align(ref_rgb: np.ndarray, mov_rgb: np.ndarray, mask: np.ndarray, max_shift: int = 12) -> tuple[np.ndarray, tuple[float, float]]:
    ref_g = (0.299 * ref_rgb[..., 0] + 0.587 * ref_rgb[..., 1] + 0.114 * ref_rgb[..., 2]).astype(np.float32)
    mov_g = (0.299 * mov_rgb[..., 0] + 0.587 * mov_rgb[..., 1] + 0.114 * mov_rgb[..., 2]).astype(np.float32)
    w = mask.astype(np.float32)
    if w.sum() < 200:
        return mov_rgb, (0.0, 0.0)
    ref_m = (ref_g - (ref_g * w).sum() / w.sum()) * w
    mov_m = (mov_g - (mov_g * w).sum() / w.sum()) * w
    r2 = ref_m[::2, ::2]
    m2 = mov_m[::2, ::2]
    best_score = -1e18
    best_dy, best_dx = 0, 0
    rad = max_shift // 2
    H2, W2 = r2.shape
    for dy in range(-rad, rad + 1):
        for dx in range(-rad, rad + 1):
            y0r, y1r = max(0, dy), min(H2, H2 + dy)
            x0r, x1r = max(0, dx), min(W2, W2 + dx)
            y0m, y1m = max(0, -dy), min(H2, H2 - dy)
            x0m, x1m = max(0, -dx), min(W2, W2 - dx)
            sc = float((r2[y0r:y1r, x0r:x1r] * m2[y0m:y1m, x0m:x1m]).sum())
            if sc > best_score:
                best_score = sc
                best_dy, best_dx = dy * 2, dx * 2
    H, W = ref_m.shape
    best_score = -1e18
    f_dy, f_dx = best_dy, best_dx
    for dy in range(best_dy - 2, best_dy + 3):
        for dx in range(best_dx - 2, best_dx + 3):
            y0r, y1r = max(0, dy), min(H, H + dy)
            x0r, x1r = max(0, dx), min(W, W + dx)
            y0m, y1m = max(0, -dy), min(H, H - dy)
            x0m, x1m = max(0, -dx), min(W, W - dx)
            sc = float((ref_m[y0r:y1r, x0r:x1r] * mov_m[y0m:y1m, x0m:x1m]).sum())
            if sc > best_score:
                best_score = sc
                f_dy, f_dx = dy, dx
    if f_dy == 0 and f_dx == 0:
        return mov_rgb, (0.0, 0.0)
    shifted = np.empty_like(mov_rgb)
    for c in range(3):
        shifted[..., c] = ndimage.shift(mov_rgb[..., c], shift=(f_dy, f_dx), order=1, mode="nearest")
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
    """Clean forehead & eyebrow mask covering old+raised eyebrows cleanly down to spectacle rims."""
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
        # Preserve crisp dark black spectacles/aviator top rim pixels cleanly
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


def make_tile(ref_rgb: np.ndarray, raw_rgb: np.ndarray, alpha_full: np.ndarray,
              rect_px: tuple[int, int, int, int], anchor_mask: np.ndarray) -> Image.Image:
    x0, y0, x1, y1 = rect_px
    ref_crop = ref_rgb[y0:y1, x0:x1]
    raw_crop = raw_rgb[y0:y1, x0:x1]
    anc_crop = anchor_mask[y0:y1, x0:x1]
    alp_crop = alpha_full[y0:y1, x0:x1]

    aligned, _ = phase_align(ref_crop, raw_crop, anc_crop, max_shift=10)
    matched = match_perimeter_color(ref_crop, aligned, alp_crop)

    rgba = np.zeros((ref_crop.shape[0], ref_crop.shape[1], 4), dtype=np.uint8)
    rgba[..., :3] = matched
    rgba[..., 3] = np.round(alp_crop * 255.0).astype(np.uint8)
    im = Image.fromarray(rgba, mode="RGBA")
    if im.size != (TILE_SZ, TILE_SZ):
        im = im.resize((TILE_SZ, TILE_SZ), Image.LANCZOS)
    return im


def place_wilson_crop_on_canvas(crop_rgb: np.ndarray, crop_box: list[int],
                                orig_rgba: np.ndarray) -> np.ndarray:
    bg = np.full((orig_rgba.shape[0], orig_rgba.shape[1], 3), 152, dtype=np.float32)
    a = orig_rgba[..., 3:4].astype(np.float32) / 255.0
    base_rgb = (orig_rgba[..., :3].astype(np.float32) * a + bg * (1.0 - a)).astype(np.uint8)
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


def composite_qa_preview(base_rgb: np.ndarray, atlas_im: Image.Image, tile_col: int, tile_row: int,
                         rect_uv: list[float]) -> np.ndarray:
    H, W = base_rgb.shape[:2]
    x0 = int(round(rect_uv[0] * W))
    y0 = int(round(rect_uv[1] * H))
    rw = max(1, int(round(rect_uv[2] * W)))
    rh = max(1, int(round(rect_uv[3] * H)))
    tile = atlas_im.crop((tile_col * TILE_SZ, tile_row * TILE_SZ, (tile_col + 1) * TILE_SZ, (tile_row + 1) * TILE_SZ))
    tile = tile.resize((rw, rh), Image.LANCZOS)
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

    # Pre-embed all Wilson Pose 0 crops onto full canvases
    wilson_p0_full: dict[str, dict[str, np.ndarray]] = {}
    for w_style in ("classic", "ega"):
        p0_key = f"wilson:{w_style}:0"
        p0_entry = portraits[p0_key]
        p0_rgba = np.asarray(Image.open(ROOT / p0_entry["source_file"]).convert("RGBA"), dtype=np.uint8)
        p0_proud_rgba = np.asarray(Image.open(VANCE_DIR / p0_entry["expressions"]["proud"]).convert("RGBA"), dtype=np.uint8)
        crop_box = wilson_crops[f"wilson_{w_style}"]["base"]["box"]
        d = {}
        for kind, _, _, is_p in MOUTH_TILE_SPEC:
            raw_crop = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_{kind}.png").convert("RGB"), dtype=np.uint8)
            d[kind] = place_wilson_crop_on_canvas(raw_crop, crop_box, p0_proud_rgba if is_p else p0_rgba)
        raw_blink = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_blink.png").convert("RGB"), dtype=np.uint8)
        d["blink"] = place_wilson_crop_on_canvas(raw_blink, crop_box, p0_rgba)
        raw_hb = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_half_blink.png").convert("RGB"), dtype=np.uint8)
        d["half_blink"] = place_wilson_crop_on_canvas(raw_hb, crop_box, p0_rgba)
        raw_brow = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_brow_up.png").convert("RGB"), dtype=np.uint8)
        d["brow_up"] = place_wilson_crop_on_canvas(raw_brow, crop_box, p0_rgba)
        raw_squint = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_squint.png").convert("RGB"), dtype=np.uint8)
        d["squint"] = place_wilson_crop_on_canvas(raw_squint, crop_box, p0_rgba)
        raw_glare = np.asarray(Image.open(RAW_DIR / f"wilson_{w_style}_glare.png").convert("RGB"), dtype=np.uint8)
        d["glare"] = place_wilson_crop_on_canvas(raw_glare, crop_box, p0_rgba)
        skep_p = RAW_DIR / f"wilson_{w_style}_skeptical_brow.png"
        d["skeptical_brow"] = place_wilson_crop_on_canvas(np.asarray(Image.open(skep_p).convert("RGB"), dtype=np.uint8), crop_box, p0_rgba) if skep_p.is_file() else None
        wilson_p0_full[w_style] = d

    qa_crew_rows = []
    qa_wilson_rows = []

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
            for kind, _, _, _ in MOUTH_TILE_SPEC:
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
            for kind, _, _, _ in MOUTH_TILE_SPEC:
                raw_imgs[kind] = p0_imgs[kind] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs[kind], p0_entry, entry, W, H, p0_w, p0_h)
            raw_blink = p0_imgs["blink"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["blink"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_hb = p0_imgs["half_blink"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["half_blink"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_brow = p0_imgs["brow_up"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["brow_up"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_squint = p0_imgs["squint"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["squint"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_glare = p0_imgs["glare"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["glare"], p0_entry, entry, W, H, p0_w, p0_h)
            raw_skep = (p0_imgs["skeptical_brow"] if pose == 0 else warp_wilson_pose0_to_target(p0_imgs["skeptical_brow"], p0_entry, entry, W, H, p0_w, p0_h)) if p0_imgs.get("skeptical_brow") is not None else None
            raw_grit = None
            base_ref = donor_rgb
            if pose == 0:
                proud_ref_rgba = np.asarray(Image.open(VANCE_DIR / entry["expressions"]["proud"]).convert("RGBA"), dtype=np.uint8)
                a_p = proud_ref_rgba[..., 3:4].astype(np.float32) / 255.0
                proud_ref = (proud_ref_rgba[..., :3].astype(np.float32) * a_p + bg * (1.0 - a_p)).astype(np.uint8)
            else:
                proud_ref = donor_rgb
            has_blink = True
            has_closed_tile = pose in (1, 5)

        atlas = Image.new("RGBA", (ATLAS_W, ATLAS_H), (0, 0, 0, 0))
        for kind, col, row, is_p in MOUTH_TILE_SPEC:
            ref_use = proud_ref if is_p else base_ref
            alp_use = p_alpha if is_p else mouth_alpha
            anc_use = p_anchor if is_p else mouth_anchor
            tile = make_tile(ref_use, raw_imgs[kind], alp_use, mouth_rect_px, anc_use)
            atlas.paste(tile, (col * TILE_SZ, row * TILE_SZ))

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

        def pack_upper_tile(raw_src: np.ndarray, alpha_c: np.ndarray, anchor_c: np.ndarray) -> Image.Image:
            crop_raw = raw_src[ey0:ey1, ex0:ex1]
            aligned_u, _ = phase_align(e_crop_ref, crop_raw, anchor_c, max_shift=8)
            matched_u = match_perimeter_color(e_crop_ref, aligned_u, alpha_c)
            u_rgba = np.zeros((e_crop_ref.shape[0], e_crop_ref.shape[1], 4), dtype=np.uint8)
            u_rgba[..., :3] = matched_u
            u_rgba[..., 3] = np.round(alpha_c * 255.0).astype(np.uint8)
            return Image.fromarray(u_rgba, mode="RGBA").resize((TILE_SZ, TILE_SZ), Image.LANCZOS)

        if has_blink and raw_blink is not None:
            atlas.paste(pack_upper_tile(raw_blink, e_alpha_crop, e_anchor_crop), (BLINK_COL * TILE_SZ, BLINK_ROW * TILE_SZ))
        if has_blink and raw_hb is not None:
            atlas.paste(pack_upper_tile(raw_hb, e_alpha_crop, e_anchor_crop), (HALF_BLINK_COL * TILE_SZ, HALF_BLINK_ROW * TILE_SZ))
            has_half_blink = True
        if raw_brow is not None:
            atlas.paste(pack_upper_tile(raw_brow, b_alpha_crop, b_anchor_crop), (BROW_UP_COL * TILE_SZ, BROW_UP_ROW * TILE_SZ))
            has_acting_tiles = True
        if raw_skep is not None:
            atlas.paste(pack_upper_tile(raw_skep, b_alpha_crop, b_anchor_crop), (SKEPTICAL_COL * TILE_SZ, SKEPTICAL_ROW * TILE_SZ))
            has_acting_tiles = True
            has_skeptical_tile = True
        if raw_squint is not None:
            atlas.paste(pack_upper_tile(raw_squint, e_alpha_crop, e_anchor_crop), (SQUINT_COL * TILE_SZ, SQUINT_ROW * TILE_SZ))
            has_acting_tiles = True
        if raw_glare is not None:
            g_alpha = np.maximum(b_alpha_crop, e_alpha_crop) if has_blink else b_alpha_crop
            g_anchor = (g_alpha < 0.15).astype(np.float32)
            atlas.paste(pack_upper_tile(raw_glare, g_alpha, g_anchor), (GLARE_COL * TILE_SZ, GLARE_ROW * TILE_SZ))
            has_acting_tiles = True
            has_glare_tile = True
        if raw_grit is not None:
            # Commander cheek_grit packed in mouth_rect UV space (strictly below sunglasses, cheeks + nose bridge!)
            yy_g, xx_g = np.mgrid[0:H, 0:W].astype(np.float32)
            gl_b = entry["glasses"]["l"][1] + entry["glasses"]["l"][3]
            gr_b = entry["glasses"]["r"][1] + entry["glasses"]["r"][3]
            glass_bot = max(gl_b, gr_b) * H
            g_rx = lwh * 2.15
            g_ry = lwh * 0.95
            g_cy = glass_bot + g_ry * 0.72
            gr_r = np.sqrt(((xx_g - lcx) / max(g_rx, 8.0)) ** 2 + ((yy_g - g_cy) / max(g_ry, 8.0)) ** 2)
            grit_alp = (1.0 - smoothstep(0.60, 1.0, gr_r)) * smoothstep(glass_bot - 4.0, glass_bot + 10.0, yy_g) * face_active
            grit_alp *= (1.0 - smoothstep(lcy - lwh * 0.25, lcy + lwh * 0.05, yy_g))  # stay above lips/mouth!
            grit_anc = ((grit_alp < 0.15) & (face_active > 0.35)).astype(np.float32)
            t_grit = make_tile(base_ref, raw_grit, grit_alp.astype(np.float32), mouth_rect_px, grit_anc)
            atlas.paste(t_grit, (CHEEK_GRIT_COL * TILE_SZ, CHEEK_GRIT_ROW * TILE_SZ))
            has_cheek_grit = True

        safe_key = key.replace(":", "_")
        out_path = ATLAS_DIR / f"{safe_key}_comic_atlas.png"
        atlas.save(out_path, compress_level=6)
        entry["comic_atlas"] = f"atlases/{safe_key}_comic_atlas.png"
        entry["comic_atlas_sha256"] = sha256_file(out_path)
        entry["comic_atlas_grid"] = [COLS, ROWS]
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
        print(f"Built 6x5 {out_path.name} (22 visemes + hb={has_half_blink} + skep={has_skeptical_tile} + grit={has_cheek_grit} + act={has_acting_tiles})")

        if not is_wilson:
            row = [
                (f"{actor} grit_ee", composite_qa_preview(base_ref, atlas, 1, 3, mouth_rect_uv)),
                (f"{actor} alarm_aa", composite_qa_preview(base_ref, atlas, 2, 3, mouth_rect_uv)),
                (f"{actor} tight_oo", composite_qa_preview(base_ref, atlas, 3, 3, mouth_rect_uv)),
                (f"{actor} wide_aa", composite_qa_preview(base_ref, atlas, 0, 2, mouth_rect_uv)),
                (f"{actor} half_bl", composite_qa_preview(base_ref, atlas, HALF_BLINK_COL, HALF_BLINK_ROW, eye_rect_uv) if has_half_blink else (composite_qa_preview(base_ref, atlas, CHEEK_GRIT_COL, CHEEK_GRIT_ROW, mouth_rect_uv) if has_cheek_grit else base_ref)),
            ]
            qa_crew_rows.append(row)
        elif int(key.split(":")[2]) == 0:
            row = [
                (f"{key} grit_ee", composite_qa_preview(base_ref, atlas, 1, 3, mouth_rect_uv)),
                (f"{key} alarm_aa", composite_qa_preview(base_ref, atlas, 2, 3, mouth_rect_uv)),
                (f"{key} tight_oo", composite_qa_preview(base_ref, atlas, 3, 3, mouth_rect_uv)),
                (f"{key} skep_br", composite_qa_preview(base_ref, atlas, SKEPTICAL_COL, SKEPTICAL_ROW, eye_rect_uv)),
                (f"{key} half_bl", composite_qa_preview(base_ref, atlas, HALF_BLINK_COL, HALF_BLINK_ROW, eye_rect_uv)),
            ]
            qa_wilson_rows.append((row, wilson_crops[f"wilson_{key.split(':')[1]}"]["base"]["box"]))

    catalog["engine"] = "vance_comic_nb3_v11_30tile_emotion"
    CATALOG_PATH.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n")

    cell = 240
    sheet_c = Image.new("RGB", (cell * 5, cell * len(qa_crew_rows)), (16, 18, 20))
    dc = ImageDraw.Draw(sheet_c)
    for r_i, row in enumerate(qa_crew_rows):
        for c_i, (lbl, rgb) in enumerate(row):
            im = Image.fromarray(rgb).resize((cell, cell), Image.LANCZOS)
            sheet_c.paste(im, (c_i * cell, r_i * cell))
            dc.rectangle((c_i * cell, r_i * cell, c_i * cell + 145, r_i * cell + 16), fill=(15, 15, 18))
            dc.text((c_i * cell + 4, r_i * cell + 2), lbl, fill=(255, 255, 255))
    sheet_c.save(QA_DIR / "_qa_v11_new_crew.png")

    wcell = 260
    sheet_w = Image.new("RGB", (wcell * 5, wcell * len(qa_wilson_rows)), (16, 18, 20))
    dw = ImageDraw.Draw(sheet_w)
    for r_i, (row, box) in enumerate(qa_wilson_rows):
        x0, y0, x1, y1 = box
        for c_i, (lbl, rgb) in enumerate(row):
            im = Image.fromarray(rgb).crop((x0, y0, x1, y1)).resize((wcell, wcell), Image.LANCZOS)
            sheet_w.paste(im, (c_i * wcell, r_i * wcell))
            dw.rectangle((c_i * wcell, r_i * wcell, c_i * wcell + 155, r_i * wcell + 16), fill=(15, 15, 18))
            dw.text((c_i * wcell + 4, r_i * wcell + 2), lbl, fill=(255, 255, 255))
    sheet_w.save(QA_DIR / "_qa_v11_new_wilson.png")
    print(f"Saved 5-column v11 QA sheets to {QA_DIR}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
