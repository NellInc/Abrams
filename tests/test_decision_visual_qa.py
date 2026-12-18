"""Offline unit tests for Abrams 3x3 contact-sheet Decision 2 visual QA."""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

from tools.decision_visual_qa import TILE_CHECKS, audit_contact_sheet, build_contact_sheet


def test_abrams_contact_sheet_and_mock_audit(tmp_path: Path) -> None:
    imgs = []
    for i in range(3):
        p = tmp_path / f"asset_{i}.png"
        Image.new("RGBA", (64, 64), (40 * i, 120, 80, 255)).save(p)
        imgs.append(p)

    png_bytes, mapping = build_contact_sheet(imgs, tile_size=128)
    assert png_bytes[:8] == b"\x89PNG\r\n\x1a\n"
    assert [m[0] for m in mapping] == ["T1", "T2", "T3"]

    def mock_opener(req, timeout):
        body = json.loads(req.data.decode())
        ans = {}
        for label, _ in mapping:
            for cid, _, _, _ in TILE_CHECKS:
                ans[f"{label}_{cid}"] = {"type": "noul", "noul": 0.85 if (label == "T2" and cid == "alpha_halo") else 0.02}
            ans[f"{label}_ship_quality"] = {"type": "score", "score": 1.1 if label == "T2" else 2.7}
        return 200, json.dumps({"answers": ans})

    results = audit_contact_sheet(imgs, api_key="AIzaTest", opener=mock_opener)
    assert len(results) == 3
    assert results[0].passed is True
    assert results[1].passed is False and "alpha_halo" in results[1].flagged_defects
    assert results[2].passed is True
