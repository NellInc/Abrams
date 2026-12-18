"""The low-memory menu reader must extract exactly the original JSON values."""
import hashlib
import json
from pathlib import Path
import re
import unittest

GODOT = Path(__file__).resolve().parents[1] / "godot"
SLICE = r"bytes\.slice\((\d+),\s*(\d+)\)"


class MenuArtSlices(unittest.TestCase):
    def check_export(self, script, asset, pin, fields):
        path = GODOT / "assets" / asset
        if not path.exists():
            self.skipTest(f"Optional artwork absent: {asset}")
        source = (GODOT / "scripts" / script).read_text()
        raw = path.read_bytes()
        self.assertIn(f'const {pin} := "{hashlib.sha256(raw).hexdigest()}"', source)
        original = json.loads(raw)
        self.assertEqual(set(fields), set(original))
        for name, pattern in fields.items():
            with self.subTest(field=name):
                match = re.search(pattern, source)
                self.assertIsNotNone(match)
                start, end = map(int, match.groups())
                part = raw[start:end]
                value = part.decode("ascii") if isinstance(original[name], str) else json.loads(part)
                self.assertTrue(value == original[name], f"Incorrect slice for {name}")

    def test_cover(self):
        self.check_export("cover_scene.gd", "cover_finish_v1.json", "FINISH_SHA", {
            name: rf"art\.{name}\s*=\s*(?:JSON\.parse_string\()?{SLICE}"
            for name in ("surface", "sky", "edges", "visibility")
        })

    def test_crew(self):
        self.check_export("vehicle.gd", "crew_portraits_v1.json", "PORTRAIT_SHA", {
            "reference": r"base64_to_raw\(" + SLICE,
            "tailoring": r"studio\.tailoring\s*=\s*JSON\.parse_string\(" + SLICE,
            "relief": r"studio\.relief\s*=\s*JSON\.parse_string\(" + SLICE,
            "face": r"portrait_" + SLICE + r" if entry\.portrait",
            "glove": r"if entry\.portrait else portrait_" + SLICE,
        })
