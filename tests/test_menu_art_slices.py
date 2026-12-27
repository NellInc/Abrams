"""The low-memory menu reader must extract exactly the original JSON values."""
import base64
import hashlib
import json
from pathlib import Path
import re
import struct
import unittest
import zlib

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

    def test_title_crew(self):
        path = GODOT / "assets" / "title_crew_v1.json"
        if not path.exists():
            self.skipTest("Optional artwork absent: title_crew_v1.json")
        raw = path.read_bytes()
        self.assertIn(f'const FILE_SHA := "{hashlib.sha256(raw).hexdigest()}"',
                      (GODOT / "scripts" / "title_crew.gd").read_text())
        start = raw.index(b"\n") + 1
        values = iter(json.loads(raw)["data"])
        for man in json.loads(raw[:start] + b"]}")["men"]:
            points = man["vertices"]
            sizes = {"points": points * 12, "normals": points * 12, "bulk": points * 4, "uv": points * 8,
                     "joints": points * 16, "weights": points * 16, "index": man["triangles"] * 12}
            for name, (first, last, size) in man["blocks"].items():
                with self.subTest(man=man["name"], block=name):
                    text = raw[start + first:start + last].decode("ascii")
                    self.assertTrue(text == next(values), "Incorrect slice")
                    part = base64.b64decode(text, validate=True)
                    if name in sizes:
                        self.assertEqual((size, len(zlib.decompress(part))), (sizes[name], sizes[name]))
                    else:
                        self.assertEqual((size, part[:2]), (0, b"\xff\xd8"))
            self.assertLessEqual(set(sizes), set(man["blocks"]))
        self.assertIsNone(next(values, None))

    def test_title_station(self):
        path = GODOT / "assets" / "title_station_v1.json"
        if not path.exists():
            self.skipTest("Optional artwork absent: title_station_v1.json")
        raw = path.read_bytes()
        source = (GODOT / "scripts" / "vehicle.gd").read_text()
        self.assertIn(f'const STATION_SHA := "{hashlib.sha256(raw).hexdigest()}"', source)
        tones = json.loads(re.search(r"const STATION_TONES := (\{.*?\})", source, re.S).group(1))
        parts = json.loads(raw)["parts"]
        self.assertEqual({part["kind"].split(":")[-1] for part in parts}, set(tones))
        for part in parts:
            points, corners = part["vertices"], part["triangles"] * 3
            sizes = {"points": points * 12, "normals": points * 12, "shade": points, "edge": points,
                     "index": corners * 4}
            for name, size in sizes.items():
                with self.subTest(part=part["kind"], block=name):
                    text, length = part[name]
                    block = zlib.decompress(base64.b64decode(text, validate=True))
                    self.assertEqual((length, len(block)), (size, size))
            self.assertLess(max(struct.unpack(f"<{corners}i", block)), points)
