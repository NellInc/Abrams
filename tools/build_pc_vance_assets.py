#!/usr/bin/env python3
"""Build local VANCE v26.3 portrait maps, Apple Vision landmarks, and speech timings.

All outputs live under ``local-art/pc-vance-v1/`` (gitignored local-only art
derived from local remastered portraits and installed crew WAVs). No original
PC/Genesis bytes are modified or exported into the source repository.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import subprocess
import sys
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.source_guard import inside_source

import numpy as np
from PIL import Image
from scipy import ndimage

AI_GUARDIAN_ATLAS_DIR = Path(
    "/Users/nellwatson/Documents/GitHub/AI Guardian/Contents/Resources/autorun/game/images/chars/_derived/nb3_3d_v2"
)

PORTRAIT_SPECS = [
    # Four crew popup portraits (1254x1254 RGB on royal-blue backdrop)
    {
        "key": "crew:commander",
        "actor": "commander",
        "role": "crew",
        "path": "local-art/genesis/remastered/crew-v1/commander-v1.png",
        "bg_mode": "blue_chroma",
        "glasses_mode": "opaque_sunglasses",
        "has_moustache": True,
        "blink_enabled": False,
        "base_emotion": "firm",
        "chin_safe": False,
        "has_boom_mic": False,
    },
    {
        "key": "crew:gunner",
        "actor": "gunner",
        "role": "crew",
        "path": "local-art/genesis/remastered/crew-v1/gunner-v2.png",
        "bg_mode": "blue_chroma",
        "glasses_mode": "none",
        "has_moustache": False,
        "blink_enabled": True,
        "base_emotion": "confident",
        "chin_safe": True,
        "has_boom_mic": False,
    },
    {
        "key": "crew:driver",
        "actor": "driver",
        "role": "crew",
        "path": "local-art/genesis/remastered/crew-v1/driver-v2.png",
        "bg_mode": "blue_chroma",
        "glasses_mode": "opaque_aviators",
        "has_moustache": False,
        "blink_enabled": False,
        "base_emotion": "serious",
        "chin_safe": False,
        "has_boom_mic": True,
    },
    {
        "key": "crew:loader",
        "actor": "loader",
        "role": "crew",
        "path": "local-art/genesis/remastered/crew-v1/loader-v1.png",
        "bg_mode": "blue_chroma",
        "glasses_mode": "none",
        "has_moustache": False,
        "blink_enabled": True,
        "base_emotion": "firm",
        "chin_safe": False,
        "has_boom_mic": False,
    },
    # Classic Col. Wilson (6 RGBA cutouts)
    {
        "key": "wilson:classic:0",
        "actor": "wilson",
        "style": "classic",
        "pose": 0,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "firm",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:classic:1",
        "actor": "wilson",
        "style": "classic",
        "pose": 1,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-gesture-v2.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "serious",
        "base_open_hint": 0.22,
        "chin_safe": True,
    },
    {
        "key": "wilson:classic:2",
        "actor": "wilson",
        "style": "classic",
        "pose": 2,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-facepalm-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "none",
        "has_moustache": False,
        "blink_enabled": False,
        "face_occluded": True,
        "base_emotion": "frustrated",
        "chin_safe": False,
    },
    {
        "key": "wilson:classic:3",
        "actor": "wilson",
        "style": "classic",
        "pose": 3,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-completion-v1/wilson-arm-lowered-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "stern",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:classic:4",
        "actor": "wilson",
        "style": "classic",
        "pose": 4,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-completion-v1/wilson-pistol-raised-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "angry",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:classic:5",
        "actor": "wilson",
        "style": "classic",
        "pose": 5,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-completion-v1/wilson-thumbs-up-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "proud",
        "base_open_hint": 0.56,
        "chin_safe": True,
    },
    # EGA Palette (Black) Col. Wilson (6 RGBA cutouts)
    {
        "key": "wilson:ega:0",
        "actor": "wilson",
        "style": "ega",
        "pose": 0,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "firm",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:ega:1",
        "actor": "wilson",
        "style": "ega",
        "pose": 1,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-gesture-v2.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "serious",
        "base_open_hint": 0.22,
        "chin_safe": True,
    },
    {
        "key": "wilson:ega:2",
        "actor": "wilson",
        "style": "ega",
        "pose": 2,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-facepalm-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "none",
        "has_moustache": False,
        "blink_enabled": False,
        "face_occluded": True,
        "base_emotion": "frustrated",
        "chin_safe": False,
    },
    {
        "key": "wilson:ega:3",
        "actor": "wilson",
        "style": "ega",
        "pose": 3,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-arm-lowered-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "stern",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:ega:4",
        "actor": "wilson",
        "style": "ega",
        "pose": 4,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-pistol-raised-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "angry",
        "base_open_hint": 0.0,
        "chin_safe": True,
    },
    {
        "key": "wilson:ega:5",
        "actor": "wilson",
        "style": "ega",
        "pose": 5,
        "role": "wilson",
        "path": "local-art/genesis/remastered/wilson-black-v1/wilson-thumbs-up-v1.png",
        "bg_mode": "alpha",
        "glasses_mode": "clear_spectacles",
        "has_moustache": True,
        "blink_enabled": True,
        "base_emotion": "proud",
        "base_open_hint": 0.56,
        "chin_safe": True,
    },
]

SWIFT_VISION_PROBE = r"""
import Foundation
import Vision
import AppKit

func regionPoints(_ region: VNFaceLandmarkRegion2D?, bbox: CGRect) -> [[Double]] {
    guard let r = region else { return [] }
    let pts = r.normalizedPoints
    var out: [[Double]] = []
    out.reserveCapacity(pts.count)
    for p in pts {
        let gx = Double(bbox.origin.x + p.x * bbox.size.width)
        let gy = 1.0 - Double(bbox.origin.y + p.y * bbox.size.height)
        out.append([gx, gy])
    }
    return out
}

