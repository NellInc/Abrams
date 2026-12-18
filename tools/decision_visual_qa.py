#!/usr/bin/env python3
"""3x3 Contact-Sheet Multimodal Gemini Decision 2 Visual QA Gate for Abrams.

Packs up to 9 game/art assets per 3x3 labeled contact sheet and evaluates 6 visual
defects per tile (54 visual decisions per single Gemini Decisions API call, 0 output
tokens, ~$0.0002 per sheet). Supports Direct Gemini (AIza...) or OpenRouter (sk-or-...)
BYOK with fail-closed error handling.
"""

from __future__ import annotations

import argparse
import base64
import io
import json
import os
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

from PIL import Image, ImageDraw

GEMINI_DECISIONS_URL = "https://generativelanguage.googleapis.com/v1beta/decisions"
OPENROUTER_DECISIONS_URL = "https://openrouter.ai/api/v1/decisions"
GEMINI_DECISION_MODEL = "gemini-decision-2"
OPENROUTER_DECISION_MODEL = "google/gemini-decision-2"

TILE_CHECKS: tuple[tuple[str, str, str, str], ...] = (
    (
        "alpha_halo",
        "Does tile {label} show visible green-screen/magenta/white edge halos, fringe, or background cutout bleed?",
        "Visible background halo, fringe, or cutout artifact around edges.",
        "Clean edges with no background halo or fringe.",
    ),
    (
        "clipping_crop",
        "Is the main tank, vehicle, portrait, or UI subject in tile {label} awkwardly clipped or cut off at the frame border?",
        "Subject is unintentionally clipped or truncated at tile boundary.",
        "Subject is cleanly framed inside the tile.",
    ),
    (
        "garbled_text",
        "Does tile {label} contain garbled, corrupted, unreadable, or AI-mangled text/labels/instruments?",
        "Garbled, misspelled, or corrupted text or gauges.",
        "No text present or all text/instruments are crisp and legible.",
    ),
    (
        "banding_noise",
        "Does tile {label} suffer severe color banding, compression blocks, checkerboarding, or severe visual noise?",
        "Severe banding, macroblocking, or visual corruption.",
        "Clean, coherent rendering appropriate for military/tactical game art.",
    ),
    (
        "style_mismatch",
        "Does tile {label} clash severely with cohesive grounded tactical armored-warfare game art (e.g. broken geometry, wrong palette)?",
        "Severely broken geometry, anatomy/chassis distortion, or clashing artifact.",
        "Coherent, credible tactical art asset.",
    ),
)


def detect_provider(api_key: str) -> str:
    return "openrouter" if str(api_key or "").strip().startswith("sk-or-") else "gemini"