var results: [String: Any] = [:]
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    guard let img = NSImage(contentsOf: url),
          let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        results[path] = ["error": "unreadable"]
        continue
    }
    let req = VNDetectFaceLandmarksRequest()
    req.revision = VNDetectFaceLandmarksRequestRevision3
    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    do {
        try handler.perform([req])
        let faces = (req.results ?? []).sorted { ($0.boundingBox.width * $0.boundingBox.height) > ($1.boundingBox.width * $1.boundingBox.height) }
        guard let face = faces.first, let lm = face.landmarks else {
            results[path] = ["detected": false]
            continue
        }
        let bb = face.boundingBox
        results[path] = [
            "detected": true,
            "bbox": [Double(bb.origin.x), 1.0 - Double(bb.origin.y + bb.size.height), Double(bb.size.width), Double(bb.size.height)],
            "yaw": face.yaw?.doubleValue ?? 0.0,
            "roll": face.roll?.doubleValue ?? 0.0,
            "leftEye": regionPoints(lm.leftEye, bbox: bb),
            "rightEye": regionPoints(lm.rightEye, bbox: bb),
            "leftPupil": regionPoints(lm.leftPupil, bbox: bb),
            "rightPupil": regionPoints(lm.rightPupil, bbox: bb),
            "leftEyebrow": regionPoints(lm.leftEyebrow, bbox: bb),
            "rightEyebrow": regionPoints(lm.rightEyebrow, bbox: bb),
            "outerLips": regionPoints(lm.outerLips, bbox: bb),
            "innerLips": regionPoints(lm.innerLips, bbox: bb),
            "faceContour": regionPoints(lm.faceContour, bbox: bb),
            "nose": regionPoints(lm.nose, bbox: bb),
            "noseCrest": regionPoints(lm.noseCrest, bbox: bb),
        ]
    } catch {
        results[path] = ["detected": false, "error": "\(error)"]
    }
}
let data = try JSONSerialization.data(withJSONObject: results, options: [.sortedKeys])
FileHandle.standardOutput.write(data)
"""


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def run_apple_vision(image_paths: list[Path]) -> dict[str, dict]:
    cmd = ["swift", "-", *[str(p) for p in image_paths]]
    proc = subprocess.run(
        cmd,
        input=SWIFT_VISION_PROBE,
        text=True,
        capture_output=True,
        check=True,
    )
    return json.loads(proc.stdout)


def _box_from_pts(pts: list[list[float]], min_rx: float = 0.008, min_ry: float = 0.006) -> list[float]:
    arr = np.asarray(pts, dtype=np.float64)
    cx = float(arr[:, 0].mean())
    cy = float(arr[:, 1].mean())
    rx = max(min_rx, float(arr[:, 0].max() - arr[:, 0].min()) * 0.5)
    ry = max(min_ry, float(arr[:, 1].max() - arr[:, 1].min()) * 0.5)
    return [round(cx, 5), round(cy, 5), round(rx, 5), round(ry, 5)]


def _derive_eye_contour(eye_pts: list[list[float]], brow_pts: list[list[float]], is_viewer_left: bool) -> dict:
    e = np.asarray(eye_pts, dtype=np.float64)
    b = np.asarray(brow_pts, dtype=np.float64)
    leftmost = e[np.argmin(e[:, 0])]
    rightmost = e[np.argmax(e[:, 0])]
    # Medial (inner tear duct) is toward nose center; lateral (outer corner) is toward temple.
    in_pt = rightmost if is_viewer_left else leftmost
    out_pt = leftmost if is_viewer_left else rightmost
    mid = 0.5 * (in_pt + out_pt)
    axis = out_pt - in_pt
    norm = max(float(np.linalg.norm(axis)), 1e-4)
    ax_o = axis / norm
    ax_d = np.array([-ax_o[1], ax_o[0]])
    if ax_d[1] < 0.0:
        ax_d = -ax_d
    rel = e - mid
    ey = rel @ ax_d
    h_up = max(0.006, float(-ey.min()))
    h_lo = max(0.004, float(ey.max()))
    b_rel = b - mid
    b_ey = b_rel @ ax_d
    h_brow = max(h_up * 1.45, float(-b_ey.mean()) * 0.92)
    return {
        "in_pt": [round(float(in_pt[0]), 5), round(float(in_pt[1]), 5)],
        "out_pt": [round(float(out_pt[0]), 5), round(float(out_pt[1]), 5)],
        "h_up": round(h_up, 5),
        "h_lo": round(h_lo, 5),
        "h_brow": round(h_brow, 5),
    }


def _derive_lip_geometry(vision: dict, spec: dict, img_rgb: np.ndarray) -> dict:
    outer = np.asarray(vision["outerLips"], dtype=np.float64)
    inner = np.asarray(vision.get("innerLips") or [], dtype=np.float64)
    contour = np.asarray(vision.get("faceContour") or [], dtype=np.float64)

    left_c = outer[np.argmin(outer[:, 0])]
    right_c = outer[np.argmax(outer[:, 0])]
    w_span = max(float(right_c[0] - left_c[0]), 0.03)
    w_half = 0.5 * w_span
    tilt = float(math.atan2(right_c[1] - left_c[1], max(right_c[0] - left_c[0], 1e-4)))

    # Center in mouth coordinates
    cx = float(0.5 * (left_c[0] + right_c[0]))
    if len(inner) >= 4:
        inner_top = float(inner[:, 1].min())
        inner_bot = float(inner[:, 1].max())
        cy = 0.5 * (inner_top + inner_bot)
        inner_h = max(0.0, inner_bot - inner_top)
    else:
        cy = float(outer[:, 1].mean())
        inner_h = 0.0

    upper_y = float(outer[:, 1].min())
    lower_y = float(outer[:, 1].max())
    upper_h = max(0.009, cy - upper_y)
    lower_h = max(0.010, lower_y - cy)
    corner_mid_y = 0.5 * (float(left_c[1]) + float(right_c[1]))
    corner_dy = float(corner_mid_y - cy)

    # Chin distance from face contour bottom
    if len(contour) >= 5:
        chin_y = float(contour[:, 1].max())
        chin_d_norm = max(1.3, min(3.4, (chin_y - cy) / max(w_half, 1e-4)))
    else:
        chin_d_norm = 2.15

    # 3/4 yaw asymmetry for Loader / Gunner
    yaw = float(vision.get("yaw", 0.0))
    w_asym = max(-0.18, min(0.18, -yaw * 0.22))
    corner_asym = max(-0.08, min(0.08, (float(right_c[1]) - float(left_c[1])) / max(w_span, 1e-4) * 0.25))

    # Base open aperture (for Wilson speaking pose 1 and smiling pose 5)
    base_open = float(spec.get("base_open_hint", 0.0))
    if base_open <= 0.0 and inner_h > 0.0:
        ratio = inner_h / max(w_half, 1e-4)
        if ratio > 0.16:
            base_open = min(0.65, (ratio - 0.12) * 1.4)
    part_clear = min(0.18, inner_h / max(w_half, 1e-4) * 0.45) if base_open > 0.05 else 0.0

    # Sample local skin luminance near mouth to calibrate dental/oral light_gain & tint
    h_img, w_img = img_rgb.shape[:2]
    px = int(np.clip(cx * w_img, 8, w_img - 9))
    py = int(np.clip((cy + lower_h * 1.6) * h_img, 8, h_img - 9))
    patch = img_rgb[py - 6 : py + 7, px - 6 : px + 7].astype(np.float32) / 255.0
    lum = float(np.mean(patch[..., 0] * 0.30 + patch[..., 1] * 0.59 + patch[..., 2] * 0.11))
    light_gain = round(max(0.66, min(0.92, 0.56 + lum * 0.46)), 4)

    return {
        "cx": round(cx, 5),
        "cy": round(cy, 5),
        "w_half": round(w_half, 5),
        "corner_dy": round(corner_dy, 5),
        "upper_h": round(upper_h, 5),
        "lower_h": round(lower_h, 5),
        "tilt": round(tilt, 5),
        "base_open": round(base_open, 4),
        "inner_h": round(inner_h, 5),
        "chin_d_norm": round(chin_d_norm, 4),
        "hinge_y_norm": -0.35,
        "corner_asym": round(corner_asym, 4),
        "w_asym": round(w_asym, 4),
        "part_clear": round(part_clear, 4),
        "light_gain": light_gain,
        "tint": [1.02, 0.99, 0.97],
        "has_moustache": bool(spec.get("has_moustache", False)),
    }


def _detect_glasses(spec: dict, eye_l: list[float], eye_r: list[float], brow_l: list[float], brow_r: list[float]) -> dict | None:
    mode = spec.get("glasses_mode", "none")
    if mode == "none":
        return None
    ipd = max(0.06, eye_r[0] - eye_l[0])
    roll = math.atan2(eye_r[1] - eye_l[1], max(eye_r[0] - eye_l[0], 1e-4))
    if mode == "clear_spectacles":
        # Col. Wilson's classic dark-rimmed rectangular spectacles
        rx = ipd * 0.39
        ry = ipd * 0.255
        return {
            "l": [round(eye_l[0] - ipd * 0.03, 5), round(eye_l[1] + ipd * 0.035, 5), round(rx, 5), round(ry, 5)],
            "r": [round(eye_r[0] + ipd * 0.03, 5), round(eye_r[1] + ipd * 0.035, 5), round(rx, 5), round(ry, 5)],
            "p": 2.9,
            "roll": round(roll, 5),
            "opaque": False,
        }
    if mode == "opaque_sunglasses":
        # Commander's dark wayfarer sunglasses
        rx = ipd * 0.43
        ry = ipd * 0.25
        return {
            "l": [round(eye_l[0] - ipd * 0.02, 5), round(eye_l[1] + ipd * 0.02, 5), round(rx, 5), round(ry, 5)],
            "r": [round(eye_r[0] + ipd * 0.02, 5), round(eye_r[1] + ipd * 0.02, 5), round(rx, 5), round(ry, 5)],
            "p": 3.0,
            "roll": round(roll, 5),
            "opaque": True,
        }
    if mode == "opaque_aviators":
        # Driver's brown-tinted aviator sunglasses
        rx = ipd * 0.44
        ry = ipd * 0.33
        return {
            "l": [round(eye_l[0] - ipd * 0.04, 5), round(eye_l[1] + ipd * 0.06, 5), round(rx, 5), round(ry, 5)],
            "r": [round(eye_r[0] + ipd * 0.04, 5), round(eye_r[1] + ipd * 0.06, 5), round(rx, 5), round(ry, 5)],
            "p": 2.6,
            "roll": round(roll, 5),
            "opaque": True,
        }
    return None


def _detect_boom_mic_exclusion(img_rgb: np.ndarray, lip: dict) -> list[float]:
    """Locate Driver's dark foam boom mic directly beneath the mouth for hard lock."""
    # Driver's boom mic foam tip sits right at the bottom-left of his lower lip/chin.
    # Measure dark low-saturation pixels in the lower-left chin band to pin exact UV box.
    h, w = img_rgb.shape[:2]
    arr = img_rgb.astype(np.float32) / 255.0
    lum = arr[..., 0] * 0.30 + arr[..., 1] * 0.59 + arr[..., 2] * 0.11
    sat = arr.max(axis=-1) - arr.min(axis=-1)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ux = xx / float(w)
    uy = yy / float(h)
    cx = lip["cx"]
    cy = lip["cy"]
    wh = lip["w_half"]
    # Boom mic foam sits to the lower-left of the mouth; measure tightly on dark foam pixels
    zone = (
        (ux >= cx - 1.75 * wh)
        & (ux <= cx - 0.18 * wh)
        & (uy >= cy + float(lip.get("lower_h", 0.020)) * 1.35)
        & (uy <= cy + 1.25 * wh)
        & (lum < 0.16)
        & (sat < 0.14)
    )
    if zone.sum() > 80:
        ys, xs = np.where(zone)
        x_lo, x_hi = float(xs.min()) / w, float(xs.max()) / w
        y_lo, y_hi = float(ys.min()) / h, float(ys.max()) / h
        # Keep strictly below lower lip & left of lower-lip midpoint so AA/OO never notch!
        y_lo = max(y_lo, cy + float(lip.get("lower_h", 0.020)) * 1.55)
        x_hi = min(x_hi, cx - 0.18 * wh)
        mx = 0.5 * (x_lo + x_hi)
        my = 0.5 * (y_lo + y_hi)
        rx = max(0.032, 0.5 * (x_hi - x_lo) * 1.02)
        ry = max(0.016, 0.5 * (y_hi - y_lo) * 1.02)
        return [round(mx, 5), round(my, 5), round(rx, 5), round(ry, 5)]
    return [round(cx - 0.65 * wh, 5), round(cy + 0.65 * wh, 5), round(wh * 0.72, 5), round(wh * 0.40, 5)]