def build_contact_sheet(paths: list[Path], tile_size: int = 384) -> tuple[bytes, list[tuple[str, Path]]]:
    """Compose up to 9 images onto a labeled 3x3 PNG contact sheet on checkerboard backdrop."""
    if not paths or len(paths) > 9:
        raise ValueError("Contact sheet expects 1 to 9 images")
    cols = 3
    rows = (len(paths) + 2) // 3
    sheet = Image.new("RGB", (cols * tile_size, rows * tile_size), (26, 30, 34))
    draw = ImageDraw.Draw(sheet)
    mapping: list[tuple[str, Path]] = []
    for idx, img_path in enumerate(paths):
        r, c = divmod(idx, cols)
        x0, y0 = c * tile_size, r * tile_size
        label = f"T{idx + 1}"
        mapping.append((label, img_path))
        # Subtle checkerboard behind transparent assets so alpha halos pop clearly
        for yy in range(y0, y0 + tile_size, 16):
            for xx in range(x0, x0 + tile_size, 16):
                if ((xx // 16) + (yy // 16)) % 2 == 0:
                    draw.rectangle([xx, yy, min(xx + 15, x0 + tile_size - 1), min(yy + 15, y0 + tile_size - 1)], fill=(42, 46, 52))
        with Image.open(img_path) as im:
            im_rgba = im.convert("RGBA")
            im_rgba.thumbnail((tile_size - 12, tile_size - 28), Image.Resampling.LANCZOS)
            px = x0 + (tile_size - im_rgba.width) // 2
            py = y0 + 22 + (tile_size - 28 - im_rgba.height) // 2
            sheet.paste(im_rgba, (px, py), im_rgba)
        draw.rectangle([x0, y0, x0 + tile_size - 1, y0 + 20], fill=(12, 16, 20))
        draw.text((x0 + 6, y0 + 4), f"{label}: {img_path.name[:34]}", fill=(235, 240, 245))
    buf = io.BytesIO()
    sheet.save(buf, format="PNG", optimize=True)
    return buf.getvalue(), mapping


@dataclass(frozen=True)
class AssetQAResult:
    path: str
    tile: str
    passed: bool
    ship_score_0_to_3: float
    defect_probs: dict[str, float]
    flagged_defects: tuple[str, ...]


def audit_contact_sheet(
    paths: list[Path],
    *,
    api_key: str,
    defect_threshold: float = 0.55,
    timeout_s: float = 45.0,
    opener: Callable[[urllib.request.Request, float], tuple[int, str]] | None = None,
) -> list[AssetQAResult]:
    """Audit 1..9 Abrams assets in ONE multimodal Gemini Decision 2 call."""
    key = str(api_key or "").strip()
    if not key:
        raise RuntimeError("Missing Gemini (AIza...) or OpenRouter (sk-or-...) API key")
    provider = detect_provider(key)
    model = OPENROUTER_DECISION_MODEL if provider == "openrouter" else GEMINI_DECISION_MODEL
    endpoint = OPENROUTER_DECISIONS_URL if provider == "openrouter" else GEMINI_DECISIONS_URL

    png_bytes, mapping = build_contact_sheet(paths)
    b64 = base64.b64encode(png_bytes).decode("ascii")

    questions: dict[str, Any] = {}
    for label, _ in mapping:
        for cid, instr, t_desc, f_desc in TILE_CHECKS:
            qid = f"{label}_{cid}"
            questions[qid] = {
                "type": "noul",
                "instructions": instr.format(label=label),
                "criteria": {"true_description": t_desc, "false_description": f_desc},
            }
        questions[f"{label}_ship_quality"] = {
            "type": "score",
            "instructions": f"Rate overall ship-readiness visual quality of tile {label} (0=broken, 3=ship-ready).",
            "criteria": [
                "0 - Broken/corrupted asset requiring immediate replacement.",
                "1 - Noticeable defects (halo, clipping, garbled text, or distortion).",
                "2 - Good usable asset with minor polish opportunities.",
                "3 - Crisp, cohesive, ship-ready game asset.",
            ],
        }

    if provider == "openrouter":
        or_qs: dict[str, Any] = {}
        for qid, q in questions.items():
            if q["type"] == "noul":
                or_qs[qid] = {
                    "type": "noul",
                    "instructions": q["instructions"],
                    "criteria": {
                        "true": q["criteria"]["true_description"],
                        "false": q["criteria"]["false_description"],
                    },
                }
            else:
                or_qs[qid] = q
        payload: dict[str, Any] = {
            "model": model,
            "state": [
                {"type": "text", "text": "Inspect each labeled tile T1..T9 of this Abrams game asset contact sheet."},
                {"type": "image_url", "image_url": {"url": f"data:image/png;base64,{b64}"}},
            ],
            "questions": or_qs,
        }
        headers = {"Content-Type": "application/json", "Authorization": f"Bearer {key}"}
    else:
        payload = {
            "model": model,
            "input": [
                {"type": "text", "text": "Inspect each labeled tile T1..T9 of this Abrams game asset contact sheet."},
                {"type": "image", "data": b64, "mime_type": "image/png"},
            ],
            "questions": questions,
        }
        headers = {"Content-Type": "application/json", "x-goog-api-key": key}

    req = urllib.request.Request(endpoint, data=json.dumps(payload).encode(), headers=headers, method="POST")
    if opener is not None:
        status, resp_text = opener(req, timeout_s)
    else:
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as resp:
                status, resp_text = resp.status, resp.read().decode()
        except urllib.error.HTTPError as exc:
            status, resp_text = exc.code, exc.read().decode(errors="replace")
    if status >= 400:
        raise RuntimeError(f"Decision 2 visual QA HTTP {status}: {resp_text[:250]}")

    ans = json.loads(resp_text)["answers"]
    results: list[AssetQAResult] = []
    for label, img_path in mapping:
        defects = {cid: round(float(ans[f"{label}_{cid}"]["noul"]), 4) for cid, _, _, _ in TILE_CHECKS}
        ship_score = round(float(ans[f"{label}_ship_quality"]["score"]), 4)
        flagged = tuple(k for k, v in defects.items() if v >= defect_threshold)
        results.append(
            AssetQAResult(
                path=str(img_path),
                tile=label,
                passed=(not flagged and ship_score >= 1.5),
                ship_score_0_to_3=ship_score,
                defect_probs=defects,
                flagged_defects=flagged,
            )
        )
    return results


def main() -> int:
    ap = argparse.ArgumentParser(description="Abrams 3x3 Contact-Sheet Gemini Decision 2 Visual QA")
    ap.add_argument("dir", type=Path, help="Directory of PNG/WebP/JPG assets to audit")
    ap.add_argument("--limit", type=int, default=27, help="Max assets to audit")
    args = ap.parse_args()
    key = (
        os.environ.get("GEMINI_API_KEY")
        or os.environ.get("OPENROUTER_API_KEY")
        or ""
    ).strip()
    imgs = sorted(p for p in args.dir.rglob("*") if p.suffix.lower() in (".png", ".webp", ".jpg"))[: args.limit]
    all_res: list[AssetQAResult] = []
    for i in range(0, len(imgs), 9):
        all_res.extend(audit_contact_sheet(imgs[i : i + 9], api_key=key))
    flagged = [r for r in all_res if not r.passed]
    print(json.dumps({"audited": len(all_res), "flagged": len(flagged), "items": [r.__dict__ for r in all_res]}, indent=2))
    return 1 if flagged else 0


if __name__ == "__main__":
    raise SystemExit(main())