def _build_face_interior_mask(
    size_hw: tuple[int, int],
    spec: dict,
    entry: dict,
    parse_map: np.ndarray | None,
    img_rgba: np.ndarray | None = None,
    vision: dict | None = None,
) -> np.ndarray:
    """Build a smooth [0..1] active face/head mask:
    - Crew: strictly INSIDE the helmet/cap opening using Apple Vision's faceContour +
      forehead/brow arch, guaranteeing 100% bit-exact donor lock on every helmet, cap,
      headset, ear cup, boom mic, uniform, and background pixel (never trusting SegFormer
      on military helmets!).
    - Col. Wilson: seamless full-head + upper-neck mask (1.0 across bald dome, ears,
      spectacles, eyes, brows, cheeks, moustache, mouth, chin; smooth feather strictly
      across the lower neck into his olive shirt collar; outermost 2px alpha AA fringe
      preserved from donor). Zero cheek oval seams and zero spectacles donut-holes!
    """
    import cv2

    h, w = size_hw
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    xx /= float(w)
    yy /= float(h)

    if spec["role"] == "wilson":
        if entry.get("face_occluded"):
            # Facepalm pose: head/hand gently active above collar
            mask = 1.0 - np.clip((yy - 0.42) / 0.08, 0.0, 1.0)
            mask = mask * mask * (3.0 - 2.0 * mask)
            return np.clip(mask, 0.0, 1.0).astype(np.float32)

        el = entry.get("eye_l", [0.43, 0.25, 0.02, 0.01])
        er = entry.get("eye_r", [0.57, 0.25, 0.02, 0.01])
        lip = entry.get("lip")
        ipd = max(0.05, abs(er[0] - el[0]))
        fcx = 0.5 * (el[0] + er[0])
        if lip:
            chin_y = lip["cy"] + lip["chin_d_norm"] * lip["w_half"]
        else:
            chin_y = 0.5 * (el[1] + er[1]) + ipd * 1.45

        # Seamless vertical feather ONLY across the lower neck into his olive shirt collar
        collar_top = chin_y + 0.014
        collar_bot = chin_y + 0.064
        v_w = 1.0 - np.clip((yy - collar_top) / max(collar_bot - collar_top, 0.02), 0.0, 1.0)
        v_w = v_w * v_w * (3.0 - 2.0 * v_w)

        # Wide lateral clearance well outside ears so raised arm/hand on Pose 1 stays 100% donor
        lat_d = np.abs(xx - fcx) / (ipd * 1.95)
        lat_w = 1.0 - np.clip((lat_d - 0.86) / 0.24, 0.0, 1.0)
        lat_w = lat_w * lat_w * (3.0 - 2.0 * lat_w)
        mask = (v_w * lat_w).astype(np.float32)

        # Keep the outermost 2px alpha anti-aliasing fringe on bald dome/ears locked to donor
        # so zero 1px background-color fringe ever leaks onto transparent edges!
        if img_rgba is not None and img_rgba.shape[2] == 4:
            a_ch = img_rgba[..., 3]
            if a_ch.shape != (h, w):
                a_ch = np.asarray(
                    Image.fromarray(a_ch, mode="L").resize((w, h), Image.Resampling.BILINEAR),
                    dtype=np.uint8,
                )
            solid = a_ch >= 242
            erode_px = max(2, int(round(w * 0.0025)))
            inner_a = ndimage.binary_erosion(solid, iterations=erode_px).astype(np.float32)
            inner_a = ndimage.gaussian_filter(inner_a, sigma=max(1.0, erode_px * 0.65))
            mask = mask * np.clip(inner_a, 0.0, 1.0)
        return np.clip(mask, 0.0, 1.0).astype(np.float32)

    # --- CREW PORTRAITS: strict face-opening polygon inside helmet/cap/headset ---
    poly_mask = np.zeros((h, w), dtype=np.float32)
    el = entry.get("eye_l", [0.43, 0.36, 0.02, 0.012])
    er = entry.get("eye_r", [0.57, 0.36, 0.02, 0.012])
    bl = entry.get("brow_l", [0.43, 0.31, 0.04, 0.012])
    br = entry.get("brow_r", [0.57, 0.31, 0.04, 0.012])
    lip = entry.get("lip")
    ipd = max(0.06, abs(er[0] - el[0]))

    fc_pts = (vision or {}).get("faceContour") or []
    if len(fc_pts) >= 7:
        # Construct closed face-opening polygon: Apple Vision jawline contour + arched inner forehead
        # strictly below the helmet/cap rim (never touches olive helmet/cap!).
        fc = np.asarray(fc_pts, dtype=np.float64)
        # Ensure contour runs viewer-left -> chin -> viewer-right
        if fc[0, 0] > fc[-1, 0]:
            fc = fc[::-1]
        # Inset left/right temple points slightly inward from ear cups/headset rim
        cx_fc = float(np.mean(fc[:, 0]))
        fc_in = fc.copy()
        fc_in[:, 0] = cx_fc + (fc[:, 0] - cx_fc) * 0.94
        # Keep chin slightly inset so blue background / collar edge never bleeds
        cy_fc = float(np.mean(fc[:, 1]))
        fc_in[:, 1] = cy_fc + (fc[:, 1] - cy_fc) * 0.96

        # Arched forehead strictly above brows (conservative clearance so cap/helmet brim stays 100% locked)
        brow_top_l = bl[1] - bl[3] * 1.45
        brow_top_r = br[1] - br[3] * 1.45
        fore_clearance = ipd * (0.20 if spec["actor"] == "commander" else 0.34)
        top_r = [fc_in[-1, 0], min(fc_in[-1, 1], brow_top_r - fore_clearance * 0.35)]
        top_br = [br[0], brow_top_r - fore_clearance]
        top_mid = [0.5 * (bl[0] + br[0]), min(brow_top_l, brow_top_r) - fore_clearance * 1.08]
        top_bl = [bl[0], brow_top_l - fore_clearance]
        top_l = [fc_in[0, 0], min(fc_in[0, 1], brow_top_l - fore_clearance * 0.35)]
        poly_norm = np.vstack([fc_in, np.array([top_r, top_br, top_mid, top_bl, top_l])])
        pts_px = np.round(poly_norm * np.array([[w, h]])).astype(np.int32)
        canvas_u8 = np.zeros((h, w), dtype=np.uint8)
        cv2.fillPoly(canvas_u8, [pts_px], 255)
        poly_mask = canvas_u8.astype(np.float32) / 255.0
    else:
        fcx = 0.5 * (el[0] + er[0])
        fcy = 0.5 * (0.5 * (el[1] + er[1]) + (lip["cy"] if lip else el[1] + ipd))
        poly_mask = ((((xx - fcx) / (ipd * 1.25)) ** 2 + ((yy - fcy) / (ipd * 1.55)) ** 2) <= 1.0).astype(np.float32)

    # Hard-lock non-skin pixels (olive helmets/caps/uniforms, charcoal CVC shell, ear cups, blue bg)
    # strictly to 0.0 outside the core inner facial features (eyes, nose, moustache, mouth).
    hard_lock = np.zeros((h, w), dtype=bool)
    if img_rgba is not None:
        rgb_im = Image.fromarray(img_rgba[..., :3], mode="RGB")
        if rgb_im.size != (w, h):
            rgb_im = rgb_im.resize((w, h), Image.Resampling.BILINEAR)
        arr = np.asarray(rgb_im, dtype=np.float32) / 255.0
        r, g, b = arr[..., 0], arr[..., 1], arr[..., 2]
        lum = r * 0.30 + g * 0.59 + b * 0.11
        sat = arr.max(axis=-1) - arr.min(axis=-1)
        # Royal blue backdrop
        blue_dom = b - np.maximum(r, g)
        is_blue_bg = (blue_dom > 0.24) & (b > 0.50) & (r < 0.38)
        # Olive-green / dark charcoal-green helmet, cap, headset, uniform pixels (skin always has r > g + 0.03!)
        is_gear_hue = (g >= r - 0.015) & ((g > b + 0.01) | (lum < 0.42))
        is_dark_helmet_metal = (sat < 0.065) & (lum < 0.48) & (r - b < 0.055)
        # Protect core inner face (brows, eyes, moustache, mouth) so dark brows/eyes/moustache stay active
        core = np.zeros((h, w), dtype=bool)
        if lip:
            core |= (
                (np.abs(xx - lip["cx"]) <= lip["w_half"] * 1.35)
                & (yy >= lip["cy"] - lip["w_half"] * 0.80)
                & (yy <= lip["cy"] + lip["w_half"] * 0.65)
            )
        for ek in ("eye_l", "eye_r", "brow_l", "brow_r"):
            ex_, ey_, erx_, ery_ = entry[ek]
            core |= (((xx - ex_) / max(erx_ * 1.45, 0.02)) ** 2 + ((yy - ey_) / max(ery_ * 1.75, 0.015)) ** 2) <= 1.0
        hard_lock = is_blue_bg | ((is_gear_hue | is_dark_helmet_metal) & (~core))
        # Also include exterior connected SegFormer bg/hat/cloth if available (never relying on SegFormer alone)
        if parse_map is not None:
            pm = np.asarray(
                Image.fromarray(parse_map, mode="L").resize((w, h), Image.Resampling.NEAREST),
                dtype=np.uint8,
            )
            hard_lock |= np.isin(pm, [0, 14, 18]) & (~core)
        # Dilate gear/helmet lock slightly so feather NEVER bleeds onto olive helmet rims or blue bg!
        hard_lock = ndimage.binary_dilation(hard_lock, iterations=max(2, int(round(w * 0.004))))

    mask = np.where(hard_lock, 0.0, poly_mask)

    # Hard-lock opaque sunglasses lenses & rims (Commander & Driver) so rims stay razor-sharp
    if entry.get("glasses") and entry["glasses"].get("opaque"):
        gl = entry["glasses"]
        p_exp = float(gl.get("p", 3.0))
        for side in ("l", "r"):
            gx, gy, grx, gry = gl[side]
            dx_g = np.abs((xx - gx) / max(grx * 1.12, 0.01))
            dy_g = np.abs((yy - gy) / max(gry * 1.12, 0.01))
            d_se = (dx_g ** p_exp + dy_g ** p_exp) ** (1.0 / p_exp)
            hard_lock |= d_se <= 1.0
        gx_mid = 0.5 * (gl["l"][0] + gl["r"][0])
        gy_mid = 0.5 * (gl["l"][1] + gl["r"][1])
        bridge = (np.abs(xx - gx_mid) < abs(gl["r"][0] - gl["l"][0]) * 0.28) & (np.abs(yy - gy_mid) < gl["l"][3] * 0.95)
        hard_lock |= bridge
        mask = np.where(hard_lock, 0.0, mask)

    # Hard-lock Driver's boom mic foam windscreen & arm (tight bounds so lower lip never notches!)
    if entry.get("exclusion"):
        ex, ey, erx, ery = entry["exclusion"]
        ed = ((xx - ex) / max(erx * 1.02, 0.01)) ** 2 + ((yy - ey) / max(ery * 1.02, 0.01)) ** 2
        arm = (xx < ex - erx * 0.5) & (np.abs(yy - (ey - (ex - xx) * 0.16)) < ery * 0.72)
        hard_lock |= (ed < 1.0) | arm
        mask = np.where(hard_lock, 0.0, mask)

    # Erode slightly before feathering, then re-zero hard locks so ZERO helmet/mic/bg pixel ever shifts!
    mask = ndimage.binary_erosion(mask > 0.5, iterations=max(2, int(round(w * 0.004)))).astype(np.float32)
    sigma = max(3.5, w * 0.007)
    mask = ndimage.gaussian_filter(mask, sigma=sigma)
    mask = np.where(hard_lock, 0.0, mask)
    return np.clip(mask, 0.0, 1.0).astype(np.float32)


def _align_expression_to_donor(
    donor_rgb: np.ndarray,
    raw_rgb: np.ndarray,
    donor_eye_l: list[float] | None = None,
    donor_eye_r: list[float] | None = None,
    raw_vis: dict | None = None,
) -> np.ndarray:
    """Align a generated expression plate to its approved donor using exact Apple Vision
    eye-landmark similarity registration (scale + rotation + translation), guaranteeing
    subpixel spectacles & eye alignment even if the image model zoomed or shifted."""
    import cv2

    h, w = donor_rgb.shape[:2]
    aligned = raw_rgb

    # 1. Exact closed-form 2-point similarity transform on viewer-left & viewer-right eye centers
    if donor_eye_l and donor_eye_r and raw_vis and raw_vis.get("detected") and raw_vis.get("leftEye") and raw_vis.get("rightEye"):
        e_pair = [raw_vis["leftEye"], raw_vis["rightEye"]]
        e_pair.sort(key=lambda pts: float(np.mean([p[0] for p in pts])))
        rx_l = float(np.mean([p[0] for p in e_pair[0]])) * w
        ry_l = float(np.mean([p[1] for p in e_pair[0]])) * h
        rx_r = float(np.mean([p[0] for p in e_pair[1]])) * w
        ry_r = float(np.mean([p[1] for p in e_pair[1]])) * h

        dx_l, dy_l = float(donor_eye_l[0]) * w, float(donor_eye_l[1]) * h
        dx_r, dy_r = float(donor_eye_r[0]) * w, float(donor_eye_r[1]) * h

        src_v = np.array([rx_r - rx_l, ry_r - ry_l], dtype=np.float64)
        dst_v = np.array([dx_r - dx_l, dy_r - dy_l], dtype=np.float64)
        src_len = float(np.hypot(src_v[0], src_v[1]))
        dst_len = float(np.hypot(dst_v[0], dst_v[1]))
        if src_len > 8.0 and dst_len > 8.0:
            sc = float(np.clip(dst_len / src_len, 0.85, 1.18))
            ang = math.atan2(dst_v[1], dst_v[0]) - math.atan2(src_v[1], src_v[0])
            ang = float(np.clip(ang, -0.08, 0.08))
            c, s = sc * math.cos(ang), sc * math.sin(ang)
            src_mid = np.array([0.5 * (rx_l + rx_r), 0.5 * (ry_l + ry_r)], dtype=np.float64)
            dst_mid = np.array([0.5 * (dx_l + dx_r), 0.5 * (dy_l + dy_r)], dtype=np.float64)
            tx = dst_mid[0] - (c * src_mid[0] - s * src_mid[1])
            ty = dst_mid[1] - (s * src_mid[0] + c * src_mid[1])
            mat = np.array([[c, -s, tx], [s, c, ty]], dtype=np.float32)
            aligned = cv2.warpAffine(
                raw_rgb,
                mat,
                (w, h),
                flags=cv2.INTER_CUBIC,
                borderMode=cv2.BORDER_REPLICATE,
            )
            return aligned

    # 2. Fallback: subpixel ECC Euclidean alignment when landmarks are absent
    try:
        scale = 512.0 / float(max(h, w))
        sw, sh = int(round(w * scale)), int(round(h * scale))
        g0 = cv2.cvtColor(cv2.resize(donor_rgb, (sw, sh), interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2GRAY).astype(np.float32) / 255.0
        g1 = cv2.cvtColor(cv2.resize(aligned, (sw, sh), interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2GRAY).astype(np.float32) / 255.0
        warp = np.eye(2, 3, dtype=np.float32)
        crit = (cv2.TERM_CRITERIA_EPS | cv2.TERM_CRITERIA_COUNT, 60, 1e-4)
        _, warp = cv2.findTransformECC(g0, g1, warp, cv2.MOTION_EUCLIDEAN, crit)
        if abs(warp[0, 2]) < 14.0 and abs(warp[1, 2]) < 14.0 and abs(warp[0, 1]) < 0.04:
            warp_full = warp.copy()
            warp_full[0, 2] /= scale
            warp_full[1, 2] /= scale
            return cv2.warpAffine(
                aligned,
                warp_full,
                (w, h),
                flags=cv2.INTER_CUBIC | cv2.WARP_INVERSE_MAP,
                borderMode=cv2.BORDER_REPLICATE,
            )
    except Exception:
        pass
    return aligned


def _build_locked_expressions(
    out_dir: Path,
    slug: str,
    src_img: Image.Image,
    spec: dict,
    entry: dict,
    parse_map: np.ndarray | None,
    expr_vision: dict[str, dict] | None = None,
    donor_vision: dict | None = None,
) -> dict[str, str]:
    """Composite any raw generated expression plates into pixel-locked face-interior variants."""
    expr_dir = out_dir / "expressions"
    if not expr_dir.exists() or entry.get("face_occluded"):
        return {}
    # Match both `<actor>_<slot>_raw.png` (crew) and `<slug>_<slot>_raw.png` (wilson)
    prefixes = [slug]
    if spec["role"] == "crew":
        prefixes.insert(0, spec["actor"])

    donor_rgba = src_img.convert("RGBA")
    donor_rgba_arr = np.asarray(donor_rgba, dtype=np.uint8)
    donor_rgb = donor_rgba_arr[..., :3]
    donor_a = donor_rgba_arr[..., 3]
    mask = None
    locked_out: dict[str, str] = {}

    for slot in ("proud", "alarmed", "stern"):
        raw_path = None
        for pref in prefixes:
            cand = expr_dir / f"{pref}_{slot}_raw.png"
            if cand.exists():
                raw_path = cand
                break
        if raw_path is None:
            continue
        if mask is None:
            mask = _build_face_interior_mask(
                (donor_rgb.shape[0], donor_rgb.shape[1]),
                spec,
                entry,
                parse_map,
                img_rgba=donor_rgba_arr,
                vision=donor_vision,
            )
        raw_img = Image.open(raw_path).convert("RGB")
        if raw_img.size != src_img.size:
            raw_img = raw_img.resize(src_img.size, Image.Resampling.LANCZOS)
        raw_rgb = _align_expression_to_donor(
            donor_rgb,
            np.asarray(raw_img, dtype=np.uint8),
            donor_eye_l=entry.get("eye_l"),
            donor_eye_r=entry.get("eye_r"),
            raw_vis=(expr_vision or {}).get(str(raw_path)),
        )

        # Match mean skin tone/luminance inside the face mask so there is ZERO cheek/jaw seam!
        m_core = mask > 0.45
        if m_core.sum() > 200:
            raw_f = raw_rgb.astype(np.float32)
            don_f = donor_rgb.astype(np.float32)
            for c in range(3):
                d_mean = float(don_f[..., c][m_core].mean())
                r_mean = float(raw_f[..., c][m_core].mean())
                delta = float(np.clip(d_mean - r_mean, -14.0, 14.0))
                raw_f[..., c] = np.clip(raw_f[..., c] + delta * 0.85, 0.0, 255.0)
            raw_rgb = np.round(raw_f).astype(np.uint8)

        m3 = mask[..., None]
        comp_rgb = np.clip(
            np.round(donor_rgb.astype(np.float32) * (1.0 - m3) + raw_rgb.astype(np.float32) * m3),
            0, 255
        ).astype(np.uint8)

        out_path = expr_dir / f"{slug}_{slot}.png"
        if spec["bg_mode"] == "alpha":
            out_arr = np.dstack([comp_rgb, donor_a])
            Image.fromarray(out_arr, mode="RGBA").save(out_path, format="PNG", optimize=True)
        else:
            Image.fromarray(comp_rgb, mode="RGB").save(out_path, format="PNG", optimize=True)
        locked_out[slot] = f"expressions/{out_path.name}"
    return locked_out


def build_pbr_and_normal_maps(
    img: Image.Image,
    spec: dict,
    entry: dict,
    size: int = 512,
    neural_depth: np.ndarray | None = None,
    parse_map: np.ndarray | None = None,
    donor_vision: dict | None = None,
) -> tuple[Image.Image, Image.Image]:
    """Generate VANCE v3 512x512 RGBA PBR packed + camera-space normals/AO maps."""
    rgba = img.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
    rgba_u8 = np.asarray(rgba, dtype=np.uint8)
    arr = rgba_u8.astype(np.float32) / 255.0
    rgb = arr[..., :3]
    alpha = arr[..., 3]

    # 1. Foreground matte (strictly 0.0 on protected backdrop!)
    if spec["bg_mode"] == "blue_chroma":
        r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
        blue_dom = b - np.maximum(r, g)
        # Royal blue backdrop is roughly (36, 72, 255) -> blue_dom > 0.55
        is_bg = (blue_dom > 0.28) & (b > 0.55) & (r < 0.35)
        # Keep only exterior connected blue regions so interior blue shirt/eyes stay foreground
        labeled, _ = ndimage.label(is_bg)
        border_labels = set(np.unique(np.concatenate([
            labeled[0, :], labeled[-1, :], labeled[:, 0], labeled[:, -1]
        ]))) - {0}
        bg_mask = np.isin(labeled, list(border_labels))
        fg = (~bg_mask).astype(np.float32)
        fg = ndimage.gaussian_filter(fg, sigma=0.8)
        fg = np.where(bg_mask, 0.0, np.clip(fg, 0.0, 1.0))
    else:
        fg = np.clip(alpha, 0.0, 1.0)
        fg = np.where(fg < 0.02, 0.0, fg)

    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / float(size)
    lum = rgb[..., 0] * 0.30 + rgb[..., 1] * 0.59 + rgb[..., 2] * 0.11

    # 2. Material class B channel: 0.25 fabric/helmet, 0.50 skin, 0.74 hair/moustache, 0.94 glossy
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    is_olive = (g >= r - 0.02) & (g > b + 0.03)
    face_cx = 0.50
    face_cy = 0.42
    face_rx = 0.24
    face_ry = 0.26
    if "eye_l" in entry and "eye_r" in entry:
        el = entry["eye_l"]
        er = entry["eye_r"]
        ipd = max(0.06, abs(er[0] - el[0]))
        face_cx = 0.5 * (el[0] + er[0])
        face_cy = 0.5 * (el[1] + er[1]) + ipd * 0.45
        face_rx = ipd * 1.45
        face_ry = ipd * 1.85

    if parse_map is not None:
        pm = np.asarray(
            Image.fromarray(parse_map, mode="L").resize((size, size), Image.Resampling.NEAREST),
            dtype=np.uint8,
        )
        # SegFormer 19-class semantic material basis (matches AI Guardian VANCE material codes)
        mat = np.full((size, size), 0.25, dtype=np.float32)  # fabric/helmet/hat/cloth (14, 18)
        mat = np.where(np.isin(pm, [1, 2, 8, 9, 10, 11, 12, 17]), 0.50, mat)  # skin/nose/lips/neck
        mat = np.where(np.isin(pm, [6, 7, 13]), 0.74, mat)  # hair/brows
        # IMPORTANT: Only mark opaque sunglasses (`glasses.opaque == True`) as glossy 0.94 in PBR!
        # Marking clear spectacles (Col. Wilson) as 0.94 glossy stacks bright specular fog on top
        # of his eyes; clear spectacles use subtle V8.0 optical reflections instead.
        if entry.get("glasses") and entry["glasses"].get("opaque"):
            mat = np.where(np.isin(pm, [3]), 0.94, mat)
        else:
            mat = np.where(np.isin(pm, [3]), 0.50, mat)
        mat = np.where(np.isin(pm, [4, 5]), 0.68, mat)  # eyes (wet cornea handled by dedicated catchlight)
        # Also catch thick dark moustache directly above upper lip as hair (0.74)
        if spec.get("has_moustache") and entry.get("lip"):
            lip = entry["lip"]
            m_zone = (
                (np.abs(xx - lip["cx"]) < lip["w_half"] * 1.25)
                & (yy >= lip["cy"] - lip["w_half"] * 0.60)
                & (yy <= lip["cy"] + lip["w_half"] * 0.10)
                & (lum < 0.24)
            )
            mat = np.where(m_zone, 0.74, mat)
    else:
        warm_skin = (
            (r > b + 0.06)
            & (r > g - 0.02)
            & (g > b + 0.02)
            & (lum > 0.11)
            & (lum < 0.88)
            & ((g - r) < 0.06)
        )
        is_dark_hair_or_gear = (lum < 0.18) & ((r - b) < 0.09)
        in_face_oval = (((xx - face_cx) / max(face_rx, 0.08)) ** 2 + ((yy - face_cy) / max(face_ry, 0.08)) ** 2) < 1.35
        skin_mask = warm_skin & (~is_olive) & (in_face_oval | (spec["role"] == "wilson"))
        mat = np.full((size, size), 0.25, dtype=np.float32)
        mat = np.where(skin_mask, 0.50, mat)
        mat = np.where(is_dark_hair_or_gear & in_face_oval & (~is_olive), 0.74, mat)

    # Reinforce ONLY opaque sunglasses lenses as glossy (0.94); clear spectacles stay crystal clear
    if entry.get("glasses") and entry["glasses"].get("opaque"):
        gl = entry["glasses"]
        for side in ("l", "r"):
            gx, gy, grx, gry = gl[side]
            d = ((xx - gx) / max(grx, 0.01)) ** 2 + ((yy - gy) / max(gry, 0.01)) ** 2
            mat = np.where(d < 0.92, 0.94, mat)

    # Keep chin skin cleanly classified as skin (0.50) even in dark comic ink shadows,
    # while preserving Driver's boom mic as fabric/gear (0.25) so jaw mobility locks it.
    if entry.get("lip") and not entry.get("face_occluded"):
        lcx = entry["lip"]["cx"]
        lcy = entry["lip"]["cy"]
        lwh = entry["lip"]["w_half"]
        chin_d = entry["lip"]["chin_d_norm"] * lwh
        chin_zone = (
            (np.abs(xx - lcx) < lwh * 1.15)
            & (yy >= lcy - lwh * 0.25)
            & (yy <= lcy + chin_d * 0.95)
        )
        mat = np.where(chin_zone & (~is_olive), np.where(mat < 0.45, 0.50, mat), mat)
        if entry.get("exclusion"):
            ex, ey, erx, ery = entry["exclusion"]
            ed = ((xx - ex) / max(erx, 0.01)) ** 2 + ((yy - ey) / max(ery, 0.01)) ** 2
            mat = np.where(ed < 1.0, 0.25, mat)

    # Build clean active face/head mask to store in `pbr.g` (unused emissivity slot on humans):
    # - On crew: strictly inside helmet/cap opening (0.0 on helmets, caps, ear cups, boom mic, uniform, bg)
    # - On Wilson: seamless full head + upper neck (0.0 on olive uniform, arms, hands, chair)
    face_active = _build_face_interior_mask(
        (size, size), spec, entry, parse_map, img_rgba=rgba_u8, vision=donor_vision
    )
    # Force all crew pixels outside face_active (helmets, caps, ear cups, uniforms) to fabric/matte (0.25)
    # so misclassified SegFormer helmet pixels NEVER receive skin/hair PBR specular washout!
    if spec["role"] == "crew":
        mat = np.where(face_active < 0.25, 0.25, mat)
        # Keep opaque sunglasses glossy (0.94) strictly inside their lenses
        if entry.get("glasses") and entry["glasses"].get("opaque"):
            gl = entry["glasses"]
            for side in ("l", "r"):
                gx, gy, grx, gry = gl[side]
                d = ((xx - gx) / max(grx, 0.01)) ** 2 + ((yy - gy) / max(gry, 0.01)) ** 2
                mat = np.where(d < 0.90, 0.94, mat)
    mat = ndimage.gaussian_filter(mat, sigma=1.1)
    mat = np.clip(mat, 0.15, 0.96)

    # 3. Portrait-calibrated metric depth (R channel):
    # Prefer true neural Depth-Anything-V2-Large depth when present; smooth & clamp cleanly.
    if neural_depth is not None:
        nd_map = np.asarray(
            Image.fromarray(neural_depth).resize((size, size), Image.Resampling.BICUBIC),
            dtype=np.float32,
        )
        if nd_map.max() > 1.5:
            nd_map = nd_map / 65535.0
        # Remap neural depth cleanly into VANCE's [0.22..0.95] foreground relief band
        fg_b = fg > 0.35
        if fg_b.sum() > 100:
            lo = float(np.percentile(nd_map[fg_b], 2.0))
            hi = float(np.percentile(nd_map[fg_b], 98.5))
            nd_norm = np.clip((nd_map - lo) / max(hi - lo, 1e-4), 0.0, 1.0)
        else:
            nd_norm = np.clip(nd_map, 0.0, 1.0)
        # Edge-preserving gentle smooth so normals stay painterly & Toksvig-clean (zero noise)
        depth = 0.22 + 0.72 * ndimage.gaussian_filter(nd_norm, sigma=1.8)
        lum_smooth = ndimage.gaussian_filter(lum, sigma=4.0)
        depth = np.clip(depth + (lum_smooth - 0.5) * 0.025, 0.18, 0.96) * (fg > 0.01)
    else:
        dist_fg = ndimage.distance_transform_edt(fg > 0.5)
        edge_curve = np.sqrt(np.clip(dist_fg / (size * 0.12), 0.0, 1.0))
        torso_d = 0.30 + 0.18 * edge_curve * (1.0 - np.clip((yy - 0.55) / 0.45, 0.0, 0.35))
        hx = (xx - face_cx) / max(face_rx * 1.12, 0.10)
        hy = (yy - (face_cy - face_ry * 0.08)) / max(face_ry * 1.15, 0.12)
        head_dome = np.sqrt(np.clip(1.0 - (hx * hx + hy * hy), 0.0, 1.0))
        depth = np.maximum(torso_d, 0.36 + 0.44 * head_dome)
        if not entry.get("face_occluded") and "eye_l" in entry and "eye_r" in entry and entry.get("lip"):
            el, er, lip = entry["eye_l"], entry["eye_r"], entry["lip"]
            eye_mid_x, eye_mid_y = 0.5 * (el[0] + er[0]), 0.5 * (el[1] + er[1])
            ipd = max(0.06, abs(er[0] - el[0]))
            nose_x = 0.55 * eye_mid_x + 0.45 * lip["cx"]
            nose_y = 0.45 * eye_mid_y + 0.55 * (lip["cy"] - ipd * 0.22)
            nose_bump = np.exp(-(((xx - nose_x) / (ipd * 0.26)) ** 2 + ((yy - nose_y) / (ipd * 0.42)) ** 2)) * 0.14
            chk_l = np.exp(-(((xx - (el[0] - ipd * 0.15)) / (ipd * 0.42)) ** 2 + ((yy - (el[1] + ipd * 0.52)) / (ipd * 0.36)) ** 2))
            chk_r = np.exp(-(((xx - (er[0] + ipd * 0.15)) / (ipd * 0.42)) ** 2 + ((yy - (er[1] + ipd * 0.52)) / (ipd * 0.36)) ** 2))
            orb_l = np.exp(-(((xx - el[0]) / (ipd * 0.28)) ** 2 + ((yy - el[1]) / (ipd * 0.20)) ** 2))
            orb_r = np.exp(-(((xx - er[0]) / (ipd * 0.28)) ** 2 + ((yy - er[1]) / (ipd * 0.20)) ** 2))
            depth = depth + nose_bump + 0.055 * (chk_l + chk_r) - 0.035 * (orb_l + orb_r)
        lum_smooth = ndimage.gaussian_filter(lum, sigma=5.0)
        depth = ndimage.gaussian_filter(depth + (lum_smooth - 0.5) * 0.055, sigma=3.5)
        depth = np.clip(depth, 0.20, 0.96) * (fg > 0.01)

    # 4. Camera-space 3D normals + multi-radius cavity AO from smooth depth field
    normal_gain = (size / 20.0) if neural_depth is not None else (size / 26.0)
    dz_dy, dz_dx = np.gradient(depth * 2.8)
    nx = -dz_dx * normal_gain
    ny = dz_dy * normal_gain  # +Y up in VANCE lighting coordinates
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-6)
    nx = ndimage.gaussian_filter(nx * inv_len, sigma=1.35)
    ny = ndimage.gaussian_filter(ny * inv_len, sigma=1.35)
    nz = ndimage.gaussian_filter(nz * inv_len, sigma=1.35)
    inv_len2 = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-6)
    nx, ny, nz = nx * inv_len2, ny * inv_len2, nz * inv_len2

    # Multi-radius facial cavity AO (fine creases + orbital/neck hollows)
    blur_s = ndimage.gaussian_filter(depth, sigma=5.5)
    blur_l = ndimage.gaussian_filter(depth, sigma=14.0)
    cavity = np.clip((blur_s - depth) * 2.4 + (blur_l - depth) * 2.2, 0.0, 0.46)
    ao = np.clip(1.0 - cavity, 0.54, 1.0)
    ao = np.where(fg > 0.01, ao, 1.0)

    # Premultiply PBR packed RGB by fg to match VANCE shader un-premultiply convention.
    # Channel G carries `face_active` ([0..1]) for non-emissive human portraits so the shader
    # guarantees 100% bit-exact donor lock on all crew helmets/caps/mic/uniforms and Wilson's uniform!
    pbr = np.zeros((size, size, 4), dtype=np.uint8)
    pbr[..., 0] = np.clip(np.round(depth * fg * 255.0), 0, 255).astype(np.uint8)
    pbr[..., 1] = np.clip(np.round(face_active * fg * 255.0), 0, 255).astype(np.uint8)
    pbr[..., 2] = np.clip(np.round(mat * fg * 255.0), 0, 255).astype(np.uint8)
    pbr[..., 3] = np.clip(np.round(fg * 255.0), 0, 255).astype(np.uint8)

    nrm = np.zeros((size, size, 4), dtype=np.uint8)
    # Normal RGB premultiplied by AO alpha (matches shader `ns_c.rgb / max(ns_c.a, 0.10)`)
    n_enc_x = np.clip(nx * 0.5 + 0.5, 0.0, 1.0)
    n_enc_y = np.clip(ny * 0.5 + 0.5, 0.0, 1.0)
    n_enc_z = np.clip(nz * 0.5 + 0.5, 0.0, 1.0)
    nrm[..., 0] = np.clip(np.round(n_enc_x * ao * 255.0), 0, 255).astype(np.uint8)
    nrm[..., 1] = np.clip(np.round(n_enc_y * ao * 255.0), 0, 255).astype(np.uint8)
    nrm[..., 2] = np.clip(np.round(n_enc_z * ao * 255.0), 0, 255).astype(np.uint8)
    nrm[..., 3] = np.clip(np.round(ao * 255.0), 0, 255).astype(np.uint8)

    return Image.fromarray(pbr, mode="RGBA"), Image.fromarray(nrm, mode="RGBA")


DIGIT_WORDS = {
    "0": "zero", "1": "one", "2": "two", "3": "three", "4": "four",
    "5": "five", "6": "six", "7": "seven", "8": "eight", "9": "nine",
}


def expand_spoken_text(raw: str) -> str:
    """Expand numeric bearings & military model designations for G2P alignment."""
    text = re.sub(r"<[^>]+>", " ", raw)
    # Bearing / heading 3-digit sequences -> digit by digit
    def _rep_bearing(m: re.Match[str]) -> str:
        digits = " ".join(DIGIT_WORDS[c] for c in m.group(2))
        return f"{m.group(1)} {digits}"

    text = re.sub(r"\b(bearing|heading)\s+(\d{3})\b", _rep_bearing, text, flags=re.IGNORECASE)
    # Common military designations: M1, M113, T-62, T-72, T-80, BMP, ZSU-23, Mi-24, FST
    def _rep_model(m: re.Match[str]) -> str:
        prefix = m.group(1)
        nums = " ".join(DIGIT_WORDS[c] for c in m.group(2))
        return f"{prefix} {nums}"

    text = re.sub(r"\b([A-Za-z]{1,3})-?(\d{1,3})\b", _rep_model, text)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def classify_cue_emotion(cue_id: str, cue: dict) -> tuple[str, float, str]:
    """Map an authored cue's direction & caption to (emotion, intensity, expr_slot)."""
    direction = str(cue.get("direction", "")).lower()
    caption = str(cue.get("caption", "")).lower()
    role = str(cue.get("role", "")).lower()

    if "excited" in direction or "delighted" in direction or "hard-won" in direction:
        return ("excited", 0.94, "proud")
    if "proud" in direction or "satisfaction" in direction or "pleased" in direction or "relief" in direction or "smiling" in direction:
        if "relief" in direction or "relieved" in direction:
            return ("relieved", 0.88, "proud")
        return ("proud", 0.92, "proud")
    if "warmly" in direction or "camaraderie" in direction:
        return ("warm", 0.86, "proud")
    if "frustrated" in direction or "disappointed" in direction or "disbelief" in direction:
        return ("frustrated", 0.90, "stern")
    if "alarm" in direction or "overheating" in caption or "immediate danger" in direction or "rear" in caption:
        return ("anxious", 0.94, "alarmed")
    if "we've been hit" in caption or "incoming" in direction:
        return ("anxious", 0.90, "alarmed")
    if "destroyed" in caption and ("damaged" in direction or "loss" in direction or "halon" in caption or "gun" in caption or "turret" in caption or "radio" in caption or "computer" in caption or "tread" in caption or "engine" in caption or "convoy" in caption or "gps" in caption or "coax" in caption or "thermal" in caption or "smoke" in caption):
        return ("worried", 0.92, "alarmed")
    if "destroyed" in caption or "killed him" in caption or "good hit" in caption:
        return ("proud", 0.88, "proud")
    if "getting really bad" in caption or "out of fuel" in caption or "inoperable" in caption or "no smoke" in caption or "no rounds" in caption:
        return ("concerned", 0.90, "alarmed")
    if "damaged" in caption:
        return ("concerned", 0.86, "alarmed")
    if "cannot leave" in caption or "not clear" in caption or "still intact" in caption or "must destroy" in caption or "not achieved" in caption or "not concluded" in caption or "not completed" in caption or "haven't destroyed" in caption or "abort" in caption:
        return ("stern", 0.92, "stern")
    if "not amphibious" in caption or "too steep" in caption:
        return ("stern", 0.86, "stern")
    if "on the way" in caption or cue_id in ("on_the_way", "loaded", "smoke"):
        return ("confident", 0.84, "")
    if "cease fire" in caption or "ready" in caption or "moving" in caption or "target acquired" in caption or "game speed" in caption:
        return ("professional", 0.78, "")
    if "urgent" in direction:
        return ("stern", 0.86, "stern")
    if role == "pc_crew_2":
        return ("serious", 0.78, "")
    return ("firm", 0.78, "")


def extract_acoustic_cues(wav_path: Path) -> tuple[float, list[list]]:
    """Extract Rhubarb-compatible acoustic landmark cues [t0, t1, shape] from a mono WAV."""
    with wave.open(str(wav_path), "rb") as wf:
        sr = wf.getframerate()
        n_ch = wf.getnchannels()
        sw = wf.getsampwidth()
        n_frames = wf.getnframes()
        raw = wf.readframes(n_frames)

    if sw == 2:
        pcm = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    elif sw == 1:
        pcm = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) - 128.0) / 128.0
    else:
        pcm = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    if n_ch > 1:
        pcm = pcm.reshape(-1, n_ch).mean(axis=1)

    duration = float(len(pcm)) / max(float(sr), 1.0)
    if len(pcm) < 256 or duration <= 0.02:
        return (round(duration, 4), [[0.0, round(duration, 4), "X"]], [0])

    hop = max(1, int(round(sr * 0.010)))   # 10ms hop
    win = max(64, int(round(sr * 0.025)))  # 25ms window
    n_steps = max(1, (len(pcm) - win) // hop + 1)
    hann = np.hanning(win).astype(np.float32)
    freqs = np.fft.rfftfreq(win, d=1.0 / sr)
    lo_band = (freqs >= 120.0) & (freqs < 850.0)
    mid_band = (freqs >= 850.0) & (freqs < 2600.0)
    hi_band = (freqs >= 2600.0) & (freqs < 7500.0)

    rms = np.zeros(n_steps, dtype=np.float32)
    lo_e = np.zeros(n_steps, dtype=np.float32)
    mid_e = np.zeros(n_steps, dtype=np.float32)
    hi_e = np.zeros(n_steps, dtype=np.float32)
    zcr = np.zeros(n_steps, dtype=np.float32)

    for i in range(n_steps):
        seg = pcm[i * hop : i * hop + win]
        rms[i] = float(np.sqrt(np.mean(seg * seg) + 1e-12))
        zcr[i] = float(np.mean(seg[:-1] * seg[1:] < 0.0))
        spec = np.abs(np.fft.rfft(seg * hann))
        lo_e[i] = float(np.mean(spec[lo_band])) if lo_band.any() else 0.0
        mid_e[i] = float(np.mean(spec[mid_band])) if mid_band.any() else 0.0
        hi_e[i] = float(np.mean(spec[hi_band])) if hi_band.any() else 0.0

    # Smooth RMS slightly for stable island detection
    rms_s = ndimage.gaussian_filter1d(rms, sigma=1.1)
    peak = float(np.percentile(rms_s, 97)) if n_steps > 4 else float(rms_s.max())
    if peak < 1e-4:
        return (round(duration, 4), [[0.0, round(duration, 4), "X"]], [0])

    norm_rms = rms_s / peak
    # Compact 25 Hz (40ms step) acoustic energy envelope (0..100) for real vocal loudness & accent sync
    env_25hz = [int(round(min(1.0, max(0.0, float(norm_rms[k]))) * 100.0)) for k in range(0, n_steps, 4)]
    if not env_25hz:
        env_25hz = [0]
    sil_thr = 0.085

    # Classify each 10ms frame into Rhubarb shapes (X/A/B/C/D/E/F/G/H)
    shapes: list[str] = []
    for i in range(n_steps):
        e = float(norm_rms[i])
        if e < sil_thr:
            shapes.append("X")
            continue
        tot = lo_e[i] + mid_e[i] + hi_e[i] + 1e-8
        lo_r = lo_e[i] / tot
        mid_r = mid_e[i] / tot
        hi_r = hi_e[i] / tot
        z = float(zcr[i])
        if e < 0.16:
            shapes.append("A")  # Soft bilabial closure / transition dip
        elif hi_r > 0.34 or z > 0.24:
            shapes.append("B" if hi_r > 0.42 else "G")  # Sibilant / fricative
        elif e > 0.68 and mid_r > 0.26:
            shapes.append("D")  # Wide open stressed vowel
        elif lo_r > 0.64 and hi_r < 0.10:
            shapes.append("F" if e < 0.48 else "E")  # Rounded back vowel
        elif mid_r > 0.34:
            shapes.append("C")  # Mid-open front vowel
        else:
            shapes.append("H" if lo_r > 0.50 else "C")

    # Merge contiguous identical shapes, absorbing ultra-short (<30ms) glitches
    raw_runs: list[list] = []
    cur = shapes[0]
    start_i = 0
    for i in range(1, n_steps):
        if shapes[i] != cur:
            raw_runs.append([start_i * 0.010, i * 0.010, cur])
            cur = shapes[i]
            start_i = i
    raw_runs.append([start_i * 0.010, duration, cur])

    merged: list[list] = []
    for run in raw_runs:
        dur_r = run[1] - run[0]
        if merged and dur_r < 0.025 and run[2] != "X":
            merged[-1][1] = run[1]
        elif merged and merged[-1][2] == run[2]:
            merged[-1][1] = run[1]
        else:
            merged.append([round(run[0], 3), round(run[1], 3), run[2]])

    # Clean rounding continuity
    for i in range(len(merged) - 1):
        merged[i][1] = merged[i + 1][0]
    if merged:
        merged[-1][1] = round(duration, 3)

    return (round(duration, 4), merged, env_25hz)


def build_speech_timings(root: Path) -> dict:
    script_files = [
        "godot/data/crew_voice_script.json",
        "godot/data/pc_crew_voice_script.json",
        "godot/data/pc_bearing_voice_script.json",
        "godot/data/pc_damage_voice_script.json",
        "godot/data/pc_warning_voice_script.json",
        "godot/data/pc_remaining_voice_script.json",
        "godot/data/pc_radio_voice_script.json",
    ]
    cues_out: dict[str, dict] = {}
    audio_dir = root / "godot/assets/audio"
    for rel in script_files:
        p = root / rel
        if not p.exists():
            continue
        data = json.loads(p.read_text(encoding="utf-8"))
        for cue_id, cue in (data.get("cues") or {}).items():
            wav_path = audio_dir / f"voice_{cue_id}.wav"
            if not wav_path.exists():
                continue
            dur, landmarks, env_25hz = extract_acoustic_cues(wav_path)
            emotion, intensity, expr_slot = classify_cue_emotion(cue_id, cue)
            spoken = expand_spoken_text(str(cue.get("text") or cue.get("caption") or ""))
            cues_out[cue_id] = {
                "text": spoken,
                "caption": str(cue.get("caption") or ""),
                "emotion": emotion,
                "expr_slot": expr_slot,
                "intensity": round(intensity, 2),
                "duration": dur,
                "speaker": cue.get("speaker"),
                "role": str(cue.get("role") or ""),
                "cues": landmarks,
                "energy": env_25hz,
            }
    # Also include Col. Wilson dual-voice WAV bank (Classic White + EGA Black) when present locally
    wilson_dir = root / "local-audio/pc-wilson-voices-v1"
    wilson_manifest = wilson_dir / "manifest.json"
    if wilson_manifest.is_file():
        wm = json.loads(wilson_manifest.read_text(encoding="utf-8"))
        for style_name in ("classic", "ega"):
            bank = (wm.get("banks") or {}).get(style_name) or {}
            for cid, entry in bank.items():
                rel = entry.get("file", "")
                wp = wilson_dir / rel
                if not rel or not wp.is_file():
                    continue
                dur, landmarks, env_25hz = extract_acoustic_cues(wp)
                emo = str(entry.get("emotion", "firm"))
                slot = "proud" if emo in ("proud", "happy", "excited", "warm", "relieved") else ("stern" if emo in ("stern", "angry", "frustrated", "anxious", "worried") else "")
                tkey = f"wilson_{style_name}_{cid.removeprefix('wilson_')}"
                cues_out[tkey] = {
                    "text": str(entry.get("spoken_text", "")),
                    "caption": str((entry.get("match_texts") or [""])[0]),
                    "emotion": emo,
                    "expr_slot": slot,
                    "intensity": 0.85,
                    "duration": dur,
                    "speaker": 99,
                    "role": f"wilson_{style_name}",
                    "cues": landmarks,
                    "energy": env_25hz,
                }
    return {
        "schema": 1,
        "engine": "vance_comic_nb3_v7",
        "cue_count": len(cues_out),
        "cues": cues_out,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        default=str(ROOT / "local-art/pc-vance-v1"),
        help="Destination directory for local VANCE assets.",
    )
    parser.add_argument(
        "--timings-only",
        action="store_true",
        help="Rebuild only speech_timings.json (crew + Col. Wilson WAVs) without regenerating maps.",
    )
    args = parser.parse_args()
    out_dir = Path(args.output)
    if inside_source(out_dir, ROOT):
        parser.error("output must be outside original sources")
    if args.timings_only:
        out_dir.mkdir(parents=True, exist_ok=True)
        timings = build_speech_timings(ROOT)
        timings_path = out_dir / "speech_timings.json"
        timings_path.write_text(json.dumps(timings, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
        print(f"VANCE_TIMINGS_BUILT: {timings['cue_count']} voiced cues -> {timings_path}", flush=True)
        return 0
    maps_dir = out_dir / "maps"
    maps_dir.mkdir(parents=True, exist_ok=True)

    # 1. Copy/convert hand-painted VANCE dental & lash atlases from AI Guardian
    atlases_meta: dict[str, dict] = {}
    for name, src_name in [
        ("dental_atlas", "vance_v10_dental_atlas.webp"),
        ("lash_atlas", "vance_v13_lash_atlas.webp"),
    ]:
        src = AI_GUARDIAN_ATLAS_DIR / src_name
        dst = out_dir / f"{name}.png"
        if src.exists():
            Image.open(src).convert("RGBA").save(dst, format="PNG", optimize=True)
        elif not dst.exists():
            raise FileNotFoundError(f"Missing VANCE atlas source: {src}")
        atlases_meta[name] = {"file": dst.name, "sha256": sha256_file(dst)}

    # 2. Run Apple Vision face landmarks on all available portraits + raw expression plates in ONE pass
    abs_paths = [ROOT / spec["path"] for spec in PORTRAIT_SPECS if (ROOT / spec["path"]).exists()]
    raw_expr_paths = sorted((out_dir / "expressions").glob("*_raw.png")) if (out_dir / "expressions").exists() else []
    print(f"Running Apple Vision landmark detection on {len(abs_paths)} portraits + {len(raw_expr_paths)} expression plates...", flush=True)
    vision_raw = run_apple_vision(abs_paths + raw_expr_paths)

    portraits_out: dict[str, dict] = {}
    for spec in PORTRAIT_SPECS:
        src_path = ROOT / spec["path"]
        if not src_path.exists():
            print(f"SKIP missing portrait: {spec['path']}", file=sys.stderr)
            continue
        img = Image.open(src_path)
        img_rgb = np.asarray(img.convert("RGB"), dtype=np.uint8)
        vis = vision_raw.get(str(src_path), {})
        detected = bool(vis.get("detected")) and not spec.get("face_occluded", False)

        entry: dict = {
            "key": spec["key"],
            "actor": spec["actor"],
            "role": spec["role"],
            "source_file": spec["path"],
            "source_sha256": sha256_file(src_path),
            "size": [img.width, img.height],
            "face_occluded": bool(spec.get("face_occluded", False)),
            "blink_enabled": bool(spec.get("blink_enabled", False)) and detected,
            "jali_enabled": detected and not bool(spec.get("face_occluded", False)),
            "chin_safe": bool(spec.get("chin_safe", False)),
            "base_emotion": spec["base_emotion"],
            "has_moustache": bool(spec.get("has_moustache", False)),
        }

        if detected and vis.get("leftEye") and vis.get("rightEye"):
            # Sort eyes & brows strictly by viewer-left vs viewer-right X
            e_pair = [vis["leftEye"], vis["rightEye"]]
            e_pair.sort(key=lambda pts: float(np.mean([p[0] for p in pts])))
            b_pair = [vis["leftEyebrow"], vis["rightEyebrow"]]
            b_pair.sort(key=lambda pts: float(np.mean([p[0] for p in pts])))

            entry["eye_l"] = _box_from_pts(e_pair[0], min_rx=0.012, min_ry=0.008)
            entry["eye_r"] = _box_from_pts(e_pair[1], min_rx=0.012, min_ry=0.008)
            entry["brow_l"] = _box_from_pts(b_pair[0], min_rx=0.025, min_ry=0.009)
            entry["brow_r"] = _box_from_pts(b_pair[1], min_rx=0.025, min_ry=0.009)
            entry["v13_eye"] = {
                "left": _derive_eye_contour(e_pair[0], b_pair[0], is_viewer_left=True),
                "right": _derive_eye_contour(e_pair[1], b_pair[1], is_viewer_left=False),
                "lash_style": 0.28,  # Natural masculine military lash weight
                "lash_rgb": [0.055, 0.042, 0.036],
            }
            entry["lip"] = _derive_lip_geometry(vis, spec, img_rgb)
            entry["glasses"] = _detect_glasses(spec, entry["eye_l"], entry["eye_r"], entry["brow_l"], entry["brow_r"])
            if spec.get("has_boom_mic"):
                entry["exclusion"] = _detect_boom_mic_exclusion(img_rgb, entry["lip"])
            else:
                entry["exclusion"] = None
            neck_piv_y = max(0.64, min(0.90, entry["lip"]["cy"] + entry["lip"]["chin_d_norm"] * entry["lip"]["w_half"] * 1.65))
            entry["neck_piv_y"] = round(neck_piv_y, 4)
        else:
            entry["eye_l"] = [0.43, 0.36, 0.02, 0.012]
            entry["eye_r"] = [0.57, 0.36, 0.02, 0.012]
            entry["brow_l"] = [0.43, 0.31, 0.04, 0.012]
            entry["brow_r"] = [0.57, 0.31, 0.04, 0.012]
            entry["v13_eye"] = None
            entry["lip"] = None
            entry["glasses"] = None
            entry["exclusion"] = None
            entry["neck_piv_y"] = 0.82

        # Build 512x512 sculpted PBR packed + camera-space normals/AO maps (fusing neural depth & face parsing!)
        slug = spec["key"].replace(":", "_")
        neural_dir = out_dir / "neural"
        n_depth = None
        n_parse = None
        if (neural_dir / f"{slug}_depth16.png").exists():
            n_depth = np.asarray(Image.open(neural_dir / f"{slug}_depth16.png"))
        if (neural_dir / f"{slug}_parse.png").exists():
            n_parse = np.asarray(Image.open(neural_dir / f"{slug}_parse.png").convert("L"), dtype=np.uint8)
        pbr_img, nrm_img = build_pbr_and_normal_maps(
            img, spec, entry, size=512, neural_depth=n_depth, parse_map=n_parse, donor_vision=vis
        )
        pbr_path = maps_dir / f"{slug}_pbr_packed.png"
        nrm_path = maps_dir / f"{slug}_normals_ao.png"
        pbr_img.save(pbr_path, format="PNG", optimize=True)
        nrm_img.save(nrm_path, format="PNG", optimize=True)
        entry["pbr_packed"] = f"maps/{pbr_path.name}"
        entry["pbr_packed_sha256"] = sha256_file(pbr_path)
        entry["normals_ao"] = f"maps/{nrm_path.name}"
        entry["normals_ao_sha256"] = sha256_file(nrm_path)
        entry["neural_depth"] = n_depth is not None
        entry["neural_parse"] = n_parse is not None
        entry["expressions"] = _build_locked_expressions(
            out_dir, slug, img, spec, entry, n_parse, expr_vision=vision_raw, donor_vision=vis
        )
        portraits_out[spec["key"]] = entry

        lip_info = (
            f"lip=({entry['lip']['cx']:.3f},{entry['lip']['cy']:.3f},wh={entry['lip']['w_half']:.3f},open={entry['lip']['base_open']:.2f})"
            if entry["lip"]
            else "occluded"
        )
        expr_keys = sorted(entry["expressions"].keys())
        print(
            f"  {spec['key']:18s} detected={detected} neural={entry['neural_depth']}/{entry['neural_parse']} exprs={expr_keys} {lip_info}",
            flush=True,
        )

    # 2b. Extract exact per-expression Apple Vision lip landmarks on every saved locked expression plate
    # so the JALI mouth aperture tracks each expression's exact smile/frown seam (zero double lips!).
    locked_expr_paths: list[tuple[str, str, Path]] = []
    spec_by_key = {s["key"]: s for s in PORTRAIT_SPECS}
    for key, entry in portraits_out.items():
        for slot, rel_p in (entry.get("expressions") or {}).items():
            ep = out_dir / rel_p
            if ep.exists():
                locked_expr_paths.append((key, slot, ep))
    if locked_expr_paths:
        print(f"Extracting per-expression Apple Vision lip geometry on {len(locked_expr_paths)} locked plates...", flush=True)
        locked_vis = run_apple_vision([p for _, _, p in locked_expr_paths])
        for key, slot, ep in locked_expr_paths:
            v = locked_vis.get(str(ep), {})
            if v.get("detected"):
                im_rgb_e = np.asarray(Image.open(ep).convert("RGB"), dtype=np.uint8)
                # Expression plates have their own mouth state (usually closed smile/frown);
                # do NOT inherit the neutral donor's `base_open_hint` (e.g. Wilson pose 1's 0.22)!
                expr_spec = dict(spec_by_key[key])
                expr_spec["base_open_hint"] = 0.0
                elip = _derive_lip_geometry(v, expr_spec, im_rgb_e)
                portraits_out[key].setdefault("expr_lips", {})[slot] = elip

    catalog = {
        "schema": 1,
        "engine": "vance_v26.3_abrams",
        "atlases": atlases_meta,
        "portraits": portraits_out,
    }
    catalog_path = out_dir / "catalog.json"
    catalog_path.write_text(json.dumps(catalog, indent=2, sort_keys=True) + "\n", encoding="utf-8")

    # 3. Build acoustic + emotion speech timing bank for all installed crew WAVs
    print("Extracting acoustic speech landmarks & emotion map across crew WAVs...", flush=True)
    timings = build_speech_timings(ROOT)
    timings_path = out_dir / "speech_timings.json"
    timings_path.write_text(json.dumps(timings, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
    print(
        f"VANCE_ASSETS_BUILT: {len(portraits_out)} portraits, {timings['cue_count']} voiced cues -> {out_dir}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
